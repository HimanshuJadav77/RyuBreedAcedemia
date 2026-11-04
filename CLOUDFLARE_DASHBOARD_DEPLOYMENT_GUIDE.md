# RyuBreed Academia — Cloudflare Worker Dashboard Deployment Guide (Zero-Wrangler)

This guide walks you through deploying the authoritative Subscription Backend Worker to Cloudflare **entirely through the Cloudflare Dashboard web interface**. No CLI, terminal setup, or Wrangler tools are required on your development machine.

---

## 1. Quick Overview

- **Artifact File**: `cloudflare-worker/worker.js` (Standalone, pre-bundled single-file JavaScript ~55 KB).
- **Embedded Components**:
  - Web Crypto API for RS256 Google Service Account & Firebase Token JWK verification.
  - Firestore REST API client with atomic existence preconditions (compatible with Spark/Free Firebase plans).
  - FCM HTTP v1 notifications with multi-state retry markers (`pending`, `sending`, `sent`, `failed`, `no_token`).
  - Automatic HTTP 302 redirect from `GET /admin` to the dedicated Node.js Admin Dashboard (`ADMIN_DASHBOARD_URL`).
  - Cron trigger handler for automated hourly expiry checks (`0 * * * *` UTC).

---

## 2. Step-by-Step Cloudflare Dashboard Deployment

### Step 2.1: Log in & Create a Worker
1. Log in to [Cloudflare Dashboard](https://dash.cloudflare.com/).
2. In the left navigation menu, click **Workers & Pages**.
3. Click the **Create application** button.
4. Select the **Workers** tab and click **Create Worker**.
5. Name your worker (for example: `ryubreed-subscription-api`).
6. Click **Deploy**.

---

### Step 2.2: Paste the Bundled Code
1. Once deployed, click **Edit code** (the Quick Editor in your browser).
2. Open `cloudflare-worker/worker.js` from this repository in your local text editor or VS Code.
3. Select and copy the entire file contents (`Ctrl+A` -> `Ctrl+C`).
4. In the Cloudflare Quick Editor, replace all default code with your copied `worker.js`.
5. Click **Save and deploy**.

---

### Step 2.3: Configure Environment Variables & Secrets
1. Return to your Worker's overview page: click the worker name in the breadcrumb navigation.
2. Click the **Settings** tab.
3. Under the **Variables and Secrets** section, add the following:

| Variable Name | Type | Recommended Value / Description |
| :--- | :--- | :--- |
| `ALLOWED_ORIGINS` | Text | Comma-separated list of allowed browser domains (e.g. `https://academia.ryubreed.com,https://admin.ryubreed.com`). Do NOT use `*` in production when authenticated browser access is involved. Note that mobile apps (Android/iOS) do not send Origin and are never blocked. |
| `FIREBASE_PROJECT_ID` | Text | Your Firebase Project ID (e.g., `ryubreed-academia-prod`) |
| `FIREBASE_CLIENT_EMAIL` | Secret / Text | The `client_email` from your Firebase Service Account JSON |
| `FIREBASE_PRIVATE_KEY` | **Secret** (Encrypt) | The `private_key` (including `-----BEGIN PRIVATE KEY-----` and `-----END PRIVATE KEY-----`) |
| `ADMIN_API_KEY` | **Secret** (Encrypt) | Strong random secret token (64+ chars) authorizing Node.js server-to-server calls. Never share with clients or enter into browsers. |
| `ADMIN_BOOTSTRAP_UID` | Text / Secret | Designated Firebase Auth UID granted unconditional admin access |
| `ADMIN_DASHBOARD_URL` | Text | Public URL of the dedicated Node.js admin portal (e.g., `https://admin.ryubreed.com` or `http://localhost:3000`) |
| `RAZORPAY_KEY_ID` | Secret | Your Razorpay Key ID (leave empty or unset until actual credentials are provided) |
| `RAZORPAY_KEY_SECRET` | **Secret** (Encrypt) | Your Razorpay Key Secret (leave empty or unset until actual credentials are provided) |
| `ENABLE_PAYMENT_ACTIVATION` | Text | `false` (default: keep `false` until real payment gateway keys are ready) |

4. Click **Save and Deploy**.

> [!IMPORTANT]
> When adding `FIREBASE_PRIVATE_KEY` as a Secret in the Cloudflare Dashboard, paste the multi-line PEM key directly or with `\n` linebreaks intact. The Worker's Web Crypto parser automatically converts `\n` strings into proper PEM newlines.

---

### Step 2.4: Set Up Hourly Expiry Cron Trigger
1. In your Worker's **Settings** tab, click **Triggers**.
2. Scroll to the **Cron Triggers** section and click **Add Cron Trigger**.
3. In the Cron Expression input, enter:
   ```text
   0 * * * *
   ```
   *(All Cloudflare Cron Triggers execute strictly in UTC. Hourly execution at minute 0 guarantees that expired institutes lose cloud access within 60 minutes and failed notifications are retried promptly without unnecessary 24-hour delays).*
4. Click **Add Trigger**.

---

## 3. Verify Deployment

### Test 1: Health Check
In your browser or via curl:
```bash
curl https://<your-worker-subdomain>.workers.dev/health
```
**Expected Response (200 OK)**:
```json
{
  "success": true,
  "status": "healthy",
  "service": "ryubreed-subscription-api",
  "timestamp": "2026-11-04T..."
}
```

### Test 2: Public Subscription Plans Catalog
```bash
curl https://<your-worker-subdomain>.workers.dev/subscription/plans
```
**Expected Response (200 OK)**:
```json
{
  "success": true,
  "plans": [
    {
      "id": "core99",
      "name": "Core Plan",
      "priceINR": 99,
      "durationDays": 30
    },
    {
      "id": "smart199",
      "name": "Smart Plan",
      "priceINR": 199,
      "durationDays": 30
    }
  ],
  "trialDurationDays": 7
}
```

### Test 3: Admin Route Redirection
1. Open in your browser:
   ```text
   https://<your-worker-subdomain>.workers.dev/admin
   ```
2. Verify that your browser receives an immediate **HTTP 302 redirect** to your dedicated Node.js admin dashboard (`ADMIN_DASHBOARD_URL`).
3. Note: The embedded Worker dashboard has been permanently disabled; all administrative access occurs through the dedicated Node.js application.

---

## 4. Connect Flutter App to Your Cloudflare Worker
In your Flutter project, update the API base URL in `lib/core/subscription/subscription_api_client.dart`:

```dart
class SubscriptionApiClient {
  static const String defaultBaseUrl = 'https://<your-worker-subdomain>.workers.dev';
  // ...
}
```
Or pass the `--dart-define` flag at build time:
```bash
flutter build apk --release --dart-define=SUBSCRIPTION_API_URL=https://<your-worker-subdomain>.workers.dev
```
