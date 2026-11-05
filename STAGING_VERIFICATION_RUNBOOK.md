# RyuBreed Academia — Staging & Production Verification Runbook

**Version**: 1.0.0  
**Target Environment**: Staging / Production Pre-Flight  
**Architecture**: Flutter (Client) + Cloudflare Worker (Authoritative Subscriptions) + Node.js (Admin Dashboard) + SQLite (Local-First DB) + Firebase (Auth, Firestore, FCM on Spark Tier)  

---

## 1. Prerequisites & Environment Setup

### 1.1 Cloudflare Worker Configuration
Deploy the generated standalone bundle `cloudflare-worker/worker.js` via the Cloudflare Dashboard Quick Editor. Ensure the following environment variables and secrets are configured:

| Variable | Type | Description | Staging Value |
| :--- | :--- | :--- | :--- |
| `FIREBASE_PROJECT_ID` | String | Firebase Project ID | e.g. `ryubreed-staging` |
| `FIREBASE_CLIENT_EMAIL` | String | Service Account Client Email | e.g. `firebase-adminsdk@...` |
| `FIREBASE_PRIVATE_KEY` | Secret | Service Account RSA Private Key | `-----BEGIN PRIVATE KEY-----\n...` |
| `ADMIN_BOOTSTRAP_UID` | String | Initial Administrator UID | e.g. `admin_super_user_01` |
| `ADMIN_API_KEY` | Secret | Shared API Key for Dashboard Calls | Strong random token (32+ chars) |
| `ADMIN_DASHBOARD_URL` | String | External URL of Admin Dashboard | e.g. `https://admin.staging.ryubreed.com` |
| `ALLOWED_ORIGINS` | String | CORS Whitelist | `https://admin.staging.ryubreed.com,http://localhost:3000` |
| `ENVIRONMENT` | String | Runtime environment | `staging` or `production` |
| `RAZORPAY_KEY_ID` | String | (Optional until activation) | Omitted or test key |
| `RAZORPAY_KEY_SECRET` | Secret | (Optional until activation) | Omitted or test secret |
| `RAZORPAY_WEBHOOK_SECRET` | Secret | (Optional until activation) | Omitted or webhook secret |

### 1.2 Node.js Admin Dashboard Configuration
Create `.env` inside `admin-dashboard/` with:
```bash
PORT=3000
SESSION_SECRET="generate-a-strong-random-64-character-string"
WORKER_API_URL="https://your-worker-subdomain.workers.dev"
FIREBASE_PROJECT_ID="ryubreed-staging"
FIREBASE_CLIENT_EMAIL="firebase-adminsdk@ryubreed-staging.iam.gserviceaccount.com"
FIREBASE_PRIVATE_KEY="-----BEGIN PRIVATE KEY-----\n..."
ADMIN_BOOTSTRAP_UID="admin_super_user_01"
ADMIN_API_KEY="matches-cloudflare-worker-admin-api-key"
```

---

## 2. Step-by-Step Staging Verification Procedures

### Procedure 1: Firebase Service-Account OAuth & Token Verification
1. **Health & Connectivity Check**:
   ```bash
   curl -s -X GET "https://your-worker-subdomain.workers.dev/health"
   ```
   **Expected Result**:
   ```json
   {
     "success": true,
     "status": "healthy",
     "service": "ryubreed-subscription-api",
     "dependencies": {
       "firestore": { "status": "up", "latencyMs": 142 }
     }
   }
   ```
2. **Missing Token Rejection**:
   ```bash
   curl -s -i -X GET "https://your-worker-subdomain.workers.dev/subscription/status"
   ```
   **Expected Result**: HTTP `401 Unauthorized` with `{"success": false, "error": {"code": "UNAUTHORIZED"}}`.

3. **Real Firebase ID Token Authentication**:
   - Obtain a real ID token from Firebase Client SDK (`await user.getIdToken()`).
   ```bash
   curl -s -X GET "https://your-worker-subdomain.workers.dev/subscription/status" \
     -H "Authorization: Bearer <REAL_ID_TOKEN>"
   ```
   **Expected Result**: HTTP `200 OK` with `success: true` returning current subscription status.

---

### Procedure 2: Concurrent 7-Day Trial Activation
1. **Concurrency Race Test**:
   - Issue two simultaneous trial activation requests for the same newly registered institute using `curl` background jobs:
   ```bash
   curl -s -X POST "https://your-worker-subdomain.workers.dev/subscription/start-trial" \
     -H "Authorization: Bearer <TOKEN_INSTITUTE_A>" \
     -H "Content-Type: application/json" \
     -d '{"instituteId": "institute_A"}' & \
   curl -s -X POST "https://your-worker-subdomain.workers.dev/subscription/start-trial" \
     -H "Authorization: Bearer <TOKEN_INSTITUTE_A>" \
     -H "Content-Type: application/json" \
     -d '{"instituteId": "institute_A"}'
   ```
2. **Expected Result**:
   - Both requests return HTTP `200 OK`.
   - Exactly **one** trial document exists in `subscription_trials/institute_A` in Firestore.
   - The second concurrent request is recognized via existence precondition check and returns the existing trial (`isExisting: true`).
   - Re-requesting after trial has expired returns HTTP `409 Conflict` with `Trial has already been consumed for this institute`.

---

### Procedure 3: Admin Subscription Grant, Extension, and Revocation
1. **Trial Grant with Idempotency**:
   ```bash
   curl -s -X POST "https://your-worker-subdomain.workers.dev/admin/trials/grant" \
     -H "X-Admin-Api-Key: <ADMIN_API_KEY>" \
     -H "Idempotency-Key: admin_grant_test_001" \
     -H "Content-Type: application/json" \
     -d '{
       "instituteId": "institute_A",
       "durationDays": 14,
       "reason": "Staging promotional extension"
     }'
   ```
   **Expected Result**: HTTP `200 OK`, `success: true`. Repeating the identical request returns `idempotentReplay: true` with cached result.

2. **Subscription Extension**:
   ```bash
   curl -s -X POST "https://your-worker-subdomain.workers.dev/admin/subscriptions/extend" \
     -H "X-Admin-Api-Key: <ADMIN_API_KEY>" \
     -H "Idempotency-Key: admin_extend_test_001" \
     -H "Content-Type: application/json" \
     -d '{
       "subscriptionId": "sub_institute_A_xxxx",
       "days": 30,
       "reason": "Administrative renewal"
     }'
   ```
   **Expected Result**: `sub.endAt`, `institutes/institute_A/license/current.validUntil`, and audit log updated atomically.

3. **Subscription Revocation**:
   ```bash
   curl -s -X POST "https://your-worker-subdomain.workers.dev/admin/subscriptions/revoke" \
     -H "X-Admin-Api-Key: <ADMIN_API_KEY>" \
     -H "Content-Type: application/json" \
     -d '{
       "instituteId": "institute_A",
       "reason": "Policy violation test"
     }'
   ```
   **Expected Result**: `subscriptionStatus` immediately updated to `revoked`.

---

### Procedure 4: Subscription Expiry & Stale Active Status Denial
1. **Stale Active Status Verification**:
   - In Firestore, update `institutes/institute_A`: set `subscriptionStatus: "active"`, but set `validUntil` in license or `endAt` in subscription to a past timestamp (e.g. 1 hour ago).
   - Call the protected subscription status endpoint:
   ```bash
   curl -s -X GET "https://your-worker-subdomain.workers.dev/subscription/status" \
     -H "Authorization: Bearer <TOKEN_INSTITUTE_A>"
   ```
2. **Expected Result**:
   - Access is immediately denied / marked expired.
   - Worker immediately updates `institutes/institute_A.subscriptionStatus` to `expired` in Firestore.
   - Client is restricted to Local-Only mode without waiting for the hourly Cron job.

---

### Procedure 5: Physical-Device FCM Delivery Verification
1. **Device Registration**:
   - Launch Flutter app on a real Android/iOS device.
   - Verify device FCM token is saved to `institutes/<ID>/settings/fcm`.
2. **Trigger Expiry Cron**:
   - Trigger worker scheduled job or set trial expiration within 7 days.
   - Verify `notification_markers/reminder_7d` is created with status `sent`.
   - Verify notification arrives on device lock screen / system tray.

---

### Procedure 6: Live Razorpay Gateway Activation Procedure
When commercial credentials become available:
1. Obtain `Key ID` and `Key Secret` from Razorpay Dashboard (`https://dashboard.razorpay.com`).
2. Add secrets to Cloudflare Worker:
   - `RAZORPAY_KEY_ID`: Live key ID
   - `RAZORPAY_KEY_SECRET`: Live key secret
   - `RAZORPAY_WEBHOOK_SECRET`: Webhook secret
3. In Razorpay Webhook settings, register URL:
   - `https://your-worker-subdomain.workers.dev/subscription/webhook`
   - Active Events: `payment.captured`, `order.paid`
4. Test live payment cycle:
   - Initiate ₹99 Core Plan payment.
   - Complete checkout.
   - Confirm atomic activation in Firestore and instantaneous license delivery.
