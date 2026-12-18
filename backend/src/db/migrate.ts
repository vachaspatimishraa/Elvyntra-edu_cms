import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { closeDb, getDb, type DbClient } from './connection.js';

const __filename = fileURLToPath(import.meta.url);
const __dirname = path.dirname(__filename);

export async function runMigrations(db: DbClient = getDb()): Promise<void> {
  const localSchema = path.join(__dirname, 'schema.sql');
  const srcSchema = path.resolve(__dirname, '../../src/db/schema.sql');
  const schemaPath = fs.existsSync(localSchema) ? localSchema : srcSchema;
  const sql = fs.readFileSync(schemaPath, 'utf8');

  // Drop legacy unused exams schema if an older database lacked program_id
  const examCols = await db.query<{ column_name: string }>(
    `SELECT column_name
     FROM information_schema.columns
     WHERE table_schema = 'public' AND table_name = 'exams'`,
  );
  if (examCols.length > 0 && !examCols.some((c) => c.column_name === 'program_id')) {
    await db.exec('DROP TABLE IF EXISTS exam_marks CASCADE; DROP TABLE IF EXISTS exam_subjects CASCADE; DROP TABLE IF EXISTS exams CASCADE;');
  }

  await db.exec(sql);

  // Additive idempotent column guards for databases initialized before newer fields
  await db.exec(`
    ALTER TABLE users ADD COLUMN IF NOT EXISTS modules_json TEXT NOT NULL DEFAULT '[]';
    ALTER TABLE users ADD COLUMN IF NOT EXISTS permissions_json TEXT NOT NULL DEFAULT '[]';
    ALTER TABLE users ADD COLUMN IF NOT EXISTS token_version INTEGER NOT NULL DEFAULT 1;

    ALTER TABLE students ADD COLUMN IF NOT EXISTS academic_year TEXT;
    ALTER TABLE students ADD COLUMN IF NOT EXISTS semester TEXT;

    ALTER TABLE subjects ADD COLUMN IF NOT EXISTS academic_year TEXT;

    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS target_cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS academic_year TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS semester TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS dob TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS gender TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS blood_group TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS gov_id_number TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS guardian_relation TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS guardian_phone TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS guardian_email TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS address TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS city TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS state TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS postal_code TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS previous_institution TEXT;
    ALTER TABLE admission_inquiries ADD COLUMN IF NOT EXISTS previous_score TEXT;

    ALTER TABLE employee_attendance ADD COLUMN IF NOT EXISTS adjustment_type TEXT NOT NULL DEFAULT 'regular';
    ALTER TABLE employee_attendance ADD COLUMN IF NOT EXISTS adjustment_reason TEXT;

    ALTER TABLE academic_programs ALTER COLUMN code DROP NOT NULL;

    CREATE TABLE IF NOT EXISTS schema_migrations (
      id TEXT PRIMARY KEY,
      checksum TEXT NOT NULL,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    );
  `);

  const checksum = crypto.createHash('sha256').update(sql).digest('hex');
  await db.run(
    `INSERT INTO schema_migrations (id, checksum)
     VALUES ($1, $2)
     ON CONFLICT (id) DO UPDATE SET checksum = EXCLUDED.checksum, applied_at = NOW()`,
    ['001_base_schema', checksum],
  );
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === __filename;
if (isMain) {
  runMigrations()
    .then(async () => {
      console.log('PostgreSQL database migrations applied successfully.');
      await closeDb();
    })
    .catch(async (err) => {
      console.error('Migration failed:', err);
      await closeDb();
      process.exit(1);
    });
}
