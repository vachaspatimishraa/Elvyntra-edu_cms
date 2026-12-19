import bcrypt from 'bcryptjs';
import jwt from 'jsonwebtoken';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createApp } from '../src/app.js';
import { env } from '../src/config/env.js';
import { closeDb, createStandaloneMemoryPgForTesting, initMemoryPgForTesting } from '../src/db/connection.js';
import { runMigrations } from '../src/db/migrate.js';
import { ensureDefaultAdminAccount, seedDatabase } from '../src/db/seed.js';
import { assertProductionConfig } from '../src/config/env.js';
import { setMailSenderForTesting, type OtpMailPayload } from '../src/utils/mailer.js';
import { setWhatsappSenderForTesting, type WhatsappDeliveryRequest } from '../src/utils/whatsapp.js';

describe('Elvyntra EduCRM Backend API', () => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'elvyntra-educrm-test-'));
  const tmpUploadsDir = path.join(tmpDir, 'uploads');
  let app: ReturnType<typeof createApp>;

  let superToken = '';
  let spsAdminToken = '';
  let spsAccToken = '';
  let spsHrToken = '';
  let spsTeacherToken = '';
  let ucerAdminToken = '';

  beforeAll(async () => {
    process.env.NODE_ENV = 'test';
    env.uploadDir = tmpUploadsDir;
    fs.mkdirSync(tmpUploadsDir, { recursive: true });

    const db = await initMemoryPgForTesting();
    await runMigrations(db);
    await seedDatabase(db);

    app = createApp();

    const login = async (email: string) => {
      const res = await request(app).post('/api/v1/auth/login').send({ email, password: 'Pass@1234' });
      expect(res.status).toBe(200);
      return res.body.token as string;
    };

    superToken = await login('superadmin@elvyntra.com');
    spsAdminToken = await login('admin@springfield.edu');
    spsAccToken = await login('accounts@springfield.edu');
    spsHrToken = await login('hr@springfield.edu');
    spsTeacherToken = await login('teacher@springfield.edu');
    ucerAdminToken = await login('admin@ucer.edu');
  });

  afterAll(async () => {
    await closeDb();
    fs.rmSync(tmpDir, { recursive: true, force: true });
  });

  it('returns health and dual-layer white-label branding', async () => {
    const health = await request(app).get('/api/v1/health');
    expect(health.status).toBe(200);
    expect(health.body.vendor).toBe('Elvyntra');
    expect(health.body.database).toBe('connected');

    const ucerBrand = await request(app).get('/api/v1/branding?orgCode=UCER');
    expect(ucerBrand.status).toBe(200);
    expect(ucerBrand.body.vendor.companyName).toBe('Elvyntra');
    expect(ucerBrand.body.vendor.showPoweredBy).toBe(true);
    expect(ucerBrand.body.tenant.crmTitle).toBe('UCER CRM');
    expect(ucerBrand.body.tenant.institutionType).toBe('college');
  });

  it('enforces multi-tenant isolation while allowing super_admin switching', async () => {
    const spsStudents = await request(app)
      .get('/api/v1/students')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(spsStudents.status).toBe(200);
    expect(spsStudents.body.items.every((s: { organization_id: string }) => s.organization_id === 'org-sps')).toBe(true);

    const spoofAttempt = await request(app)
      .get('/api/v1/students')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .set('X-Organization-Id', 'org-ucer');
    expect(spoofAttempt.status).toBe(403);

    const superUcer = await request(app)
      .get('/api/v1/students')
      .set('Authorization', `Bearer ${superToken}`)
      .set('X-Organization-Id', 'org-ucer');
    expect(superUcer.status).toBe(200);
    expect(superUcer.body.items.some((s: { first_name: string }) => s.first_name === 'Rohan')).toBe(true);

    const crossDoc = await request(app)
      .get('/api/v1/students/stu-ucer-1')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(crossDoc.status).toBe(404);
  });

  it('enforces RBAC across teacher, accountant, and hr_manager roles', async () => {
    const teacherFee = await request(app)
      .post('/api/v1/fees/invoices')
      .set('Authorization', `Bearer ${spsTeacherToken}`)
      .send({ studentId: 'stu-sps-1', title: 'Test', dueDate: '2026-12-01', totalAmount: 500 });
    expect(teacherFee.status).toBe(403);

    const accPayroll = await request(app)
      .post('/api/v1/hr/payroll/runs')
      .set('Authorization', `Bearer ${spsAccToken}`)
      .send({ month: 8, year: 2026 });
    expect(accPayroll.status).toBe(403);

    const hrPayment = await request(app)
      .post('/api/v1/fees/payments')
      .set('Authorization', `Bearer ${spsHrToken}`)
      .send({ invoiceId: 'inv-sps-2', amount: 100, paymentMode: 'cash' });
    expect(hrPayment.status).toBe(403);

    // UCER admin still works cleanly in its own org
    const ucerDash = await request(app)
      .get('/api/v1/dashboard/summary')
      .set('Authorization', `Bearer ${ucerAdminToken}`);
    expect(ucerDash.status).toBe(200);
    expect(ucerDash.body.kpis.activeStudents).toBeGreaterThanOrEqual(2);
  });

  it('converts an admission inquiry atomically into an enrolled student', async () => {
    const conv = await request(app)
      .post('/api/v1/admissions/inquiries/inq-sps-1/convert')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ cohortId: 'coh-sps-9a', gender: 'Male' });

    expect(conv.status).toBe(201);
    expect(conv.body.inquiry.stage).toBe('enrolled');
    expect(conv.body.student.first_name).toBe('Kabir');
    expect(conv.body.student.cohort_id).toBe('coh-sps-9a');
  });

  it('manages student document upload, verification, authenticated download, and deletion', async () => {
    const uploadRes = await request(app)
      .post('/api/v1/documents/upload')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .field('entityType', 'student')
      .field('entityId', 'stu-sps-1')
      .field('docType', 'birth_certificate')
      .field('title', 'Aarav Birth Certificate')
      .attach('file', Buffer.from('%PDF-1.4\n%Test PDF\n'), {
        filename: 'birth_cert.pdf',
        contentType: 'application/pdf',
      });

    expect(uploadRes.status).toBe(201);
    const docId = uploadRes.body.item.id as string;
    const storedPath = uploadRes.body.item.stored_path as string;
    expect(uploadRes.body.item.verification_status).toBe('pending');
    expect(fs.existsSync(storedPath)).toBe(true);

    const verifyRes = await request(app)
      .patch(`/api/v1/documents/${docId}/verify`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ status: 'verified' });
    expect(verifyRes.status).toBe(200);
    expect(verifyRes.body.item.verification_status).toBe('verified');

    const dlRes = await request(app)
      .get(`/api/v1/documents/${docId}/download`)
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(dlRes.status).toBe(200);

    const delRes = await request(app)
      .delete(`/api/v1/documents/${docId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(delRes.status).toBe(200);
    expect(fs.existsSync(storedPath)).toBe(false);
  });

  it('enforces fee payment bounds, sequential receipts, and invoice transitions', async () => {
    // inv-sps-2: total 18000, discount 2000, paid 6000 -> remaining balance = 10000
    const overpay = await request(app)
      .post('/api/v1/fees/payments')
      .set('Authorization', `Bearer ${spsAccToken}`)
      .send({ invoiceId: 'inv-sps-2', amount: 12000, paymentMode: 'upi' });
    expect(overpay.status).toBe(400);

    const partPay = await request(app)
      .post('/api/v1/fees/payments')
      .set('Authorization', `Bearer ${spsAccToken}`)
      .send({ invoiceId: 'inv-sps-2', amount: 4000, paymentMode: 'upi', transactionRef: 'UPI-11' });
    expect(partPay.status).toBe(201);
    expect(partPay.body.invoice.status).toBe('partial');

    const finalPay = await request(app)
      .post('/api/v1/fees/payments')
      .set('Authorization', `Bearer ${spsAccToken}`)
      .send({ invoiceId: 'inv-sps-2', amount: 6000, paymentMode: 'cash' });
    expect(finalPay.status).toBe(201);
    expect(finalPay.body.invoice.status).toBe('paid');
    expect(finalPay.body.payment.receipt_no).toMatch(/^RCPT-\d{4}-\d{4}$/);

    const receipt = await request(app)
      .get(`/api/v1/fees/payments/${finalPay.body.payment.id}/receipt`)
      .set('Authorization', `Bearer ${spsAccToken}`);
    expect(receipt.status).toBe(200);
    expect(receipt.body.branding.tenant.crmTitle).toBe('Springfield School CRM');
  });

  it('rejects overlapping timetable slots', async () => {
    const conflict = await request(app)
      .post('/api/v1/academics/timetable')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        sessionId: 'ses-sps-2026',
        cohortId: 'coh-sps-9a',
        subjectId: 'sub-sps-math',
        teacherId: 'emp-sps-1', // already teaching coh-sps-10a Mon 09:00-09:50
        dayOfWeek: 'Mon',
        startTime: '09:15',
        endTime: '09:45',
        roomNo: 'Room 201',
      });
    expect(conflict.status).toBe(409);
  });

  it('syncs approved unpaid leave with employee attendance and payroll LOP deduction', async () => {
    // Teacher applies for 2 days unpaid LOP leave in October 2026
    const leaveReq = await request(app)
      .post('/api/v1/hr/leaves')
      .set('Authorization', `Bearer ${spsTeacherToken}`)
      .send({
        leaveTypeId: 'lt-sps-lop',
        startDate: '2026-10-05',
        endDate: '2026-10-06',
        daysCount: 2,
        reason: 'Personal travel',
      });
    expect(leaveReq.status).toBe(201);

    const approve = await request(app)
      .patch(`/api/v1/hr/leaves/${leaveReq.body.item.id}/decision`)
      .set('Authorization', `Bearer ${spsHrToken}`)
      .send({ decision: 'approved' });
    expect(approve.status).toBe(200);

    const payroll = await request(app)
      .post('/api/v1/hr/payroll/runs')
      .set('Authorization', `Bearer ${spsHrToken}`)
      .send({ month: 10, year: 2026, workingDays: 26 });
    expect(payroll.status).toBe(201);

    const teacherSlip = payroll.body.item.items.find(
      (i: { employee_id: string }) => i.employee_id === 'emp-sps-1',
    );
    expect(teacherSlip.lop_days).toBe(2);
    expect(teacherSlip.lop_deduction).toBeGreaterThan(0);
    expect(teacherSlip.net_pay).toBeLessThan(teacherSlip.gross_pay);
  });

  it('allows org_admin to create custom-permission users and dynamically update module access', async () => {
    const catalog = await request(app)
      .get('/api/v1/organizations/permissions-catalog')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(catalog.status).toBe(200);
    expect(catalog.body.modules.some((m: { id: string }) => m.id === 'hr')).toBe(true);

    const createUser = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'Priya HR Custom',
        email: 'priya.custom@springfield.edu',
        password: 'Initial@123',
        role: 'staff',
        modules: ['hr'],
        permissions: [
          'employees.view',
          'employees.manage',
          'employees.documents.manage',
          'employees.documents.verify',
          'attendance.employees.view',
          'attendance.employees.manage',
          'leaves.view',
          'leaves.approve',
          'payroll.view',
          'payroll.run',
        ],
      });
    expect(createUser.status).toBe(201);
    const customUserId = createUser.body.item.id as string;
    expect(createUser.body.item.modules).toEqual(['hr']);

    const customLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'priya.custom@springfield.edu', password: 'Initial@123' });
    expect(customLogin.status).toBe(200);
    const customToken = customLogin.body.token as string;
    expect(customLogin.body.user.modules).toContain('hr');

    // Allowed: HR employee attendance & creation
    const createEmp = await request(app)
      .post('/api/v1/employees')
      .set('Authorization', `Bearer ${customToken}`)
      .send({
        firstName: 'Kiran',
        lastName: 'Joshi',
        phone: '+91-98100-77777',
        department: 'Operations',
        designation: 'Coordinator',
        employeeType: 'non_teaching',
        joiningDate: '2026-11-01',
      });
    expect(createEmp.status).toBe(201);

    // Denied: Fees & Users & Access
    const deniedFees = await request(app)
      .get('/api/v1/fees/invoices')
      .set('Authorization', `Bearer ${customToken}`);
    expect(deniedFees.status).toBe(403);

    const deniedUsers = await request(app)
      .get('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${customToken}`);
    expect(deniedUsers.status).toBe(403);

    // Admin grants Fees module + fees.view to this user
    const grantFees = await request(app)
      .patch(`/api/v1/organizations/users/${customUserId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        modules: ['hr', 'fees'],
        permissions: [
          'employees.view',
          'employees.manage',
          'attendance.employees.manage',
          'leaves.approve',
          'payroll.run',
          'fees.view',
        ],
      });
    expect(grantFees.status).toBe(200);

    const allowedFees = await request(app)
      .get('/api/v1/fees/invoices')
      .set('Authorization', `Bearer ${customToken}`);
    expect(allowedFees.status).toBe(200);

    // Admin resets password
    const resetRes = await request(app)
      .post(`/api/v1/organizations/users/${customUserId}/reset-password`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ newPassword: 'NewPass@999' });
    expect(resetRes.status).toBe(200);

    const relogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'priya.custom@springfield.edu', password: 'NewPass@999' });
    expect(relogin.status).toBe(200);
  });

  it('restricts organization and branding management strictly to super_admin', async () => {
    const orgAdminPatch = await request(app)
      .patch('/api/v1/organizations/org-sps')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ crmTitle: 'Unauthorized Rename' });
    expect(orgAdminPatch.status).toBe(403);

    const orgAdminList = await request(app)
      .get('/api/v1/organizations')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(orgAdminList.status).toBe(403);

    const superPatch = await request(app)
      .patch('/api/v1/organizations/org-sps')
      .set('Authorization', `Bearer ${superToken}`)
      .send({ shortName: 'SPS-HQ' });
    expect(superPatch.status).toBe(200);
    expect(superPatch.body.item.shortName).toBe('SPS-HQ');
  });

  it('updates full student details including address, city, state, postalCode, govIdNumber, academicYear and semester', async () => {
    const patchRes = await request(app)
      .patch('/api/v1/students/stu-sps-1')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        address: '108 Lakeview Residency',
        city: 'Noida',
        state: 'UP',
        postalCode: '201301',
        govIdNumber: 'IND-998877',
        academicYear: '2nd Year',
        semester: 'Semester 3',
        admissionDate: '2026-04-01',
      });
    expect(patchRes.status).toBe(200);
    expect(patchRes.body.item.address).toBe('108 Lakeview Residency');
    expect(patchRes.body.item.postal_code).toBe('201301');
    expect(patchRes.body.item.gov_id_number).toBe('IND-998877');
    expect(patchRes.body.item.academic_year).toBe('2nd Year');
    expect(patchRes.body.item.semester).toBe('Semester 3');
    expect(patchRes.body.item.admission_date).toBe('2026-04-01');
  });

  it('tracks admission inquiry follow-ups, due reminders, and fee-linked conversion', async () => {
    const createInq = await request(app)
      .post('/api/v1/admissions/inquiries')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        applicantName: 'Riya Sharma',
        guardianName: 'Deepak Sharma',
        phone: '+91-98111-90001',
        source: 'website',
        targetProgramId: 'prg-sps-10',
      });
    expect(createInq.status).toBe(201);
    const inqId = createInq.body.item.id as string;

    const fu = await request(app)
      .post(`/api/v1/admissions/inquiries/${inqId}/followups`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        channel: 'call',
        summary: 'Parent asked for fee breakdown and campus visit',
        nextFollowupAt: '2026-01-01',
      });
    expect(fu.status).toBe(201);

    const dueList = await request(app)
      .get('/api/v1/admissions/inquiries?dueOnly=true')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(dueList.status).toBe(200);
    expect(dueList.body.items.some((i: { id: string; stage: string }) => i.id === inqId && i.stage === 'contacted')).toBe(true);

    const conv = await request(app)
      .post(`/api/v1/admissions/inquiries/${inqId}/convert`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        cohortId: 'coh-sps-10a',
        address: '55 Civil Lines',
        city: 'Delhi',
        feeStructureId: 'fs-sps-10',
      });
    expect(conv.status).toBe(201);
    expect(conv.body.student.address).toBe('55 Civil Lines');
    expect(conv.body.invoice).toBeTruthy();
    expect(conv.body.invoice.total_amount).toBe(18000);

    const summary = await request(app)
      .get('/api/v1/admissions/summary')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(summary.status).toBe(200);
    expect(summary.body.enrolled).toBeGreaterThanOrEqual(2);
  });

  it('separates leads and admissions scopes and promotes leads to applied applications', async () => {
    const leadRes = await request(app)
      .post('/api/v1/admissions/inquiries')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        applicantName: 'Aryan Khanna',
        phone: '+91-98111-88888',
        source: 'referral',
      });
    expect(leadRes.status).toBe(201);
    const leadId = leadRes.body.item.id as string;

    const leadsOnly = await request(app)
      .get('/api/v1/admissions/inquiries?scope=leads')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(leadsOnly.status).toBe(200);
    expect(leadsOnly.body.items.some((i: { id: string }) => i.id === leadId)).toBe(true);

    const promote = await request(app)
      .post(`/api/v1/admissions/inquiries/${leadId}/promote`)
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(promote.status).toBe(200);
    expect(promote.body.item.stage).toBe('applied');

    const admOnly = await request(app)
      .get('/api/v1/admissions/inquiries?scope=admissions')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(admOnly.status).toBe(200);
    expect(admOnly.body.items.some((i: { id: string }) => i.id === leadId)).toBe(true);
  });

  it('supports fee summary, invoice breakdown, discounts/fines, waive and delete', async () => {
    const createInv = await request(app)
      .post('/api/v1/fees/invoices')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        studentId: 'stu-sps-1',
        title: 'Lab & Library Fee',
        dueDate: '2026-12-20',
        totalAmount: 5000,
      });
    expect(createInv.status).toBe(201);
    const invId = createInv.body.item.id;

    const patchInv = await request(app)
      .patch(`/api/v1/fees/invoices/${invId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ discountAmount: 500, fineAmount: 100, discountReason: 'Merit' });
    expect(patchInv.status).toBe(200);
    expect(patchInv.body.item.discount_amount).toBe(500);
    expect(patchInv.body.item.fine_amount).toBe(100);

    const detail = await request(app)
      .get(`/api/v1/fees/invoices/${invId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(detail.status).toBe(200);
    expect(detail.body.item.balance_amount).toBe(4600);

    const summary = await request(app)
      .get('/api/v1/fees/summary')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(summary.status).toBe(200);
    expect(summary.body.totalBilled).toBeGreaterThanOrEqual(4600);

    const del = await request(app)
      .delete(`/api/v1/fees/invoices/${invId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(del.status).toBe(200);
    expect(del.body.deleted).toBe(true);
  });

  it('requires reason for backdated and advance employee attendance and highlights them', async () => {
    const missingReason = await request(app)
      .post('/api/v1/attendance/employees/bulk')
      .set('Authorization', `Bearer ${spsHrToken}`)
      .send({
        date: '2025-01-10',
        records: [{ employeeId: 'emp-sps-1', status: 'present' }],
      });
    expect(missingReason.status).toBe(400);

    const backdated = await request(app)
      .post('/api/v1/attendance/employees/bulk')
      .set('Authorization', `Bearer ${spsHrToken}`)
      .send({
        date: '2025-01-10',
        adjustmentReason: 'Biometric sync offline yesterday',
        records: [{ employeeId: 'emp-sps-1', status: 'present' }],
      });
    expect(backdated.status).toBe(201);
    expect(backdated.body.adjustmentType).toBe('backdated');

    const advance = await request(app)
      .post('/api/v1/attendance/employees/bulk')
      .set('Authorization', `Bearer ${spsHrToken}`)
      .send({
        date: '2030-05-01',
        adjustmentReason: 'Pre-approved annual holiday',
        records: [{ employeeId: 'emp-sps-1', status: 'holiday' }],
      });
    expect(advance.status).toBe(201);
    expect(advance.body.adjustmentType).toBe('advance');

    const getBack = await request(app)
      .get('/api/v1/attendance/employees?date=2025-01-10')
      .set('Authorization', `Bearer ${spsHrToken}`);
    expect(getBack.status).toBe(200);
    const row = getBack.body.items.find((i: { employee_id: string }) => i.employee_id === 'emp-sps-1');
    expect(row.adjustment_type).toBe('backdated');
    expect(row.adjustment_reason).toBe('Biometric sync offline yesterday');
  });

  it('supports leave balances, cancel pending leave, salary structures list, and deleting unpaid payroll runs', async () => {
    const salList = await request(app)
      .get('/api/v1/hr/salary-structures')
      .set('Authorization', `Bearer ${spsHrToken}`);
    expect(salList.status).toBe(200);
    expect(salList.body.items.length).toBeGreaterThan(0);

    const balances = await request(app)
      .get('/api/v1/hr/leave-balances')
      .set('Authorization', `Bearer ${spsHrToken}`);
    expect(balances.status).toBe(200);
    expect(balances.body.items.length).toBeGreaterThan(0);

    const reqLeave = await request(app)
      .post('/api/v1/hr/leaves')
      .set('Authorization', `Bearer ${spsTeacherToken}`)
      .send({
        leaveTypeId: 'lt-sps-cl',
        startDate: '2026-11-12',
        endDate: '2026-11-12',
        daysCount: 1,
        reason: 'Personal errand',
      });
    expect(reqLeave.status).toBe(201);

    const cancel = await request(app)
      .patch(`/api/v1/hr/leaves/${reqLeave.body.item.id}/cancel`)
      .set('Authorization', `Bearer ${spsTeacherToken}`);
    expect(cancel.status).toBe(200);
    expect(cancel.body.item.status).toBe('cancelled');

    const run = await request(app)
      .post('/api/v1/hr/payroll/runs')
      .set('Authorization', `Bearer ${spsHrToken}`)
      .send({ month: 12, year: 2026, workingDays: 24 });
    expect(run.status).toBe(201);

    const delRun = await request(app)
      .delete(`/api/v1/hr/payroll/runs/${run.body.item.id}`)
      .set('Authorization', `Bearer ${spsHrToken}`);
    expect(delRun.status).toBe(200);
    expect(delRun.body.deleted).toBe(true);
  });

  it('supports suspending, reactivating, and permanently deleting customer organizations and staff users', async () => {
    const createCust = await request(app)
      .post('/api/v1/organizations')
      .set('Authorization', `Bearer ${superToken}`)
      .send({
        name: 'PITM Institute of Technology',
        code: 'PITM',
        crmTitle: 'PITM CRM',
        institutionType: 'college',
        adminEmail: 'admin@pitm.edu',
        adminPassword: 'Password123',
      });
    expect(createCust.status).toBe(201);
    const pitmId = createCust.body.item.id as string;

    const suspendRes = await request(app)
      .patch(`/api/v1/organizations/${pitmId}`)
      .set('Authorization', `Bearer ${superToken}`)
      .send({ status: 'suspended' });
    expect(suspendRes.status).toBe(200);
    expect(suspendRes.body.item.status).toBe('suspended');

    const blockedLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'admin@pitm.edu', password: 'Password123' });
    expect(blockedLogin.status).toBe(401);

    const reactivateRes = await request(app)
      .patch(`/api/v1/organizations/${pitmId}`)
      .set('Authorization', `Bearer ${superToken}`)
      .send({ status: 'active' });
    expect(reactivateRes.status).toBe(200);

    const pitmAdminLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'admin@pitm.edu', password: 'Password123' });
    expect(pitmAdminLogin.status).toBe(200);
    const pitmAdminId = pitmAdminLogin.body.user.id as string;

    const createStaff = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${pitmAdminLogin.body.token}`)
      .send({
        email: 'temp.staff@pitm.edu',
        password: 'Password123',
        fullName: 'Temp Staff',
        role: 'staff',
      });
    expect(createStaff.status).toBe(201);

    const selfDel = await request(app)
      .delete(`/api/v1/organizations/users/${pitmAdminId}`)
      .set('Authorization', `Bearer ${pitmAdminLogin.body.token}`);
    expect(selfDel.status).toBe(400);

    const staffDel = await request(app)
      .delete(`/api/v1/organizations/users/${createStaff.body.item.id}`)
      .set('Authorization', `Bearer ${pitmAdminLogin.body.token}`);
    expect(staffDel.status).toBe(200);

    const delOrg = await request(app)
      .delete(`/api/v1/organizations/${pitmId}`)
      .set('Authorization', `Bearer ${superToken}`);
    expect(delOrg.status).toBe(200);

    const deletedLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'admin@pitm.edu', password: 'Password123' });
    expect(deletedLogin.status).toBe(401);
  });

  it('enforces security boundaries: rejects query-string JWTs, magic-byte spoofing, cross-tenant refs, negative-net discounts, IDORs, and rate limits', async () => {
    // 1. Rejects query-param JWT tokens
    const queryJwt = await request(app).get(`/api/v1/students?token=${spsAdminToken}`);
    expect(queryJwt.status).toBe(401);

    // 2. HR-only user (without students module) cannot access student PII or student documents
    const hrOnlyUser = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'Strict HR Only',
        email: 'strict.hr@springfield.edu',
        password: 'Password123',
        role: 'staff',
        modules: ['hr'],
        permissions: ['employees.view'],
      });
    expect(hrOnlyUser.status).toBe(201);
    const hrOnlyLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'strict.hr@springfield.edu', password: 'Password123' });
    const hrOnlyToken = hrOnlyLogin.body.token as string;

    const hrStudents = await request(app)
      .get('/api/v1/students')
      .set('Authorization', `Bearer ${hrOnlyToken}`);
    expect(hrStudents.status).toBe(403);

    // Upload a valid PDF first as admin
    const validUpload = await request(app)
      .post('/api/v1/documents/upload')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .field('entityType', 'student')
      .field('entityId', 'stu-sps-1')
      .field('docType', 'id_proof')
      .field('title', 'ID Card')
      .attach('file', Buffer.from('%PDF-1.4\n%Valid\n'), {
        filename: 'id.pdf',
        contentType: 'application/pdf',
      });
    expect(validUpload.status).toBe(201);
    const stuDocId = validUpload.body.item.id as string;

    const hrDocDl = await request(app)
      .get(`/api/v1/documents/${stuDocId}/download`)
      .set('Authorization', `Bearer ${hrOnlyToken}`);
    expect(hrDocDl.status).toBe(403);

    // 3. Reject disguised HTML/script uploaded with .png extension
    const spoofUpload = await request(app)
      .post('/api/v1/documents/upload')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .field('entityType', 'student')
      .field('entityId', 'stu-sps-1')
      .field('docType', 'other')
      .field('title', 'Spoofed PNG')
      .attach('file', Buffer.from('<script>alert(1)</script>'), {
        filename: 'evil.png',
        contentType: 'image/png',
      });
    expect(spoofUpload.status).toBe(400);
    expect(spoofUpload.body.error.code).toBe('INVALID_FILE_SIGNATURE');

    // 4. Teacher cannot read employee salary/bank details or clock-in/submit leave for another employee
    const empListAsTeacher = await request(app)
      .get('/api/v1/employees')
      .set('Authorization', `Bearer ${spsTeacherToken}`);
    expect(empListAsTeacher.status).toBe(200);
    expect(empListAsTeacher.body.items[0].basic_salary).toBeUndefined();
    expect(empListAsTeacher.body.items[0].bank_name).toBeUndefined();

    const empDetailAsTeacher = await request(app)
      .get('/api/v1/employees/emp-sps-2')
      .set('Authorization', `Bearer ${spsTeacherToken}`);
    expect(empDetailAsTeacher.status).toBe(403);

    const peerCheckIn = await request(app)
      .post('/api/v1/attendance/employees/check-in-out')
      .set('Authorization', `Bearer ${spsTeacherToken}`)
      .send({ employeeId: 'emp-sps-2', action: 'check_in' });
    expect(peerCheckIn.status).toBe(403);

    const peerLeave = await request(app)
      .post('/api/v1/hr/leaves')
      .set('Authorization', `Bearer ${spsTeacherToken}`)
      .send({
        employeeId: 'emp-sps-2',
        leaveTypeId: 'lt-sps-cl',
        startDate: '2026-12-20',
        endDate: '2026-12-20',
        daysCount: 1,
        reason: 'Unauthorized proxy leave',
      });
    expect(peerLeave.status).toBe(403);

    // 5. Read-only fees.view user cannot mutate invoices or record payments
    const roUser = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'Audit Fee Viewer',
        email: 'audit.fees@springfield.edu',
        password: 'Password123',
        role: 'staff',
        modules: ['fees'],
        permissions: ['fees.view'],
      });
    expect(roUser.status).toBe(201);
    const roLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'audit.fees@springfield.edu', password: 'Password123' });
    expect(roLogin.status).toBe(200);

    const roInvList = await request(app)
      .get('/api/v1/fees/invoices')
      .set('Authorization', `Bearer ${roLogin.body.token}`);
    expect(roInvList.status).toBe(200);

    const roMutate = await request(app)
      .post('/api/v1/fees/invoices')
      .set('Authorization', `Bearer ${roLogin.body.token}`)
      .send({ studentId: 'stu-sps-1', title: 'Bad', dueDate: '2026-12-30', totalAmount: 500 });
    expect(roMutate.status).toBe(403);

    // 6. Rejects cross-tenant FK injection & invalid discounts
    const crossCohortStu = await request(app)
      .post('/api/v1/students')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ firstName: 'Cross', lastName: 'Tenant', cohortId: 'coh-ucer-bca1' });
    expect(crossCohortStu.status).toBe(404);

    const badDiscount = await request(app)
      .post('/api/v1/fees/invoices')
      .set('Authorization', `Bearer ${spsAccToken}`)
      .send({
        studentId: 'stu-sps-1',
        title: 'Invalid Discount Invoice',
        dueDate: '2026-12-30',
        totalAmount: 1000,
        discountAmount: 2500,
      });
    expect(badDiscount.status).toBe(400);

    // 7. Rate limiter blocks excessive auth attempts
    let hit429 = false;
    for (let i = 0; i < 30; i++) {
      const attempt = await request(app)
        .post('/api/v1/auth/login')
        .set('x-enforce-rate-limit', '1')
        .send({ email: 'wrong@springfield.edu', password: 'wrong' });
      if (attempt.status === 429) {
        hit429 = true;
        break;
      }
    }
    expect(hit429).toBe(true);
  });

  it('provisions only the default super_admin account on a clean database', async () => {
    const cleanHandle = await createStandaloneMemoryPgForTesting();
    try {
      await runMigrations(cleanHandle.db);
      await ensureDefaultAdminAccount(cleanHandle.db);
      await ensureDefaultAdminAccount(cleanHandle.db); // idempotent on restart

      const users = await cleanHandle.db.query<{
        email: string;
        password_hash: string;
        role: string;
        is_active: number;
      }>('SELECT email, password_hash, role, is_active FROM users');
      expect(users).toHaveLength(1);
      expect(users[0].email).toBe('elvyntra@gmail.com');
      expect(users[0].role).toBe('super_admin');
      expect(users[0].is_active).toBe(1);
      expect(bcrypt.compareSync('Admin123', users[0].password_hash)).toBe(true);

      const orgCount = (await cleanHandle.db.queryOne<{ cnt: number }>('SELECT COUNT(*)::int AS cnt FROM organizations'))?.cnt ?? 0;
      expect(orgCount).toBe(0);
    } finally {
      await cleanHandle.close();
    }
  });

  it('allows an authenticated user to reset password with current and new password', async () => {
    const createRes = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        email: 'reset.user@springfield.edu',
        password: 'OldPass123',
        fullName: 'Password Reset Tester',
        role: 'staff',
      });
    expect(createRes.status).toBe(201);

    const firstLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'reset.user@springfield.edu', password: 'OldPass123' });
    expect(firstLogin.status).toBe(200);
    const userToken = firstLogin.body.token as string;

    const wrongCurr = await request(app)
      .post('/api/v1/auth/change-password')
      .set('Authorization', `Bearer ${userToken}`)
      .send({ currentPassword: 'WrongPassword', newPassword: 'NewPass456' });
    expect(wrongCurr.status).toBe(400);

    const resetRes = await request(app)
      .post('/api/v1/auth/change-password')
      .set('Authorization', `Bearer ${userToken}`)
      .send({ currentPassword: 'OldPass123', newPassword: 'NewPass456' });
    expect(resetRes.status).toBe(200);

    const oldLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'reset.user@springfield.edu', password: 'OldPass123' });
    expect(oldLogin.status).toBe(401);

    const newLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'reset.user@springfield.edu', password: 'NewPass456' });
    expect(newLogin.status).toBe(200);

    // Old JWT captured before password reset must be rejected immediately (token_version check)
    const staleCall = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${userToken}`);
    expect(staleCall.status).toBe(401);

    // Admin resets ANOTHER user's password WITHOUT currentPassword
    const targetId = firstLogin.body.user.id as string;
    const adminOverride = await request(app)
      .post(`/api/v1/organizations/users/${targetId}/reset-password`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ newPassword: 'AdminSet789' });
    expect(adminOverride.status).toBe(200);

    // Admin CANNOT reset THEIR OWN password without currentPassword
    const spsMe = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    const spsAdminId = spsMe.body.user.id as string;
    const selfNoCurr = await request(app)
      .post(`/api/v1/organizations/users/${spsAdminId}/reset-password`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ newPassword: 'SelfHack999' });
    expect(selfNoCurr.status).toBe(400);

    const selfWrongCurr = await request(app)
      .post(`/api/v1/organizations/users/${spsAdminId}/reset-password`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ currentPassword: 'WrongPassword', newPassword: 'SelfHack999' });
    expect(selfWrongCurr.status).toBe(400);

    const selfValid = await request(app)
      .post(`/api/v1/organizations/users/${spsAdminId}/reset-password`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ currentPassword: 'Pass@1234', newPassword: 'SelfValid999' });
    expect(selfValid.status).toBe(200);
    expect(typeof selfValid.body.token).toBe('string');

    // Old spsAdminToken was revoked when password changed; switch back with new token
    const staleAdmin = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(staleAdmin.status).toBe(401);

    const restoreAdmin = await request(app)
      .post('/api/v1/auth/change-password')
      .set('Authorization', `Bearer ${selfValid.body.token}`)
      .send({ currentPassword: 'SelfValid999', newPassword: 'Pass@1234' });
    expect(restoreAdmin.status).toBe(200);
    spsAdminToken = restoreAdmin.body.token as string;
  });

  it('returns 413 for oversized JSON payloads and structured pagination on students', async () => {
    const oversized = await request(app)
      .post('/api/v1/auth/login')
      .set('Content-Type', 'application/json')
      .send(JSON.stringify({ email: 'a@b.com', password: 'x'.repeat(2500000) }));
    expect(oversized.status).toBe(413);
    expect(oversized.body.error.code).toBe('PAYLOAD_TOO_LARGE');

    const paged = await request(app)
      .get('/api/v1/students?page=1&limit=1')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(paged.status).toBe(200);
    expect(paged.body.items).toHaveLength(1);
    expect(paged.body.total).toBeGreaterThanOrEqual(1);
    expect(paged.body.page).toBe(1);
    expect(paged.body.limit).toBe(1);
  });

  it('refines Users & Access: filters by role/status/search, prevents self-lockout, retains empty custom perms, and revokes token on suspend', async () => {
    const spsMe = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    const spsAdminId = spsMe.body.user.id as string;

    // 1. Self-lockout protection
    const lockDeactivate = await request(app)
      .patch(`/api/v1/organizations/users/${spsAdminId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ isActive: false });
    expect(lockDeactivate.status).toBe(400);
    expect(lockDeactivate.body.error.code).toBe('CANNOT_LOCK_SELF');

    const lockDowngrade = await request(app)
      .patch(`/api/v1/organizations/users/${spsAdminId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ role: 'staff', modules: ['academics'], permissions: ['academics.view'] });
    expect(lockDowngrade.status).toBe(400);
    expect(lockDowngrade.body.error.code).toBe('CANNOT_LOCK_SELF');

    // Catalog and user creation must no longer expose 'teacher' preset option
    const catalog = await request(app)
      .get('/api/v1/organizations/permissions-catalog')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(catalog.status).toBe(200);
    expect(catalog.body.presets.teacher).toBeUndefined();

    const rejectTeacher = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        email: 'legacy.teacher@springfield.edu',
        password: 'Pass@1234',
        fullName: 'Legacy Teacher',
        role: 'teacher',
      });
    expect(rejectTeacher.status).toBe(400);

    // 2. Create user, filter via ?role=&status=&search=, clear permissions cleanly, and suspend (revoking token)
    const created = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        email: 'access.refined@springfield.edu',
        password: 'Pass@1234',
        fullName: 'Access Refined Staff',
        role: 'admissions_counselor',
      });
    expect(created.status).toBe(201);
    const uid = created.body.item.id as string;

    const filtered = await request(app)
      .get('/api/v1/organizations/users?role=admissions_counselor&status=active&search=Refined')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(filtered.status).toBe(200);
    expect(filtered.body.items.some((u: { id: string }) => u.id === uid)).toBe(true);

    // Explicitly clearing all modules/permissions must stay empty instead of reverting to preset
    const cleared = await request(app)
      .patch(`/api/v1/organizations/users/${uid}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ modules: [], permissions: [] });
    expect(cleared.status).toBe(200);
    expect(cleared.body.item.modules).toEqual([]);
    expect(cleared.body.item.permissions).toEqual([]);

    const userLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'access.refined@springfield.edu', password: 'Pass@1234' });
    expect(userLogin.status).toBe(200);
    const activeToken = userLogin.body.token as string;

    const suspend = await request(app)
      .patch(`/api/v1/organizations/users/${uid}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ isActive: false });
    expect(suspend.status).toBe(200);

    const revokedCheck = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${activeToken}`);
    expect(revokedCheck.status).toBe(401);
  });

  it('rejects weak JWT_SECRET, wildcard CORS_ORIGIN, and missing DATABASE_URL when NODE_ENV=production', () => {
    const prevEnv = process.env.NODE_ENV;
    const prevSecret = process.env.JWT_SECRET;
    const prevCors = process.env.CORS_ORIGIN;
    const prevDbUrl = process.env.DATABASE_URL;
    try {
      process.env.NODE_ENV = 'production';
      process.env.JWT_SECRET = 'too-short';
      expect(() => assertProductionConfig()).toThrow(/JWT_SECRET/);

      process.env.JWT_SECRET = 'a'.repeat(48);
      process.env.CORS_ORIGIN = 'https://crm.example.com';
      process.env.DATABASE_URL = '';
      expect(() => assertProductionConfig()).toThrow(/DATABASE_URL/);

      process.env.DATABASE_URL = 'postgresql://postgres:pass@localhost:5432/edu_crm';
      expect(() => assertProductionConfig()).not.toThrow();

      process.env.CORS_ORIGIN = '*';
      expect(() => assertProductionConfig()).toThrow(/CORS_ORIGIN/);
    } finally {
      process.env.NODE_ENV = prevEnv;
      if (prevSecret === undefined) delete process.env.JWT_SECRET;
      else process.env.JWT_SECRET = prevSecret;
      if (prevCors === undefined) delete process.env.CORS_ORIGIN;
      else process.env.CORS_ORIGIN = prevCors;
      if (prevDbUrl === undefined) delete process.env.DATABASE_URL;
      else process.env.DATABASE_URL = prevDbUrl;
    }
  });

  it('prevents delegated users.manage escalation, clears stale perms on role downgrade, and enforces strict token_version', async () => {
    const clerkRes = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'Delegated User Clerk',
        email: 'delegated.clerk@springfield.edu',
        password: 'Password123',
        role: 'staff',
        modules: ['org_settings'],
        permissions: ['users.manage'],
      });
    expect(clerkRes.status).toBe(201);
    const clerkId = clerkRes.body.item.id as string;

    const clerkLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ email: 'delegated.clerk@springfield.edu', password: 'Password123' });
    const clerkToken = clerkLogin.body.token as string;

    // Cannot self-promote to org_admin, create org_admin, grant unheld fees perms, or touch org_admin
    const selfPromote = await request(app)
      .patch(`/api/v1/organizations/users/${clerkId}`)
      .set('Authorization', `Bearer ${clerkToken}`)
      .send({ role: 'org_admin' });
    expect(selfPromote.status).toBe(403);

    const createAdmin = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${clerkToken}`)
      .send({
        fullName: 'Rogue Admin',
        email: 'rogue@springfield.edu',
        password: 'Password123',
        role: 'org_admin',
      });
    expect(createAdmin.status).toBe(403);

    const unheldPerm = await request(app)
      .patch(`/api/v1/organizations/users/${clerkId}`)
      .set('Authorization', `Bearer ${clerkToken}`)
      .send({ modules: ['org_settings', 'fees'], permissions: ['users.manage', 'fees.payments.collect'] });
    expect(unheldPerm.status).toBe(403);

    // Role downgrade without explicit arrays resets stale permissions
    const hrRes = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'Demote Target',
        email: 'demote.target@springfield.edu',
        password: 'Password123',
        role: 'hr_manager',
      });
    expect(hrRes.status).toBe(201);
    const demoteRes = await request(app)
      .patch(`/api/v1/organizations/users/${hrRes.body.item.id}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ role: 'staff' });
    expect(demoteRes.status).toBe(200);
    expect(demoteRes.body.item.permissions).toEqual([]);

    // JWT missing `tv` claim must be rejected strictly
    const legacyToken = jwt.sign(
      { sub: clerkId, role: 'staff', organizationId: 'org-sps' },
      env.jwtSecret,
      { expiresIn: '1h' },
    );
    const legacyCheck = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${legacyToken}`);
    expect(legacyCheck.status).toBe(401);
  });

  it('enforces granular RBAC across dashboard, notifications, employees, students, timetable, admissions & cross-tenant FKs', async () => {
    const zeroUser = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'Zero Perms User',
        email: 'zero.perms@springfield.edu',
        password: 'Password123',
        role: 'staff',
        modules: [],
        permissions: [],
      });
    expect(zeroUser.status).toBe(201);
    const zeroToken = (
      await request(app).post('/api/v1/auth/login').send({ email: 'zero.perms@springfield.edu', password: 'Password123' })
    ).body.token as string;

    // Generate broadcast fee reminder & verify zero-perm user cannot read it, while admin read state is per-user
    await request(app)
      .post('/api/v1/communications/fee-reminders')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ channel: 'in_app' });
    await request(app)
      .post('/api/v1/communications/notices')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ title: 'Campus Holiday', body: 'Closed tomorrow for maintenance.' });

    const zeroDash = await request(app).get('/api/v1/dashboard/summary').set('Authorization', `Bearer ${zeroToken}`);
    expect(zeroDash.status).toBe(200);
    expect(zeroDash.body.kpis.feeCollected).toBeNull();
    expect(zeroDash.body.admissionFunnel).toEqual([]);

    const zeroNotifs = await request(app).get('/api/v1/communications/notifications').set('Authorization', `Bearer ${zeroToken}`);
    expect(zeroNotifs.status).toBe(200);
    expect(zeroNotifs.body.items.some((n: { category: string }) => n.category === 'fee_reminder')).toBe(false);
    const noticeNotif = zeroNotifs.body.items.find((n: { category: string }) => n.category === 'notice');
    expect(noticeNotif).toBeTruthy();

    await request(app)
      .patch(`/api/v1/communications/notifications/${noticeNotif.id}/read`)
      .set('Authorization', `Bearer ${zeroToken}`);
    const adminNotifs = await request(app).get('/api/v1/communications/notifications').set('Authorization', `Bearer ${spsAdminToken}`);
    const sameNoticeForAdmin = adminNotifs.body.items.find((n: { id: string }) => n.id === noticeNotif.id);
    expect(sameNoticeForAdmin.is_read).toBe(0);

    const zeroAcad = await request(app).get('/api/v1/academics/programs').set('Authorization', `Bearer ${zeroToken}`);
    expect(zeroAcad.status).toBe(403);

    // Doc clerk cannot see payroll/bank on employee detail; attendance viewer cannot dump student fee invoices
    await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'Scoped Doc Att',
        email: 'scoped.doc@springfield.edu',
        password: 'Password123',
        role: 'staff',
        modules: ['hr', 'students'],
        permissions: ['employees.documents.view', 'attendance.students.view'],
      });
    const scopedToken = (
      await request(app).post('/api/v1/auth/login').send({ email: 'scoped.doc@springfield.edu', password: 'Password123' })
    ).body.token as string;

    const empDetail = await request(app).get('/api/v1/employees/emp-sps-1').set('Authorization', `Bearer ${scopedToken}`);
    expect(empDetail.status).toBe(200);
    expect(empDetail.body.salaryStructure).toBeNull();
    expect(empDetail.body.employee.bank_name).toBeUndefined();
    expect(empDetail.body.payslips).toEqual([]);

    const stuDetailDenied = await request(app).get('/api/v1/students/stu-sps-1').set('Authorization', `Bearer ${scopedToken}`);
    expect(stuDetailDenied.status).toBe(403);

    // Cross-tenant references rejected
    const crossInq = await request(app)
      .post('/api/v1/admissions/inquiries')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ applicantName: 'Cross Tenant', phone: '9876543210', targetProgramId: 'prg-ucer-cse' });
    expect(crossInq.status).toBe(404);

    // academics.manage works for scheduling, and fee defaulters ignore future non-overdue invoices
    await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'TT User',
        email: 'tt.perm@springfield.edu',
        password: 'Password123',
        role: 'staff',
        modules: ['academics'],
        permissions: ['academics.view', 'academics.manage'],
      });
    const ttToken = (
      await request(app).post('/api/v1/auth/login').send({ email: 'tt.perm@springfield.edu', password: 'Password123' })
    ).body.token as string;
    const slotRes = await request(app)
      .post('/api/v1/academics/timetable')
      .set('Authorization', `Bearer ${ttToken}`)
      .send({
        sessionId: 'ses-sps-2026',
        cohortId: 'coh-sps-9a',
        subjectId: 'sub-sps-math',
        dayOfWeek: 'Sat',
        startTime: '15:00',
        endTime: '16:00',
        roomNo: 'Lab-2',
      });
    expect(slotRes.status).toBe(201);

    const tinyInv = await request(app)
      .post('/api/v1/fees/invoices')
      .set('Authorization', `Bearer ${spsAccToken}`)
      .send({ studentId: 'stu-sps-1', title: 'Tiny', dueDate: '2099-01-01', totalAmount: 0.004 });
    expect(tinyInv.status).toBe(400);

    const futureInv = await request(app)
      .post('/api/v1/fees/invoices')
      .set('Authorization', `Bearer ${spsAccToken}`)
      .send({ studentId: 'stu-sps-1', title: 'Future Fee', dueDate: '2099-01-01', totalAmount: 2500 });
    expect(futureInv.status).toBe(201);
    const defaulters = await request(app).get('/api/v1/fees/defaulters').set('Authorization', `Bearer ${spsAccToken}`);
    expect(defaulters.body.items.some((d: { id: string }) => d.id === futureInv.body.item.id)).toBe(false);

    // File-first multipart upload still routes into <orgId>/<entityType>/<entityId>
    const fileFirst = await request(app)
      .post('/api/v1/documents/upload')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .attach('file', Buffer.from('%PDF-1.4\n%Order\n'), {
        filename: 'ordered.pdf',
        contentType: 'application/pdf',
      })
      .field('entityType', 'student')
      .field('entityId', 'stu-sps-1')
      .field('docType', 'id_proof')
      .field('title', 'Field Order Test');
    expect(fileFirst.status).toBe(201);
    expect(fileFirst.body.item.stored_path).toContain(path.join('org-sps', 'student', 'stu-sps-1'));
  });

  it('prevents leave quota overspend & overlap, blocks /auth/me on suspended orgs, and preserves preset modules on partial PATCH', async () => {
    // 1. Overlapping leaves & pending-quota overspend blocked
    const ltRes = await request(app)
      .get('/api/v1/hr/leave-types')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    const paidType = (ltRes.body.items as Array<{ id: string; is_paid: number; annual_quota: number }>).find(
      (t) => t.is_paid === 1,
    )!;
    const empRes = await request(app).get('/api/v1/employees').set('Authorization', `Bearer ${spsAdminToken}`);
    const empId = empRes.body.items[0].id as string;

    const firstLeave = await request(app)
      .post('/api/v1/hr/leaves')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        employeeId: empId,
        leaveTypeId: paidType.id,
        startDate: '2026-11-01',
        endDate: '2026-11-05',
        daysCount: 5,
        reason: 'Annual leave',
      });
    expect(firstLeave.status).toBe(201);

    const overlapLeave = await request(app)
      .post('/api/v1/hr/leaves')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        employeeId: empId,
        leaveTypeId: paidType.id,
        startDate: '2026-11-03',
        endDate: '2026-11-06',
        daysCount: 4,
        reason: 'Overlap test',
      });
    expect(overlapLeave.status).toBe(409);

    // Exhaust remaining quota via pending requests -> next request exceeding quota is rejected
    const remaining = Math.max(0, paidType.annual_quota - 5);
    if (remaining > 0) {
      const exceedLeave = await request(app)
        .post('/api/v1/hr/leaves')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          employeeId: empId,
          leaveTypeId: paidType.id,
          startDate: '2026-12-01',
          endDate: '2026-12-15',
          daysCount: Math.min(15, remaining + 1),
          reason: 'Quota overspend',
        });
      expect(exceedLeave.status).toBe(400);
    }

    // 2. Unpaired admin fields on POST /organizations rejected
    const unpaired = await request(app)
      .post('/api/v1/organizations')
      .set('Authorization', `Bearer ${superToken}`)
      .send({
        name: 'Broken Org',
        code: 'BRK',
        crmTitle: 'Broken CRM',
        institutionType: 'school',
        adminEmail: 'only-email@brk.edu',
      });
    expect(unpaired.status).toBe(400);

    // 3. Partial PATCH on preset user preserves existing effective modules
    const accList = await request(app)
      .get('/api/v1/organizations/users?role=accountant')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    const accId = accList.body.items[0].id as string;
    const validPartialPatch = await request(app)
      .patch(`/api/v1/organizations/users/${accId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ permissions: ['fees.view', 'fees.payments.collect'] });
    expect(validPartialPatch.status).toBe(200);
    expect(validPartialPatch.body.item.modules).toContain('fees');

    // 4. GET /auth/me blocks suspended org users
    const susp = await request(app)
      .patch('/api/v1/organizations/org-sps')
      .set('Authorization', `Bearer ${superToken}`)
      .send({ status: 'suspended' });
    expect(susp.status).toBe(200);

    const meSuspended = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(meSuspended.status).toBe(401);

    // Restore org-sps active
    await request(app)
      .patch('/api/v1/organizations/org-sps')
      .set('Authorization', `Bearer ${superToken}`)
      .send({ status: 'active' });

    // 5. PATCH /students/:id clears nullable fields with ""
    const clearedStu = await request(app)
      .patch('/api/v1/students/stu-sps-1')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ email: '', rollNo: '' });
    expect(clearedStu.status).toBe(200);
    expect(clearedStu.body.item.email).toBeNull();
    expect(clearedStu.body.item.roll_no).toBeNull();

    // 6. Deleting in-use program/cohort returns 409
    const progId = clearedStu.body.item.program_id as string;
    const cohId = clearedStu.body.item.cohort_id as string;
    const delProg = await request(app)
      .delete(`/api/v1/academics/programs/${progId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(delProg.status).toBe(409);
    const delCoh = await request(app)
      .delete(`/api/v1/academics/cohorts/${cohId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(delCoh.status).toBe(409);

    // 7. Duplicate bulk invoice generation for same structure+cohort returns 409
    const structs = await request(app)
      .get('/api/v1/fees/structures')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    const structId = structs.body.items[0]?.id as string | undefined;
    if (structId) {
      const bulk1 = await request(app)
        .post('/api/v1/fees/invoices/bulk-generate')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ structureId: structId, cohortId: cohId, dueDate: '2026-12-31' });
      expect([201, 409]).toContain(bulk1.status);
      const bulk2 = await request(app)
        .post('/api/v1/fees/invoices/bulk-generate')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ structureId: structId, cohortId: cohId, dueDate: '2026-12-31' });
      expect(bulk2.status).toBe(409);
    }

    // 8. PATCH /employees/:id clears nullable fields & deleting in-use leave type returns 409
    const clearedEmp = await request(app)
      .patch(`/api/v1/employees/${empId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ email: '', qualification: '' });
    expect(clearedEmp.status).toBe(200);
    expect(clearedEmp.body.item.email).toBeNull();
    expect(clearedEmp.body.item.qualification).toBeNull();

    const delLeaveType = await request(app)
      .delete(`/api/v1/hr/leave-types/${paidType.id}`)
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(delLeaveType.status).toBe(409);
  });

  it('supports class/year-wise exams (CT-1/Half Yearly/Final), date-time subject timetable, and admit card generation with timetable', async () => {
    const subRes = await request(app)
      .get('/api/v1/academics/subjects')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    const firstSub = subRes.body.items[0] as { id: string; program_id: string };
    const progId = firstSub.program_id;
    const progSubjects = (subRes.body.items as Array<{ id: string; program_id: string }>).filter(
      (s) => s.program_id === progId,
    );
    const sesRes = await request(app)
      .get('/api/v1/organizations/sessions')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    const sesId = sesRes.body.items[0].id as string;

    // 1. Create CT-1 Exam for a class/year
    const examRes = await request(app)
      .post('/api/v1/exams')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        sessionId: sesId,
        programId: progId,
        academicYear: '1st Year',
        name: 'CT-1 Autumn 2026',
        examType: 'ct_1',
        startDate: '2026-10-10',
        endDate: '2026-10-15',
        examCenter: 'Main Block',
      });
    expect(examRes.status).toBe(201);
    const examId = examRes.body.item.id as string;

    // 2. Add subject-wise date & time slot + reject overlap
    const slot1 = await request(app)
      .post(`/api/v1/exams/${examId}/timetable`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        subjectId: progSubjects[0].id,
        examDate: '2026-10-10',
        startTime: '10:00',
        endTime: '12:00',
        roomNo: 'Hall-101',
        maxMarks: 50,
      });
    expect(slot1.status).toBe(201);

    // Inline new subject creation inside Exam Timetable
    const inlineSlot = await request(app)
      .post(`/api/v1/exams/${examId}/timetable`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        subjectName: 'Applied Physics',
        subjectCode: 'PHY101',
        examDate: '2026-10-12',
        startTime: '10:00',
        endTime: '12:00',
        roomNo: 'Hall-102',
        maxMarks: 50,
      });
    expect(inlineSlot.status).toBe(201);
    expect(inlineSlot.body.item.subject_name).toBe('Applied Physics');

    if (progSubjects.length > 1) {
      const overlap = await request(app)
        .post(`/api/v1/exams/${examId}/timetable`)
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          subjectId: progSubjects[1].id,
          examDate: '2026-10-10',
          startTime: '11:00',
          endTime: '13:00',
        });
      expect(overlap.status).toBe(409);
    }

    // 3. Bulk generate admit cards for the class
    const genRes = await request(app)
      .post(`/api/v1/exams/${examId}/admit-cards/generate`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ roomNo: 'Hall-101', seatPrefix: 'CT' });
    expect(genRes.status).toBe(201);
    expect(genRes.body.generatedCount).toBeGreaterThanOrEqual(1);
    const cardId = genRes.body.createdIds[0] as string;

    // 4. Fetch admit card + student's exam timetable
    const detail = await request(app)
      .get(`/api/v1/exams/admit-cards/${cardId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(detail.status).toBe(200);
    expect(detail.body.admitCard.admit_card_no).toMatch(/^AC-/);
    expect(detail.body.timetable.length).toBe(2);
    expect(detail.body.timetable[0].subject_id).toBe(progSubjects[0].id);

    // 5. Revoke admit card
    const rev = await request(app)
      .patch(`/api/v1/exams/admit-cards/${cardId}`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ status: 'revoked' });
    expect(rev.status).toBe(200);
    expect(rev.body.item.status).toBe('revoked');

    // 6. RBAC: accountant without exams.manage cannot create exams
    const accForbidden = await request(app)
      .post('/api/v1/exams')
      .set('Authorization', `Bearer ${spsAccToken}`)
      .send({
        sessionId: sesId,
        programId: progId,
        name: 'Unauthorized Exam',
        examType: 'half_yearly',
      });
    expect(accForbidden.status).toBe(403);
  });

  it('supports SMTP 6-digit OTP forgot-password & reset-password flow with anti-enumeration and attempt lockout', async () => {
    // 1. Returns 503 when SMTP is not configured
    setMailSenderForTesting(null);
    const noSmtp = await request(app)
      .post('/api/v1/auth/forgot-password')
      .send({ email: 'accounts@springfield.edu' });
    expect(noSmtp.status).toBe(503);

    // 2. Capture delivered 6-digit OTP via test mail sender hook
    const sent: OtpMailPayload[] = [];
    setMailSenderForTesting(async (payload) => {
      sent.push(payload);
    });

    try {
      // Unknown email returns same safe 200 without sending email
      const unknownRes = await request(app)
        .post('/api/v1/auth/forgot-password')
        .send({ email: 'nobody@springfield.edu' });
      expect(unknownRes.status).toBe(200);
      expect(sent.length).toBe(0);

      // Known active user receives 6-digit OTP with 150s (2.5m) resend cooldown
      const reqRes = await request(app)
        .post('/api/v1/auth/forgot-password')
        .send({ email: 'accounts@springfield.edu' });
      expect(reqRes.status).toBe(200);
      expect(reqRes.body.resendCooldownSeconds).toBe(150);
      expect(sent.length).toBe(1);
      expect(sent[0].otp).toMatch(/^\d{6}$/);
      const otp = sent[0].otp;

      // Immediate resend within 2.5 minutes is blocked with 429
      const resendTooSoon = await request(app)
        .post('/api/v1/auth/forgot-password')
        .send({ email: 'accounts@springfield.edu' });
      expect(resendTooSoon.status).toBe(429);
      expect(sent.length).toBe(1);

      // Wrong OTP is rejected
      const badOtp = await request(app)
        .post('/api/v1/auth/reset-password-otp')
        .send({ email: 'accounts@springfield.edu', otp: otp === '000000' ? '111111' : '000000', newPassword: 'OtpReset@123' });
      expect(badOtp.status).toBe(400);

      // Valid 6-digit OTP resets password & revokes old token
      const okReset = await request(app)
        .post('/api/v1/auth/reset-password-otp')
        .send({ email: 'accounts@springfield.edu', otp, newPassword: 'OtpReset@123' });
      expect(okReset.status).toBe(200);

      // Old token invalidated via token_version increment
      const oldTokCheck = await request(app)
        .get('/api/v1/auth/me')
        .set('Authorization', `Bearer ${spsAccToken}`);
      expect(oldTokCheck.status).toBe(401);

      // Reuse same OTP rejected
      const reuse = await request(app)
        .post('/api/v1/auth/reset-password-otp')
        .send({ email: 'accounts@springfield.edu', otp, newPassword: 'AnotherPass@1' });
      expect(reuse.status).toBe(400);

      // Sign in with new password succeeds
      const newLogin = await request(app)
        .post('/api/v1/auth/login')
        .send({ email: 'accounts@springfield.edu', password: 'OtpReset@123' });
      expect(newLogin.status).toBe(200);
      spsAccToken = newLogin.body.token as string;
    } finally {
      setMailSenderForTesting(null);
    }
  });

  it('enforces branch GPS geofencing, self-attendance workspace, and personal tracker', async () => {
    // Enable geofencing on SPS main branch (28.6139, 77.2090, radius 150m)
    const branchesRes = await request(app)
      .get('/api/v1/organizations/branches')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    expect(branchesRes.status).toBe(200);
    const branchId = branchesRes.body.items[0].id as string;

    const geoCfgRes = await request(app)
      .patch(`/api/v1/organizations/branches/${branchId}/geofence`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ latitude: 28.6139, longitude: 77.209, geofenceRadiusMeters: 150, geofenceEnabled: true });
    expect(geoCfgRes.status).toBe(200);
    expect(Number(geoCfgRes.body.item.geofence_enabled)).toBe(1);

    // Outside radius (~2km away) is rejected
    const outsideRes = await request(app)
      .post('/api/v1/attendance/employees/check-in-out')
      .set('Authorization', `Bearer ${spsTeacherToken}`)
      .send({ action: 'check_in', lat: 28.635, lng: 77.225 });
    expect(outsideRes.status).toBe(403);
    expect(outsideRes.body.error.code).toBe('GEOFENCE_OUTSIDE_RADIUS');

    // Mock GPS flagged on Android is rejected
    const mockRes = await request(app)
      .post('/api/v1/attendance/employees/check-in-out')
      .set('Authorization', `Bearer ${spsTeacherToken}`)
      .send({ action: 'check_in', lat: 28.6139, lng: 77.209, isMocked: true });
    expect(mockRes.status).toBe(403);
    expect(mockRes.body.error.code).toBe('MOCK_GPS_DETECTED');

    // Inside radius succeeds and records coordinates + distance
    const insideRes = await request(app)
      .post('/api/v1/attendance/employees/check-in-out')
      .set('Authorization', `Bearer ${spsTeacherToken}`)
      .send({ action: 'check_in', lat: 28.6142, lng: 77.2091 });
    expect(insideRes.status).toBe(200);
    expect(insideRes.body.geofence.status).toBe('inside');
    expect(insideRes.body.item.geofence_status).toBe('inside');

    // Employee Workspace & Personal Attendance Tracker work for linked teacher
    const [dashRes, myAttRes] = await Promise.all([
      request(app).get('/api/v1/dashboard/summary').set('Authorization', `Bearer ${spsTeacherToken}`),
      request(app).get('/api/v1/attendance/employees/my').set('Authorization', `Bearer ${spsTeacherToken}`),
    ]);
    expect(dashRes.status).toBe(200);
    expect(dashRes.body.myWorkspace?.employee?.id).toBeTruthy();
    expect(myAttRes.status).toBe(200);
    expect(myAttRes.body.linked).toBe(true);
    expect(myAttRes.body.summary.present).toBeGreaterThanOrEqual(1);

    // Disable geofence cleanly so other suite runs aren't affected
    await request(app)
      .patch(`/api/v1/organizations/branches/${branchId}/geofence`)
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ latitude: 28.6139, longitude: 77.209, geofenceRadiusMeters: 150, geofenceEnabled: false });
  });

  it('supports BYO WhatsApp config, Academic Calendar PDF on admission, monthly grid, classwork, promotion, student portal isolation & signed webhooks', async () => {
    const sentWa: WhatsappDeliveryRequest[] = [];
    setWhatsappSenderForTesting(async (req) => {
      sentWa.push(req);
      return { ok: true, providerMessageId: `wa-test-${sentWa.length}` };
    });

    try {
      // 1. Configure BYO WhatsApp & Payment/UPI on SPS as org_admin
      const waSave = await request(app)
        .put('/api/v1/organizations/whatsapp-config')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          provider: 'meta_cloud',
          phoneNumberId: '1234567890',
          apiToken: 'meta-secret-token-xyz',
          senderNumber: '+919900112233',
          enabled: true,
          notifyAbsent: true,
          notifyFeeDue: true,
          notifyAdmission: true,
        });
      expect(waSave.status).toBe(200);

      const paySave = await request(app)
        .put('/api/v1/organizations/payment-config')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          upiId: 'school@okaxis',
          upiPayeeName: 'Springfield Public School',
          provider: 'upi_intent',
          webhookSecret: 'whsec_test_springfield',
          publicPortalEnabled: true,
        });
      expect(paySave.status).toBe(200);

      // 2. Create Academic Calendar events & download PDF
      const holRes = await request(app)
        .post('/api/v1/academics/calendar')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          title: 'Christmas Holiday',
          eventType: 'holiday',
          startDate: '2026-12-25',
          endDate: '2026-12-25',
          isHoliday: true,
        });
      expect(holRes.status).toBe(201);

      const examCalRes = await request(app)
        .post('/api/v1/academics/calendar')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          title: 'PT-2 Assessment',
          eventType: 'pt2',
          startDate: '2026-12-10',
          endDate: '2026-12-12',
        });
      expect(examCalRes.status).toBe(201);

      const pdfRes = await request(app)
        .get('/api/v1/academics/calendar/pdf')
        .set('Authorization', `Bearer ${spsAdminToken}`);
      expect(pdfRes.status).toBe(200);
      expect(pdfRes.headers['content-type']).toContain('application/pdf');
      expect(Buffer.from(pdfRes.body).toString('utf8', 0, 4)).toBe('%PDF');

      // 3. Create program/cohort/student -> triggers automatic WhatsApp Academic Calendar PDF
      const progRes = await request(app)
        .post('/api/v1/academics/programs')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ name: 'Class 11 Science', programKind: 'school_class' });
      expect(progRes.status).toBe(201);
      const prog11Id = progRes.body.item.id as string;

      const prog12Res = await request(app)
        .post('/api/v1/academics/programs')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ name: 'Class 12 Science', programKind: 'school_class' });
      expect(prog12Res.status).toBe(201);
      const prog12Id = prog12Res.body.item.id as string;

      const s1Res = await request(app)
        .post('/api/v1/students')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          programId: prog11Id,
          admissionNo: '2026-101',
          rollNo: '11',
          firstName: 'Lucky',
          lastName: 'Sharma',
          dob: '2009-05-14',
          phone: '9876543210',
          guardianName: 'Rajesh Sharma',
          guardianPhone: '9876543210',
        });
      expect(s1Res.status).toBe(201);
      const luckyId = s1Res.body.item.id as string;
      expect(sentWa.some((m) => m.eventType === 'admission_welcome_calendar' && m.mediaUrl?.includes('/calendar-pdf/'))).toBe(true);

      const s2Res = await request(app)
        .post('/api/v1/students')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          programId: prog11Id,
          admissionNo: '2026-102',
          rollNo: '12',
          firstName: 'Shubham',
          lastName: 'Verma',
          phone: '9876500001',
        });
      expect(s2Res.status).toBe(201);
      const shubhamId = s2Res.body.item.id as string;

      // 4. Monthly Student Attendance Register Grid & Interactive Cell Update
      const cellRes = await request(app)
        .post('/api/v1/attendance/students/cell')
        .set('Authorization', `Bearer ${spsTeacherToken}`)
        .send({ studentId: luckyId, date: '2026-12-19', status: 'absent' });
      expect(cellRes.status).toBe(200);
      expect(cellRes.body.item.status).toBe('absent');

      const regRes = await request(app)
        .get(`/api/v1/attendance/students/monthly-register?month=12&year=2026&programId=${prog11Id}`)
        .set('Authorization', `Bearer ${spsTeacherToken}`);
      expect(regRes.status).toBe(200);
      expect(regRes.body.daysInMonth).toBe(31);
      expect(regRes.body.days.find((d: { day: number }) => d.day === 25)?.isHoliday).toBe(true);
      const luckyRow = regRes.body.students.find((s: { id: string }) => s.id === luckyId);
      expect(luckyRow.days['19']).toBe('absent');

      // Absentee WhatsApp alert on Holiday skips; on 2026-12-19 sends once and deduplicates repeat
      await request(app)
        .post('/api/v1/attendance/students/cell')
        .set('Authorization', `Bearer ${spsTeacherToken}`)
        .send({ studentId: luckyId, date: '2026-12-25', status: 'absent' });
      const holAlert = await request(app)
        .post('/api/v1/attendance/students/absentee-alerts')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ date: '2026-12-25', programId: prog11Id });
      expect(holAlert.status).toBe(200);
      expect(holAlert.body.skippedHoliday).toBe('Christmas Holiday');

      const dayAlert = await request(app)
        .post('/api/v1/attendance/students/absentee-alerts')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ date: '2026-12-19', programId: prog11Id });
      expect(dayAlert.status).toBe(200);
      expect(dayAlert.body.sentCount).toBe(1);

      const repeatAlert = await request(app)
        .post('/api/v1/attendance/students/absentee-alerts')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ date: '2026-12-19', programId: prog11Id });
      expect(repeatAlert.body.sentCount).toBe(0);

      // 5. Teacher posts Homework & Notes
      const hwRes = await request(app)
        .post('/api/v1/academics/classwork')
        .set('Authorization', `Bearer ${spsTeacherToken}`)
        .send({
          programId: prog11Id,
          resourceType: 'homework',
          title: 'Quadratic Equations Exercise 4.2',
          description: 'Solve Q1-Q10 in notebook',
          dueDate: '2026-12-21',
          notifyWhatsapp: true,
        });
      expect(hwRes.status).toBe(201);
      const hwId = hwRes.body.item.id as string;
      expect(hwRes.body.whatsappSent).toBeGreaterThanOrEqual(1);

      // 6. Provision Student Login ID, authenticate with Student ID, and enforce strict Student Portal isolation
      const stuAccRes = await request(app)
        .post(`/api/v1/students/${luckyId}/portal-account`)
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({});
      expect(stuAccRes.status).toBe(201);
      const { loginId, temporaryPassword } = stuAccRes.body;

      const stuLogin = await request(app)
        .post('/api/v1/auth/login')
        .send({ identifier: loginId, password: temporaryPassword });
      expect(stuLogin.status).toBe(200);
      expect(stuLogin.body.user.role).toBe('student');
      expect(stuLogin.body.studentProfile?.id).toBe(luckyId);
      const stuToken = stuLogin.body.token as string;

      // Isolation checks: student CANNOT hit admin/staff endpoints
      const deniedDirectory = await request(app).get('/api/v1/students').set('Authorization', `Bearer ${stuToken}`);
      expect(deniedDirectory.status).toBe(403);
      const deniedEmp = await request(app).get('/api/v1/attendance/employees/my').set('Authorization', `Bearer ${stuToken}`);
      expect(deniedEmp.status).toBe(403);

      // Student Portal endpoints work and return own data only
      const [spMe, spHw, spCal, spAtt, spTt, spFees, spExams, spNotices] = await Promise.all([
        request(app).get('/api/v1/student-portal/me').set('Authorization', `Bearer ${stuToken}`),
        request(app).get('/api/v1/student-portal/classwork').set('Authorization', `Bearer ${stuToken}`),
        request(app).get('/api/v1/student-portal/calendar').set('Authorization', `Bearer ${stuToken}`),
        request(app).get('/api/v1/student-portal/attendance').set('Authorization', `Bearer ${stuToken}`),
        request(app).get('/api/v1/student-portal/timetable').set('Authorization', `Bearer ${stuToken}`),
        request(app).get('/api/v1/student-portal/fees').set('Authorization', `Bearer ${stuToken}`),
        request(app).get('/api/v1/student-portal/exams').set('Authorization', `Bearer ${stuToken}`),
        request(app).get('/api/v1/student-portal/notices').set('Authorization', `Bearer ${stuToken}`),
      ]);
      expect(spMe.status).toBe(200);
      expect(spAtt.status).toBe(200);
      expect(spTt.status).toBe(200);
      expect(spFees.status).toBe(200);
      expect(spExams.status).toBe(200);
      expect(spNotices.status).toBe(200);
      expect(spMe.body.student.id).toBe(luckyId);
      expect(spHw.body.items.some((x: { id: string }) => x.id === hwId)).toBe(true);
      expect(spCal.body.items.length).toBeGreaterThanOrEqual(2);

      const markDone = await request(app)
        .post(`/api/v1/student-portal/classwork/${hwId}/complete`)
        .set('Authorization', `Bearer ${stuToken}`)
        .send({ completed: true });
      expect(markDone.status).toBe(200);
      expect(markDone.body.completed).toBe(true);

      // 7. Selective Class/Session Promotion (promote Lucky to Class 12, retain Shubham)
      const sesRes = await request(app)
        .post('/api/v1/organizations/sessions')
        .set('Authorization', `Bearer ${superToken}`)
        .set('X-Organization-Id', progRes.body.item.organization_id as string)
        .send({ name: '2027-2028', startDate: '2027-04-01', endDate: '2028-03-31', isActive: false });
      expect(sesRes.status).toBe(201);
      const nextSessionId = sesRes.body.item.id as string;

      const promoteRes = await request(app)
        .post('/api/v1/students/promote')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          studentIds: [luckyId],
          fromProgramId: prog11Id,
          toProgramId: prog12Id,
          toSessionId: nextSessionId,
          unselectedAction: 'retained',
        });
      expect(promoteRes.status).toBe(201);
      expect(promoteRes.body.promotedCount).toBe(1);
      expect(promoteRes.body.retainedCount).toBe(1);

      const shubhamAfter = await request(app)
        .get(`/api/v1/students/${shubhamId}`)
        .set('Authorization', `Bearer ${spsAdminToken}`);
      expect(shubhamAfter.body.student.program_id).toBe(prog11Id);

      // 8. Public Portal HTML, Online Admission Inquiry, Results Privacy & Signed Payment Webhook
      const portalHtml = await request(app).get('/portal/SPS');
      expect(portalHtml.status).toBe(200);
      expect(portalHtml.text).toContain('Online Admission Inquiry');

      const pubAdm = await request(app)
        .post('/api/v1/public/SPS/admissions')
        .send({ applicantName: 'Aarav Tiwari', phone: '9988776655', targetProgramId: prog11Id });
      expect(pubAdm.status).toBe(201);
      expect(pubAdm.body.submitted).toBe(true);

      // Exam marks + public result DOB privacy check
      const examRes = await request(app)
        .post('/api/v1/exams')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({
          name: 'Annual Exam 2026',
          examType: 'annual',
          sessionId: nextSessionId,
          programId: prog12Id,
          startDate: '2026-12-01',
          endDate: '2026-12-10',
        });
      expect(examRes.status).toBe(201);
      const examId = examRes.body.item.id as string;

      const subRes = await request(app)
        .post('/api/v1/academics/subjects')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ programId: prog12Id, name: 'Physics', code: 'PHY12' });
      expect(subRes.status).toBe(201);
      const subId = subRes.body.item.id as string;

      const marksRes = await request(app)
        .post(`/api/v1/exams/${examId}/marks`)
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ entries: [{ studentId: luckyId, subjectId: subId, marksObtained: 94, maxMarks: 100, passingMarks: 33 }] });
      expect(marksRes.status).toBe(201);

      const wrongDob = await request(app).get('/api/v1/public/SPS/results?rollNo=11&dob=2000-01-01');
      expect(wrongDob.status).toBe(404);
      const rightDob = await request(app).get('/api/v1/public/SPS/results?rollNo=11&dob=2009-05-14');
      expect(rightDob.status).toBe(200);
      expect(rightDob.body.marks[0].marks_obtained).toBe(94);

      // Invoice + signed payment webhook + replay guard
      const invRes = await request(app)
        .post('/api/v1/fees/invoices')
        .set('Authorization', `Bearer ${spsAdminToken}`)
        .send({ studentId: luckyId, title: 'Term 2 Tuition', dueDate: '2026-12-30', totalAmount: 2500 });
      expect(invRes.status).toBe(201);
      const invNo = invRes.body.item.invoice_no as string;
      const orgId = invRes.body.item.organization_id as string;

      const whPayload = JSON.stringify({
        externalPaymentId: 'pay_test_9911',
        invoiceNo: invNo,
        amountPaid: 2500,
        paymentMode: 'upi',
      });
      const sig = crypto.createHmac('sha256', 'whsec_test_springfield').update(whPayload).digest('hex');

      const badWh = await request(app)
        .post(`/api/v1/public/webhooks/payment/${orgId}`)
        .set('Content-Type', 'application/json')
        .set('x-webhook-signature', 'invalid-sig')
        .send(whPayload);
      expect(badWh.status).toBe(403);

      const okWh = await request(app)
        .post(`/api/v1/public/webhooks/payment/${orgId}`)
        .set('Content-Type', 'application/json')
        .set('x-webhook-signature', sig)
        .send(whPayload);
      expect(okWh.status).toBe(200);
      expect(okWh.body.duplicate).toBe(false);

      const replayWh = await request(app)
        .post(`/api/v1/public/webhooks/payment/${orgId}`)
        .set('Content-Type', 'application/json')
        .set('x-webhook-signature', sig)
        .send(whPayload);
      expect(replayWh.status).toBe(200);
      expect(replayWh.body.duplicate).toBe(true);
    } finally {
      setWhatsappSenderForTesting(null);
    }
  });

  it('auto-generates unique <orgCode><year><seq4> student IDs, sets one common class password, and lets students reset password', async () => {
    const curYear = new Date().getFullYear();
    const progRes = await request(app)
      .post('/api/v1/academics/programs')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ name: 'Class 8 Alpha', programKind: 'school_class' });
    expect(progRes.status).toBe(201);
    const progId = progRes.body.item.id as string;

    const stA = await request(app)
      .post('/api/v1/students')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: progId, firstName: 'Aarav', lastName: 'Joshi', phone: '9811000011' });
    expect(stA.status).toBe(201);
    const idA = stA.body.item.admission_no as string;

    const stB = await request(app)
      .post('/api/v1/students')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: progId, firstName: 'Diya', lastName: 'Kapoor', phone: '9811000012' });
    expect(stB.status).toBe(201);
    const idB = stB.body.item.admission_no as string;

    expect(idA).toMatch(new RegExp(`^sps${curYear}\\d{4}$`));
    expect(idB).toMatch(new RegExp(`^sps${curYear}\\d{4}$`));
    expect(idA).not.toBe(idB);

    const bulkRes = await request(app)
      .post('/api/v1/students/bulk-portal-accounts')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: progId, commonPassword: 'Class8Common@2026', resetExisting: true });
    expect(bulkRes.status).toBe(201);
    expect(bulkRes.body.commonPassword).toBe('Class8Common@2026');
    expect(bulkRes.body.createdCount).toBe(2);
    expect(bulkRes.body.credentials.every((c: { password: string }) => c.password === 'Class8Common@2026')).toBe(true);

    // Student signs in with auto-generated ID + common class password
    const loginRes = await request(app)
      .post('/api/v1/auth/login')
      .send({ identifier: idA, password: 'Class8Common@2026' });
    expect(loginRes.status).toBe(200);
    expect(loginRes.body.user.role).toBe('student');
    expect(loginRes.body.user.mustChangePassword).toBe(true);
    const tokA = loginRes.body.token as string;

    // Student resets to personal password
    const resetRes = await request(app)
      .post('/api/v1/auth/change-password')
      .set('Authorization', `Bearer ${tokA}`)
      .send({ currentPassword: 'Class8Common@2026', newPassword: 'MyPersonal@991' });
    expect(resetRes.status).toBe(200);

    const newLoginRes = await request(app)
      .post('/api/v1/auth/login')
      .send({ identifier: idA, password: 'MyPersonal@991' });
    expect(newLoginRes.status).toBe(200);
    expect(newLoginRes.body.user.mustChangePassword).toBe(false);
  });

  it('enforces class-wise & subject-wise teaching scopes for Class Teachers and Subject Teachers', async () => {
    const class12Res = await request(app)
      .post('/api/v1/academics/programs')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ name: 'Class 12 ScopeTest', programKind: 'school_class' });
    expect(class12Res.status).toBe(201);
    const class12Id = class12Res.body.item.id as string;

    const class9Res = await request(app)
      .post('/api/v1/academics/programs')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ name: 'Class 9 ScopeTest', programKind: 'school_class' });
    expect(class9Res.status).toBe(201);
    const class9Id = class9Res.body.item.id as string;

    const engRes = await request(app)
      .post('/api/v1/academics/subjects')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: class9Id, name: 'English ScopeTest', code: 'ENG9-ST' });
    expect(engRes.status).toBe(201);
    const engId = engRes.body.item.id as string;

    const hinRes = await request(app)
      .post('/api/v1/academics/subjects')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: class9Id, name: 'Hindi ScopeTest', code: 'HIN9-ST' });
    expect(hinRes.status).toBe(201);
    const hinId = hinRes.body.item.id as string;

    const mathRes = await request(app)
      .post('/api/v1/academics/subjects')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: class9Id, name: 'Math ScopeTest', code: 'MTH9-ST' });
    expect(mathRes.status).toBe(201);
    const mathId = mathRes.body.item.id as string;

    const stu12 = await request(app)
      .post('/api/v1/students')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: class12Id, firstName: 'Rohan', lastName: 'Twelve', phone: '9822000001' });
    expect(stu12.status).toBe(201);
    const stu12Id = stu12.body.item.id as string;

    const stu9 = await request(app)
      .post('/api/v1/students')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: class9Id, firstName: 'Meera', lastName: 'Nine', phone: '9822000002' });
    expect(stu9.status).toBe(201);
    const stu9Id = stu9.body.item.id as string;

    // 1. Class 12 Class Teacher
    const ctCreate = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'Class 12 Teacher',
        email: 'ct12@sps.edu',
        password: 'TeacherPass@123',
        role: 'staff',
        modules: ['academics', 'students', 'hr'],
        permissions: [
          'academics.view',
          'classwork.view',
          'classwork.manage',
          'students.view',
          'students.manage',
          'attendance.students.view',
          'attendance.students.mark',
        ],
        teachingScopes: [
          {
            programId: class12Id,
            canManageStudents: true,
            canMarkAttendance: true,
            canPostNotes: true,
          },
        ],
      });
    expect(ctCreate.status).toBe(201);

    const ctLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ identifier: 'ct12@sps.edu', password: 'TeacherPass@123' });
    expect(ctLogin.status).toBe(200);
    expect(ctLogin.body.isClassScoped).toBe(true);
    expect(ctLogin.body.teachingScopes).toHaveLength(1);
    const ctToken = ctLogin.body.token as string;

    // Allowed: Class 12 students & attendance
    const ctStudents = await request(app)
      .get('/api/v1/students')
      .set('Authorization', `Bearer ${ctToken}`);
    expect(ctStudents.status).toBe(200);
    const ctIds = (ctStudents.body.items as Array<{ id: string }>).map((s) => s.id);
    expect(ctIds).toContain(stu12Id);
    expect(ctIds).not.toContain(stu9Id);

    const ctReg12 = await request(app)
      .get(`/api/v1/attendance/students/monthly-register?month=12&year=2026&programId=${class12Id}`)
      .set('Authorization', `Bearer ${ctToken}`);
    expect(ctReg12.status).toBe(200);

    // Forbidden: Class 9 students, Class 9 register, Class 9 cell
    const ctClass9Students = await request(app)
      .get(`/api/v1/students?programId=${class9Id}`)
      .set('Authorization', `Bearer ${ctToken}`);
    expect(ctClass9Students.status).toBe(403);

    const ctReg9 = await request(app)
      .get(`/api/v1/attendance/students/monthly-register?month=12&year=2026&programId=${class9Id}`)
      .set('Authorization', `Bearer ${ctToken}`);
    expect(ctReg9.status).toBe(403);

    const ctCell9 = await request(app)
      .post('/api/v1/attendance/students/cell')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ studentId: stu9Id, date: '2026-12-19', status: 'present' });
    expect(ctCell9.status).toBe(403);

    // 2. Subject Teacher (Class 9 English & Hindi only)
    const stCreate = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'English & Hindi Teacher',
        email: 'enghin@sps.edu',
        password: 'TeacherPass@123',
        role: 'staff',
        modules: ['academics'],
        permissions: ['academics.view', 'classwork.view', 'classwork.manage'],
        teachingScopes: [
          { programId: class9Id, subjectId: engId, canPostNotes: true },
          { programId: class9Id, subjectId: hinId, canPostNotes: true },
        ],
      });
    expect(stCreate.status).toBe(201);

    const stLogin = await request(app)
      .post('/api/v1/auth/login')
      .send({ identifier: 'enghin@sps.edu', password: 'TeacherPass@123' });
    expect(stLogin.status).toBe(200);
    const stToken = stLogin.body.token as string;

    // Allowed: Class 9 English & Hindi notes
    const postEng = await request(app)
      .post('/api/v1/academics/classwork')
      .set('Authorization', `Bearer ${stToken}`)
      .send({ programId: class9Id, subjectId: engId, resourceType: 'notes', title: 'Class 9 English Notes' });
    expect(postEng.status).toBe(201);

    const postHin = await request(app)
      .post('/api/v1/academics/classwork')
      .set('Authorization', `Bearer ${stToken}`)
      .send({ programId: class9Id, subjectId: hinId, resourceType: 'notes', title: 'Class 9 Hindi Notes' });
    expect(postHin.status).toBe(201);

    // Forbidden: Class 9 Math (unassigned subject) and Class 12 (unassigned class)
    const postMath = await request(app)
      .post('/api/v1/academics/classwork')
      .set('Authorization', `Bearer ${stToken}`)
      .send({ programId: class9Id, subjectId: mathId, resourceType: 'notes', title: 'Unauthorized Math' });
    expect(postMath.status).toBe(403);

    const postClass12 = await request(app)
      .post('/api/v1/academics/classwork')
      .set('Authorization', `Bearer ${stToken}`)
      .send({ programId: class12Id, resourceType: 'notes', title: 'Unauthorized Class 12' });
    expect(postClass12.status).toBe(403);
  });

  it('enforces section-level Class Teacher isolation, blocks HR/Employee attendance, and scopes class calendar, subjects, exams & results', async () => {
    const sessRes = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', `Bearer ${spsAdminToken}`);
    const sessionId = (sessRes.body.sessions as Array<{ id: string }>)[0].id;

    const c12Res = await request(app)
      .post('/api/v1/academics/programs')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ name: 'Class 12 Iso', programKind: 'school_class' });
    expect(c12Res.status).toBe(201);
    const c12Id = c12Res.body.item.id as string;

    const c9Res = await request(app)
      .post('/api/v1/academics/programs')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ name: 'Class 9 Iso', programKind: 'school_class' });
    expect(c9Res.status).toBe(201);
    const c9Id = c9Res.body.item.id as string;

    const secARes = await request(app)
      .post('/api/v1/academics/cohorts')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: c12Id, sessionId, name: 'Section A', cohortKind: 'section' });
    expect(secARes.status).toBe(201);
    const secAId = secARes.body.item.id as string;

    const secBRes = await request(app)
      .post('/api/v1/academics/cohorts')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: c12Id, sessionId, name: 'Section B', cohortKind: 'section' });
    expect(secBRes.status).toBe(201);
    const secBId = secBRes.body.item.id as string;

    const stuA = await request(app)
      .post('/api/v1/students')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: c12Id, cohortId: secAId, sessionId, firstName: 'SecA', lastName: 'Student', phone: '9833000001' });
    expect(stuA.status).toBe(201);
    const stuAId = stuA.body.item.id as string;

    const stuB = await request(app)
      .post('/api/v1/students')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ programId: c12Id, cohortId: secBId, sessionId, firstName: 'SecB', lastName: 'Student', phone: '9833000002' });
    expect(stuB.status).toBe(201);
    const stuBId = stuB.body.item.id as string;

    // Create Class 12 Section A Class Teacher (no employee attendance, no leaves, no payroll)
    const ctCreate = await request(app)
      .post('/api/v1/organizations/users')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({
        fullName: 'Class 12-A Teacher',
        email: 'ct12a@sps.edu',
        password: 'TeacherPass@123',
        role: 'staff',
        modules: ['academics', 'students', 'exams', 'hr'],
        permissions: [
          'academics.view',
          'academics.manage',
          'calendar.view',
          'calendar.manage',
          'classwork.view',
          'classwork.manage',
          'exams.view',
          'exams.manage',
          'admit_cards.manage',
          'students.view',
          'students.manage',
          'attendance.students.view',
          'attendance.students.mark',
        ],
        teachingScopes: [
          {
            programId: c12Id,
            cohortId: secAId,
            canManageStudents: true,
            canMarkAttendance: true,
            canPostNotes: true,
          },
        ],
      });
    expect(ctCreate.status).toBe(201);

    const loginRes = await request(app)
      .post('/api/v1/auth/login')
      .send({ identifier: 'ct12a@sps.edu', password: 'TeacherPass@123' });
    expect(loginRes.status).toBe(200);
    const ctToken = loginRes.body.token as string;

    // Section isolation: sees Section A student, NOT Section B student
    const listStudents = await request(app)
      .get('/api/v1/students')
      .set('Authorization', `Bearer ${ctToken}`);
    expect(listStudents.status).toBe(200);
    const listedIds = (listStudents.body.items as Array<{ id: string }>).map((s) => s.id);
    expect(listedIds).toContain(stuAId);
    expect(listedIds).not.toContain(stuBId);

    // Blocked from Employee Attendance & Payroll/Leaves
    const empAtt = await request(app)
      .get('/api/v1/attendance/employees?date=2026-12-19')
      .set('Authorization', `Bearer ${ctToken}`);
    expect(empAtt.status).toBe(403);

    const payrollRes = await request(app)
      .get('/api/v1/hr/payroll/runs')
      .set('Authorization', `Bearer ${ctToken}`);
    expect(payrollRes.status).toBe(403);

    // Allowed: Class 12 subject, Class 12 calendar event, Class 12 exam & result sheet
    const addSub12 = await request(app)
      .post('/api/v1/academics/subjects')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ programId: c12Id, cohortId: secAId, name: 'Physics 12A', code: 'PHY12A' });
    expect(addSub12.status).toBe(201);

    const addSub9 = await request(app)
      .post('/api/v1/academics/subjects')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ programId: c9Id, name: 'Physics 9', code: 'PHY9' });
    expect(addSub9.status).toBe(403);

    const addCal12 = await request(app)
      .post('/api/v1/academics/calendar')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ programId: c12Id, title: 'Class 12 Pre-Board Prep', eventType: 'other', startDate: '2026-12-22' });
    expect(addCal12.status).toBe(201);

    const addCal9 = await request(app)
      .post('/api/v1/academics/calendar')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ programId: c9Id, title: 'Class 9 Event', eventType: 'other', startDate: '2026-12-22' });
    expect(addCal9.status).toBe(403);

    const addExam12 = await request(app)
      .post('/api/v1/exams')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ sessionId, programId: c12Id, cohortId: secAId, name: 'Class 12 Pre-Board', examType: 'pre_board' });
    expect(addExam12.status).toBe(201);

    const addExam9 = await request(app)
      .post('/api/v1/exams')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ sessionId, programId: c9Id, name: 'Class 9 Exam', examType: 'unit_test' });
    expect(addExam9.status).toBe(403);

    const postResult12 = await request(app)
      .post('/api/v1/academics/classwork')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ programId: c12Id, cohortId: secAId, resourceType: 'result', title: 'Class 12-A Consolidated Result' });
    expect(postResult12.status).toBe(201);

    // Section-scoped calendar & month-wise attendance summary
    const addCalSecA = await request(app)
      .post('/api/v1/academics/calendar')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ programId: c12Id, cohortId: secAId, title: 'Section A Seminar', eventType: 'other', startDate: '2026-12-23' });
    expect(addCalSecA.status).toBe(201);

    const addCalSecB = await request(app)
      .post('/api/v1/academics/calendar')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ programId: c12Id, cohortId: secBId, title: 'Section B Event', eventType: 'other', startDate: '2026-12-23' });
    expect(addCalSecB.status).toBe(403);

    const markCell = await request(app)
      .post('/api/v1/attendance/students/cell')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ studentId: stuAId, date: '2026-12-19', status: 'present' });
    expect(markCell.status).toBe(200);

    const regRes = await request(app)
      .get(`/api/v1/attendance/students/monthly-register?month=12&year=2026&programId=${c12Id}`)
      .set('Authorization', `Bearer ${ctToken}`);
    expect(regRes.status).toBe(200);
    expect(regRes.body.monthSummary.totalStudents).toBe(1);
    expect(regRes.body.monthSummary.workingDaysCount).toBeGreaterThanOrEqual(1);
    expect(regRes.body.monthSummary.averageAttendancePercentage).toBe(100);

    // Broadcast by Admin (all students) & Class Teacher (scoped to Section A)
    const adminBcast = await request(app)
      .post('/api/v1/communications/notices')
      .set('Authorization', `Bearer ${spsAdminToken}`)
      .send({ title: 'Winter Break Notice', body: 'School closed next week.', audience: 'students', priority: 'important', isPinned: true });
    expect(adminBcast.status).toBe(201);

    const ctBcast = await request(app)
      .post('/api/v1/communications/notices')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ title: '12-A Lab Schedule', body: 'Bring lab coat tomorrow.', priority: 'urgent' });
    expect(ctBcast.status).toBe(201);
    expect(ctBcast.body.item.audience).toBe('cohort');
    expect(ctBcast.body.item.target_cohort_id).toBe(secAId);

    const ctBcastForbidden = await request(app)
      .post('/api/v1/communications/notices')
      .set('Authorization', `Bearer ${ctToken}`)
      .send({ title: '9th Notice', body: 'Unauthorized', targetCohortId: secBId });
    expect(ctBcastForbidden.status).toBe(403);
  });
});
