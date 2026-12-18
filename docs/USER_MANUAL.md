# Elvyntra EDU-CMS — User Manual

Welcome to **Elvyntra EDU-CMS**, a multi-tenant, white-label School & College Campus Management System available on **Windows (`.exe`)**, **Android (`.apk`)**, and **Web**.

---

## 1. Getting Started & Signing In

1. Open **Elvyntra EDU-CMS** on your Windows PC, Android tablet/phone, or browser.
2. Enter your **Email** and **Password** and click **Sign In**.
3. Use the **Theme Toggle** button (top-right sun/moon icon) at any time to switch between:
   - **Light Mode**: Off-White (`#F8FAFC`) with Carbon Black (`#111827`) & Signal Lime (`#A3E635`)
   - **Dark Mode**: Carbon Black (`#111827`) & Cyber Slate (`#1E293B`) with White & Signal Lime (`#A3E635`)

### Forgot Password (6-Digit Email OTP)
1. On the Sign In screen, click **Forgot Password?**.
2. Enter your registered email address and click **Send OTP**.
3. Check your email inbox for the **6-digit verification code** (valid for 10 minutes; 150-second cooldown between resends).
4. Enter the 6-digit OTP and your new password (minimum 6 characters), then submit to reset your password.

### Change Password (While Signed In)
1. Click your **Avatar** (initials badge in the top-right corner).
2. Select **Reset Password**, enter your current password and new password, and save.

---

## 2. Organizations & White-Label Branding (`super_admin`)

Platform administrators (`super_admin`) manage customer institutions under **Org & Branding**:

- **Create Organization**: Click **New School / College** to set up a new institution with:
  - Official Institution Name, White-Label CRM Display Name, Short Name, and Code
  - **Institution Mode**: `School` (Classes/Sections) or `College` (Courses/Semesters)
  - Custom Primary Color (`#RRGGBB`), PDF Receipt/Payslip Footer, and `"Powered by elvyntra"` attribution toggle
  - Custom Institution Logo upload
- **Switch Organization**: Use the top-right organization dropdown (or **Switch** button in the Organizations tab) to manage any school or college.
- **Suspend / Activate**: Temporarily block or restore all staff logins for an organization.
- **Delete Organization**: Click the **Delete** icon on any organization card in **Org & Branding → Organizations** to permanently remove an organization.
- **Branches & Academic Sessions**: Add multiple campuses/branches and manage active academic sessions (e.g., `2026-2027`).

---

## 3. Users & Access Control (RBAC)

Organization Admins (`org_admin`) and Super Admins manage staff accounts under **Users & Access**:

- **Role Presets**: `org_admin`, `accountant`, `hr_manager`, `teacher`, `admissions_counselor`, `staff`.
- **Custom Module & Permission Access**: Enable/disable specific modules (`Leads`, `Admissions`, `Academics`, `Students`, `Fees`, `HR`) and fine-grained permissions (view vs. manage/collect/verify/approve) per user.
- **Account Actions**: Filter users by role/status/search, reset a staff member's password, suspend/reactivate accounts, or delete staff accounts.

---

## 4. Module-by-Module Guide

### Dashboard
- Displays real-time KPIs tailored to your role permissions: student/employee counts, today's attendance, fee collection summary, admission funnel, and quick actions.

### Leads CRM & Admissions
- **Leads CRM**: Capture prospective inquiries, track follow-up status (`new`, `contacted`, `counseling_scheduled`, `lost`), and promote qualified leads into formal admission applications.
- **Admissions**: Manage full student applications (guardian details, previous institution, target program/cohort) and **Convert** approved applicants directly into enrolled students.

### Academics & Exams
- **Academics**: Configure Programs/Classes, Cohorts/Sections, Subjects, and Class Timetables.
- **Exams & Admit Cards**: Create exam schedules, enter/publish student marks, and generate/print Admit Cards.

### Students & Docs
- Maintain complete student profiles (academic year, semester/class, guardian info).
- Upload, view, and **verify** student documents (PDF, PNG, JPG, WEBP, DOC/DOCX).

### Fees & Receipts
- **Fee Structures**: Define fee components per program/session.
- **Invoices & Payments**: Generate student invoices, apply valid discounts, record full or partial payments, and send fee reminders.
- **PDF Receipts**: Generate and download formatted official PDF fee receipts.

### Employees, Attendance, Leaves & Payroll
- **Employees & Docs**: Maintain teaching and non-teaching staff profiles, bank details, and verified HR documents.
- **Attendance**: Mark and review daily student attendance and employee attendance (including regularization/adjustments).
- **Leaves & Payroll**: Apply for and approve/reject staff leaves, configure salary structures, run monthly payroll, and generate PDF payslips.

---

## 5. Support & Troubleshooting

- **Cannot Sign In**: Verify your email/password, check if your organization is active (not suspended), or use **Forgot Password?** to reset via 6-digit email OTP.
- **First Request Delay (Cloud Free Tier)**: If hosted on Render's free tier, allow 30–60 seconds on the first request after inactivity for the server to wake up.
- **Support**: Contact your platform administrator or `support@elvyntra.com`.
