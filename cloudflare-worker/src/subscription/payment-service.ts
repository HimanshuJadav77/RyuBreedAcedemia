import { Env, SUBSCRIPTION_PLANS } from '../config';
import { FirestoreClient } from '../firebase/firestore';
import { AppError, ConflictError } from '../utils/errors';
import { addDays, nowIso, nowUtc } from '../utils/dates';

export class PaymentService {
  private env: Env;
  private firestore: FirestoreClient;

  constructor(env: Env, firestore: FirestoreClient) {
    this.env = env;
    this.firestore = firestore;
  }

  isConfigured(): boolean {
    return Boolean(
      this.env.RAZORPAY_KEY_ID &&
      this.env.RAZORPAY_KEY_SECRET &&
      this.env.RAZORPAY_KEY_ID.trim().length > 0 &&
      this.env.RAZORPAY_KEY_SECRET.trim().length > 0
    );
  }

  async createOrder(instituteId: string, planId: string, userUid: string) {
    const plan = SUBSCRIPTION_PLANS.find((p) => p.id === planId);
    if (!plan) {
      throw new AppError(`Invalid plan ID: ${planId}`, 400);
    }

    if (!this.isConfigured()) {
      return {
        success: false,
        configured: false,
        code: 'PAYMENT_GATEWAY_NOT_CONFIGURED',
        message:
          'Razorpay payment gateway credentials (RAZORPAY_KEY_ID / RAZORPAY_KEY_SECRET) are not configured on the backend. Subscriptions cannot be purchased yet. Please use the 7-day trial or contact institute administration.',
        planId: plan.id,
        amountINR: plan.priceINR,
      };
    }

    // Call Razorpay API to generate order
    const amountInPaise = plan.priceINR * 100;
    const authHeader = btoa(`${this.env.RAZORPAY_KEY_ID}:${this.env.RAZORPAY_KEY_SECRET}`);

    const res = await fetch('https://api.razorpay.com/v1/orders', {
      method: 'POST',
      headers: {
        Authorization: `Basic ${authHeader}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({
        amount: amountInPaise,
        currency: 'INR',
        receipt: `rcpt_${instituteId.substring(0, 8)}_${Date.now()}`,
        notes: {
          instituteId,
          planId: plan.id,
          requestedBy: userUid,
        },
      }),
    });

    if (!res.ok) {
      const err = await res.text();
      console.error('Razorpay order creation error:', err);
      throw new AppError('Failed to initialize payment order with gateway', 502);
    }

    const orderData = (await res.json()) as { id: string; amount: number; currency: string };

    // Record order in Firestore for tracking
    await this.firestore.setDocument(`institutes/${instituteId}/subscription_orders/${orderData.id}`, {
      orderId: orderData.id,
      instituteId,
      planId: plan.id,
      amount: plan.priceINR,
      currency: 'INR',
      status: 'created',
      createdAt: nowIso(),
    });

    return {
      success: true,
      configured: true,
      orderId: orderData.id,
      keyId: this.env.RAZORPAY_KEY_ID,
      amount: orderData.amount,
      currency: orderData.currency,
      planId: plan.id,
      planName: plan.name,
    };
  }

  async verifyPayment(params: {
    instituteId: string;
    planId: string;
    paymentId: string;
    orderId: string;
    signature: string;
    userUid: string;
    idempotencyKey?: string;
  }) {
    const { instituteId, planId, paymentId, orderId, signature, userUid } = params;

    if (!paymentId || !orderId || !signature) {
      throw new AppError('Missing paymentId, orderId, or signature for verification', 400);
    }

    const idempotencyKey = params.idempotencyKey || `pay_${paymentId}`;

    // Check idempotency cache (HI-SEC-010)
    const cachedIdempotency = await this.firestore.getDocument<{
      result: Record<string, unknown>;
      createdAt: string;
    }>(`subscription_idempotency/${idempotencyKey}`);

    if (cachedIdempotency?.result) {
      return cachedIdempotency.result;
    }

    if (!this.isConfigured()) {
      return {
        success: false,
        configured: false,
        code: 'PAYMENT_GATEWAY_NOT_CONFIGURED',
        message:
          'Payment verification is disabled: Razorpay credentials are not yet configured on the server. No fake activations are permitted.',
      };
    }

    // Check duplicate payment
    const existingPayment = await this.firestore.getDocument(
      `subscription_payments/${paymentId}`
    );
    if (existingPayment) {
      throw new ConflictError(`Payment ${paymentId} has already been processed and activated`);
    }

    // Verify HMAC-SHA256 signature
    const secret = this.env.RAZORPAY_KEY_SECRET!;
    const encoder = new TextEncoder();
    const keyData = encoder.encode(secret);
    const key = await crypto.subtle.importKey(
      'raw',
      keyData,
      { name: 'HMAC', hash: 'SHA-256' },
      false,
      ['sign']
    );

    const payload = `${orderId}|${paymentId}`;
    const signatureBuffer = await crypto.subtle.sign('HMAC', key, encoder.encode(payload));
    const expectedSignature = Array.from(new Uint8Array(signatureBuffer))
      .map((b) => b.toString(16).padStart(2, '0'))
      .join('');

    if (expectedSignature.toLowerCase() !== signature.trim().toLowerCase()) {
      throw new AppError('Invalid payment signature verification failed', 400, 'INVALID_SIGNATURE');
    }

    const plan = SUBSCRIPTION_PLANS.find((p) => p.id === planId) || SUBSCRIPTION_PLANS[0];
    const startAt = nowUtc();
    const endAt = addDays(startAt, plan.durationDays);
    const subscriptionId = `sub_${instituteId}_${Date.now()}`;
    const licenseKey = `LIC-PAID-${plan.id.toUpperCase()}-${Date.now().toString().slice(-6)}`;

    // Store payment
    await this.firestore.setDocument(`subscription_payments/${paymentId}`, {
      paymentId,
      instituteId,
      orderId,
      razorpayPaymentId: paymentId,
      amount: plan.priceINR,
      currency: 'INR',
      status: 'captured',
      verifiedAt: nowIso(),
      createdAt: nowIso(),
    });

    // Store subscription
    await this.firestore.setDocument(`subscriptions/${subscriptionId}`, {
      subscriptionId,
      instituteId,
      planId: plan.id,
      planName: plan.name,
      amount: plan.priceINR,
      currency: 'INR',
      status: 'active',
      startAt: startAt.toISOString(),
      endAt: endAt.toISOString(),
      source: 'razorpay',
      paymentId,
      licenseKey,
      createdBy: userUid,
      createdAt: nowIso(),
      updatedAt: nowIso(),
    });

    // Update institute
    await this.firestore.setDocument(`institutes/${instituteId}`, {
      subscriptionStatus: 'active',
      activeSubscriptionId: subscriptionId,
      planTier: plan.id,
      licenseKey,
      updatedAt: nowIso(),
    });

    // Update institute license
    await this.firestore.setDocument(`institutes/${instituteId}/license/current`, {
      licenseKey,
      planId: plan.id,
      status: 'active',
      isTrial: false,
      paymentId,
      activatedAt: startAt.toISOString(),
      validUntil: endAt.toISOString(),
      updatedAt: nowIso(),
    });

    // Audit log
    await this.firestore.setDocument(`subscription_audit_logs/log_${Date.now()}`, {
      action: 'PAYMENT_VERIFIED_SUBSCRIPTION_ACTIVATED',
      instituteId,
      performedBy: userUid,
      oldValue: 'pending_or_trial',
      newValue: `active_${plan.id}`,
      reason: `Razorpay payment verified: ${paymentId}`,
      timestamp: nowIso(),
    });

    const result = {
      success: true,
      configured: true,
      subscriptionId,
      licenseKey,
      planId: plan.id,
      status: 'active',
      validUntil: endAt.toISOString(),
    };

    // Store idempotency record for duplicate request safety (HI-SEC-010)
    await this.firestore.setDocument(`subscription_idempotency/${idempotencyKey}`, {
      result,
      paymentId,
      orderId,
      instituteId,
      createdAt: nowIso(),
    });

    return result;
  }
}

