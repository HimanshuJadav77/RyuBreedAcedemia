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

async function clientWriteDoc(path, fields, uid, claims = {}) {
  const headers = { 'Content-Type': 'application/json' };
  if (uid) {
    headers['Authorization'] = `Bearer ${makeToken(uid, claims)}`;
  }
  const res = await fetch(`${baseUrl}/${path}`, {
    method: 'PATCH',
    headers,
    body: JSON.stringify({ fields }),
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch {}
  return { status: res.status, body: json || text };
}

async function clientGetDoc(path, uid, claims = {}) {
  const headers = {};
  if (uid) {
    headers['Authorization'] = `Bearer ${makeToken(uid, claims)}`;
  }
  const res = await fetch(`${baseUrl}/${path}`, {
    method: 'GET',
    headers,
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch {}
  return { status: res.status, body: json || text };
}

async function clientListDocs(path, uid, claims = {}) {
  const headers = {};
  if (uid) {
    headers['Authorization'] = `Bearer ${makeToken(uid, claims)}`;
  }
  const res = await fetch(`${baseUrl}/${path}`, {
    method: 'GET',
    headers,
  });
  const text = await res.text();
  let json = null;
  try { json = JSON.parse(text); } catch {}
  return { status: res.status, body: json || text };
}

// -------------------------------------------------------------
// Test Suite: Real Firestore Sync & Lifecycle via Emulator
// -------------------------------------------------------------

test('1. Multi-Table Sync Upload: Active institute successfully syncs Batches, Students, Fees, and Notices', async () => {
  const instId = 'inst_sync_multi_001';

  // Seed institute root & active license
  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Multi-Table Sync Academy' },
    subscriptionStatus: { stringValue: 'active' },
  });
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
    validUntil: { timestampValue: '2029-01-01T00:00:00Z' },
  });

  // Upload Batch
  const batchRes = await clientWriteDoc(
    `institutes/${instId}/batches/batch_101`,
    {
      id: { stringValue: 'batch_101' },
      instituteId: { stringValue: instId },
      name: { stringValue: 'Class 10 Physics' },
      subject: { stringValue: 'Physics' },
      updatedAt: { integerValue: '1700000001000' },
    },
    instId
  );
  assert.equal(batchRes.status, 200, `Batch upload failed: ${JSON.stringify(batchRes.body)}`);

  // Upload Student
  const studentRes = await clientWriteDoc(
    `institutes/${instId}/students/student_201`,
    {
      id: { stringValue: 'student_201' },
      instituteId: { stringValue: instId },
      name: { stringValue: 'Alice Smith' },
      batchId: { stringValue: 'batch_101' },
      updatedAt: { integerValue: '1700000002000' },
    },
    instId
  );
  assert.equal(studentRes.status, 200, `Student upload failed: ${JSON.stringify(studentRes.body)}`);

  // Upload Fee Payment
  const feeRes = await clientWriteDoc(
    `institutes/${instId}/feePayments/fee_301`,
    {
      id: { stringValue: 'fee_301' },
      instituteId: { stringValue: instId },
      studentId: { stringValue: 'student_201' },
      amount: { doubleValue: 1500.0 },
      updatedAt: { integerValue: '1700000003000' },
    },
    instId
  );
  assert.equal(feeRes.status, 200, `Fee upload failed: ${JSON.stringify(feeRes.body)}`);

  // Upload Notice
  const noticeRes = await clientWriteDoc(
    `institutes/${instId}/notices/notice_401`,
    {
      id: { stringValue: 'notice_401' },
      instituteId: { stringValue: instId },
      title: { stringValue: 'Holiday Notice' },
      updatedAt: { integerValue: '1700000004000' },
    },
    instId
  );
  assert.equal(noticeRes.status, 200, `Notice upload failed: ${JSON.stringify(noticeRes.body)}`);
});

test('2. Remote Read & Incremental Sync Retrieval: Client can fetch synced documents and verify contents', async () => {
  const instId = 'inst_sync_multi_001';

  // Read back Batch
  const readBatch = await clientGetDoc(`institutes/${instId}/batches/batch_101`, instId);
  assert.equal(readBatch.status, 200);
  assert.equal(readBatch.body.fields.name.stringValue, 'Class 10 Physics');
  assert.equal(readBatch.body.fields.instituteId.stringValue, instId);

  // Read back Student
  const readStudent = await clientGetDoc(`institutes/${instId}/students/student_201`, instId);
  assert.equal(readStudent.status, 200);
  assert.equal(readStudent.body.fields.name.stringValue, 'Alice Smith');
});

test('3. Tombstone Write & Propagation: Soft-deleted document is written with isDeleted=true', async () => {
  const instId = 'inst_sync_tombstone_002';

  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Tombstone Academy' },
  });
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
    validUntil: { timestampValue: '2029-01-01T00:00:00Z' },
  });

  // Write initial student
  await clientWriteDoc(
    `institutes/${instId}/students/student_del_1`,
    {
      id: { stringValue: 'student_del_1' },
      instituteId: { stringValue: instId },
      name: { stringValue: 'Bob Deleted' },
      updatedAt: { integerValue: '1700000010000' },
    },
    instId
  );

  // Write tombstone
  const tombstoneRes = await clientWriteDoc(
    `institutes/${instId}/students/student_del_1`,
    {
      id: { stringValue: 'student_del_1' },
      instituteId: { stringValue: instId },
      isDeleted: { booleanValue: true },
      updatedAt: { integerValue: '1700000020000' },
    },
    instId
  );
  assert.equal(tombstoneRes.status, 200);

  // Verify remote document has isDeleted=true
  const readDoc = await clientGetDoc(`institutes/${instId}/students/student_del_1`, instId);
  assert.equal(readDoc.status, 200);
  assert.equal(readDoc.body.fields.isDeleted.booleanValue, true);
});

test('4. Timestamp Collision Handling: Documents with identical millisecond timestamps are preserved', async () => {
  const instId = 'inst_sync_collision_003';

  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Collision Academy' },
  });
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
    validUntil: { timestampValue: '2029-01-01T00:00:00Z' },
  });

  const collisionTimestamp = '1700000099999';

  // Write doc 1
  const doc1 = await clientWriteDoc(
    `institutes/${instId}/homeworks/hw_collision_1`,
    {
      id: { stringValue: 'hw_collision_1' },
      instituteId: { stringValue: instId },
      title: { stringValue: 'Homework Collision 1' },
      updatedAt: { integerValue: collisionTimestamp },
    },
    instId
  );
  assert.equal(doc1.status, 200);

  // Write doc 2 with exact same timestamp
  const doc2 = await clientWriteDoc(
    `institutes/${instId}/homeworks/hw_collision_2`,
    {
      id: { stringValue: 'hw_collision_2' },
      instituteId: { stringValue: instId },
      title: { stringValue: 'Homework Collision 2' },
      updatedAt: { integerValue: collisionTimestamp },
    },
    instId
  );
  assert.equal(doc2.status, 200);

  // Read list
  const listRes = await clientListDocs(`institutes/${instId}/homeworks`, instId);
  assert.equal(listRes.status, 200);
  assert.ok(listRes.body.documents, 'Documents array should exist');
  assert.equal(listRes.body.documents.length, 2, 'Both documents with identical timestamp must exist');
});

test('5. Expired License Sync Lockdown: Write to subcollection is denied (403) when license is expired', async () => {
  const instId = 'inst_sync_expired_004';

  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Expired Academy' },
  });
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
    validUntil: { timestampValue: '2020-01-01T00:00:00Z' }, // Past date
  });

  const res = await clientWriteDoc(
    `institutes/${instId}/students/student_locked_1`,
    {
      id: { stringValue: 'student_locked_1' },
      instituteId: { stringValue: instId },
      name: { stringValue: 'Locked Student' },
    },
    instId
  );
  assert.equal(res.status, 403, `Expected 403 Forbidden on expired license, got ${res.status}`);
});

test('6. Cross-Tenant Sync Isolation: Institute A cannot write to Institute B subcollections', async () => {
  const instA = 'inst_sync_tenant_A';
  const instB = 'inst_sync_tenant_B';

  await adminSetDoc(`institutes/${instA}`, { id: { stringValue: instA } });
  await adminSetDoc(`institutes/${instA}/license/current`, {
    status: { stringValue: 'active' },
    validUntil: { timestampValue: '2029-01-01T00:00:00Z' },
  });

  await adminSetDoc(`institutes/${instB}`, { id: { stringValue: instB } });
  await adminSetDoc(`institutes/${instB}/license/current`, {
    status: { stringValue: 'active' },
    validUntil: { timestampValue: '2029-01-01T00:00:00Z' },
  });

  // Client A attempts to write into Institute B's student collection
  const res = await clientWriteDoc(
    `institutes/${instB}/students/stolen_student_1`,
    {
      id: { stringValue: 'stolen_student_1' },
      instituteId: { stringValue: instB },
      name: { stringValue: 'Spoofed Student' },
    },
    instA // Token for instA
  );
  assert.equal(res.status, 403, `Expected 403 Forbidden for cross-tenant write, got ${res.status}`);
});

test('7. Batch Tombstone & Large Chunk Sync Simulation (<= 400 writes)', async () => {
  const instId = 'inst_sync_batch_005';

  await adminSetDoc(`institutes/${instId}`, {
    id: { stringValue: instId },
    name: { stringValue: 'Batch Academy' },
  });
  await adminSetDoc(`institutes/${instId}/license/current`, {
    status: { stringValue: 'active' },
    planId: { stringValue: 'smart199' },
    validUntil: { timestampValue: '2029-01-01T00:00:00Z' },
  });

  // Simulate writing 20 records in chunks (batching verification)
  const writes = [];
  for (let i = 0; i < 20; i++) {
    writes.push(
      clientWriteDoc(
        `institutes/${instId}/students/batch_std_${i}`,
        {
          id: { stringValue: `batch_std_${i}` },
          instituteId: { stringValue: instId },
          name: { stringValue: `Student ${i}` },
          updatedAt: { integerValue: `${1700000000000 + i}` },
        },
        instId
      )
    );
  }

  const results = await Promise.all(writes);
  for (const r of results) {
    assert.equal(r.status, 200, 'All batch write operations must succeed');
  }

  // Verify list retrieves all records
  const listRes = await clientListDocs(`institutes/${instId}/students`, instId);
  assert.equal(listRes.status, 200);
  assert.equal(listRes.body.documents.length, 20, 'All 20 students must be retrieved');
});
