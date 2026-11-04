# RyuBreed Academia — Separate Node.js Admin Dashboard Deployment Guide

The `admin-dashboard/` folder contains an independent, server-rendered Express.js web portal designed for institute operations, administrative oversight, subscription overrides, and audit logs.

---

## 1. Architecture

- **Role**: The **sole primary human-facing administrative portal** for RyuBreed Academia. The embedded Worker dashboard has been permanently disabled; all browser-based administration takes place here.
- **Stack**: Express.js, EJS server templates, Bootstrap 5 UI.
- **Authentication**: Firebase Admin SDK session verification and role checks.
- **Mutations**: Delegates all subscription changes (extensions, plan changes, cancellations) to the Authoritative Cloudflare Worker API via authenticated REST calls using `ADMIN_API_KEY`.
- **State**: Stateless web server; sessions stored in secure HTTP-only cookies.

---

## 2. Environment Configuration

Create a `.env` file inside `admin-dashboard/` based on `.env.example`:

```env
PORT=3000
NODE_ENV=production
SESSION_SECRET=a_very_secure_random_string_min_32_characters

# Cloudflare Worker API Connection
WORKER_API_URL=https://<your-worker-subdomain>.workers.dev
ADMIN_API_KEY=your_cloudflare_worker_admin_api_key

# Firebase Admin Service Account Credentials
FIREBASE_PROJECT_ID=ryubreed-academia-prod
FIREBASE_CLIENT_EMAIL=firebase-adminsdk-xxxxx@ryubreed-academia-prod.iam.gserviceaccount.com
FIREBASE_PRIVATE_KEY="-----BEGIN PRIVATE KEY-----\nMIIEvgIBADANBgkqhkiG9w0BAQEFAASCBKgwggSkAgEAAoIBAQC...\n-----END PRIVATE KEY-----\n"

# Admin Access Control
ADMIN_BOOTSTRAP_UID=bootstrap_admin_uid_here
```

---

## 3. Running Locally

```bash
cd admin-dashboard
npm install
npm test      # Runs unit and route tests (19 passing)
npm start     # Starts production server at http://localhost:3000
# or
npm run dev   # Starts with node --watch for live reload
```

---

## 4. Production Hosting Options

### Option A: Render.com / Railway / Fly.io (PaaS)
1. Link your GitHub repository to Render or Railway.
2. Set the Root Directory to `admin-dashboard`.
3. Set the Build Command to `npm install`.
4. Set the Start Command to `npm start`.
5. Add the environment variables listed above in the hosting dashboard's Environment Variables section.

### Option B: Docker Container
Build and run the container:
```bash
cd admin-dashboard
docker build -t ryubreed-admin .
docker run -d -p 3000:3000 --env-file .env ryubreed-admin
```

### Option C: Traditional Linux VM (Ubuntu / Debian + PM2 + Nginx)
1. Clone the repo and install Node.js 20+:
   ```bash
   cd /var/www/RyuBreedAcedemia/admin-dashboard
   npm install --production
   ```
2. Start process with PM2:
   ```bash
   npm install -g pm2
   pm2 start src/app.js --name "ryubreed-admin"
   pm2 save
   pm2 startup
   ```
3. Configure Nginx reverse proxy with SSL (Let's Encrypt Certbot).

---

## 5. Security Architecture & Checklist

1. **CSRF Protection**: All state-changing forms (`POST /auth/login`, `POST /trials/grant`, `POST /subscriptions/extend`, `POST /subscriptions/revoke`) enforce session-backed `_csrf` tokens. Requests with missing or invalid tokens are rejected with HTTP 403.
2. **Brute Force Rate Limiting**: The `/auth/login` endpoint restricts failed attempts to 5 per 15-minute window per IP, returning HTTP 429 when threshold is reached.
3. **Session Fixation Prevention**: Sessions are re-generated via `req.session.regenerate()` immediately following successful ID token validation.
4. **Credential Isolation**: `ADMIN_API_KEY`, `SESSION_SECRET`, and `FIREBASE_PRIVATE_KEY` reside exclusively in server memory; they are never rendered in EJS HTML templates or passed to clients.
5. **Secure Cookie Transport**: In production (`NODE_ENV=production`), session cookies are set to `secure: true`, `httpOnly: true`, and `sameSite: 'lax'` with a 2-hour sliding expiry window. Logout explicitly destroys the server session and invalidates the browser cookie.

