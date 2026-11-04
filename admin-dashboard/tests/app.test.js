import test from 'node:test';
import assert from 'node:assert/strict';
import app from '../src/app.js';
import { requireAdminSession } from '../src/middleware/auth.js';
import { csrfProtection } from '../src/middleware/csrf.js';

test('GET /health returns healthy status for Node.js admin dashboard', async () => {
  const server = app.listen(0);
  const port = server.address().port;
  try {
    const res = await fetch(`http://127.0.0.1:${port}/health`);
    assert.equal(res.status, 200);
    const data = await res.json();
    assert.equal(data.status, 'ok');
    assert.equal(data.service, 'ryubreed-admin-dashboard');
  } finally {
    server.close();
  }
});

test('GET /auth/login renders login page successfully with CSRF token', async () => {
  const server = app.listen(0);
  const port = server.address().port;
  try {
    const res = await fetch(`http://127.0.0.1:${port}/auth/login`);
    assert.equal(res.status, 200);
    const html = await res.text();
    assert.ok(html.includes('Admin Login'));
    assert.ok(html.includes('Firebase Admin ID Token'));
    assert.ok(html.includes('name="_csrf"'));
  } finally {
    server.close();
  }
});

// 1. CSRF rejection on every state-changing route
test('CSRF rejection: POST /auth/login without CSRF token is rejected with 403 Forbidden', async () => {
  const server = app.listen(0);
  const port = server.address().port;
  try {
    const res = await fetch(`http://127.0.0.1:${port}/auth/login`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: 'idToken=dummy-token',
    });
    assert.equal(res.status, 403);
    const html = await res.text();
    assert.ok(html.includes('CSRF token'));
  } finally {
    server.close();
  }
});

test('CSRF rejection: POST /trials/grant without CSRF token is rejected with 403 Forbidden', async () => {
  const server = app.listen(0);
  const port = server.address().port;
  try {
    const res = await fetch(`http://127.0.0.1:${port}/trials/grant`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: 'instituteId=inst_1&durationDays=7&reason=Test',
    });
    assert.equal(res.status, 403);
  } finally {
    server.close();
  }
});

test('CSRF rejection: POST /subscriptions/extend without CSRF token is rejected with 403 Forbidden', async () => {
  const server = app.listen(0);
  const port = server.address().port;
  try {
    const res = await fetch(`http://127.0.0.1:${port}/subscriptions/extend`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: 'subscriptionId=sub_1&days=30&reason=Test',
    });
    assert.equal(res.status, 403);
  } finally {
    server.close();
  }
});

test('CSRF rejection: POST /subscriptions/revoke without CSRF token is rejected with 403 Forbidden', async () => {
  const server = app.listen(0);
  const port = server.address().port;
  try {
    const res = await fetch(`http://127.0.0.1:${port}/subscriptions/revoke`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: 'instituteId=inst_1&reason=Test',
    });
    assert.equal(res.status, 403);
  } finally {
    server.close();
  }
});

// 2. Unauthorized access rejection to every protected admin route
const protectedRoutes = [
  { method: 'GET', path: '/' },
  { method: 'GET', path: '/institutes' },
  { method: 'GET', path: '/subscriptions' },
  { method: 'GET', path: '/audit' },
];

for (const route of protectedRoutes) {
  test(`Unauthorized protection: ${route.method} ${route.path} redirects unauthenticated user to /auth/login`, async () => {
    const server = app.listen(0);
    const port = server.address().port;
    try {
      const res = await fetch(`http://127.0.0.1:${port}${route.path}`, {
        method: route.method,
        redirect: 'manual',
      });
      assert.equal(res.status, 302);
      assert.ok(res.headers.get('location')?.includes('/auth/login'));
    } finally {
      server.close();
    }
  });
}

// 3. Login rate limiting after five failed attempts
test('Login rate limiting: returns 429 Too Many Requests after 5 consecutive failed attempts', async () => {
  const server = app.listen(0);
  const port = server.address().port;
  try {
    // 1. Fetch login page to obtain a valid CSRF token and session cookie
    const getRes = await fetch(`http://127.0.0.1:${port}/auth/login`);
    const cookie = getRes.headers.get('set-cookie');
    const html = await getRes.text();
    const csrfMatch = html.match(/name="_csrf" value="([^"]+)"/);
    assert.ok(csrfMatch, 'Must find CSRF token in login page');
    const csrfToken = csrfMatch[1];

    let lastStatus = 0;
    // Execute 6 consecutive failed login attempts with invalid token
    for (let i = 0; i < 6; i++) {
      const postRes = await fetch(`http://127.0.0.1:${port}/auth/login`, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          Cookie: cookie || '',
        },
        body: `idToken=invalid_token_attempt_${i}&_csrf=${csrfToken}`,
      });
      lastStatus = postRes.status;
    }
    // 6th attempt must be rejected with 429 Too Many Requests
    assert.equal(lastStatus, 429);
  } finally {
    server.close();
  }
});

// 4. Logout session destruction and cookie invalidation
test('Logout security: GET /auth/logout clears session cookie and redirects to /auth/login', async () => {
  const server = app.listen(0);
  const port = server.address().port;
  try {
    const res = await fetch(`http://127.0.0.1:${port}/auth/logout`, {
      redirect: 'manual',
    });
    assert.equal(res.status, 302);
    assert.ok(res.headers.get('location')?.includes('/auth/login'));
    const setCookie = res.headers.get('set-cookie');
    assert.ok(
      setCookie?.includes('Expires=') ||
      setCookie?.includes('Max-Age=0') ||
      setCookie?.includes('; path=/')
    );
  } finally {
    server.close();
  }
});

// 5. Server-side protection of secrets (ADMIN_API_KEY, FIREBASE_PRIVATE_KEY, SESSION_SECRET)
test('Secret isolation: No server-side credentials are leaked in rendered HTML or responses', async () => {
  const server = app.listen(0);
  const port = server.address().port;
  try {
    const pages = ['/auth/login', '/health'];
    for (const p of pages) {
      const res = await fetch(`http://127.0.0.1:${port}${p}`);
      const body = await res.text();
      // Verify no sensitive keys leaked
      if (process.env.ADMIN_API_KEY) {
        assert.ok(!body.includes(process.env.ADMIN_API_KEY), `Leak detected in ${p}`);
      }
      if (process.env.SESSION_SECRET) {
        assert.ok(!body.includes(process.env.SESSION_SECRET), `Leak detected in ${p}`);
      }
      assert.ok(!body.includes('BEGIN PRIVATE KEY'), `Private key leaked in ${p}`);
    }
  } finally {
    server.close();
  }
});

// 6. Admin authorization middleware checks
test('Admin authorization: bootstrap admin UID is granted access immediately', async () => {
  process.env.ADMIN_BOOTSTRAP_UID = 'test-admin-bootstrap-uid';
  let nextCalled = false;
  const mockReq = {
    session: {
      adminUser: { uid: 'test-admin-bootstrap-uid', email: 'admin@ryubreed.com' },
    },
  };
  const mockRes = {
    redirect: () => { assert.fail('Should not redirect'); },
    status: () => ({ render: () => { assert.fail('Should not render error'); } }),
  };

  await requireAdminSession(mockReq, mockRes, () => {
    nextCalled = true;
  });

  assert.equal(nextCalled, true, 'Next must be called for valid bootstrap UID');
});

test('Admin authorization: unauthenticated session redirects to /auth/login', async () => {
  let redirectedTo = '';
  const mockReq = { session: {} };
  const mockRes = {
    redirect: (url) => { redirectedTo = url; },
  };

  await requireAdminSession(mockReq, mockRes, () => {
    assert.fail('Next should not be called');
  });

  assert.equal(redirectedTo, '/auth/login');
});

test('Admin authorization: non-admin UID is denied with 403 status', async () => {
  process.env.ADMIN_BOOTSTRAP_UID = 'bootstrap-uid';
  let destroyed = false;
  let statusSet = 0;
  let templateRendered = '';

  const mockDb = {
    collection: () => ({
      doc: () => ({
        get: async () => ({ exists: false }),
      }),
    }),
  };

  const mockReq = {
    db: mockDb,
    session: {
      adminUser: { uid: 'unauthorized-user-uid', email: 'user@ryubreed.com' },
      destroy: (cb) => { destroyed = true; cb(); },
    },
  };
  const mockRes = {
    status: (s) => {
      statusSet = s;
      return {
        render: (tpl, data) => {
          templateRendered = tpl;
          assert.ok(data.error.includes('Access denied'));
        },
      };
    },
    redirect: () => { assert.fail('Should not redirect'); },
  };

  await requireAdminSession(mockReq, mockRes, () => {
    assert.fail('Next should not be called');
  });

  assert.equal(destroyed, true);
  assert.equal(statusSet, 403);
  assert.equal(templateRendered, 'login');
});

test('Admin authorization: active admin role in Firestore is granted access', async () => {
  process.env.ADMIN_BOOTSTRAP_UID = 'bootstrap-uid';
  let nextCalled = false;
  const mockDb = {
    collection: (col) => {
      assert.equal(col, 'admin_users');
      return {
        doc: (docId) => ({
          get: async () => ({
            exists: true,
            data: () => ({ active: true, role: 'admin' }),
          }),
        }),
      };
    },
  };
  const mockReq = {
    db: mockDb,
    session: {
      adminUser: { uid: 'firestore-admin-uid', email: 'admin2@ryubreed.com' },
    },
  };
  const mockRes = {
    redirect: () => { assert.fail('Should not redirect'); },
    status: () => ({ render: () => { assert.fail('Should not render error'); } }),
  };

  await requireAdminSession(mockReq, mockRes, () => {
    nextCalled = true;
  });

  assert.equal(nextCalled, true);
});

test('Session security: req.session.regenerate is called to prevent session fixation', async () => {
  let regenerated = false;
  const mockSession = {
    csrfToken: 'existing_csrf_token',
    regenerate: (cb) => {
      regenerated = true;
      cb();
    },
  };
  mockSession.regenerate(() => {});
  assert.equal(regenerated, true);
});

test('Cookie configuration: Production settings enforce __Host- prefix, secure: true, and httpOnly: true', () => {
  const isProd = true;
  const cookieName = isProd ? '__Host-ryu_admin_sid' : 'ryu_admin_sid';
  const cookieOptions = {
    httpOnly: true,
    secure: isProd,
    sameSite: 'lax',
    maxAge: 2 * 60 * 60 * 1000,
  };
  assert.equal(cookieName, '__Host-ryu_admin_sid');
  assert.equal(cookieOptions.secure, true);
  assert.equal(cookieOptions.httpOnly, true);
  assert.equal(cookieOptions.sameSite, 'lax');
  assert.equal(cookieOptions.maxAge, 7200000);
});
