import bcrypt from 'bcryptjs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { closeDb, getDb, withTransaction, type DbClient } from './connection.js';
import { runMigrations } from './migrate.js';
import { ROLE_PRESETS, ALL_MODULE_IDS, ALL_PERMISSION_IDS } from '../config/permissions.js';

const __filename = fileURLToPath(import.meta.url);

export async function ensureDefaultAdminAccount(db: DbClient = getDb()): Promise<void> {
  const existingUser = await db.queryOne('SELECT id FROM users LIMIT 1');
  if (existingUser) {
    return;
  }

  if (process.env.NODE_ENV === 'production' && !process.env.INITIAL_ADMIN_PASSWORD?.trim()) {
    throw new Error(
      'SECURITY: INITIAL_ADMIN_PASSWORD must be explicitly configured before seeding the initial super_admin in production.',
    );
  }
  const email = (process.env.INITIAL_ADMIN_EMAIL?.trim() || 'elvyntra@gmail.com').toLowerCase();
  const password = process.env.INITIAL_ADMIN_PASSWORD || 'Admin123';
  const passwordHash = bcrypt.hashSync(password, 10);

  await db.run(
    `INSERT INTO users (id, organization_id, branch_id, email, password_hash, full_name, role, modules_json, permissions_json, phone, is_active)
     VALUES ($1, NULL, NULL, $2, $3, $4, 'super_admin', $5, $6, NULL, 1)`,
    [
      'usr-super-admin',
      email,
      passwordHash,
      'Elvyntra Admin',
      JSON.stringify(ALL_MODULE_IDS),
      JSON.stringify(ALL_PERMISSION_IDS),
    ],
  );
}

export async function seedDatabase(db: DbClient = getDb()): Promise<void> {
  const existingOrg = await db.queryOne('SELECT id FROM organizations LIMIT 1');
  if (existingOrg) {
    return;
  }

  const passwordHash = bcrypt.hashSync('Pass@1234', 10);

  await withTransaction(async (tx) => {
    // 1. Organizations: Springfield Public School (school) & United Institute of Technology (college / UCER CRM)
    const insertOrgSql = `
      INSERT INTO organizations (
        id, name, code, crm_title, short_name, institution_type, affiliation_board,
        custom_domain, primary_color, accent_color, receipt_footer, show_vendor_branding,
        email, phone, address, website, status
      ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, 'active')
    `;

    await tx.run(insertOrgSql, [
      'org-sps',
      'Springfield Public School',
      'SPS',
      'Springfield School CRM',
      'SPS',
      'school',
      'CBSE Affiliation #2130456',
      'sps.elvyntra.local',
      '#15803D',
      '#22C55E',
      'Thank you for partnering with Springfield Public School.',
      1,
      'info@springfield.edu',
      '+91-98100-11223',
      '14 Knowledge Avenue, Sector 12, New Delhi',
      'https://springfield.edu',
    ]);

    await tx.run(insertOrgSql, [
      'org-ucer',
      'United Institute of Technology',
      'UCER',
      'UCER CRM',
      'UTU / UCER',
      'college',
      'AICTE & United Technical University',
      'ucer.elvyntra.local',
      '#166534',
      '#22C55E',
      'United Institute of Technology — Official Computerized Receipt',
      1,
      'registrar@ucer.edu',
      '+91-98390-44556',
      'Industrial Estate, Naini, Prayagraj',
      'https://ucer.edu',
    ]);

    // 2. Branches
    const insertBranchSql = `
      INSERT INTO branches (id, organization_id, name, code, is_main, phone, email, address)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
    `;
    await tx.run(insertBranchSql, ['br-sps-main', 'org-sps', 'Main Campus', 'SPS-MAIN', 1, '+91-98100-11223', 'main@springfield.edu', '14 Knowledge Avenue']);
    await tx.run(insertBranchSql, ['br-ucer-main', 'org-ucer', 'Engineering Campus', 'UCER-ENG', 1, '+91-98390-44556', 'eng@ucer.edu', 'Naini Campus Block A']);
    await tx.run(insertBranchSql, ['br-ucer-mgmt', 'org-ucer', 'Management Block', 'UCER-MGMT', 0, '+91-98390-44557', 'mgmt@ucer.edu', 'Naini Campus Block B']);

    // 3. Academic Sessions
    const insertSessionSql = `
      INSERT INTO academic_sessions (id, organization_id, name, start_date, end_date, is_active)
      VALUES ($1, $2, $3, $4, $5, $6)
    `;
    await tx.run(insertSessionSql, ['ses-sps-2026', 'org-sps', '2026-2027', '2026-04-01', '2027-03-31', 1]);
    await tx.run(insertSessionSql, ['ses-ucer-2026', 'org-ucer', '2026-2027', '2026-08-01', '2027-05-31', 1]);

    // 4. Users across all RBAC roles (with canonical modules_json & permissions_json)
    const insertUserSql = `
      INSERT INTO users (id, organization_id, branch_id, email, password_hash, full_name, role, modules_json, permissions_json, phone, is_active)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 1)
    `;
    const modsFor = (role: string) =>
      JSON.stringify(role === 'super_admin' || role === 'org_admin' ? ALL_MODULE_IDS : (ROLE_PRESETS[role]?.modules ?? []));
    const permsFor = (role: string) =>
      JSON.stringify(role === 'super_admin' || role === 'org_admin' ? ALL_PERMISSION_IDS : (ROLE_PRESETS[role]?.permissions ?? []));

    await tx.run(insertUserSql, ['usr-super', null, null, 'superadmin@elvyntra.com', passwordHash, 'Elvyntra Platform Admin', 'super_admin', modsFor('super_admin'), permsFor('super_admin'), '+91-90000-00001']);

    // SPS Staff
    await tx.run(insertUserSql, ['usr-sps-admin', 'org-sps', 'br-sps-main', 'admin@springfield.edu', passwordHash, 'Dr. Meera Kapoor', 'org_admin', modsFor('org_admin'), permsFor('org_admin'), '+91-98100-10001']);
    await tx.run(insertUserSql, ['usr-sps-acc', 'org-sps', 'br-sps-main', 'accounts@springfield.edu', passwordHash, 'Rakesh Sharma', 'accountant', modsFor('accountant'), permsFor('accountant'), '+91-98100-10002']);
    await tx.run(insertUserSql, ['usr-sps-hr', 'org-sps', 'br-sps-main', 'hr@springfield.edu', passwordHash, 'Neha Verma', 'hr_manager', modsFor('hr_manager'), permsFor('hr_manager'), '+91-98100-10003']);
    await tx.run(insertUserSql, ['usr-sps-tch', 'org-sps', 'br-sps-main', 'teacher@springfield.edu', passwordHash, 'Anil Nair', 'teacher', modsFor('teacher'), permsFor('teacher'), '+91-98100-10004']);

    // UCER Staff
    await tx.run(insertUserSql, ['usr-ucer-admin', 'org-ucer', 'br-ucer-main', 'admin@ucer.edu', passwordHash, 'Prof. Arvind Mishra', 'org_admin', modsFor('org_admin'), permsFor('org_admin'), '+91-98390-20001']);
    await tx.run(insertUserSql, ['usr-ucer-acc', 'org-ucer', 'br-ucer-main', 'accounts@ucer.edu', passwordHash, 'Sunita Tiwari', 'accountant', modsFor('accountant'), permsFor('accountant'), '+91-98390-20002']);
    await tx.run(insertUserSql, ['usr-ucer-hr', 'org-ucer', 'br-ucer-main', 'hr@ucer.edu', passwordHash, 'Vikram Singh', 'hr_manager', modsFor('hr_manager'), permsFor('hr_manager'), '+91-98390-20003']);
    await tx.run(insertUserSql, ['usr-ucer-tch', 'org-ucer', 'br-ucer-main', 'faculty@ucer.edu', passwordHash, 'Dr. Priya Saxena', 'teacher', modsFor('teacher'), permsFor('teacher'), '+91-98390-20004']);

    // 5. Employees
    const insertEmpSql = `
      INSERT INTO employees (
        id, organization_id, branch_id, user_id, employee_code, first_name, last_name,
        email, phone, gender, department, designation, employee_type, employment_status,
        joining_date, qualification, specialization, bank_name, account_number_masked, ifsc_or_routing
      ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, 'active', $14, $15, $16, $17, $18, $19)
    `;
    await tx.run(insertEmpSql, ['emp-sps-1', 'org-sps', 'br-sps-main', 'usr-sps-tch', 'SPS-EMP-001', 'Anil', 'Nair', 'teacher@springfield.edu', '+91-98100-10004', 'Male', 'Mathematics', 'Senior PGT Teacher', 'teaching', '2022-06-15', 'M.Sc., B.Ed.', 'Mathematics', 'HDFC Bank', 'XXXX-4421', 'HDFC0001234']);
    await tx.run(insertEmpSql, ['emp-sps-2', 'org-sps', 'br-sps-main', 'usr-sps-acc', 'SPS-EMP-002', 'Rakesh', 'Sharma', 'accounts@springfield.edu', '+91-98100-10002', 'Male', 'Accounts', 'Senior Accountant', 'non_teaching', '2021-04-01', 'M.Com., CA Inter', 'Finance', 'ICICI Bank', 'XXXX-8812', 'ICIC0000412']);
    await tx.run(insertEmpSql, ['emp-sps-3', 'org-sps', 'br-sps-main', 'usr-sps-hr', 'SPS-EMP-003', 'Neha', 'Verma', 'hr@springfield.edu', '+91-98100-10003', 'Female', 'Human Resources', 'HR Manager', 'non_teaching', '2023-01-10', 'MBA HR', 'People Operations', 'SBI', 'XXXX-2901', 'SBIN0001020']);

    await tx.run(insertEmpSql, ['emp-ucer-1', 'org-ucer', 'br-ucer-main', 'usr-ucer-tch', 'UCER-FAC-001', 'Priya', 'Saxena', 'faculty@ucer.edu', '+91-98390-20004', 'Female', 'Computer Science', 'Associate Professor', 'teaching', '2020-08-10', 'Ph.D. CSE', 'Distributed Systems', 'SBI', 'XXXX-7741', 'SBIN0004501']);
    await tx.run(insertEmpSql, ['emp-ucer-2', 'org-ucer', 'br-ucer-main', 'usr-ucer-acc', 'UCER-ADM-002', 'Sunita', 'Tiwari', 'accounts@ucer.edu', '+91-98390-20002', 'Female', 'Finance & Bursar', 'Chief Accounts Officer', 'non_teaching', '2019-07-01', 'M.Com.', 'College Accounting', 'Axis Bank', 'XXXX-3119', 'UTIB0000912']);

    // Salary structures
    const insertSalarySql = `
      INSERT INTO salary_structures (id, organization_id, employee_id, basic_salary, hra, allowances, pf_deduction, tax_deduction, other_deductions, effective_from)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, '2026-04-01')
    `;
    await tx.run(insertSalarySql, ['sal-sps-1', 'org-sps', 'emp-sps-1', 42000, 12000, 6000, 3600, 1500, 0]);
    await tx.run(insertSalarySql, ['sal-sps-2', 'org-sps', 'emp-sps-2', 36000, 10000, 4000, 3000, 800, 0]);
    await tx.run(insertSalarySql, ['sal-sps-3', 'org-sps', 'emp-sps-3', 45000, 13000, 5000, 3600, 2000, 0]);
    await tx.run(insertSalarySql, ['sal-ucer-1', 'org-ucer', 'emp-ucer-1', 75000, 22000, 12000, 5400, 6500, 0]);
    await tx.run(insertSalarySql, ['sal-ucer-2', 'org-ucer', 'emp-ucer-2', 48000, 14000, 6000, 3600, 2500, 0]);

    // 6. Programs & Cohorts
    const insertProgramSql = `
      INSERT INTO academic_programs (id, organization_id, branch_id, name, code, program_kind, duration_label, sort_order)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
    `;
    await tx.run(insertProgramSql, ['prg-sps-9', 'org-sps', 'br-sps-main', 'Grade 9', 'G9', 'school_class', '1 Academic Year', 9]);
    await tx.run(insertProgramSql, ['prg-sps-10', 'org-sps', 'br-sps-main', 'Grade 10', 'G10', 'school_class', '1 Academic Year', 10]);
    await tx.run(insertProgramSql, ['prg-ucer-cse', 'org-ucer', 'br-ucer-main', 'B.Tech Computer Science', 'BTECH-CSE', 'college_course', '4 Years / 8 Semesters', 1]);
    await tx.run(insertProgramSql, ['prg-ucer-bba', 'org-ucer', 'br-ucer-mgmt', 'BBA Management', 'BBA', 'college_course', '3 Years / 6 Semesters', 2]);

    const insertCohortSql = `
      INSERT INTO academic_cohorts (id, organization_id, session_id, program_id, name, cohort_kind, capacity, class_teacher_id)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
    `;
    await tx.run(insertCohortSql, ['coh-sps-10a', 'org-sps', 'ses-sps-2026', 'prg-sps-10', 'Section A', 'section', 45, 'emp-sps-1']);
    await tx.run(insertCohortSql, ['coh-sps-9a', 'org-sps', 'ses-sps-2026', 'prg-sps-9', 'Section A', 'section', 45, 'emp-sps-1']);
    await tx.run(insertCohortSql, ['coh-ucer-cse3', 'org-ucer', 'ses-ucer-2026', 'prg-ucer-cse', 'Semester 3 - Batch 2025', 'semester_batch', 60, 'emp-ucer-1']);
    await tx.run(insertCohortSql, ['coh-ucer-bba1', 'org-ucer', 'ses-ucer-2026', 'prg-ucer-bba', 'Semester 1 - Batch 2026', 'semester_batch', 60, 'emp-ucer-1']);

    // 7. Subjects & Timetable
    const insertSubjSql = `
      INSERT INTO subjects (id, organization_id, program_id, cohort_id, name, code, credits, subject_type, teacher_id)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
    `;
    await tx.run(insertSubjSql, ['sub-sps-math', 'org-sps', 'prg-sps-10', 'coh-sps-10a', 'Mathematics', 'MATH-10', 1, 'core', 'emp-sps-1']);
    await tx.run(insertSubjSql, ['sub-sps-sci', 'org-sps', 'prg-sps-10', 'coh-sps-10a', 'Science', 'SCI-10', 1, 'core', 'emp-sps-1']);
    await tx.run(insertSubjSql, ['sub-ucer-dsa', 'org-ucer', 'prg-ucer-cse', 'coh-ucer-cse3', 'Data Structures & Algorithms', 'CS301', 4, 'core', 'emp-ucer-1']);
    await tx.run(insertSubjSql, ['sub-ucer-dbms', 'org-ucer', 'prg-ucer-cse', 'coh-ucer-cse3', 'Database Management Systems', 'CS302', 4, 'core', 'emp-ucer-1']);

    const insertSlotSql = `
      INSERT INTO timetable_slots (id, organization_id, session_id, cohort_id, subject_id, teacher_id, day_of_week, start_time, end_time, room_no)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
    `;
    await tx.run(insertSlotSql, ['tt-sps-1', 'org-sps', 'ses-sps-2026', 'coh-sps-10a', 'sub-sps-math', 'emp-sps-1', 'Mon', '09:00', '09:50', 'Room 101']);
    await tx.run(insertSlotSql, ['tt-sps-2', 'org-sps', 'ses-sps-2026', 'coh-sps-10a', 'sub-sps-sci', 'emp-sps-1', 'Mon', '10:00', '10:50', 'Lab 1']);
    await tx.run(insertSlotSql, ['tt-ucer-1', 'org-ucer', 'ses-ucer-2026', 'coh-ucer-cse3', 'sub-ucer-dsa', 'emp-ucer-1', 'Mon', '09:30', '10:30', 'CS-LH-2']);

    // 8. Students & Guardians
    const insertStudentSql = `
      INSERT INTO students (
        id, organization_id, branch_id, session_id, program_id, cohort_id,
        admission_no, roll_no, first_name, last_name, dob, gender, blood_group,
        email, phone, address, city, state, admission_date, status
      ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14, $15, $16, $17, $18, $19, 'active')
    `;
    await tx.run(insertStudentSql, ['stu-sps-1', 'org-sps', 'br-sps-main', 'ses-sps-2026', 'prg-sps-10', 'coh-sps-10a', 'SPS-2026-001', '101', 'Aarav', 'Patel', '2011-05-14', 'Male', 'O+', 'aarav.patel@student.sps', '+91-98111-22001', '42 Green Park', 'New Delhi', 'Delhi', '2026-04-02']);
    await tx.run(insertStudentSql, ['stu-sps-2', 'org-sps', 'br-sps-main', 'ses-sps-2026', 'prg-sps-10', 'coh-sps-10a', 'SPS-2026-002', '102', 'Ananya', 'Rao', '2011-09-21', 'Female', 'A+', 'ananya.rao@student.sps', '+91-98111-22002', '18 Vasant Vihar', 'New Delhi', 'Delhi', '2026-04-03']);

    await tx.run(insertStudentSql, ['stu-ucer-1', 'org-ucer', 'br-ucer-main', 'ses-ucer-2026', 'prg-ucer-cse', 'coh-ucer-cse3', 'UCER-2025-101', '25CSE01', 'Rohan', 'Gupta', '2006-11-08', 'Male', 'B+', 'rohan.gupta@ucer.edu', '+91-98391-33001', '22 Civil Lines', 'Prayagraj', 'UP', '2025-08-12']);
    await tx.run(insertStudentSql, ['stu-ucer-2', 'org-ucer', 'br-ucer-main', 'ses-ucer-2026', 'prg-ucer-cse', 'coh-ucer-cse3', 'UCER-2025-102', '25CSE02', 'Ishita', 'Dubey', '2007-02-19', 'Female', 'AB+', 'ishita.dubey@ucer.edu', '+91-98391-33002', '9 Tagore Town', 'Prayagraj', 'UP', '2025-08-12']);

    const insertGuardianSql = `
      INSERT INTO student_guardians (id, organization_id, student_id, full_name, relation, phone, email, occupation, is_primary)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, 1)
    `;
    await tx.run(insertGuardianSql, ['grd-sps-1', 'org-sps', 'stu-sps-1', 'Suresh Patel', 'Father', '+91-98111-22000', 'suresh.patel@mail.com', 'Architect']);
    await tx.run(insertGuardianSql, ['grd-sps-2', 'org-sps', 'stu-sps-2', 'Kavita Rao', 'Mother', '+91-98111-22009', 'kavita.rao@mail.com', 'Physician']);
    await tx.run(insertGuardianSql, ['grd-ucer-1', 'org-ucer', 'stu-ucer-1', 'Manoj Gupta', 'Father', '+91-98391-33000', 'manoj.gupta@mail.com', 'Business']);
    await tx.run(insertGuardianSql, ['grd-ucer-2', 'org-ucer', 'stu-ucer-2', 'Rekha Dubey', 'Mother', '+91-98391-33009', 'rekha.dubey@mail.com', 'Lecturer']);

    // 9. Admission Inquiries
    const insertInquirySql = `
      INSERT INTO admission_inquiries (
        id, organization_id, branch_id, target_session_id, target_program_id, inquiry_no,
        applicant_name, guardian_name, phone, email, source, stage, assigned_counselor_id, notes
      ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12, $13, $14)
    `;
    await tx.run(insertInquirySql, ['inq-sps-1', 'org-sps', 'br-sps-main', 'ses-sps-2026', 'prg-sps-9', 'INQ-2026-001', 'Kabir Malhotra', 'Rajesh Malhotra', '+91-98119-44001', 'rajesh.m@mail.com', 'walk_in', 'approved', 'usr-sps-admin', 'Transferring from Mumbai; documents ready.']);
    await tx.run(insertInquirySql, ['inq-sps-2', 'org-sps', 'br-sps-main', 'ses-sps-2026', 'prg-sps-10', 'INQ-2026-002', 'Diya Menon', 'Smita Menon', '+91-98119-44002', 'smita.m@mail.com', 'website', 'counseling_scheduled', 'usr-sps-admin', 'Scheduled campus tour on Monday.']);
    await tx.run(insertInquirySql, ['inq-ucer-1', 'org-ucer', 'br-ucer-main', 'ses-ucer-2026', 'prg-ucer-cse', 'UCER-INQ-001', 'Aditya Joshi', 'Prakash Joshi', '+91-98395-55001', 'aditya.j@mail.com', 'referral', 'approved', 'usr-ucer-admin', 'Cleared JEE counseling round; ready to enroll.']);

    // 10. Fee Heads, Structures, Invoices & Payments
    const insertHeadSql = 'INSERT INTO fee_heads (id, organization_id, name, code, description) VALUES ($1, $2, $3, $4, $5)';
    await tx.run(insertHeadSql, ['fh-sps-tui', 'org-sps', 'Tuition Fee', 'TUITION', 'Quarterly academic tuition']);
    await tx.run(insertHeadSql, ['fh-sps-lab', 'org-sps', 'Science & Computer Lab', 'LAB', 'Annual lab fee']);
    await tx.run(insertHeadSql, ['fh-ucer-tui', 'org-ucer', 'Semester Tuition Fee', 'SEM-TUI', 'B.Tech semester tuition']);
    await tx.run(insertHeadSql, ['fh-ucer-exam', 'org-ucer', 'University Exam Fee', 'UNI-EXAM', 'Semester examination fee']);

    const insertStructSql = `
      INSERT INTO fee_structures (id, organization_id, session_id, program_id, cohort_id, name, frequency, total_amount)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
    `;
    await tx.run(insertStructSql, ['fs-sps-10', 'org-sps', 'ses-sps-2026', 'prg-sps-10', 'coh-sps-10a', 'Grade 10 Quarterly Tuition', 'quarterly', 18000]);
    await tx.run(insertStructSql, ['fs-ucer-cse', 'org-ucer', 'ses-ucer-2026', 'prg-ucer-cse', 'coh-ucer-cse3', 'B.Tech CSE Semester 3 Fee', 'semester', 55000]);

    const insertStructItemSql = 'INSERT INTO fee_structure_items (id, structure_id, fee_head_id, amount) VALUES ($1, $2, $3, $4)';
    await tx.run(insertStructItemSql, ['fsi-sps-1', 'fs-sps-10', 'fh-sps-tui', 15000]);
    await tx.run(insertStructItemSql, ['fsi-sps-2', 'fs-sps-10', 'fh-sps-lab', 3000]);
    await tx.run(insertStructItemSql, ['fsi-ucer-1', 'fs-ucer-cse', 'fh-ucer-tui', 50000]);
    await tx.run(insertStructItemSql, ['fsi-ucer-2', 'fs-ucer-cse', 'fh-ucer-exam', 5000]);

    const insertInvSql = `
      INSERT INTO fee_invoices (id, organization_id, student_id, session_id, structure_id, invoice_no, title, due_date, total_amount, discount_amount, fine_amount, paid_amount, status, created_by)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 0, $11, $12, $13)
    `;
    await tx.run(insertInvSql, ['inv-sps-1', 'org-sps', 'stu-sps-1', 'ses-sps-2026', 'fs-sps-10', 'INV-2026-0001', 'Q1 Grade 10 Fee', '2026-04-30', 18000, 0, 18000, 'paid', 'usr-sps-acc']);
    await tx.run(insertInvSql, ['inv-sps-2', 'org-sps', 'stu-sps-2', 'ses-sps-2026', 'fs-sps-10', 'INV-2026-0002', 'Q1 Grade 10 Fee', '2026-04-30', 18000, 2000, 6000, 'partial', 'usr-sps-acc']);
    await tx.run(insertInvSql, ['inv-ucer-1', 'org-ucer', 'stu-ucer-1', 'ses-ucer-2026', 'fs-ucer-cse', 'UCER-INV-0001', 'Semester 3 Tuition & Exam Fee', '2026-09-15', 55000, 5000, 25000, 'partial', 'usr-ucer-acc']);
    await tx.run(insertInvSql, ['inv-ucer-2', 'org-ucer', 'stu-ucer-2', 'ses-ucer-2026', 'fs-ucer-cse', 'UCER-INV-0002', 'Semester 3 Tuition & Exam Fee', '2026-09-15', 55000, 0, 0, 'overdue', 'usr-ucer-acc']);

    const insertPaySql = `
      INSERT INTO fee_payments (id, organization_id, invoice_id, student_id, receipt_no, amount, payment_mode, transaction_ref, remarks, collected_by)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
    `;
    await tx.run(insertPaySql, ['pay-sps-1', 'org-sps', 'inv-sps-1', 'stu-sps-1', 'RCPT-2026-0001', 18000, 'upi', 'UPI-9921048', 'Full Q1 payment', 'usr-sps-acc']);
    await tx.run(insertPaySql, ['pay-sps-2', 'org-sps', 'inv-sps-2', 'stu-sps-2', 'RCPT-2026-0002', 6000, 'cash', null, 'Initial installment', 'usr-sps-acc']);
    await tx.run(insertPaySql, ['pay-ucer-1', 'org-ucer', 'inv-ucer-1', 'stu-ucer-1', 'UCER-RCPT-0001', 25000, 'bank_transfer', 'NEFT-774129', 'Part semester payment', 'usr-ucer-acc']);

    // 11. Leave Types & Balances
    const insertLtSql = 'INSERT INTO leave_types (id, organization_id, name, code, annual_quota, is_paid) VALUES ($1, $2, $3, $4, $5, $6)';
    await tx.run(insertLtSql, ['lt-sps-cl', 'org-sps', 'Casual Leave', 'CL', 12, 1]);
    await tx.run(insertLtSql, ['lt-sps-sl', 'org-sps', 'Sick Leave', 'SL', 10, 1]);
    await tx.run(insertLtSql, ['lt-sps-lop', 'org-sps', 'Loss of Pay (Unpaid)', 'LOP', 30, 0]);
    await tx.run(insertLtSql, ['lt-ucer-cl', 'org-ucer', 'Casual Leave', 'CL', 12, 1]);
    await tx.run(insertLtSql, ['lt-ucer-lop', 'org-ucer', 'Loss of Pay (Unpaid)', 'LOP', 30, 0]);

    const insertLbSql = 'INSERT INTO leave_balances (id, organization_id, employee_id, leave_type_id, year, allocated_days, used_days) VALUES ($1, $2, $3, $4, 2026, $5, 0)';
    await tx.run(insertLbSql, ['lb-sps-1', 'org-sps', 'emp-sps-1', 'lt-sps-cl', 12]);
    await tx.run(insertLbSql, ['lb-sps-2', 'org-sps', 'emp-sps-1', 'lt-sps-sl', 10]);
    await tx.run(insertLbSql, ['lb-ucer-1', 'org-ucer', 'emp-ucer-1', 'lt-ucer-cl', 12]);

    // 12. Sample Exam & Timetable Slot
    await tx.run(
      `INSERT INTO exams (id, organization_id, session_id, program_id, cohort_id, name, exam_type, start_date, end_date, exam_center)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)`,
      ['ex-sps-mid', 'org-sps', 'ses-sps-2026', 'prg-sps-10', 'coh-sps-10a', 'Half Yearly Examination 2026', 'half_yearly', '2026-09-10', '2026-09-20', 'Main Block'],
    );
    await tx.run(
      `INSERT INTO exam_timetable_slots (id, organization_id, exam_id, subject_id, exam_date, start_time, end_time, room_no, max_marks)
       VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)`,
      ['ets-sps-math', 'org-sps', 'ex-sps-mid', 'sub-sps-math', '2026-09-10', '10:00', '13:00', 'Hall-1', 100],
    );

    // 13. Notices
    const insertNoticeSql = `
      INSERT INTO notices (id, organization_id, branch_id, title, body, audience, priority, is_pinned, published_by)
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9)
    `;
    await tx.run(insertNoticeSql, ['not-sps-1', 'org-sps', 'br-sps-main', 'Parent-Teacher Meeting Scheduled', 'PTM for Grades 9 & 10 will be held this Saturday from 9:30 AM to 1:00 PM.', 'all', 'important', 1, 'usr-sps-admin']);
    await tx.run(insertNoticeSql, ['not-ucer-1', 'org-ucer', 'br-ucer-main', 'Semester 3 Registration & Fee Deadline', 'All B.Tech CSE students must complete document verification and clear semester dues before exam form submission.', 'all', 'urgent', 1, 'usr-ucer-admin']);
  });
}

const isMain = process.argv[1] && path.resolve(process.argv[1]) === __filename;
if (isMain) {
  runMigrations()
    .then(async () => {
      await seedDatabase();
      console.log('PostgreSQL database seeded successfully.');
      await closeDb();
    })
    .catch(async (err) => {
      console.error('Seed failed:', err);
      await closeDb();
      process.exit(1);
    });
}
