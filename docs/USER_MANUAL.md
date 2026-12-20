# Elvyntra EDU-CMS — User Manual

Welcome to **Elvyntra EDU-CMS**, a multi-tenant, white-label School & College Campus Management System with:
- **Admin & Staff App** (`frontend/` — Web, Android, Windows, Linux)
- **Standalone Student App — EDU-CSM** (`student_app/` — Android, Web, Desktop)

---

## 1. Getting Started & Signing In

### Admin & Staff App
1. Open **Elvyntra EDU-CMS** on your browser, Android device, or desktop.
2. Enter your **Email** and **Password** and click **Sign In**.
3. Use the navigation drawer (mobile) or sidebar (desktop) to move between modules and trigger **Broadcasts**.
4. Use the **Theme Toggle** (sun/moon icon) at any time to switch between Light and Dark modes (Signal Lime accent on neutral surfaces).

### Forgot Password (6-Digit Email OTP)
1. Click **Forgot Password?** on the Sign In screen.
2. Enter your registered email address and click **Send OTP**.
3. Enter the **6-digit verification code** (valid for 10 minutes; 150-second resend cooldown) and your new password.

### Profile & Password Screen (While Signed In)
1. Open your **Avatar / Profile** menu to launch the full-screen **Profile & Password** view (`/profile`).
2. Review your account/role details and update your password securely.

### Student App (`EDU-CSM`)
1. Open **EDU-CSM** (standalone student app).
2. Log in with your auto-generated **Student ID** (format: `<ORG_CODE><YEAR><SEQ>`, e.g., `lps20260001`) and the initial **class common password** provided by your school/college.
3. On first login, use **Reset Personal Password** from the banner or profile screen to set your own private password.
4. Access **Home**, **Homework & Notes** (with direct PDF viewing and personal per-student item delete/clear), **Attendance**, **Fees**, **Exams & Admit Cards**, and **Notifications** (persistent read badge clearing, detail popup, and delete).

---

## 2. Organizations & White-Label Branding (`super_admin`)

Under **Org & Branding** (`/organizations`), platform administrators manage customer institutions:

- **Create / Edit Organization:** Set official name, CRM display name, short code, **Institution Mode** (`school`, `college`, or `both`), primary color (`#RRGGBB`), PDF footer, `"Powered by elvyntra"` toggle, and custom logo upload.
- **Student App Branding:** Manage unified **EDU-CSM** student app logo, title, and theme settings per organization.
- **Switch / Suspend / Delete:** Switch active tenant from the header dropdown, suspend/reactivate all logins, or permanently delete an organization (with confirmation).
- **Branches & Academic Sessions:** Manage multiple campuses/branches and active academic sessions.

---

## 3. Users, Roles & Scoped Teacher Permissions

Under **Users & Access** (`/users-access`), **Org Admins** and **Super Admins** manage staff accounts:

- **Role Presets:** `org_admin`, `accountant`, `hr_manager`, `teacher`, `admissions_counselor`, `staff`.
- **Module & Action Permissions:** Toggle access per module (`Leads`, `Admissions`, `Academics`, `Students`, `Fees`, `HR`, `Attendance`).
- **Class Teacher & Subject Teacher Scopes:**
  - Assign a teacher to specific **Classes / Sections** (Class Teacher scope) so they only view/manage students and attendance for their assigned class/section.
  - Assign **Subject Teacher** scopes so teachers can upload homework/PDF notes strictly to the classes, sections, and subjects they teach.
  - Teachers with multiple assignments can switch their active scope from the drawer.

---

## 4. Geofencing, Operating Hours & Smart Attendance Rules

Accessible to **Org Admin** and **Super Admin** under **WhatsApp & Geo** (`/integrations`) → **Geofence & Operating Hours** per branch:

1. **Campus GPS Geofencing:** Toggle enforcement, enter campus latitude/longitude (or tap **Use Current GPS**), and set allowed radius in meters (e.g., `150m`).
2. **Organization Operating Hours:** Toggle **Enforce Organization Operating Hours & Attendance Rules** and pick:
   - **Quick Presets:** **School (9–3)** (`09:00–15:00`), **College (10–4)** (`10:00–16:00`), or **Batch (4–5)** (`16:00–17:00`).
   - **Custom Start / End Time:** Automatically scales windows for both full-day shifts and short shifts (`< 180 min`).
   - **Policy Mode:**
     - **Balanced:** Early → **Present (On Time)** → **Late** → **Half Day** → **Blocked**.
     - **Strict Gate:** Early → **Present (On Time)** → **Late** → **Blocked**.
   - **Grace Period Chips:** `0m (Exact)`, `5m`, `10m`, or `15m`.
   - **Live Rule Preview:** Plain-English summary of every check-in/out band before saving.
   - **Fine-Tune Cutoffs (Optional):** Collapsible overrides for early check-in minutes, late cutoff, check-out close, and half-day windows (with reset-to-auto buttons).
3. **Server-Side Timezone Accuracy:** Punch timestamps are evaluated against the employee's device timezone offset (`tzOffsetMinutes`), preventing UTC mismatches on cloud servers.
4. **Duplicate Punch Protection:** Retrying check-in does not overwrite an already recorded punch status.

---

## 5. Module-by-Module Guide

### Dashboard & Employee Workspace
- **Admin/Staff Dashboard:** Role-tailored KPIs, quick actions, and upcoming events.
- **Employee Personal Attendance Card:**
  - Displays **Org Hours**, policy mode, rule cutoffs, and a **live punch-zone badge** (`Now: PRESENT`, `Now: LATE`, `Now: HALF DAY`, `Check-In Closed`, `Check-Out: OPEN`).
  - Live GPS verification status banner before punching **GPS Check In / Check Out**.
  - Personal-only summary KPIs: **This Month Present / Absent / Late**, **Yearly Absent & Attendance %**, and a **Manual Timeline Filter** (presets: *This Month*, *Mar–Dec*, *This Year*, *Last 3M*, or custom dates) showing absent dates and `Late` counts.
  - Quick actions for **My QR ID**, **Upload Notes / PDF**, and **Broadcast**.

### Leads CRM & Admissions
- Capture prospective inquiries, track follow-up stages, promote leads to admissions applications, and convert approved applicants into enrolled students.

### Academics, Calendar, Homework & Notes
- Configure **Programs/Classes**, **Cohorts/Sections**, **Subjects**, and **Timetables**.
- Manage the **Academic Calendar** (holidays, PT1/PT2/PT3, half-yearly/annual exams, events).
- Upload **Homework & PDF Notes** scoped to a specific class, section, and subject (opens directly via native PDF viewer or web blob tab).

### Exams, Marks Entry & Admit Cards
- Schedule exams, record/publish subject marks using the redesigned **Results & Marks Entry** tab, and generate/print **Admit Cards**.

### Students & Documents
- Maintain student profiles, auto-generated school-code IDs, class common password resets, guardian info, and verified document uploads (PDF, PNG, JPG, WEBP, DOC/DOCX).

### Attendance (`/attendance`)
- **Student Quick-Mark & Monthly Register:** Mark today's attendance rapidly or edit the full month matrix (dates 1–31 with weekday headers).
- **Backdated / Future Attendance Safety:** Marking past or future dates requires confirmation and a recorded reason.
- **Employee Attendance:** Review daily self-check-ins, GPS distances, `late` / `half_day` statuses, and adjustments.

### Fees, Receipts, Leaves & Payroll
- Configure session-based fee structures, apply discounts, record full/partial payments, send reminders, and generate official PDF fee receipts.
- Manage employee profiles, HR document verification, leave requests/approvals, salary structures, monthly payroll runs, and PDF payslips.

### Broadcasts & Synced Notifications
- Send targeted announcements (All, Employees, Students, or specific Class/Section) from the **Broadcast** action in the drawer/sidebar or dashboard.
- Viewing the notification bell clears the unread badge persistently; clicking a notice opens full details with an option to delete.

---

## 6. Support & Troubleshooting

- **Check-In Blocked (`OUTSIDE_TIME_WINDOW`):** Check the **Org Hours** and live punch-zone badge on your dashboard, or ask your Org Admin to review **WhatsApp & Geo → Geofence & Operating Hours**.
- **GPS Outside Radius / Denied:** Ensure device Location Services are enabled and app location permission is allowed, then tap **Verify GPS**.
- **First Request Delay (Render Free Tier):** Allow 30–60 seconds on the first request after inactivity for the server to wake up.
- **Support:** Contact your platform administrator or `support@elvyntra.com`.
