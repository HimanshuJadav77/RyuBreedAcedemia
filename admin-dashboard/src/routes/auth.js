import { Router } from 'express';
import { getAuth } from '../config/firebase.js';
import { loginRateLimiter } from '../middleware/rate-limiter.js';

const router = Router();

router.get('/login', (req, res) => {
  res.render('login', { error: null });
});

router.post('/login', loginRateLimiter, async (req, res) => {
  const { idToken } = req.body;
  if (!idToken) {
    return res.render('login', { error: 'Please provide a valid Firebase ID Token' });
  }

  try {
    const auth = getAuth();
    const decoded = await auth.verifyIdToken(idToken);

    // Regenerate session to eliminate session fixation vulnerability
    const prevCsrf = req.session.csrfToken;
    req.session.regenerate((err) => {
      if (err) {
        return res.render('login', { error: 'Session initialization failed' });
      }

      req.session.csrfToken = prevCsrf;
      req.session.adminUser = {
        uid: decoded.uid,
        email: decoded.email,
        name: decoded.name || decoded.email,
      };
      req.session.adminToken = idToken;

      req.session.save((saveErr) => {
        if (saveErr) {
          return res.render('login', { error: 'Failed to save session' });
        }
        res.redirect('/');
      });
    });
  } catch (err) {
    res.render('login', { error: `Authentication failed: ${err.message}` });
  }
});

router.get('/logout', (req, res) => {
  const cookieName = process.env.NODE_ENV === 'production' ? '__Host-ryu_admin_sid' : 'ryu_admin_sid';
  req.session.destroy(() => {
    res.clearCookie(cookieName);
    res.redirect('/auth/login');
  });
});

export default router;

