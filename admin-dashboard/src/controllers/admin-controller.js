import { getFirestore, getAuth } from '../config/firebase.js';
import { WorkerApiClient } from '../services/worker-api.js';

const workerClient = new WorkerApiClient();

export class AdminController {
  static async getDashboard(req, res) {
    try {
      const db = getFirestore();
      const auth = getAuth();

      // Get count of registered Firebase users using Admin SDK
      const usersList = await auth.listUsers(100).catch(() => ({ users: [] }));
      const institutesSnap = await db.collection('institutes').get();
      const subsSnap = await db.collection('subscriptions').get();
      const paymentsSnap = await db.collection('subscription_payments').get();

      let activeSubs = 0;
      let activeTrials = 0;
      let expiredSubs = 0;

      institutesSnap.forEach((doc) => {
        const s = doc.data()?.subscriptionStatus;
        if (s === 'active') activeSubs++;
        else if (s === 'trial') activeTrials++;
        else if (s === 'expired') expiredSubs++;
      });

      let totalRevenue = 0;
      paymentsSnap.forEach((doc) => {
        totalRevenue += Number(doc.data()?.amount || 0);
      });

      res.render('dashboard', {
        title: 'Executive Overview',
        totalUsers: usersList.users.length,
        totalInstitutes: institutesSnap.size,
        activeSubscriptions: activeSubs,
        activeTrials,
        expiredSubscriptions: expiredSubs,
        totalRevenue,
        user: req.session.adminUser,
      });
    } catch (e) {
      console.error(e);
      res.render('dashboard', {
        title: 'Executive Overview',
        totalUsers: 0,
        totalInstitutes: 0,
        activeSubscriptions: 0,
        activeTrials: 0,
        expiredSubscriptions: 0,
        totalRevenue: 0,
        user: req.session.adminUser,
        error: e.message,
      });
    }
  }

  static async getInstitutes(req, res) {
    const search = (req.query.search || '').toLowerCase().trim();
    try {
      let institutes = [];
      try {
        const resp = await workerClient.listInstitutes(req.session?.adminToken, search);
        institutes = resp.data || [];
      } catch (workerErr) {
        // Fallback to direct Firestore Admin SDK if worker call is unavailable or unconfigured
        const db = getFirestore();
        const snap = await db.collection('institutes').limit(50).get();
        snap.forEach((doc) => {
          const data = doc.data();
          data.id = doc.id;
          if (!search || data.name?.toLowerCase().includes(search) || data.email?.toLowerCase().includes(search) || doc.id.toLowerCase().includes(search)) {
            institutes.push(data);
          }
        });
      }

      res.render('institutes', {
        title: 'Institute Directory & Management',
        institutes,
        search,
        user: req.session.adminUser,
      });
    } catch (e) {
      res.render('institutes', {
        title: 'Institute Directory & Management',
        institutes: [],
        search,
        user: req.session.adminUser,
        error: e.message,
      });
    }
  }

  static async getSubscriptions(req, res) {
    const statusFilter = req.query.status || 'all';
    try {
      let subscriptions = [];
      try {
        const resp = await workerClient.listSubscriptions(req.session?.adminToken, statusFilter);
        subscriptions = resp.data || [];
      } catch (workerErr) {
        // Fallback to direct Firestore Admin SDK
        const db = getFirestore();
        let query = db.collection('subscriptions');
        if (statusFilter !== 'all') {
          query = query.where('status', '==', statusFilter);
        }
        const snap = await query.limit(50).get();
        snap.forEach((doc) => {
          const d = doc.data();
          d.id = doc.id;
          subscriptions.push(d);
        });
      }

      res.render('subscriptions', {
        title: 'Subscription Ledger',
        subscriptions,
        statusFilter,
        user: req.session.adminUser,
      });
    } catch (e) {
      res.render('subscriptions', {
        title: 'Subscription Ledger',
        subscriptions: [],
        statusFilter: 'all',
        user: req.session.adminUser,
        error: e.message,
      });
    }
  }

  static async getAuditLogs(req, res) {
    try {
      let logs = [];
      try {
        const resp = await workerClient.getAuditLogs(req.session?.adminToken);
        logs = resp.data || [];
      } catch (workerErr) {
        // Fallback to direct Firestore Admin SDK
        const db = getFirestore();
        const snap = await db.collection('subscription_audit_logs').limit(100).get();
        snap.forEach((doc) => {
          const d = doc.data();
          d.id = doc.id;
          logs.push(d);
        });
      }

      res.render('audit', {
        title: 'Security & Audit Logs',
        logs,
        user: req.session.adminUser,
      });
    } catch (e) {
      res.render('audit', {
        title: 'Security & Audit Logs',
        logs: [],
        user: req.session.adminUser,
        error: e.message,
      });
    }
  }

  // Mutations calling Authoritative Cloudflare Worker
  static async grantTrial(req, res) {
    const { instituteId, durationDays, reason } = req.body;
    try {
      const token = req.session.adminToken;
      await workerClient.grantTrial(instituteId, Number(durationDays), reason, token);
      res.redirect('/institutes?success=Trial+granted+successfully');
    } catch (e) {
      res.redirect(`/institutes?error=${encodeURIComponent(e.message)}`);
    }
  }

  static async extendSubscription(req, res) {
    const { subscriptionId, days, reason } = req.body;
    try {
      const token = req.session.adminToken;
      await workerClient.extendSubscription(subscriptionId, Number(days), reason, token);
      res.redirect('/subscriptions?success=Subscription+extended+successfully');
    } catch (e) {
      res.redirect(`/subscriptions?error=${encodeURIComponent(e.message)}`);
    }
  }

  static async revokeSubscription(req, res) {
    const { instituteId, reason } = req.body;
    try {
      const token = req.session.adminToken;
      await workerClient.revokeSubscription(instituteId, reason, token);
      res.redirect('/institutes?success=Subscription+revoked+successfully');
    } catch (e) {
      res.redirect(`/institutes?error=${encodeURIComponent(e.message)}`);
    }
  }
}

