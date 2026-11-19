import test from 'node:test';
import assert from 'node:assert/strict';

const host = process.env.FIRESTORE_EMULATOR_HOST || '127.0.0.1:8080';
const projectId = process.env.GCLOUD_PROJECT || 'ryubreedacedemia';
const baseUrl = `http://${host}/v1/projects/${projectId}/databases/(default)/documents`;

function makeToken(uid, claims = {}) {
  const header = Buffer.from(JSON.stringify({ alg: 'none', typ: 'JWT' })).toString('base64url');
  const payload = Buffer.from(JSON.stringify({
    sub: uid,
    user_id: uid,
    uid: uid,
    ...claims,
  })).toString('base64url');
  return `${header}.${payload}.`;
}

async function adminSetDoc(path, fields) {
  const res = await fetch(`${baseUrl}/${path}`, {
    method: 'PATCH',
    headers: {
      'Authorization': 'Bearer owner',
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ fields }),
  });
  if (!res.ok) {
    const body = await res.text();
    throw new Error(`adminSetDoc failed on ${path} (${res.status}): ${body}`);
  }
  return res.json();
}

async function clientWrite(path, fields, uid, claims = {}, updateMask = null) {
  const headers = { 'Content-Type': 'application/json' };
  if (uid) {
    headers['Authorization'] = `Bearer ${makeToken(uid, claims)}`;
  }
  let url = `${baseUrl}/${path}`;
  if (updateMask && updateMask.length > 0) {
    const params = updateMask.map((f) => `updateMask.fieldPaths=${encodeURIComponent(f)}`).join('&');
    url += `?${params}`;
  }
  const res = await fetch(url, {
    method: 'PATCH',
    headers,
    body: JSON.stringify({ fields }),
  });
  return res.status;
}

async function clientRead(path, uid, claims = {}) {
  const headers = {};
  if (uid) {
    headers['Authorization'] = `Bearer ${makeToken(uid, claims)}`;
  }
  const res = await fetch(`${baseUrl}/${path}`, {
    method: 'GET',
    headers,
  });
  return res.status;
}

// -------------------------------------------------------------
// Test Suite: Real Firestore Rules Verification via Emulator
// -------------------------------------------------------------

test('1. Active License: Owner with status=active and future validUntil can write subcollections', async () => {
  const instId = 'inst_active_001';
  // Seed institute root
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Active Academy' },
    subscriptionStatus: { stringValue: 'active' },
  });
  // Seed active license mirror with future timestamp
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
    validUntil: { timestampValue: '2028-12-31T23:59:59Z' },
  });

  const status = await clientWrite(
    `institutes/${instId}/students/student_101`,
    {
      name: { stringValue: 'John Doe' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 200, `Expected 200 for active license write, got ${status}`);
});

test('2. Trial License: Owner with status=trial and future validUntil can write subcollections', async () => {
  const instId = 'inst_trial_002';
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Trial Academy' },
  });
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'trial' },
    planId: { stringValue: 'smart199' },
    validUntil: { timestampValue: '2028-12-31T23:59:59Z' },
  });

  const status = await clientWrite(
    `institutes/${instId}/batches/batch_201`,
    {
      name: { stringValue: 'Morning Batch' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 200, `Expected 200 for trial license write, got ${status}`);
});

test('3. Expired License Status: Owner with status=expired is denied subcollection write', async () => {
  const instId = 'inst_expired_003';
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Expired Academy' },
  });
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'expired' },
    planId: { stringValue: 'core99' },
    validUntil: { timestampValue: '2028-12-31T23:59:59Z' },
  });

  const status = await clientWrite(
    `institutes/${instId}/students/student_301`,
    {
      name: { stringValue: 'Blocked Student' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 403, `Expected 403 for expired status write, got ${status}`);
});

test('4. Independent Timestamp Expiry: status=active with past validUntil is denied write', async () => {
  const instId = 'inst_past_expiry_004';
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Temporal Expiry Academy' },
  });
  // License document still says status='active', but timestamp has expired
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
    validUntil: { timestampValue: '2020-01-01T00:00:00Z' },
  });

  const status = await clientWrite(
    `institutes/${instId}/attendance/att_401`,
    {
      date: { stringValue: '2026-11-05' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 403, `Expected 403 for past validUntil write, got ${status}`);
});

test('5. Revoked License: Owner with status=revoked is denied subcollection write', async () => {
  const instId = 'inst_revoked_005';
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Revoked Academy' },
  });
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'revoked' },
    planId: { stringValue: 'smart199' },
  });

  const status = await clientWrite(
    `institutes/${instId}/fees/fee_501`,
    {
      amount: { integerValue: '500' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 403, `Expected 403 for revoked license write, got ${status}`);
});

test('6. Missing License Document: Owner without license/current document is denied subcollection write', async () => {
  const instId = 'inst_no_lic_006';
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'No License Academy' },
  });

  const status = await clientWrite(
    `institutes/${instId}/students/student_601`,
    {
      name: { stringValue: 'Denied Student' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 403, `Expected 403 for missing license document, got ${status}`);
});

test('7. Stale Token Claim Bypass Elimination: planTier token claim cannot bypass expired license', async () => {
  const instId = 'inst_stale_claim_007';
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Stale Claim Academy' },
  });
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'expired' },
    planId: { stringValue: 'smart199' },
    validUntil: { timestampValue: '2020-01-01T00:00:00Z' },
  });

  // Client attempts write while presenting a planTier claim
  const status = await clientWrite(
    `institutes/${instId}/students/student_701`,
    {
      name: { stringValue: 'Bypass Attempt' },
      instituteId: { stringValue: instId },
    },
    instId,
    { planTier: 'smart199' }
  );
  assert.equal(status, 403, `Expected 403 when trying to bypass expired license via token claim, got ${status}`);
});

test('8. Unauthenticated Access: Unauthenticated request is denied read and write', async () => {
  const instId = 'inst_active_001';
  const readStatus = await clientRead(`institutes/${instId}/students/student_101`, null);
  assert.equal(readStatus, 403, `Expected 403 for unauthenticated read, got ${readStatus}`);

  const writeStatus = await clientWrite(
    `institutes/${instId}/students/unauth_student`,
    { name: { stringValue: 'Unauth' } },
    null
  );
  assert.equal(writeStatus, 403, `Expected 403 for unauthenticated write, got ${writeStatus}`);
});

test('9. Tenant Isolation: Foreign user cannot read or write another institute subcollection', async () => {
  const victimId = 'inst_active_001';
  const attackerId = 'inst_attacker_009';
  await adminSetDoc(`institutes/${attackerId}`, {
    id: { stringValue: attackerId },
    name: { stringValue: 'Attacker Academy' },
  });
  await adminSetDoc(`institutes/${attackerId}/license/current`, {
    status: { stringValue: 'active' },
    validUntil: { timestampValue: '2028-12-31T23:59:59Z' },
  });

  // Attacker tries to read victim's student
  const readStatus = await clientRead(`institutes/${victimId}/students/student_101`, attackerId);
  assert.equal(readStatus, 403, `Expected 403 for cross-institute read, got ${readStatus}`);

  // Attacker tries to write into victim's students
  const writeStatus = await clientWrite(
    `institutes/${victimId}/students/student_injected`,
    {
      name: { stringValue: 'Injected' },
      instituteId: { stringValue: victimId },
    },
    attackerId
  );
  assert.equal(writeStatus, 403, `Expected 403 for cross-institute write, got ${writeStatus}`);
});

test('10. Client Write Lockdown: Clients cannot write to /license/current directly', async () => {
  const instId = 'inst_active_001';
  const status = await clientWrite(
    `institutes/${instId}/license/current`,
    {
      status: { stringValue: 'active' },
      planId: { stringValue: 'smart199' },
      validUntil: { timestampValue: '2099-01-01T00:00:00Z' },
    },
    instId
  );
  assert.equal(status, 403, `Expected 403 when client tries to forge license document, got ${status}`);
});

test('11. Server-Only Collections: Client cannot write to /subscriptions, /subscription_payments, or /admin_users', async () => {
  const instId = 'inst_active_001';
  const subStatus = await clientWrite(
    `subscriptions/sub_forged`,
    { instituteId: { stringValue: instId } },
    instId
  );
  assert.equal(subStatus, 403, `Expected 403 for client write to /subscriptions, got ${subStatus}`);

  const payStatus = await clientWrite(
    `subscription_payments/pay_forged`,
    { instituteId: { stringValue: instId } },
    instId
  );
  assert.equal(payStatus, 403, `Expected 403 for client write to /subscription_payments, got ${payStatus}`);

  const adminReadStatus = await clientRead(`admin_users/admin_root`, instId);
  assert.equal(adminReadStatus, 403, `Expected 403 for client read of /admin_users, got ${adminReadStatus}`);

  const adminWriteStatus = await clientWrite(
    `admin_users/admin_injected`,
    { role: { stringValue: 'superadmin' } },
    instId
  );
  assert.equal(adminWriteStatus, 403, `Expected 403 for client write to /admin_users, got ${adminWriteStatus}`);
});

test('12. Root Institute Restricted Field Immutability: Client cannot mutate subscriptionStatus or planTier', async () => {
  const instId = 'inst_active_001';
  // Try to illegally mutate subscriptionStatus directly on root document
  const illegalStatus = await clientWrite(
    `institutes/${instId}`,
    {
      name: { stringValue: 'Active Academy Updated' },
      subscriptionStatus: { stringValue: 'lifetime' },
    },
    instId
  );
  assert.equal(illegalStatus, 403, `Expected 403 for client altering subscriptionStatus, got ${illegalStatus}`);

  // Legal profile update (allowed fields: name, phone) via updateMask
  const legalStatus = await clientWrite(
    `institutes/${instId}`,
    {
      name: { stringValue: 'Active Academy Renamed' },
      phone: { stringValue: '+919876543210' },
    },
    instId,
    {},
    ['name', 'phone']
  );
  assert.equal(legalStatus, 200, `Expected 200 for legal profile update, got ${legalStatus}`);
});

test('13. Subcollection Document Spoofing Prevention: Foreign instituteId inside document payload is rejected', async () => {
  const instId = 'inst_active_001';
  const spoofedStatus = await clientWrite(
    `institutes/${instId}/students/student_spoofed`,
    {
      name: { stringValue: 'Spoofed Student' },
      instituteId: { stringValue: 'foreign_institute_id' },
    },
    instId
  );
  assert.equal(spoofedStatus, 403, `Expected 403 for foreign instituteId in subcollection payload, got ${spoofedStatus}`);
});

test('14. Initial Registration Grace Period: Newly registered institute (createdAt within 7 days) can write subcollections without license doc', async () => {
  const instId = 'inst_grace_014';
  const now = new Date().toISOString();
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Fresh Academy' },
    createdAt: { timestampValue: now },
  });

  const status = await clientWrite(
    `institutes/${instId}/students/student_grace_01`,
    {
      name: { stringValue: 'Early Bird Student' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 200, `Expected 200 for newly registered institute in 7-day grace period, got ${status}`);
});

test('15. Expired Grace Period: Institute registered > 7 days ago without license doc is denied write', async () => {
  const instId = 'inst_expired_grace_015';
  const eightDaysAgo = new Date(Date.now() - 8 * 24 * 60 * 60 * 1000).toISOString();
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Old Registration Academy' },
    createdAt: { timestampValue: eightDaysAgo },
  });

  const status = await clientWrite(
    `institutes/${instId}/students/student_expired_grace_01`,
    {
      name: { stringValue: 'Blocked Student' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 403, `Expected 403 for institute past 7-day registration grace period, got ${status}`);
});

test('16. Future Timestamp Protection: Institute with future createdAt cannot exploit grace period', async () => {
  const instId = 'inst_future_016';
  const futureDate = new Date(Date.now() + 10 * 24 * 60 * 60 * 1000).toISOString();
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Time Traveler Academy' },
    createdAt: { timestampValue: futureDate },
  });

  const status = await clientWrite(
    `institutes/${instId}/students/student_future_01`,
    {
      name: { stringValue: 'Blocked Future Student' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 403, `Expected 403 for institute with future createdAt, got ${status}`);
});

test('17. Fail-Closed validUntil: Missing validUntil on active license is denied write (REG-IMPL-04)', async () => {
  const instId = 'inst_no_valid_until_017';
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Malformed License Academy' },
  });
  // License document has status='active' but NO validUntil field
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
  });

  const status = await clientWrite(
    `institutes/${instId}/students/student_failclosed_01`,
    {
      name: { stringValue: 'Denied Student' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 403, `Expected 403 for missing validUntil (fail-closed), got ${status}`);
});

test('18. Fail-Closed validUntil: Non-timestamp string validUntil is denied write (REG-IMPL-04)', async () => {
  const instId = 'inst_string_valid_until_018';
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'String Timestamp Academy' },
  });
  // License document has stringValue instead of timestampValue
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
    validUntil: { stringValue: '2028-12-31T23:59:59Z' },
  });

  const status = await clientWrite(
    `institutes/${instId}/students/student_failclosed_02`,
    {
      name: { stringValue: 'Denied Student' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 403, `Expected 403 for non-timestamp validUntil (fail-closed), got ${status}`);
});

test('19. Lifetime Exemption: isLifetime=true grants access even without validUntil timestamp (REG-IMPL-04)', async () => {
  const instId = 'inst_lifetime_019';
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Lifetime Academy' },
  });
  // License document has isLifetime: true
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
    isLifetime: { booleanValue: true },
  });

  const status = await clientWrite(
    `institutes/${instId}/students/student_lifetime_01`,
    {
      name: { stringValue: 'Lifetime Student' },
      instituteId: { stringValue: instId },
    },
    instId
  );
  assert.equal(status, 200, `Expected 200 for lifetime license write, got ${status}`);
});

test('20. System Config Plans: Public/authenticated read allowed, client write denied', async () => {
  // Seed the system_config/plans document via admin
  await adminSetDoc('system_config/plans', {
    availablePlans: {
      arrayValue: {
        values: [
          { stringValue: 'core99' },
          { stringValue: 'smart199' },
        ],
      },
    },
  });

  // 1. Unauthenticated read should succeed (200)
  const unauthReadStatus = await clientRead('system_config/plans', null);
  assert.equal(unauthReadStatus, 200, `Expected 200 for unauthenticated read of system_config/plans, got ${unauthReadStatus}`);

  // 2. Authenticated read should succeed (200)
  const authReadStatus = await clientRead('system_config/plans', 'user_random_123');
  assert.equal(authReadStatus, 200, `Expected 200 for authenticated read of system_config/plans, got ${authReadStatus}`);

  // 3. Client write should be denied (403)
  const writeStatus = await clientWrite(
    'system_config/plans',
    {
      maliciousField: { stringValue: 'hacked' },
    },
    'user_random_123'
  );
  assert.equal(writeStatus, 403, `Expected 403 for client write to system_config/plans, got ${writeStatus}`);
});
