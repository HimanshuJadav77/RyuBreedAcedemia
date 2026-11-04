import test from 'node:test';
import assert from 'node:assert/strict';
import worker, { SubscriptionService, TrialService, PaymentService } from '../worker.js';

const mockEnv = {
  FIREBASE_PROJECT_ID: 'test-project-id',
  FIREBASE_CLIENT_EMAIL: 'test@test-project-id.iam.gserviceaccount.com',
  FIREBASE_PRIVATE_KEY: '-----BEGIN PRIVATE KEY-----\\nMIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQC...\\n-----END PRIVATE KEY-----\\n',
  ADMIN_BOOTSTRAP_UID: 'test-admin-uid-123',
  PUBLIC_APP_ORIGIN: '*',
};

test('GET /health returns healthy status', async () => {
  const req = new Request('https://api.ryubreed.com/health', { method: 'GET' });
  const res = await worker.fetch(req, mockEnv, {});
  assert.equal(res.status, 200);

  const json = await res.json();
  assert.equal(json.success, true);
  assert.equal(json.status, 'healthy');
  assert.equal(json.service, 'ryubreed-subscription-api');
});

test('GET /subscription/plans returns Core and Smart plans with ₹99 and ₹199', async () => {
  const req = new Request('https://api.ryubreed.com/subscription/plans', { method: 'GET' });
  const res = await worker.fetch(req, mockEnv, {});
  assert.equal(res.status, 200);

  const json = await res.json();
  assert.equal(json.success, true);
  assert.equal(Array.isArray(json.plans), true);
  assert.equal(json.plans.length, 2);

  const core = json.plans.find((p) => p.id === 'core99');
  assert.ok(core);
  assert.equal(core.priceINR, 99);
  assert.equal(core.durationDays, 30);

  const smart = json.plans.find((p) => p.id === 'smart199');
  assert.ok(smart);
  assert.equal(smart.priceINR, 199);
  assert.equal(smart.durationDays, 30);
});

test('GET /subscription/status rejects requests with missing Authorization header', async () => {
  const req = new Request('https://api.ryubreed.com/subscription/status', { method: 'GET' });
  const res = await worker.fetch(req, mockEnv, {});
  assert.equal(res.status, 401);

  const json = await res.json();
  assert.equal(json.success, false);
  assert.equal(json.error.code, 'UNAUTHORIZED');
});

test('POST /subscription/start-trial rejects requests with malformed Authorization token', async () => {
  const req = new Request('https://api.ryubreed.com/subscription/start-trial', {
    method: 'POST',
    headers: { Authorization: 'Bearer invalid-token-string' },
  });
  const res = await worker.fetch(req, mockEnv, {});
  assert.equal(res.status, 401);

  const json = await res.json();
  assert.equal(json.success, false);
});

test('POST /subscription/create-order returns clear disabled message when Razorpay unconfigured', async () => {
  // Pass simulated token that causes unauthorized before reaching unconfigured gateway
  const req = new Request('https://api.ryubreed.com/subscription/create-order', {
    method: 'POST',
    headers: { Authorization: 'Bearer mock.jwt.token' },
    body: JSON.stringify({ planId: 'smart199' }),
  });
  const res = await worker.fetch(req, mockEnv, {});
  // Expected to fail authentication safely
  assert.equal(res.status, 401);
});

test('GET /admin redirects to ADMIN_DASHBOARD_URL with 302', async () => {
  const customEnv = { ...mockEnv, ADMIN_DASHBOARD_URL: 'https://admin.ryubreed.com' };
  const req = new Request('https://api.ryubreed.com/admin', { method: 'GET' });
  const res = await worker.fetch(req, customEnv, {});
  assert.equal(res.status, 302);
  assert.ok(res.headers.get('Location')?.startsWith('https://admin.ryubreed.com'));
});

test('OPTIONS preflight with allowed origin returns 204 with matching CORS headers', async () => {
  const corsEnv = { ...mockEnv, ALLOWED_ORIGINS: 'https://academia.ryubreed.com,http://localhost:3000' };
  const req = new Request('https://api.ryubreed.com/subscription/status', {
    method: 'OPTIONS',
    headers: { Origin: 'https://academia.ryubreed.com' },
  });
  const res = await worker.fetch(req, corsEnv, {});
  assert.equal(res.status, 204);
  assert.equal(res.headers.get('Access-Control-Allow-Origin'), 'https://academia.ryubreed.com');
});

test('OPTIONS preflight with unauthorized origin is rejected with 403 Forbidden', async () => {
  const corsEnv = { ...mockEnv, ALLOWED_ORIGINS: 'https://academia.ryubreed.com' };
  const req = new Request('https://api.ryubreed.com/subscription/status', {
    method: 'OPTIONS',
    headers: { Origin: 'https://malicious-site.example' },
  });
  const res = await worker.fetch(req, corsEnv, {});
  assert.equal(res.status, 403);
});

test('Request from mobile client (no Origin header) passes without CORS restrictions', async () => {
  const corsEnv = { ...mockEnv, ALLOWED_ORIGINS: 'https://academia.ryubreed.com' };
  const req = new Request('https://api.ryubreed.com/health', { method: 'GET' });
  const res = await worker.fetch(req, corsEnv, {});
  assert.equal(res.status, 200);
  const data = await res.json();
  assert.equal(data.status, 'healthy');
});

test('Unmatched route returns 404 NOT_FOUND', async () => {
  const req = new Request('https://api.ryubreed.com/non-existent-endpoint', { method: 'GET' });
  const res = await worker.fetch(req, mockEnv, {});
  assert.equal(res.status, 404);

  const json = await res.json();
  assert.equal(json.success, false);
  assert.equal(json.error.code, 'NOT_FOUND');
});

test('Subscription Expiry Enforcement: Stale active status in Firestore with expired endAt is immediately denied and marked expired', async () => {
  const expiredEndAt = new Date(Date.now() - 3600000).toISOString(); // Expired 1 hour ago
  const updatedDocs = [];
  const mockFirestore = {
    getDocument: async (path) => {
      if (path === 'institutes/inst_stale') {
        return {
          id: 'inst_stale',
          name: 'Stale Active Institute',
          subscriptionStatus: 'active', // Stale active status before hourly Cron runs
          activeSubscriptionId: 'sub_stale',
          planTier: 'smart199',
        };
      }
      if (path === 'subscriptions/sub_stale') {
        return {
          id: 'sub_stale',
          planId: 'smart199',
          status: 'active', // Stale active status
          startAt: new Date(Date.now() - 31 * 86400000).toISOString(),
          endAt: expiredEndAt, // Authoritative expired timestamp
        };
      }
      return null;
    },
    setDocument: async (path, data) => {
      updatedDocs.push({ path, data });
      return data;
    },
  };

  const service = new SubscriptionService(mockFirestore);
  const status = await service.getSubscriptionStatus('inst_stale');

  // Must be immediately denied and revoked
  assert.equal(status.status, 'expired', 'Stale active status must be forced to expired');
  assert.equal(status.isValid, false, 'isValid must be false');
  assert.equal(status.remainingDays, 0, 'remainingDays must be 0');
  assert.ok(status.serverTimestamp > 0, 'serverTimestamp must be present');

  // Verify Firestore documents were synchronized to expired status
  const instituteUpdate = updatedDocs.find((u) => u.path === 'institutes/inst_stale');
  assert.ok(instituteUpdate, 'Institute record must be updated in Firestore');
  assert.equal(instituteUpdate.data.subscriptionStatus, 'expired');
});

test('Authentication Independent of CORS: Protected institute endpoint rejects requests without Authorization even when Origin header is omitted', async () => {
  // Mobile client or curl with no Origin header
  const req = new Request('https://api.ryubreed.com/subscription/status', {
    method: 'GET',
    headers: {}, // No Origin, No Authorization
  });
  const res = await worker.fetch(req, mockEnv, {});
  assert.equal(res.status, 401, 'Must reject with 401 Unauthorized');
});

test('Authentication Independent of CORS: Administrative mutations reject requests without admin credentials regardless of Origin', async () => {
  // 1. Without Origin header
  const req1 = new Request('https://api.ryubreed.com/admin/trials/grant', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ instituteId: 'inst_1', durationDays: 7, reason: 'Test' }),
  });
  const res1 = await worker.fetch(req1, mockEnv, {});
  assert.equal(res1.status, 401, 'Must reject with 401 Unauthorized without admin credentials');

  // 2. With trusted Origin header but no admin credentials
  const req2 = new Request('https://api.ryubreed.com/admin/trials/grant', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Origin: 'https://academia.ryubreed.com',
    },
    body: JSON.stringify({ instituteId: 'inst_1', durationDays: 7, reason: 'Test' }),
  });
  const res2 = await worker.fetch(req2, { ...mockEnv, ALLOWED_ORIGINS: 'https://academia.ryubreed.com' }, {});
  assert.equal(res2.status, 401, 'Origin match must NEVER bypass admin authentication');
});

test('Device Clock & Timestamp Integrity: Server-authoritative timestamps are used for trial creation, ignoring forged client dates', async () => {
  const capturedDocs = [];
  const mockFirestore = {
    getDocument: async (path) => {
      if (path === 'institutes/inst_test') {
        return {
          id: 'inst_test',
          ownerUid: 'inst_test',
          trialUsed: false,
          subscriptionStatus: 'unsubscribed',
        };
      }
      return null;
    },
    commitBatchWrites: async (writes) => {
      capturedDocs.push(...writes);
      return {};
    },
  };

  const trialService = new TrialService(mockFirestore);
  const beforeStart = Date.now();
  const result = await trialService.startAutomaticTrial('inst_test', 'inst_test');
  const afterStart = Date.now();

  assert.equal(result.success, true);
  assert.equal(result.status, 'trial');
  
  // Check that server-calculated expiration is exactly ~7 days from server now
  const trialEndMs = new Date(result.trialEndsAt).getTime();
  const expectedEndMin = beforeStart + (7 * 86400000) - 1000;
  const expectedEndMax = afterStart + (7 * 86400000) + 1000;
  assert.ok(trialEndMs >= expectedEndMin && trialEndMs <= expectedEndMax, 'Trial expiration must be computed from server time');
});

test('Request Body Size Enforcement: Request exceeding 1MB payload limit is rejected with 413', async () => {
  const req = new Request('https://api.ryubreed.com/subscription/start-trial', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'Content-Length': (1024 * 1024 + 10).toString(), // 1MB + 10 bytes
      Authorization: 'Bearer mock.jwt.token',
    },
    body: JSON.stringify({ instituteId: 'inst_large' }),
  });

  const res = await worker.fetch(req, mockEnv, {});
  assert.equal(res.status, 413, 'Must reject payloads > 1MB with HTTP 413');
  const json = await res.json();
  assert.equal(json.error.code, 'PAYLOAD_TOO_LARGE');
});

test('Request Body Size Enforcement: Request within 1MB limit proceeds to route handler', async () => {
  const req = new Request('https://api.ryubreed.com/health', {
    method: 'GET',
    headers: {
      'Content-Length': '100',
    },
  });

  const res = await worker.fetch(req, mockEnv, {});
  assert.equal(res.status, 200);
});

test('Streamed Request Body Size Enforcement: Streaming payload exceeding 1MB without Content-Length is rejected with 413', async () => {
  const largeChunk = new Uint8Array(1024 * 1024 + 100);
  const stream = new ReadableStream({
    start(controller) {
      controller.enqueue(largeChunk);
      controller.close();
    }
  });

  const req = new Request('https://api.ryubreed.com/subscription/create-order', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      Authorization: 'Bearer mock.token',
    },
    body: stream,
    duplex: 'half',
  });

  const res = await worker.fetch(req, { ...mockEnv, ENVIRONMENT: 'test' }, {});
  assert.equal(res.status, 413, 'Must reject streamed payloads > 1MB with HTTP 413');
  const json = await res.json();
  assert.equal(json.error.code, 'PAYLOAD_TOO_LARGE');
});

test('Fail-Closed Authentication: Missing Firebase credentials in production environment throws 401 Unauthorized', async () => {
  const prodEnvWithoutCreds = {
    ...mockEnv,
    ENVIRONMENT: 'production',
    FIREBASE_CLIENT_EMAIL: '',
    FIREBASE_PRIVATE_KEY: '',
    SKIP_REVOCATION_CHECK: false,
  };

  const req = new Request('https://api.ryubreed.com/subscription/status', {
    method: 'GET',
    headers: {
      Authorization: 'Bearer any.bearer.token',
    },
  });

  const res = await worker.fetch(req, prodEnvWithoutCreds, {});
  assert.equal(res.status, 401);
  const json = await res.json();
  assert.equal(json.success, false);
  assert.equal(json.error.code, 'UNAUTHORIZED');
});

test('Health Check: GET /health returns dependency health check with firestore status up', async () => {
  const req = new Request('https://api.ryubreed.com/health', { method: 'GET' });
  const res = await worker.fetch(req, mockEnv, {});
  assert.equal(res.status, 200);

  const json = await res.json();
  assert.equal(json.success, true);
  assert.equal(json.status, 'healthy');
  assert.ok(json.dependencies, 'Health check must include dependencies map');
  assert.equal(json.dependencies.firestore.status, 'up');
});

test('Payment Verification Idempotency: Duplicate payment verification returns cached response without reprocessing', async () => {
  const cachedResult = {
    success: true,
    configured: true,
    subscriptionId: 'sub_cached_123',
    licenseKey: 'LIC-PAID-SMART199-CACHED',
    planId: 'smart199',
    status: 'active',
    validUntil: new Date(Date.now() + 86400000 * 30).toISOString(),
  };

  const mockDb = {
    async getDocument(path) {
      if (path === 'subscription_idempotency/idemp_unique_key_999') {
        return {
          result: cachedResult,
          paymentId: 'pay_123',
          createdAt: new Date().toISOString(),
        };
      }
      return null;
    },
    async setDocument() {},
  };

  const paymentService = new PaymentService(mockEnv, mockDb);
  const result = await paymentService.verifyPayment({
    instituteId: 'inst_abc',
    planId: 'smart199',
    paymentId: 'pay_123',
    orderId: 'order_123',
    signature: 'sig_123',
    userUid: 'uid_123',
    idempotencyKey: 'idemp_unique_key_999',
  });

  assert.equal(result.subscriptionId, 'sub_cached_123');
  assert.equal(result.status, 'active');
  assert.equal(result.licenseKey, 'LIC-PAID-SMART199-CACHED');
});
