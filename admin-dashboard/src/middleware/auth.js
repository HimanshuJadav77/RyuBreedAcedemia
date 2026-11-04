import { getFirestore } from '../config/firebase.js';

export async function requireAdminSession(req, res, next) {
  if (!req.session || !req.session.adminUser) {
    return res.redirect('/auth/login');
  }

  const { uid } = req.session.adminUser;
  const bootstrapUid = process.env.ADMIN_BOOTSTRAP_UID;

  if (bootstrapUid && bootstrapUid.trim() === uid.trim()) {
    return next();
  }

  try {
    const db = req.db || getFirestore();
    const adminDoc = await db.collection('admin_users').doc(uid).get();

    if (adminDoc.exists && adminDoc.data()?.active === true && adminDoc.data()?.role === 'admin') {
      return next();
    }
  } catch (e) {
    console.error('Admin session validation error:', e);
  }

  req.session.destroy(() => {
    res.status(403).render('login', {
      error: 'Access denied: You do not have administrator permissions.',
    });
  });
}

