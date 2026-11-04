import { Env } from '../config';
import { FirestoreClient } from '../firebase/firestore';
import { ForbiddenError } from '../utils/errors';

export async function verifyAdminUser(
  uid: string,
  env: Env,
  firestore: FirestoreClient
): Promise<boolean> {
  if (!uid) {
    throw new ForbiddenError('Unauthorized: Missing user UID');
  }

  // 1. Check bootstrap UID from environment secret
  if (env.ADMIN_BOOTSTRAP_UID && env.ADMIN_BOOTSTRAP_UID.trim() === uid.trim()) {
    return true;
  }

  // 2. Query admin_users/{uid} in Firestore
  const adminDoc = await firestore.getDocument<{ active?: boolean; role?: string }>(
    `admin_users/${uid}`
  );

  if (adminDoc && adminDoc.active === true && adminDoc.role === 'admin') {
    return true;
  }

  throw new ForbiddenError('Administrator permissions required for this operation');
}

