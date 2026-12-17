import type { NextFunction, Request, Response } from 'express';
import multer from 'multer';
import { ZodError } from 'zod';
import { AppError } from '../utils/errors.js';

export function errorHandler(
  err: unknown,
  req: Request,
  res: Response,
  _next: NextFunction,
): void {
  if (err instanceof AppError) {
    res.status(err.statusCode).json({
      error: {
        code: err.code,
        message: err.message,
        details: err.details,
      },
    });
    return;
  }

  if (err instanceof ZodError) {
    res.status(400).json({
      error: {
        code: 'VALIDATION_ERROR',
        message: err.issues.map((e) => `${e.path.join('.') || 'field'}: ${e.message}`).join('; '),
        details: err.issues,
      },
    });
    return;
  }

  if (err instanceof multer.MulterError) {
    res.status(400).json({
      error: {
        code: 'UPLOAD_ERROR',
        message: err.message,
      },
    });
    return;
  }

  if (err && typeof err === 'object') {
    const anyErr = err as { type?: unknown; status?: unknown; statusCode?: unknown };
    if (anyErr.type === 'entity.too.large' || anyErr.status === 413 || anyErr.statusCode === 413) {
      res.status(413).json({
        error: {
          code: 'PAYLOAD_TOO_LARGE',
          message: 'Request payload exceeds the maximum allowed size',
        },
      });
      return;
    }
    if (anyErr.type === 'entity.parse.failed' || (err instanceof SyntaxError && anyErr.status === 400)) {
      res.status(400).json({
        error: {
          code: 'INVALID_JSON',
          message: 'Malformed JSON request body',
        },
      });
      return;
    }
  }

  if (err && typeof err === 'object' && 'code' in err) {
    const pgCode = String((err as { code?: unknown }).code || '');
    if (pgCode === '23505' || pgCode === 'SQLITE_CONSTRAINT_UNIQUE') {
      res.status(409).json({
        error: {
          code: 'DUPLICATE_ENTRY',
          message: 'A record with this unique identifier already exists',
        },
      });
      return;
    }
    if (
      pgCode === '23503' ||
      pgCode === '23514' ||
      pgCode === '23502' ||
      pgCode === 'SQLITE_CONSTRAINT_FOREIGNKEY' ||
      pgCode === 'SQLITE_CONSTRAINT_CHECK'
    ) {
      res.status(400).json({
        error: {
          code: 'CONSTRAINT_VIOLATION',
          message: 'Invalid reference or field constraint value',
        },
      });
      return;
    }
  }

  console.error(
    JSON.stringify({
      level: 'error',
      timestamp: new Date().toISOString(),
      requestId: req.requestId || null,
      method: req.method,
      path: req.originalUrl,
      message: err instanceof Error ? err.message : String(err),
      stack: err instanceof Error ? err.stack : undefined,
    }),
  );
  res.status(500).json({
    error: {
      code: 'INTERNAL_SERVER_ERROR',
      message: 'An unexpected internal error occurred',
      requestId: req.requestId,
    },
  });
}
