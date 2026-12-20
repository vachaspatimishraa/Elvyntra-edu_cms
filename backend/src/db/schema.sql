-- Elvyntra EduCRM PostgreSQL Schema

CREATE TABLE IF NOT EXISTS organizations (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  code TEXT NOT NULL UNIQUE,
  crm_title TEXT NOT NULL,
  short_name TEXT,
  institution_type TEXT NOT NULL CHECK (institution_type IN ('school', 'college', 'both')),
  affiliation_board TEXT,
  custom_domain TEXT UNIQUE,
  logo_path TEXT,
  student_app_name TEXT,
  student_app_logo_path TEXT,
  primary_color TEXT NOT NULL DEFAULT '#15803D',
  accent_color TEXT NOT NULL DEFAULT '#22C55E',
  receipt_footer TEXT,
  show_vendor_branding INTEGER NOT NULL DEFAULT 1,
  email TEXT,
  phone TEXT,
  address TEXT,
  website TEXT,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'suspended')),
  public_portal_enabled INTEGER NOT NULL DEFAULT 1,
  upi_id TEXT,
  upi_payee_name TEXT,
  payment_gateway_provider TEXT NOT NULL DEFAULT 'none' CHECK (payment_gateway_provider IN ('none', 'upi_intent', 'razorpay', 'cashfree')),
  payment_gateway_key TEXT,
  payment_gateway_secret TEXT,
  payment_webhook_secret TEXT,
  whatsapp_provider TEXT NOT NULL DEFAULT 'none' CHECK (whatsapp_provider IN ('none', 'meta_cloud', 'twilio', 'custom_webhook')),
  whatsapp_api_url TEXT,
  whatsapp_api_token TEXT,
  whatsapp_phone_number_id TEXT,
  whatsapp_sender_number TEXT,
  whatsapp_enabled INTEGER NOT NULL DEFAULT 0,
  whatsapp_notify_absent INTEGER NOT NULL DEFAULT 1,
  whatsapp_notify_fee_due INTEGER NOT NULL DEFAULT 1,
  whatsapp_notify_admission INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS branches (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  code TEXT NOT NULL,
  is_main INTEGER NOT NULL DEFAULT 0,
  phone TEXT,
  email TEXT,
  address TEXT,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  geofence_radius_meters INTEGER NOT NULL DEFAULT 150,
  geofence_enabled INTEGER NOT NULL DEFAULT 0,
  time_window_enabled INTEGER NOT NULL DEFAULT 0,
  operating_start TEXT,
  operating_end TEXT,
  attendance_policy_mode TEXT NOT NULL DEFAULT 'balanced',
  check_in_early_minutes INTEGER NOT NULL DEFAULT 15,
  late_grace_minutes INTEGER NOT NULL DEFAULT 5,
  late_cutoff_time TEXT,
  check_in_start TEXT,
  check_in_end TEXT,
  check_out_start TEXT,
  check_out_end TEXT,
  half_day_enabled INTEGER NOT NULL DEFAULT 0,
  half_day_check_in_start TEXT,
  half_day_check_in_end TEXT,
  half_day_check_out_start TEXT,
  half_day_check_out_end TEXT,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, code)
);

CREATE TABLE IF NOT EXISTS academic_sessions (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  is_active INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, name)
);

CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  organization_id TEXT REFERENCES organizations(id) ON DELETE CASCADE,
  branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
  email TEXT NOT NULL UNIQUE,
  login_id TEXT,
  password_hash TEXT NOT NULL,
  full_name TEXT NOT NULL,
  role TEXT NOT NULL CHECK (role IN ('super_admin', 'org_admin', 'accountant', 'hr_manager', 'teacher', 'admissions_counselor', 'staff', 'student')),
  modules_json TEXT NOT NULL DEFAULT '[]',
  permissions_json TEXT NOT NULL DEFAULT '[]',
  phone TEXT,
  is_active INTEGER NOT NULL DEFAULT 1,
  must_change_password INTEGER NOT NULL DEFAULT 0,
  token_version INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS employees (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
  user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  employee_code TEXT NOT NULL,
  first_name TEXT NOT NULL,
  last_name TEXT NOT NULL,
  email TEXT,
  phone TEXT NOT NULL,
  dob TEXT,
  gender TEXT,
  department TEXT NOT NULL,
  designation TEXT NOT NULL,
  employee_type TEXT NOT NULL CHECK (employee_type IN ('teaching', 'non_teaching')),
  employment_status TEXT NOT NULL DEFAULT 'active' CHECK (employment_status IN ('active', 'on_leave', 'resigned', 'terminated')),
  joining_date TEXT NOT NULL,
  qualification TEXT,
  specialization TEXT,
  address TEXT,
  bank_name TEXT,
  account_number_masked TEXT,
  ifsc_or_routing TEXT,
  tax_id TEXT,
  geofence_exempt INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, employee_code)
);

CREATE TABLE IF NOT EXISTS academic_programs (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  code TEXT,
  program_kind TEXT NOT NULL CHECK (program_kind IN ('school_class', 'college_course')),
  duration_label TEXT,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, code)
);

CREATE TABLE IF NOT EXISTS academic_cohorts (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  session_id TEXT NOT NULL REFERENCES academic_sessions(id) ON DELETE CASCADE,
  program_id TEXT NOT NULL REFERENCES academic_programs(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  cohort_kind TEXT NOT NULL CHECK (cohort_kind IN ('section', 'semester_batch')),
  capacity INTEGER NOT NULL DEFAULT 60,
  class_teacher_id TEXT REFERENCES employees(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS subjects (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  program_id TEXT NOT NULL REFERENCES academic_programs(id) ON DELETE CASCADE,
  cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  academic_year TEXT,
  name TEXT NOT NULL,
  code TEXT NOT NULL,
  credits INTEGER NOT NULL DEFAULT 1,
  subject_type TEXT NOT NULL DEFAULT 'core' CHECK (subject_type IN ('core', 'elective', 'lab')),
  teacher_id TEXT REFERENCES employees(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, code)
);

CREATE TABLE IF NOT EXISTS timetable_slots (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  session_id TEXT NOT NULL REFERENCES academic_sessions(id) ON DELETE CASCADE,
  cohort_id TEXT NOT NULL REFERENCES academic_cohorts(id) ON DELETE CASCADE,
  subject_id TEXT NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
  teacher_id TEXT REFERENCES employees(id) ON DELETE SET NULL,
  day_of_week TEXT NOT NULL CHECK (day_of_week IN ('Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat')),
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  room_no TEXT,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS students (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
  user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  session_id TEXT REFERENCES academic_sessions(id) ON DELETE SET NULL,
  program_id TEXT REFERENCES academic_programs(id) ON DELETE SET NULL,
  cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  academic_year TEXT,
  semester TEXT,
  admission_no TEXT NOT NULL,
  roll_no TEXT,
  first_name TEXT NOT NULL,
  last_name TEXT NOT NULL,
  dob TEXT,
  gender TEXT,
  blood_group TEXT,
  gov_id_number TEXT,
  email TEXT,
  phone TEXT,
  address TEXT,
  city TEXT,
  state TEXT,
  postal_code TEXT,
  previous_institution TEXT,
  previous_score TEXT,
  admission_date TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'alumni', 'transferred', 'suspended')),
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, admission_no)
);

CREATE TABLE IF NOT EXISTS student_guardians (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  full_name TEXT NOT NULL,
  relation TEXT NOT NULL,
  phone TEXT NOT NULL,
  email TEXT,
  occupation TEXT,
  is_primary INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS admission_inquiries (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
  target_session_id TEXT REFERENCES academic_sessions(id) ON DELETE SET NULL,
  target_program_id TEXT REFERENCES academic_programs(id) ON DELETE SET NULL,
  target_cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  academic_year TEXT,
  semester TEXT,
  inquiry_no TEXT NOT NULL,
  applicant_name TEXT NOT NULL,
  dob TEXT,
  gender TEXT,
  blood_group TEXT,
  gov_id_number TEXT,
  guardian_name TEXT,
  guardian_relation TEXT,
  guardian_phone TEXT,
  guardian_email TEXT,
  phone TEXT NOT NULL,
  email TEXT,
  address TEXT,
  city TEXT,
  state TEXT,
  postal_code TEXT,
  previous_institution TEXT,
  previous_score TEXT,
  source TEXT NOT NULL DEFAULT 'walk_in' CHECK (source IN ('walk_in', 'website', 'referral', 'social', 'campaign')),
  stage TEXT NOT NULL DEFAULT 'new' CHECK (stage IN ('new', 'contacted', 'counseling_scheduled', 'applied', 'approved', 'enrolled', 'lost')),
  assigned_counselor_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  notes TEXT,
  expected_joining_date TEXT,
  converted_student_id TEXT REFERENCES students(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  updated_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, inquiry_no)
);

CREATE TABLE IF NOT EXISTS inquiry_followups (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  inquiry_id TEXT NOT NULL REFERENCES admission_inquiries(id) ON DELETE CASCADE,
  counselor_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  channel TEXT NOT NULL DEFAULT 'call' CHECK (channel IN ('call', 'visit', 'email', 'whatsapp')),
  summary TEXT NOT NULL,
  next_followup_at TEXT,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS documents (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  entity_type TEXT NOT NULL CHECK (entity_type IN ('student', 'employee')),
  entity_id TEXT NOT NULL,
  doc_type TEXT NOT NULL,
  title TEXT NOT NULL,
  file_name TEXT NOT NULL,
  stored_path TEXT NOT NULL,
  mime_type TEXT NOT NULL,
  file_size_bytes INTEGER NOT NULL,
  verification_status TEXT NOT NULL DEFAULT 'pending' CHECK (verification_status IN ('pending', 'verified', 'rejected')),
  rejection_reason TEXT,
  verified_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  verified_at TEXT,
  expiry_date TEXT,
  uploaded_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS fee_heads (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  code TEXT NOT NULL,
  description TEXT,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, code)
);

CREATE TABLE IF NOT EXISTS fee_structures (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  session_id TEXT NOT NULL REFERENCES academic_sessions(id) ON DELETE CASCADE,
  program_id TEXT NOT NULL REFERENCES academic_programs(id) ON DELETE CASCADE,
  cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  frequency TEXT NOT NULL CHECK (frequency IN ('one_time', 'monthly', 'quarterly', 'semester', 'annual')),
  total_amount DOUBLE PRECISION NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS fee_structure_items (
  id TEXT PRIMARY KEY,
  structure_id TEXT NOT NULL REFERENCES fee_structures(id) ON DELETE CASCADE,
  fee_head_id TEXT NOT NULL REFERENCES fee_heads(id) ON DELETE CASCADE,
  amount DOUBLE PRECISION NOT NULL CHECK (amount >= 0)
);

CREATE TABLE IF NOT EXISTS fee_invoices (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  session_id TEXT REFERENCES academic_sessions(id) ON DELETE SET NULL,
  structure_id TEXT REFERENCES fee_structures(id) ON DELETE SET NULL,
  invoice_no TEXT NOT NULL,
  title TEXT NOT NULL,
  due_date TEXT NOT NULL,
  total_amount DOUBLE PRECISION NOT NULL CHECK (total_amount >= 0),
  discount_amount DOUBLE PRECISION NOT NULL DEFAULT 0 CHECK (discount_amount >= 0),
  discount_reason TEXT,
  fine_amount DOUBLE PRECISION NOT NULL DEFAULT 0 CHECK (fine_amount >= 0),
  paid_amount DOUBLE PRECISION NOT NULL DEFAULT 0 CHECK (paid_amount >= 0),
  status TEXT NOT NULL DEFAULT 'unpaid' CHECK (status IN ('unpaid', 'partial', 'paid', 'overdue', 'waived')),
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, invoice_no)
);

CREATE TABLE IF NOT EXISTS fee_invoice_items (
  id TEXT PRIMARY KEY,
  invoice_id TEXT NOT NULL REFERENCES fee_invoices(id) ON DELETE CASCADE,
  fee_head_id TEXT REFERENCES fee_heads(id) ON DELETE SET NULL,
  label TEXT NOT NULL,
  amount DOUBLE PRECISION NOT NULL CHECK (amount >= 0)
);

CREATE TABLE IF NOT EXISTS fee_payments (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  invoice_id TEXT NOT NULL REFERENCES fee_invoices(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  receipt_no TEXT NOT NULL,
  amount DOUBLE PRECISION NOT NULL CHECK (amount > 0),
  payment_mode TEXT NOT NULL CHECK (payment_mode IN ('cash', 'upi', 'bank_transfer', 'card', 'cheque')),
  transaction_ref TEXT,
  remarks TEXT,
  collected_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  paid_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, receipt_no)
);

CREATE TABLE IF NOT EXISTS student_attendance (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  session_id TEXT REFERENCES academic_sessions(id) ON DELETE CASCADE,
  cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  subject_id TEXT REFERENCES subjects(id) ON DELETE SET NULL,
  subject_key TEXT NOT NULL DEFAULT '',
  attendance_date TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('present', 'absent', 'late', 'half_day', 'leave', 'excused')),
  remarks TEXT,
  adjustment_type TEXT NOT NULL DEFAULT 'regular',
  adjustment_reason TEXT,
  alert_sent INTEGER NOT NULL DEFAULT 0,
  marked_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, cohort_id, student_id, attendance_date, subject_key)
);

CREATE TABLE IF NOT EXISTS employee_attendance (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
  attendance_date TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('present', 'absent', 'late', 'half_day', 'on_leave', 'holiday')),
  check_in_time TEXT,
  check_out_time TEXT,
  check_in_lat DOUBLE PRECISION,
  check_in_lng DOUBLE PRECISION,
  check_in_distance_meters DOUBLE PRECISION,
  check_out_lat DOUBLE PRECISION,
  check_out_lng DOUBLE PRECISION,
  check_out_distance_meters DOUBLE PRECISION,
  geofence_status TEXT DEFAULT 'not_checked',
  remarks TEXT,
  adjustment_type TEXT NOT NULL DEFAULT 'regular' CHECK (adjustment_type IN ('regular', 'backdated', 'advance')),
  adjustment_reason TEXT,
  marked_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, employee_id, attendance_date)
);

CREATE TABLE IF NOT EXISTS leave_types (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  code TEXT NOT NULL,
  annual_quota INTEGER NOT NULL DEFAULT 12,
  is_paid INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, code)
);

CREATE TABLE IF NOT EXISTS leave_balances (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
  leave_type_id TEXT NOT NULL REFERENCES leave_types(id) ON DELETE CASCADE,
  year INTEGER NOT NULL,
  allocated_days DOUBLE PRECISION NOT NULL DEFAULT 0,
  used_days DOUBLE PRECISION NOT NULL DEFAULT 0,
  UNIQUE (employee_id, leave_type_id, year)
);

CREATE TABLE IF NOT EXISTS leave_requests (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
  leave_type_id TEXT NOT NULL REFERENCES leave_types(id) ON DELETE CASCADE,
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  days_count DOUBLE PRECISION NOT NULL CHECK (days_count > 0),
  reason TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected', 'cancelled')),
  reviewed_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  reviewed_at TEXT,
  review_notes TEXT,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS salary_structures (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL UNIQUE REFERENCES employees(id) ON DELETE CASCADE,
  basic_salary DOUBLE PRECISION NOT NULL DEFAULT 0,
  hra DOUBLE PRECISION NOT NULL DEFAULT 0,
  allowances DOUBLE PRECISION NOT NULL DEFAULT 0,
  pf_deduction DOUBLE PRECISION NOT NULL DEFAULT 0,
  tax_deduction DOUBLE PRECISION NOT NULL DEFAULT 0,
  other_deductions DOUBLE PRECISION NOT NULL DEFAULT 0,
  effective_from TEXT NOT NULL,
  updated_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS payroll_runs (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  month INTEGER NOT NULL CHECK (month BETWEEN 1 AND 12),
  year INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'finalized', 'paid')),
  total_gross DOUBLE PRECISION NOT NULL DEFAULT 0,
  total_deductions DOUBLE PRECISION NOT NULL DEFAULT 0,
  total_net DOUBLE PRECISION NOT NULL DEFAULT 0,
  generated_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  paid_at TEXT,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, month, year)
);

CREATE TABLE IF NOT EXISTS payroll_items (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  payroll_run_id TEXT NOT NULL REFERENCES payroll_runs(id) ON DELETE CASCADE,
  employee_id TEXT NOT NULL REFERENCES employees(id) ON DELETE CASCADE,
  working_days INTEGER NOT NULL DEFAULT 26,
  present_days DOUBLE PRECISION NOT NULL DEFAULT 0,
  paid_leave_days DOUBLE PRECISION NOT NULL DEFAULT 0,
  lop_days DOUBLE PRECISION NOT NULL DEFAULT 0,
  basic_salary DOUBLE PRECISION NOT NULL DEFAULT 0,
  hra DOUBLE PRECISION NOT NULL DEFAULT 0,
  allowances DOUBLE PRECISION NOT NULL DEFAULT 0,
  gross_pay DOUBLE PRECISION NOT NULL DEFAULT 0,
  statutory_deductions DOUBLE PRECISION NOT NULL DEFAULT 0,
  lop_deduction DOUBLE PRECISION NOT NULL DEFAULT 0,
  net_pay DOUBLE PRECISION NOT NULL DEFAULT 0,
  payment_status TEXT NOT NULL DEFAULT 'pending' CHECK (payment_status IN ('pending', 'paid')),
  payment_ref TEXT,
  paid_at TEXT
);

CREATE TABLE IF NOT EXISTS certificates (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  cert_type TEXT NOT NULL CHECK (cert_type IN ('transfer', 'bonafide', 'character', 'completion')),
  certificate_no TEXT NOT NULL,
  issue_date TEXT NOT NULL,
  purpose TEXT,
  remarks TEXT,
  issued_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, certificate_no)
);

CREATE TABLE IF NOT EXISTS notices (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  audience TEXT NOT NULL DEFAULT 'all' CHECK (audience IN ('all', 'students', 'employees', 'program', 'cohort')),
  program_id TEXT REFERENCES academic_programs(id) ON DELETE SET NULL,
  target_cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  priority TEXT NOT NULL DEFAULT 'normal' CHECK (priority IN ('normal', 'important', 'urgent')),
  is_pinned INTEGER NOT NULL DEFAULT 0,
  expires_at TEXT,
  published_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS notifications (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
  channel TEXT NOT NULL DEFAULT 'in_app' CHECK (channel IN ('in_app', 'sms_log', 'email_log', 'whatsapp')),
  category TEXT NOT NULL DEFAULT 'general' CHECK (category IN ('general', 'fee_reminder', 'leave', 'document', 'notice')),
  title TEXT NOT NULL,
  message TEXT NOT NULL,
  reference_type TEXT,
  reference_id TEXT,
  is_read INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS notification_reads (
  notification_id TEXT NOT NULL REFERENCES notifications(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  read_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  PRIMARY KEY (notification_id, user_id)
);

CREATE TABLE IF NOT EXISTS sequence_counters (
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  scope_key TEXT NOT NULL,
  last_seq INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (organization_id, scope_key)
);

CREATE TABLE IF NOT EXISTS password_reset_otps (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  email TEXT NOT NULL,
  otp_hash TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  expires_at TEXT NOT NULL,
  used_at TEXT,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE INDEX IF NOT EXISTS idx_pwd_reset_otp_email ON password_reset_otps(email, created_at DESC);

CREATE TABLE IF NOT EXISTS exams (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  session_id TEXT NOT NULL REFERENCES academic_sessions(id) ON DELETE CASCADE,
  program_id TEXT NOT NULL REFERENCES academic_programs(id) ON DELETE CASCADE,
  cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  academic_year TEXT,
  name TEXT NOT NULL,
  exam_type TEXT NOT NULL CHECK (exam_type IN (
    'half_yearly', 'annual', 'unit_test', 'pre_board',
    'ct_1', 'ct_2', 'sessional_1', 'sessional_2', 'mid_sem', 'final_exam', 'practical', 'other'
  )),
  start_date TEXT,
  end_date TEXT,
  exam_center TEXT,
  instructions TEXT,
  status TEXT NOT NULL DEFAULT 'scheduled' CHECK (status IN ('draft', 'scheduled', 'completed')),
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS exam_timetable_slots (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  exam_id TEXT NOT NULL REFERENCES exams(id) ON DELETE CASCADE,
  subject_id TEXT NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
  exam_date TEXT NOT NULL,
  start_time TEXT NOT NULL,
  end_time TEXT NOT NULL,
  room_no TEXT,
  max_marks DOUBLE PRECISION NOT NULL DEFAULT 100 CHECK (max_marks > 0),
  notes TEXT,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (exam_id, subject_id)
);

CREATE TABLE IF NOT EXISTS admit_cards (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  exam_id TEXT NOT NULL REFERENCES exams(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  admit_card_no TEXT NOT NULL,
  seat_no TEXT,
  room_no TEXT,
  status TEXT NOT NULL DEFAULT 'issued' CHECK (status IN ('issued', 'revoked')),
  issued_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  issued_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, admit_card_no),
  UNIQUE (exam_id, student_id)
);

CREATE INDEX IF NOT EXISTS idx_exams_org_prog ON exams(organization_id, program_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_exam_slots_exam_date ON exam_timetable_slots(exam_id, exam_date ASC, start_time ASC);
CREATE INDEX IF NOT EXISTS idx_admit_cards_org_exam ON admit_cards(organization_id, exam_id, issued_at DESC);

CREATE INDEX IF NOT EXISTS idx_students_org ON students(organization_id, cohort_id, status);
CREATE INDEX IF NOT EXISTS idx_students_org_created ON students(organization_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_students_org_adm ON students(organization_id, admission_no);
CREATE INDEX IF NOT EXISTS idx_employees_org ON employees(organization_id, department, employment_status);
CREATE INDEX IF NOT EXISTS idx_employees_org_created ON employees(organization_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_documents_entity ON documents(organization_id, entity_type, entity_id);
CREATE INDEX IF NOT EXISTS idx_invoices_org_student ON fee_invoices(organization_id, student_id, status);
CREATE INDEX IF NOT EXISTS idx_invoices_org_created ON fee_invoices(organization_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_invoices_org_due ON fee_invoices(organization_id, status, due_date);
CREATE INDEX IF NOT EXISTS idx_fee_payments_org_paid ON fee_payments(organization_id, paid_at DESC);
CREATE INDEX IF NOT EXISTS idx_inquiries_org_upd ON admission_inquiries(organization_id, stage, updated_at DESC, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_inquiry_followups_org_inq ON inquiry_followups(organization_id, inquiry_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_leave_balances_org_year ON leave_balances(organization_id, year, employee_id);
CREATE INDEX IF NOT EXISTS idx_student_att_date ON student_attendance(organization_id, cohort_id, attendance_date);
CREATE INDEX IF NOT EXISTS idx_emp_att_date ON employee_attendance(organization_id, attendance_date);
CREATE INDEX IF NOT EXISTS idx_notices_org ON notices(organization_id, created_at);
CREATE INDEX IF NOT EXISTS idx_notifications_org_user ON notifications(organization_id, user_id, is_read, created_at DESC);

CREATE TABLE IF NOT EXISTS whatsapp_logs (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  recipient_phone TEXT NOT NULL,
  recipient_name TEXT,
  recipient_type TEXT NOT NULL DEFAULT 'custom',
  recipient_id TEXT,
  event_type TEXT NOT NULL,
  provider TEXT NOT NULL,
  message_body TEXT NOT NULL,
  media_url TEXT,
  status TEXT NOT NULL DEFAULT 'sent' CHECK (status IN ('queued', 'sent', 'failed', 'skipped')),
  provider_message_id TEXT,
  error_message TEXT,
  sent_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS academic_calendar_events (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
  session_id TEXT REFERENCES academic_sessions(id) ON DELETE SET NULL,
  program_id TEXT REFERENCES academic_programs(id) ON DELETE SET NULL,
  cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  title TEXT NOT NULL,
  event_type TEXT NOT NULL CHECK (event_type IN ('holiday', 'pt1', 'pt2', 'pt3', 'half_term_exam', 'annual_exam', 'annual_function', 'freshers', 'farewell', 'sports_day', 'other')),
  start_date TEXT NOT NULL,
  end_date TEXT NOT NULL,
  is_holiday INTEGER NOT NULL DEFAULT 0,
  description TEXT,
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  updated_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS student_promotions (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  from_session_id TEXT REFERENCES academic_sessions(id) ON DELETE SET NULL,
  to_session_id TEXT REFERENCES academic_sessions(id) ON DELETE SET NULL,
  from_program_id TEXT REFERENCES academic_programs(id) ON DELETE SET NULL,
  to_program_id TEXT REFERENCES academic_programs(id) ON DELETE SET NULL,
  from_cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  to_cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  action TEXT NOT NULL CHECK (action IN ('promoted', 'retained', 'alumni')),
  remarks TEXT,
  promoted_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS class_resources (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  branch_id TEXT REFERENCES branches(id) ON DELETE SET NULL,
  session_id TEXT REFERENCES academic_sessions(id) ON DELETE SET NULL,
  program_id TEXT NOT NULL REFERENCES academic_programs(id) ON DELETE CASCADE,
  cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL,
  subject_id TEXT REFERENCES subjects(id) ON DELETE SET NULL,
  resource_type TEXT NOT NULL CHECK (resource_type IN ('homework', 'classwork', 'notes', 'assignment', 'material', 'result')),
  title TEXT NOT NULL,
  description TEXT,
  due_date TEXT,
  attachment_url TEXT,
  attachment_name TEXT,
  mime_type TEXT,
  posted_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  updated_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

CREATE TABLE IF NOT EXISTS student_resource_completions (
  resource_id TEXT NOT NULL REFERENCES class_resources(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  completed_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  PRIMARY KEY (resource_id, student_id)
);

CREATE TABLE IF NOT EXISTS payment_webhook_events (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  provider TEXT NOT NULL,
  external_payment_id TEXT NOT NULL,
  invoice_id TEXT REFERENCES fee_invoices(id) ON DELETE SET NULL,
  amount_paid NUMERIC(12,2) NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, external_payment_id)
);

CREATE TABLE IF NOT EXISTS exam_marks (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  exam_id TEXT NOT NULL REFERENCES exams(id) ON DELETE CASCADE,
  subject_id TEXT NOT NULL REFERENCES subjects(id) ON DELETE CASCADE,
  student_id TEXT NOT NULL REFERENCES students(id) ON DELETE CASCADE,
  marks_obtained DOUBLE PRECISION,
  max_marks DOUBLE PRECISION NOT NULL DEFAULT 100,
  passing_marks DOUBLE PRECISION NOT NULL DEFAULT 33,
  is_absent INTEGER NOT NULL DEFAULT 0,
  grade TEXT,
  remarks TEXT,
  status TEXT NOT NULL DEFAULT 'published' CHECK (status IN ('draft', 'published')),
  entered_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  updated_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"')),
  UNIQUE (organization_id, exam_id, subject_id, student_id)
);

CREATE INDEX IF NOT EXISTS idx_exam_marks_exam ON exam_marks(organization_id, exam_id, student_id);

CREATE INDEX IF NOT EXISTS idx_whatsapp_logs_org ON whatsapp_logs(organization_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_calendar_org_dates ON academic_calendar_events(organization_id, start_date, end_date);
CREATE INDEX IF NOT EXISTS idx_promotions_org_student ON student_promotions(organization_id, student_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_class_resources_org ON class_resources(organization_id, program_id, cohort_id, resource_type, created_at DESC);

CREATE TABLE IF NOT EXISTS user_teaching_scopes (
  id TEXT PRIMARY KEY,
  organization_id TEXT NOT NULL REFERENCES organizations(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  program_id TEXT NOT NULL REFERENCES academic_programs(id) ON DELETE CASCADE,
  cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE CASCADE,
  subject_id TEXT REFERENCES subjects(id) ON DELETE CASCADE,
  can_manage_students INTEGER NOT NULL DEFAULT 0,
  can_mark_attendance INTEGER NOT NULL DEFAULT 1,
  can_post_notes INTEGER NOT NULL DEFAULT 1,
  is_class_teacher INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (TO_CHAR(NOW() AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'))
);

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

CREATE INDEX IF NOT EXISTS idx_teaching_scopes_user ON user_teaching_scopes(organization_id, user_id, program_id);

ALTER TABLE academic_calendar_events ADD COLUMN IF NOT EXISTS program_id TEXT REFERENCES academic_programs(id) ON DELETE SET NULL;
ALTER TABLE academic_calendar_events ADD COLUMN IF NOT EXISTS cohort_id TEXT REFERENCES academic_cohorts(id) ON DELETE SET NULL;
ALTER TABLE notices ADD COLUMN IF NOT EXISTS program_id TEXT REFERENCES academic_programs(id) ON DELETE SET NULL;
ALTER TABLE notices DROP CONSTRAINT IF EXISTS notices_audience_check;
ALTER TABLE notices ADD CONSTRAINT notices_audience_check CHECK (audience IN ('all', 'students', 'employees', 'program', 'cohort'));
ALTER TABLE class_resources DROP CONSTRAINT IF EXISTS class_resources_resource_type_check;
ALTER TABLE class_resources ADD CONSTRAINT class_resources_resource_type_check CHECK (resource_type IN ('homework', 'classwork', 'notes', 'assignment', 'material', 'result'));
