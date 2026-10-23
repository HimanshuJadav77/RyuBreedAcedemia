/**
 * RyuBreed Academia — Trusted Server-Side Payment & License Engine (Node.js 22)
 * 
 * SECURITY MANDATE:
 * 1. Razorpay Key Secret is NEVER exposed to Flutter clients.
 * 2. Orders are created securely on the backend with correct INR pricing.
 * 3. Payment signatures are verified using HMAC-SHA256 in this secure environment.
 * 4. Payment status ('captured'), currency ('INR'), and order matching are verified with Razorpay API.
 * 5. Idempotency guarantees prevent duplicate fulfillment or re-use of payment IDs.
 * 6. Tenant isolation guarantees payments can never activate another institute's subscription.
 * 7. Licenses are minted using Firebase Admin SDK, bypassing client-side Firestore rules.
 */

const { onCall, HttpsError } = require("firebase-functions/v2/https");
const { defineSecret } = require("firebase-functions/params");
const admin = require("firebase-admin");
const crypto = require("crypto");
const Razorpay = require("razorpay");

admin.initializeApp();
const db = admin.firestore();

// Define secrets using Firebase-supported Secret Manager
const razorpayKeyId = defineSecret("RAZORPAY_KEY_ID");
const razorpayKeySecret = defineSecret("RAZORPAY_KEY_SECRET");

// Supported Plan Catalog (Prices in Paise, Currency INR)
// Razorpay requires integer amounts in smallest currency unit: 1 INR = 100 Paise
const PLAN_CATALOG = {
  core99: {
    id: "core99",
    name: "RyuBreed Core ₹99",
    monthlyAmount: 9900,   // ₹99.00
    annualAmount: 94800,   // ₹79/mo * 12 = ₹948.00
    currency: "INR",
  },
  smart199: {
    id: "smart199",
    name: "RyuBreed Smart ₹199",
    monthlyAmount: 19900,  // ₹199.00
    annualAmount: 190800,  // ₹159/mo * 12 = ₹1,908.00
    currency: "INR",
  },
};

/**
 * Helper to resolve credentials from Firebase Secret Manager or process.env (Emulator fallback)
 */
function getRazorpayCredentials() {
  const keyId = razorpayKeyId.value() || process.env.RAZORPAY_KEY_ID;
  const keySecret = razorpayKeySecret.value() || process.env.RAZORPAY_KEY_SECRET;

  if (!keyId || !keySecret) {
    throw new HttpsError(
      "failed-precondition",
      "Razorpay merchant credentials are not configured in Firebase Secret Manager."
    );
  }

  return { keyId, keySecret };
}

/**
 * Callable Function 1: createSubscriptionOrder
 * 
 * Creates a server-verified Razorpay Order with strict INR plan pricing.
 * 
 * Request Data:
 * {
 *   instituteId: string,
 *   planId: 'core99' | 'smart199'
 * }
 */
exports.createSubscriptionOrder = onCall(
  { secrets: [razorpayKeyId, razorpayKeySecret] },
  async (request) => {
    // 1. Authenticate Caller
    if (!request.auth || !request.auth.uid) {
      throw new HttpsError("unauthenticated", "Authentication required to create subscription order.");
    }

    const { instituteId, planId } = request.data || {};

    if (!instituteId || !planId) {
      throw new HttpsError("invalid-argument", "Missing required parameters: instituteId, planId.");
    }

    // 2. Multi-tenant Authorization: Caller must own the target institute
    if (request.auth.uid !== instituteId) {
      throw new HttpsError("permission-denied", "You are not authorized to create orders for this institute.");
    }

    // 3. Plan Lookup
    const plan = PLAN_CATALOG[planId.toLowerCase()];
    if (!plan) {
      throw new HttpsError("invalid-argument", `Unsupported plan tier: ${planId}.`);
    }

    // 4. Determine Billing Cycle & Amount (in Paise)
    const isAnnual = Boolean(request.data?.isAnnual);
    const amount = isAnnual ? plan.annualAmount : plan.monthlyAmount;

    // 5. Initialize Razorpay Client
    const { keyId, keySecret } = getRazorpayCredentials();
    const razorpay = new Razorpay({ key_id: keyId, key_secret: keySecret });

    try {
      const receipt = `rcpt_${instituteId.substring(0, 8)}_${Date.now()}`;
      const orderOptions = {
        amount,
        currency: "INR",
        receipt,
        notes: {
          instituteId,
          planId: plan.id,
          isAnnual: String(isAnnual),
          createdBy: request.auth.uid,
        },
      };

      const order = await razorpay.orders.create(orderOptions);

      // 6. Store pending order in Firestore under institute subcollection
      await db
        .collection("institutes")
        .doc(instituteId)
        .collection("subscription_orders")
        .doc(order.id)
        .set({
          orderId: order.id,
          instituteId,
          planId: plan.id,
          isAnnual,
          amount,
          currency: "INR",
          receipt: order.receipt,
          status: "created",
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
          createdBy: request.auth.uid,
        });

      return {
        success: true,
        orderId: order.id,
        amount,
        currency: "INR",
        keyId, // Safe public key ID for Flutter Razorpay SDK
        planId: plan.id,
        isAnnual,
      };
    } catch (err) {
      console.error("Error creating Razorpay order:", err);
      throw new HttpsError("internal", "Failed to create payment order with gateway: " + err.message);
    }
  }
);

/**
 * Callable Function 2: verifyAndActivateSubscription
 * 
 * Verifies Razorpay payment signature, payment status ('captured'), order matching,
 * amount, currency, and idempotency, then atomically mints license via Admin SDK.
 * 
 * Request Data:
 * {
 *   instituteId: string,
 *   planId: 'core99' | 'smart199',
 *   paymentId: string,
 *   orderId: string,
 *   signature: string
 * }
 */
exports.verifyAndActivateSubscription = onCall(
  { secrets: [razorpayKeyId, razorpayKeySecret] },
  async (request) => {
    // 1. Authenticate Caller
    if (!request.auth || !request.auth.uid) {
      throw new HttpsError("unauthenticated", "Authentication required to activate subscription.");
    }

    const { instituteId, planId, paymentId, orderId, signature } = request.data || {};

    if (!instituteId || !planId || !paymentId || !orderId || !signature) {
      throw new HttpsError(
        "invalid-argument",
        "Missing required parameters: instituteId, planId, paymentId, orderId, signature."
      );
    }

    // 2. Tenant Isolation: Caller must own the target institute
    if (request.auth.uid !== instituteId) {
      throw new HttpsError("permission-denied", "Unauthorized attempt to activate another institute's subscription.");
    }

    const plan = PLAN_CATALOG[planId.toLowerCase()];
    if (!plan) {
      throw new HttpsError("invalid-argument", `Unsupported plan tier: ${planId}.`);
    }

    // 3. Idempotency Check: Prevent duplicate processing of the same payment ID
    const processedPaymentRef = db
      .collection("institutes")
      .doc(instituteId)
      .collection("processed_payments")
      .doc(paymentId);

    const processedDoc = await processedPaymentRef.get();
    if (processedDoc.exists) {
      console.log(`Payment ${paymentId} was already fulfilled. Returning existing license.`);
      return {
        success: true,
        alreadyProcessed: true,
        licenseKey: processedDoc.data().licenseKey,
        planId: processedDoc.data().planId,
      };
    }

    // 4. Order Verification: Ensure order was created for this institute
    const orderRef = db
      .collection("institutes")
      .doc(instituteId)
      .collection("subscription_orders")
      .doc(orderId);

    const orderDoc = await orderRef.get();
    if (!orderDoc.exists) {
      throw new HttpsError("not-found", "Order record not found for this institute.");
    }

    const orderData = orderDoc.data();
    if (orderData.instituteId !== instituteId) {
      throw new HttpsError("permission-denied", "Order ownership mismatch.");
    }

    if (orderData.planId !== plan.id) {
      throw new HttpsError("invalid-argument", "Plan tier mismatch between order and activation request.");
    }

    // 5. Cryptographic HMAC-SHA256 Signature Verification
    const { keyId, keySecret } = getRazorpayCredentials();
    const expectedSignature = crypto
      .createHmac("sha256", keySecret)
      .update(`${orderId}|${paymentId}`)
      .digest("hex");

    if (expectedSignature !== signature) {
      console.warn(`SECURITY ALERT: Invalid signature for payment ${paymentId} on order ${orderId}`);
      throw new HttpsError("permission-denied", "Invalid cryptographic payment signature.");
    }

    // 6. Direct Razorpay API Status & Order Matching Verification
    const razorpay = new Razorpay({ key_id: keyId, key_secret: keySecret });
    let paymentRecord;
    try {
      paymentRecord = await razorpay.payments.fetch(paymentId);
    } catch (err) {
      console.error("Error fetching payment from Razorpay API:", err);
      throw new HttpsError("internal", "Could not verify payment with gateway: " + err.message);
    }

    // Check order ID matching
    if (paymentRecord.order_id !== orderId) {
      throw new HttpsError("invalid-argument", "Payment order ID mismatch.");
    }

    // Check currency
    if (paymentRecord.currency !== "INR") {
      throw new HttpsError("invalid-argument", `Invalid currency: ${paymentRecord.currency}. Expected INR.`);
    }

    const isAnnual = orderData.isAnnual === true || orderData.isAnnual === "true" || Boolean(request.data?.isAnnual);
    const expectedAmount = isAnnual ? plan.annualAmount : plan.monthlyAmount;

    // Check amount
    if (paymentRecord.amount < expectedAmount) {
      throw new HttpsError(
        "invalid-argument",
        `Paid amount (${paymentRecord.amount / 100}) is less than plan price (${expectedAmount / 100}).`
      );
    }

    // Check capture status
    if (paymentRecord.status !== "captured") {
      if (paymentRecord.status === "authorized") {
        // Auto-capture authorized payment server-side
        await razorpay.payments.capture(paymentId, expectedAmount, "INR");
      } else {
        throw new HttpsError(
          "failed-precondition",
          `Payment is not captured. Current status: ${paymentRecord.status}`
        );
      }
    }

    // 7. Atomic License Issuance via Firebase Admin SDK
    const now = admin.firestore.Timestamp.now();
    const validUntilDate = new Date();
    if (isAnnual) {
      validUntilDate.setFullYear(validUntilDate.getFullYear() + 1); // 1-year entitlement
    } else {
      validUntilDate.setMonth(validUntilDate.getMonth() + 1); // 1-month entitlement
    }
    const validUntil = admin.firestore.Timestamp.fromDate(validUntilDate);

    const randomSuffix = Math.floor(100000 + Math.random() * 900000);
    const licenseKey = `LIC-RYU-${plan.id.toUpperCase()}-${randomSuffix}`;

    const batch = db.batch();

    // Mark order completed
    batch.update(orderRef, {
      status: "completed",
      paymentId,
      completedAt: now,
    });

    // Save idempotency log
    batch.set(processedPaymentRef, {
      paymentId,
      orderId,
      instituteId,
      planId: plan.id,
      amount: plan.amount,
      licenseKey,
      processedAt: now,
    });

    // Write verified license document
    const licenseRef = db
      .collection("institutes")
      .doc(instituteId)
      .collection("license")
      .doc("current");

    batch.set(
      licenseRef,
      {
        licenseKey,
        planId: plan.id,
        paymentId,
        orderId,
        status: "active",
        activatedAt: now,
        validUntil,
        verifiedBy: "trusted_server_cloud_function_v2",
      },
      { merge: true }
    );

    // Update root institute profile plan tier
    const instituteRef = db.collection("institutes").doc(instituteId);
    batch.update(instituteRef, {
      planTier: plan.id,
      licenseKey,
      updatedAt: now,
    });

    await batch.commit();

    console.log(`Successfully activated ${plan.id} license (${licenseKey}) for institute ${instituteId}`);

    return {
      success: true,
      licenseKey,
      planId: plan.id,
      validUntil: validUntil.toMillis(),
    };
  }
);
