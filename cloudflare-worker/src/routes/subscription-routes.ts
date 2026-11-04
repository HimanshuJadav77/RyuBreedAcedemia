import { Env } from '../config';
import { FirestoreClient } from '../firebase/firestore';
import { FirebaseTokenPayload, verifyFirebaseIdToken } from '../auth/firebase-token';
import { SubscriptionService } from '../subscription/subscription-service';
import { TrialService } from '../subscription/trial-service';
import { PaymentService } from '../subscription/payment-service';
import { jsonResponse } from '../utils/response';
import { UnauthorizedError, AppError } from '../utils/errors';
import { assertRequiredString } from '../utils/validation';

async function authenticateRequest(
  request: Request,
  env: Env
): Promise<{ user: FirebaseTokenPayload; instituteId: string }> {
  const authHeader = request.headers.get('Authorization');
  if (!authHeader || !authHeader.startsWith('Bearer ')) {
    throw new UnauthorizedError('Missing or malformed Authorization header');
  }

  const token = authHeader.substring(7).trim();
  // Pass env for token revocation / account disabled check
  const user = await verifyFirebaseIdToken(token, env.FIREBASE_PROJECT_ID, env);

  // Derive or assert institute association
  // In RyuBreed Academia, institute owner UID is user.uid
  const instituteId = user.uid;

  return { user, instituteId };
}

export async function handleSubscriptionStatus(
  request: Request,
  env: Env,
  firestore: FirestoreClient,
  origin = '*'
): Promise<Response> {
  const { instituteId } = await authenticateRequest(request, env);
  const service = new SubscriptionService(firestore);
  const status = await service.getSubscriptionStatus(instituteId);

  return jsonResponse({ success: true, data: status }, 200, origin);
}

export async function handleStartTrial(
  request: Request,
  env: Env,
  firestore: FirestoreClient,
  origin = '*'
): Promise<Response> {
  const { user, instituteId } = await authenticateRequest(request, env);
  const trialService = new TrialService(firestore);
  const result = await trialService.startAutomaticTrial(instituteId, user.uid);

  return jsonResponse({ success: true, data: result }, 200, origin);
}

export async function handleRefreshSubscription(
  request: Request,
  env: Env,
  firestore: FirestoreClient,
  origin = '*'
): Promise<Response> {
  const { instituteId } = await authenticateRequest(request, env);
  const service = new SubscriptionService(firestore);
  const status = await service.getSubscriptionStatus(instituteId);

  return jsonResponse({ success: true, refreshed: true, data: status }, 200, origin);
}

export async function handleCreateOrder(
  request: Request,
  env: Env,
  firestore: FirestoreClient,
  origin = '*'
): Promise<Response> {
  const { user, instituteId } = await authenticateRequest(request, env);
  const body = (await request.json().catch(() => ({}))) as Record<string, unknown>;
  const planId = assertRequiredString(body.planId, 'planId');

  const paymentService = new PaymentService(env, firestore);
  const orderResult = await paymentService.createOrder(instituteId, planId, user.uid);

  return jsonResponse({ success: orderResult.success, data: orderResult }, 200, origin);
}

export async function handleVerifyPayment(
  request: Request,
  env: Env,
  firestore: FirestoreClient,
  origin = '*'
): Promise<Response> {
  const { user, instituteId } = await authenticateRequest(request, env);
  const body = (await request.json().catch(() => ({}))) as Record<string, unknown>;

  const planId = assertRequiredString(body.planId, 'planId');
  const paymentId = assertRequiredString(body.paymentId, 'paymentId');
  const orderId = assertRequiredString(body.orderId, 'orderId');
  const signature = assertRequiredString(body.signature, 'signature');

  const paymentService = new PaymentService(env, firestore);
  const verifyResult = await paymentService.verifyPayment({
    instituteId,
    planId,
    paymentId,
    orderId,
    signature,
    userUid: user.uid,
  });

  return jsonResponse({ success: verifyResult.success, data: verifyResult }, 200, origin);
}

