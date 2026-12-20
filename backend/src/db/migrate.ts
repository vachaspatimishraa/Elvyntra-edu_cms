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
    ALTER TABLE users ADD COLUMN IF NOT EXISTS notices_last_seen_at TEXT;

    ALTER TABLE student_attendance ADD COLUMN IF NOT EXISTS adjustment_type TEXT NOT NULL DEFAULT 'regular';
    ALTER TABLE student_attendance ADD COLUMN IF NOT EXISTS adjustment_reason TEXT;

    ALTER TABLE user_teaching_scopes ADD COLUMN IF NOT EXISTS is_class_teacher INTEGER NOT NULL DEFAULT 0;

    ALTER TABLE branches ADD COLUMN IF NOT EXISTS time_window_enabled INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS operating_start TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS operating_end TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS attendance_policy_mode TEXT NOT NULL DEFAULT 'balanced';
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS check_in_early_minutes INTEGER NOT NULL DEFAULT 15;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS late_grace_minutes INTEGER NOT NULL DEFAULT 5;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS late_cutoff_time TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS check_in_start TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS check_in_end TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS check_out_start TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS check_out_end TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS half_day_enabled INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS half_day_check_in_start TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS half_day_check_in_end TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS half_day_check_out_start TEXT;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS half_day_check_out_end TEXT;

    CREATE TABLE IF NOT EXISTS user_hidden_notices (
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      notice_id TEXT NOT NULL REFERENCES notices(id) ON DELETE CASCADE,
      hidden_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
      PRIMARY KEY (user_id, notice_id)
    );

    CREATE TABLE IF NOT EXISTS student_hidden_resources (
      student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
      resource_id TEXT NOT NULL REFERENCES class_resources(id) ON DELETE CASCADE,
      hidden_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
      PRIMARY KEY (student_id, resource_id)
    );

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
    ALTER TABLE employee_attendance ADD COLUMN IF NOT EXISTS check_in_lat DOUBLE PRECISION;
    ALTER TABLE employee_attendance ADD COLUMN IF NOT EXISTS check_in_lng DOUBLE PRECISION;
    ALTER TABLE employee_attendance ADD COLUMN IF NOT EXISTS check_in_distance_meters DOUBLE PRECISION;
    ALTER TABLE employee_attendance ADD COLUMN IF NOT EXISTS check_out_lat DOUBLE PRECISION;
    ALTER TABLE employee_attendance ADD COLUMN IF NOT EXISTS check_out_lng DOUBLE PRECISION;
    ALTER TABLE employee_attendance ADD COLUMN IF NOT EXISTS check_out_distance_meters DOUBLE PRECISION;
    ALTER TABLE employee_attendance ADD COLUMN IF NOT EXISTS geofence_status TEXT DEFAULT 'not_checked';

    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS public_portal_enabled INTEGER NOT NULL DEFAULT 1;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS student_app_name TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS student_app_logo_path TEXT;
    ALTER TABLE exam_marks ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'published';
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS upi_id TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS upi_payee_name TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS payment_gateway_provider TEXT NOT NULL DEFAULT 'none';
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS payment_gateway_key TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS payment_gateway_secret TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS payment_webhook_secret TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS whatsapp_provider TEXT NOT NULL DEFAULT 'none';
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS whatsapp_api_url TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS whatsapp_api_token TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS whatsapp_phone_number_id TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS whatsapp_sender_number TEXT;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS whatsapp_enabled INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS whatsapp_notify_absent INTEGER NOT NULL DEFAULT 1;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS whatsapp_notify_fee_due INTEGER NOT NULL DEFAULT 1;
    ALTER TABLE organizations ADD COLUMN IF NOT EXISTS whatsapp_notify_admission INTEGER NOT NULL DEFAULT 1;

    ALTER TABLE branches ADD COLUMN IF NOT EXISTS latitude DOUBLE PRECISION;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS longitude DOUBLE PRECISION;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS geofence_radius_meters INTEGER NOT NULL DEFAULT 150;
    ALTER TABLE branches ADD COLUMN IF NOT EXISTS geofence_enabled INTEGER NOT NULL DEFAULT 0;

    ALTER TABLE users ADD COLUMN IF NOT EXISTS login_id TEXT;
    ALTER TABLE users ADD COLUMN IF NOT EXISTS must_change_password INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE users DROP CONSTRAINT IF EXISTS users_role_check;
    ALTER TABLE users ADD CONSTRAINT users_role_check CHECK (role IN ('super_admin', 'org_admin', 'accountant', 'hr_manager', 'teacher', 'admissions_counselor', 'staff', 'student'));
    ALTER TABLE notifications DROP CONSTRAINT IF EXISTS notifications_channel_check;
    ALTER TABLE notifications ADD CONSTRAINT notifications_channel_check CHECK (channel IN ('in_app', 'sms_log', 'email_log', 'whatsapp'));

    ALTER TABLE employees ADD COLUMN IF NOT EXISTS geofence_exempt INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE students ADD COLUMN IF NOT EXISTS user_id TEXT REFERENCES users(id) ON DELETE SET NULL;
    ALTER TABLE student_attendance ADD COLUMN IF NOT EXISTS alert_sent INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE student_attendance ALTER COLUMN session_id DROP NOT NULL;
    ALTER TABLE student_attendance ALTER COLUMN cohort_id DROP NOT NULL;
    ALTER TABLE student_attendance DROP CONSTRAINT IF EXISTS student_attendance_status_check;
    ALTER TABLE student_attendance ADD CONSTRAINT student_attendance_status_check CHECK (status IN ('present', 'absent', 'late', 'half_day', 'leave', 'excused'));

    CREATE UNIQUE INDEX IF NOT EXISTS idx_users_org_login_id ON users(organization_id, LOWER(login_id)) WHERE login_id IS NOT NULL;
    CREATE INDEX IF NOT EXISTS idx_students_user_id ON students(user_id) WHERE user_id IS NOT NULL;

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
