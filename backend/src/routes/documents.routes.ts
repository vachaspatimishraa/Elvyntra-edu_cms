import fs from 'node:fs';
import path from 'node:path';
import { Router } from 'express';
import { v4 as uuidv4 } from 'uuid';
import { z } from 'zod';
import { isAdminRole, userHasPermission } from '../config/permissions.js';
import { getDb } from '../db/connection.js';
import { requireAuth } from '../middleware/auth.js';
import { requirePermission } from '../middleware/rbac.js';
import { requireTenant } from '../middleware/tenant.js';
import { sanitizeSegment, uploadDocumentMiddleware } from '../middleware/upload.js';
import type { AuthUser } from '../types/express.js';
import { env } from '../config/env.js';
import { asyncHandler } from '../utils/asyncHandler.js';
import { AppError, ForbiddenError, NotFoundError } from '../utils/errors.js';
import { matchesMagicBytes, safeResolveUploadPath, unlinkSafe } from '../utils/validation.js';

export const documentsRouter = Router();
documentsRouter.use(requireAuth, requireTenant);

const DOC_READ_PERMS = [
  'students.view',
  'students.documents.view',
  'students.documents.manage',
  'students.documents.verify',
  'employees.view',
  'employees.documents.view',
  'employees.documents.manage',
  'employees.documents.verify',
];

const MIME_BY_EXT: Record<string, string> = {
  '.pdf': 'application/pdf',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.webp': 'image/webp',
  '.doc': 'application/msword',
  '.docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
};

function canReadEntityDocs(user: AuthUser, entityType: string): boolean {
  if (isAdminRole(user.role)) return true;
  if (entityType === 'student') {
    return ['students.view', 'students.documents.view', 'students.documents.manage', 'students.documents.verify'].some((p) =>
      userHasPermission(user, p),
    );
  }
  if (entityType === 'employee') {
    return ['employees.view', 'employees.documents.view', 'employees.documents.manage', 'employees.documents.verify'].some((p) =>
      userHasPermission(user, p),
    );
  }
  return false;
}

documentsRouter.get(
  '/',
  requirePermission(...DOC_READ_PERMS),
  asyncHandler(async (req, res) => {
    const entityType = typeof req.query.entityType === 'string' ? req.query.entityType : null;
    const entityId = typeof req.query.entityId === 'string' ? req.query.entityId : null;
    const status = typeof req.query.status === 'string' ? req.query.status : null;

    if (entityType && !canReadEntityDocs(req.user!, entityType)) {
      throw new ForbiddenError(`Missing permission to view ${entityType} documents`);
    }

    const canStudent = canReadEntityDocs(req.user!, 'student');
    const canEmployee = canReadEntityDocs(req.user!, 'employee');

    const params: unknown[] = [req.tenantId];
    let sql = `
      SELECT d.*, u.full_name AS verified_by_name
      FROM documents d
      LEFT JOIN users u ON u.id = d.verified_by
      WHERE d.organization_id = ?
    `;
    if (canStudent && !canEmployee) {
      sql += " AND d.entity_type = 'student'";
    } else if (!canStudent && canEmployee) {
      sql += " AND d.entity_type = 'employee'";
    }
    if (entityType) {
      sql += ' AND d.entity_type = ?';
      params.push(entityType);
    }
    if (entityId) {
      sql += ' AND d.entity_id = ?';
      params.push(entityId);
    }
    if (status) {
      sql += ' AND d.verification_status = ?';
      params.push(status);
    }
    sql += ' ORDER BY d.created_at DESC';
    res.json({ items: await getDb().query(sql, params) });
  }),
);

documentsRouter.post(
  '/upload',
  requirePermission('students.documents.manage', 'employees.documents.manage'),
  uploadDocumentMiddleware.single('file'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      entityType: z.enum(['student', 'employee']),
      entityId: z.string().min(1),
      docType: z.string().min(2),
      title: z.string().min(2),
      expiryDate: z.string().optional(),
    });

    const parsed = schema.safeParse(req.body);
    if (!parsed.success) {
      unlinkSafe(req.file?.path);
      throw parsed.error;
    }

    if (!req.file) {
      throw new AppError('Document file is required', 400, 'FILE_REQUIRED');
    }

    const data = parsed.data;
    const neededPerm = data.entityType === 'student' ? 'students.documents.manage' : 'employees.documents.manage';
    if (!userHasPermission(req.user!, neededPerm)) {
      unlinkSafe(req.file.path);
      throw new ForbiddenError(`Missing permission: ${neededPerm}`);
    }

    const ext = path.extname(req.file.originalname).toLowerCase();
    if (!matchesMagicBytes(req.file.path, ext)) {
      unlinkSafe(req.file.path);
      throw new AppError('Uploaded file contents do not match its declared extension', 400, 'INVALID_FILE_SIGNATURE');
    }

    const db = getDb();
    const targetTable = data.entityType === 'student' ? 'students' : 'employees';
    const targetExists = await db.queryOne(`SELECT id FROM ${targetTable} WHERE id = $1 AND organization_id = $2`, [
      data.entityId,
      req.tenantId,
    ]);

    if (!targetExists) {
      unlinkSafe(req.file.path);
      throw new NotFoundError(`${data.entityType} not found in this organization`);
    }

    const canonicalMime = MIME_BY_EXT[ext] || req.file.mimetype;
    const targetDir = path.join(
      env.uploadDir,
      sanitizeSegment(req.tenantId!),
      sanitizeSegment(data.entityType),
      sanitizeSegment(data.entityId),
    );
    fs.mkdirSync(targetDir, { recursive: true });
    const finalPath = path.join(targetDir, path.basename(req.file.path));
    if (finalPath !== req.file.path) {
      try {
        fs.renameSync(req.file.path, finalPath);
      } catch {
        fs.copyFileSync(req.file.path, finalPath);
        unlinkSafe(req.file.path);
      }
    }

    const id = uuidv4();
    try {
      await db.run(
        `INSERT INTO documents (
           id, organization_id, entity_type, entity_id, doc_type, title,
           file_name, stored_path, mime_type, file_size_bytes, verification_status,
           expiry_date, uploaded_by
         ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 'pending', $11, $12)`,
        [
          id,
          req.tenantId,
          data.entityType,
          data.entityId,
          data.docType.trim(),
          data.title.trim(),
          req.file.originalname,
          finalPath,
          canonicalMime,
          req.file.size,
          data.expiryDate || null,
          req.user!.id,
        ],
      );
    } catch (err) {
      unlinkSafe(finalPath);
      throw err;
    }

    res.status(201).json({ item: await db.queryOne('SELECT * FROM documents WHERE id = $1', [id]) });
  }),
);

documentsRouter.get(
  '/:id/download',
  requirePermission(...DOC_READ_PERMS),
  asyncHandler(async (req, res) => {
    const doc = await getDb().queryOne<{ entity_type: string; file_name: string; stored_path: string; mime_type: string }>(
      'SELECT * FROM documents WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!doc) throw new NotFoundError('Document not found');
    if (!canReadEntityDocs(req.user!, doc.entity_type)) {
      throw new ForbiddenError(`Missing permission to download ${doc.entity_type} document`);
    }

    const resolvedPath = safeResolveUploadPath(doc.stored_path);
    if (!resolvedPath || !fs.existsSync(resolvedPath)) {
      throw new NotFoundError('Stored file missing on disk');
    }

    const ext = path.extname(doc.file_name).toLowerCase();
    const safeMime = MIME_BY_EXT[ext] || 'application/octet-stream';
    const safeName = doc.file_name.replace(/[\r\n";\\]/g, '_');
    const disposition = ext === '.pdf' || ext === '.png' || ext === '.jpg' || ext === '.jpeg' || ext === '.webp' ? 'inline' : 'attachment';

    res.setHeader('Content-Type', safeMime);
    res.setHeader('Content-Disposition', `${disposition}; filename="${safeName}"`);
    res.sendFile(resolvedPath);
  }),
);

documentsRouter.patch(
  '/:id/verify',
  requirePermission('students.documents.verify', 'employees.documents.verify'),
  asyncHandler(async (req, res) => {
    const schema = z.object({
      status: z.enum(['verified', 'rejected']),
      rejectionReason: z.string().optional(),
    });
    const data = schema.parse(req.body);
    if (data.status === 'rejected' && !data.rejectionReason?.trim()) {
      throw new AppError('rejectionReason is required when rejecting a document', 400, 'REASON_REQUIRED');
    }

    const db = getDb();
    const doc = await db.queryOne<{ id: string; entity_type: string }>(
      'SELECT * FROM documents WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!doc) throw new NotFoundError('Document not found');

    const neededPerm = doc.entity_type === 'student' ? 'students.documents.verify' : 'employees.documents.verify';
    if (!userHasPermission(req.user!, neededPerm)) {
      throw new ForbiddenError(`Missing permission: ${neededPerm}`);
    }

    await db.run(
      `UPDATE documents SET
         verification_status = $1,
         rejection_reason = $2,
         verified_by = $3,
         verified_at = TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')
       WHERE id = $4 AND organization_id = $5`,
      [data.status, data.status === 'rejected' ? data.rejectionReason!.trim() : null, req.user!.id, req.params.id, req.tenantId],
    );

    res.json({ item: await db.queryOne('SELECT * FROM documents WHERE id = $1', [req.params.id]) });
  }),
);

documentsRouter.delete(
  '/:id',
  requirePermission('students.documents.verify', 'employees.documents.verify'),
  asyncHandler(async (req, res) => {
    const db = getDb();
    const doc = await db.queryOne<{ id: string; stored_path: string; entity_type: string }>(
      'SELECT id, stored_path, entity_type FROM documents WHERE id = $1 AND organization_id = $2',
      [req.params.id, req.tenantId],
    );
    if (!doc) throw new NotFoundError('Document not found');
    const neededPerm = doc.entity_type === 'student' ? 'students.documents.verify' : 'employees.documents.verify';
    if (!userHasPermission(req.user!, neededPerm)) {
      throw new ForbiddenError(`Missing permission: ${neededPerm}`);
    }

    await db.run('DELETE FROM documents WHERE id = $1 AND organization_id = $2', [req.params.id, req.tenantId]);
    unlinkSafe(doc.stored_path);
    res.json({ deleted: true });
  }),
);
