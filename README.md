# Elvyntra EDU-CMS

White-label, multi-organization **School & College Campus Management System** powered by **Elvyntra**. It ships as a **Node.js + TypeScript + PostgreSQL (production) / PGlite (local dev)** backend paired with two responsive **Flutter** apps:

- **`frontend/` — Admin & Staff App (`Elvyntra EDU-CMS`):** Full multi-tenant platform targeting **Web**, **Android**, **Linux**, and **Windows** (with iOS/macOS layout support).
- **`student_app/` — Standalone Student App (`EDU-CSM`):** Dedicated student portal app with class-ID login, homework/notes, attendance, fees, timetable, exams, admit cards, academic calendar, and synced notifications.

---

## Key Features (Latest)

- **Multi-Tenant & White-Label Branding:** Per-organization name, short code, primary/accent colors, logo upload, receipt footer, school/college terminology mode, and `EDU-CSM` student app branding managed by `super_admin`.
- **Role & Class/Section-Scoped Permissions (RBAC):** Staff presets (`super_admin`, `org_admin`, `accountant`, `hr_manager`, `teacher`, `admissions_counselor`, `staff`), module/action permissions, and **Class Teacher vs. Subject Teacher** scopes restricted to assigned classes, sections, and subjects.
- **Geofenced Self-Attendance & Organization Operating Hours:**
  - Branch-level GPS radius geofencing with device timezone offset alignment (`tzOffsetMinutes`).
  - Admin-configurable **Operating Start → End Time** with 1-tap presets (**School 9–3**, **College 10–4**, **Batch 4–5**).
  - **Balanced** (Early → Present → Late → Half Day → Blocked) and **Strict Gate** (Early → Present → Late → Blocked) modes, grace chips (`0/5/10/15m`), short-shift auto-scaling (`< 180 min`), optional cutoff fine-tuning, and live plain-English rule preview.
  - Server-enforced punch validation returning distinct `present` / `late` / `half_day` statuses, duplicate-punch safeguard, and separate `Late` counts across monthly, yearly, and custom timeline summaries.
  - Live punch-zone indicator (`Now: PRESENT`, `Now: LATE`, `Now: HALF DAY`, `Check-In Closed`, `Check-Out: OPEN`) on the employee dashboard card.
- **Student Attendance Register & Personal Employee Dashboard:** Fast quick-mark daily register, monthly matrix view with backdated/advance reason confirmation, and an employee-only dashboard showing personal monthly/yearly absence counts and custom timeline filters.
- **Academics, Homework, Notes & Exams:** Programs/classes, sections/cohorts, subjects, timetables, academic calendar, PDF homework/notes upload with per-student delete, direct PDF viewer (`open_filex` / web blob), exam schedules, results & marks entry, and printable admit cards.
- **Fees, Receipts, Admissions & Payroll:** Leads CRM, admissions pipeline, student/employee document verification, fee structures, partial/full payments, PDF receipts, leave approvals, salary structures, monthly payroll runs, and PDF payslips.
- **Broadcasts, Notifications & Integrations:** Targeted broadcasts from the drawer/sidebar, synced notification feed with persistent badge clear, detail modal & delete, per-organization WhatsApp API settings, and SMTP 6-digit email OTP password recovery.

---

## Repository Structure

| Path | Description |
| --- | --- |
| `backend/` | Express + TypeScript REST API (`/api/v1`), PostgreSQL / PGlite DB, migrations, JWT RBAC, PDFKit |
| `frontend/` | Admin, HR, Accountant, Teacher & Super Admin Flutter app |
| `student_app/` | Standalone `EDU-CSM` Student Flutter app |
| `branding/` | Source brand config assets and brand kit |
| `deploy/` | Nginx and systemd production deployment templates |
| `scripts/` | `apply-brand.mjs`, `backup-db.sh`, `restore-db.sh` |
| `docs/` | [User Manual](./docs/USER_MANUAL.md) and [Customer Handover Guide](./docs/CUSTOMER_HANDOVER_GUIDE.md) |

---

## Quick Rebrand (Single Config + Assets)

To deliver a custom-branded CRM for a paying school or college:

1. Edit [`brand.config.json`](./brand.config.json) (`appName`, `shortName`, `companyName`, `showPoweredBy`, `poweredByText`, `primaryColor`, `accentColor`, `bundleId`, `defaultOrgCode`).
2. Replace images inside [`branding/assets/`](./branding/assets/) (`logo.png`, `app_icon.png`, `login_banner.png`, `favicon.png`).
3. Run from the project root (or `npm run brand:sync` inside `backend/`):
   ```bash
   node scripts/apply-brand.mjs
   ```

This updates Flutter constants (`frontend/lib/core/config/brand_config.g.dart`), bundled assets (`frontend/assets/branding/`), Web (`index.html`, `manifest.json`, icons), Android (`AndroidManifest.xml`, `build.gradle.kts`, mipmap icons), Linux/Windows runner metadata, and backend branding defaults (`backend/src/config/brand.generated.json`).

---

## Clean Bootstrap vs Demo Data

- **Production / Clean Startup (`npm start`):** Runs migrations and provisions **only** the initial `super_admin` user if the `users` table is empty (`INITIAL_ADMIN_EMAIL` / `INITIAL_ADMIN_PASSWORD`, defaulting to `elvyntra@gmail.com` / `Admin123`). Zero demo organizations, students, or invoices are inserted.
- **Immediate Password Rotation:** Sign in, open **Profile & Password** (avatar menu), and rotate the initial password immediately.
- **Optional Demo Fixtures (Development Only):** Set `SEED_DEMO_DATA=true` or run `npm run seed` on an empty database to load sample School/College data.

---

## Local Development

### 1. Backend API
```bash
cd backend
npm install
npm run dev   # starts on http://localhost:4000 using embedded PGlite (./storage/pgdata)
```
For PostgreSQL locally, copy [`backend/.env.example`](./backend/.env.example) to `backend/.env` and set `DATABASE_URL` and `JWT_SECRET`.

Health check: `GET http://localhost:4000/api/v1/health`

### 2. Admin & Staff App (`frontend/`)
```bash
cd frontend
flutter pub get
flutter run -d web-server --web-hostname localhost --web-port 8080 --dart-define=API_URL=http://localhost:4000/api/v1
# or Linux desktop: flutter run -d linux
```

### 3. Student App (`student_app/`)
```bash
cd student_app
flutter pub get
flutter run -d web-server --web-hostname localhost --web-port 8081 --dart-define=API_URL=http://localhost:4000/api/v1
```

### Android Debug Over USB
```bash
adb reverse tcp:4000 tcp:4000
flutter run -d <device-id>
```

---

## Production Build & Deployment

1. **Backend Environment:** Set `NODE_ENV=production`, a strong `JWT_SECRET` (>= 32 chars), `DATABASE_URL` (PostgreSQL), `DB_SSL=true` (if managed cloud PG), `TRUST_PROXY=true`, and an explicit `CORS_ORIGIN`. See [`backend/.env.example`](./backend/.env.example) and [`render.yaml`](./render.yaml).
2. **Android Signing:** Copy `frontend/android/key.properties.example` to `frontend/android/key.properties` with your release `.jks` keystore.
3. **Build Deliverables:**
   ```bash
   # Admin & Staff Web (same-origin Nginx/Docker)
   cd frontend
   flutter build web --release --dart-define=API_URL=/api/v1

   # Admin & Staff APK / Linux (HTTPS API)
   flutter build apk --release --dart-define=API_URL=https://crm.yourdomain.com/api/v1
   flutter build linux --release --dart-define=API_URL=https://crm.yourdomain.com/api/v1

   # Student App (EDU-CSM) APK / Web
   cd ../student_app
   flutter build apk --release --dart-define=API_URL=https://crm.yourdomain.com/api/v1
   flutter build web --release --dart-define=API_URL=/api/v1
   ```
4. **Deploy:** Use [`render.yaml`](./render.yaml) (Render Web Service), [`docker-compose.yml`](./docker-compose.yml), or [`deploy/nginx.conf.example`](./deploy/nginx.conf.example) + [`deploy/elvyntra-educrm.service`](./deploy/elvyntra-educrm.service).
5. **Backups & Handover:** See [`docs/CUSTOMER_HANDOVER_GUIDE.md`](./docs/CUSTOMER_HANDOVER_GUIDE.md), [`scripts/backup-db.sh`](./scripts/backup-db.sh), and [`scripts/restore-db.sh`](./scripts/restore-db.sh).

---

## Documentation

- [User Manual](./docs/USER_MANUAL.md)
- [Customer Production Handover Guide](./docs/CUSTOMER_HANDOVER_GUIDE.md)
- [Admin / Staff App README](./frontend/README.md)
- [Student App (`EDU-CSM`) README](./student_app/README.md)
