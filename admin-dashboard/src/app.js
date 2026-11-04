import express from 'express';
import session from 'express-session';
import cookieParser from 'cookie-parser';
import path from 'path';
import { fileURLToPath } from 'url';
import dotenv from 'dotenv';
import authRoutes from './routes/auth.js';
import adminRoutes from './routes/admin.js';

import { csrfProtection } from './middleware/csrf.js';

dotenv.config();

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const app = express();
const PORT = process.env.PORT || 3000;

app.set('views', path.join(__dirname, 'views'));
app.set('view engine', 'ejs');
// Trust upstream reverse proxies (Render, Railway, Nginx, Cloudflare) for accurate client IP resolution
app.set('trust proxy', 1);

app.use(express.json());
app.use(express.urlencoded({ extended: true }));
app.use(cookieParser());
app.use(
  session({
    name: process.env.NODE_ENV === 'production' ? '__Host-ryu_admin_sid' : 'ryu_admin_sid',
    secret: process.env.SESSION_SECRET || 'ryubreed-secret-key-prod',
    resave: false,
    saveUninitialized: false,
    cookie: {
      httpOnly: true,
      secure: process.env.NODE_ENV === 'production',
      sameSite: 'lax',
      maxAge: 2 * 60 * 60 * 1000, // 2-hour session timeout
    },
  })
);

app.use(csrfProtection);

app.use('/public', express.static(path.join(__dirname, 'public')));

// Public health check
app.get('/health', (req, res) => {
  res.json({ status: 'ok', service: 'ryubreed-admin-dashboard' });
});

app.use('/auth', authRoutes);
app.use('/', adminRoutes);

if (process.env.NODE_ENV !== 'test' && !process.env.NODE_TEST_CONTEXT) {
  app.listen(PORT, () => {
    console.log(`[Admin Dashboard] Server running at http://localhost:${PORT}`);
  });
}

export default app;
