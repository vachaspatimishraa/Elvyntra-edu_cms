import cors from 'cors';
import express, { type NextFunction, type Request, type Response } from 'express';
import helmet from 'helmet';
import morgan from 'morgan';
import crypto from 'node:crypto';
import { env } from './config/env.js';
import { getPlatformBrand } from './config/platform.js';
import { getDb, getDbEngineKind } from './db/connection.js';
import { errorHandler } from './middleware/errorHandler.js';
import { academicsRouter } from './routes/academics.routes.js';
import { admissionsRouter } from './routes/admissions.routes.js';
import { attendanceRouter } from './routes/attendance.routes.js';
import { authRouter } from './routes/auth.routes.js';
import { brandingRouter } from './routes/branding.routes.js';
import { communicationsRouter } from './routes/communications.routes.js';
import { cronRouter } from './routes/cron.routes.js';
import { dashboardRouter } from './routes/dashboard.routes.js';
import { documentsRouter } from './routes/documents.routes.js';
import { employeesRouter } from './routes/employees.routes.js';
import { examsRouter } from './routes/exams.routes.js';
import { feesRouter } from './routes/fees.routes.js';
import { hrRouter } from './routes/hr.routes.js';
import { organizationsRouter } from './routes/organizations.routes.js';
import { publicRouter, renderPublicPortalPage } from './routes/public.routes.js';
import { studentPortalRouter } from './routes/studentPortal.routes.js';
import { studentsRouter } from './routes/students.routes.js';

function createAuthRateLimiter(maxRequests = 25, windowMs = 15 * 60 * 1000) {
  const buckets = new Map<string, number[]>();
  return (req: Request, res: Response, next: NextFunction): void => {
    if (process.env.NODE_ENV === 'test' && req.headers['x-enforce-rate-limit'] !== '1') {
      return next();
    }
    const now = Date.now();
    const ipKey = `ip:${req.ip || 'unknown'}`;
    const emailRaw = typeof req.body?.email === 'string' ? req.body.email.trim().toLowerCase() : '';
    const keys = emailRaw ? [ipKey, `email:${emailRaw}`] : [ipKey];

    for (const key of keys) {
      const hits = (buckets.get(key) || []).filter((ts) => now - ts < windowMs);
      if (hits.length >= maxRequests) {
        res.status(429).json({
          error: {
            code: 'TOO_MANY_REQUESTS',
            message: 'Too many authentication attempts. Please wait and try again.',
          },
        });
        return;
      }
      hits.push(now);
      buckets.set(key, hits);
    }

    // Bound map size to avoid unbounded memory growth under DDoS
    while (buckets.size > 10000) {
      const oldestKey = buckets.keys().next().value;
      if (oldestKey) buckets.delete(oldestKey);
      else break;
    }
    next();
  };
}

export function createApp() {
  const app = express();
  app.disable('x-powered-by');
  if (env.trustProxy) {
    app.set('trust proxy', 1);
  }

  app.use(helmet({ crossOriginResourcePolicy: { policy: 'cross-origin' } }));
  app.use(
    cors({
      origin: env.corsOrigin === '*' ? true : env.corsOrigin.split(',').map((s) => s.trim()).filter(Boolean),
    }),
  );
  app.use(
    express.json({
      limit: '2mb',
      verify: (req, _res, buf) => {
        (req as Request & { rawBody?: string }).rawBody = buf.toString('utf8');
      },
    }),
  );
  app.use(express.urlencoded({ extended: true, limit: '2mb' }));
  app.use((req: Request, res: Response, next: NextFunction) => {
    const incomingId = typeof req.headers['x-request-id'] === 'string' ? req.headers['x-request-id'].trim() : '';
    const requestId = incomingId && incomingId.length <= 64 ? incomingId : crypto.randomUUID();
    req.requestId = requestId;
    res.setHeader('X-Request-Id', requestId);
    if (env.isProduction) {
      const start = Date.now();
      res.on('finish', () => {
        console.log(
          JSON.stringify({
            level: res.statusCode >= 500 ? 'error' : 'info',
            timestamp: new Date().toISOString(),
            requestId,
            method: req.method,
            path: req.originalUrl,
            status: res.statusCode,
            durationMs: Date.now() - start,
            orgId: req.user?.organizationId ?? null,
          }),
        );
      });
    }
    next();
  });
  if (process.env.NODE_ENV !== 'test' && !env.isProduction) {
    app.use(morgan('dev'));
  }

  app.get('/api/v1/health', async (_req, res) => {
    const brand = getPlatformBrand();
    try {
      await getDb().queryOne('SELECT 1 AS ok');
      res.json({
        status: 'ok',
        database: 'connected',
        engine: getDbEngineKind(),
        appName: brand.appName,
        vendor: brand.companyName,
        timestamp: new Date().toISOString(),
      });
    } catch {
      res.status(503).json({
        status: 'error',
        database: 'unavailable',
        engine: getDbEngineKind(),
        appName: brand.appName,
        vendor: brand.companyName,
        timestamp: new Date().toISOString(),
      });
    }
  });

  const authLimiter = createAuthRateLimiter();
  app.use('/api/v1/auth/login', authLimiter);
  app.use('/api/v1/auth/change-password', authLimiter);
  app.use('/api/v1/auth/forgot-password', authLimiter);
  app.use('/api/v1/auth/reset-password-otp', authLimiter);
  app.use('/api/v1/organizations/users/:id/reset-password', authLimiter);

  app.get('/portal/:orgCode', (_req, res, next) => {
    res.setHeader(
      'Content-Security-Policy',
      "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'",
    );
    next();
  }, renderPublicPortalPage);

  app.use('/api/v1/public', publicRouter);
  app.use('/api/v1/cron', cronRouter);
  app.use('/api/v1/branding', brandingRouter);
  app.use('/api/v1/auth', authRouter);
  app.use('/api/v1/organizations', organizationsRouter);
  app.use('/api/v1/academics', academicsRouter);
  app.use('/api/v1/exams', examsRouter);
  app.use('/api/v1/admissions', admissionsRouter);
  app.use('/api/v1/students', studentsRouter);
  app.use('/api/v1/student-portal', studentPortalRouter);
  app.use('/api/v1/documents', documentsRouter);
  app.use('/api/v1/fees', feesRouter);
  app.use('/api/v1/employees', employeesRouter);
  app.use('/api/v1/attendance', attendanceRouter);
  app.use('/api/v1/hr', hrRouter);
  app.use('/api/v1/communications', communicationsRouter);
  app.use('/api/v1/dashboard', dashboardRouter);

  app.use((_req, res) => {
    res.status(404).json({ error: { code: 'NOT_FOUND', message: 'API route not found' } });
  });

  app.use(errorHandler);
  return app;
}
