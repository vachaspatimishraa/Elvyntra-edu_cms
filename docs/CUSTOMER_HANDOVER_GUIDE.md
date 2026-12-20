# Customer Production Handover & Operations Guide

## 1. Pre-Go-Live Security & Environment Checklist

Before handing over credentials to a customer institution, verify every item below:

- [ ] **Strong Secrets:** Production environment has `NODE_ENV=production` and a random `JWT_SECRET` (>= 32 characters, e.g. `openssl rand -hex 32`).
- [ ] **PostgreSQL Database:** `DATABASE_URL` points to a managed PostgreSQL instance (`DB_SSL=true` on cloud hosts like Neon/Render/RDS). Local dev defaults to embedded **PGlite** at `backend/storage/pgdata`.
- [ ] **HTTPS / TLS Proxy:** Terminate HTTPS via [`deploy/nginx.conf.example`](../deploy/nginx.conf.example) or managed platform TLS (e.g., Render) and set `TRUST_PROXY=true`.
- [ ] **Strict CORS:** Set `CORS_ORIGIN=https://crm.yourdomain.com` (never `*`) in production.
- [ ] **SMTP OTP Recovery:** Configure `SMTP_HOST`, `SMTP_PORT`, `SMTP_SECURE`, `SMTP_USER`, `SMTP_PASS`, and `SMTP_FROM` so **Forgot Password (6-digit OTP)** emails deliver properly.
- [ ] **Web & App API URLs:** Build Web with `--dart-define=API_URL=/api/v1` (same-origin Nginx/Docker) or point Desktop/Mobile builds (`frontend` and `student_app`) to `https://api.yourdomain.com/api/v1`.
- [ ] **Android Release Signing:** Copy `frontend/android/key.properties.example` to `frontend/android/key.properties`, point to your release `.jks` keystore, and verify release builds disable cleartext HTTP traffic. Repeat for `student_app` if distributing a signed student APK.
- [ ] **Clean Database:** Confirm the production PostgreSQL database contains no test organizations or sample users before handover.
- [ ] **Password Rotation:** Log in as the provisioned `super_admin` (`elvyntra@gmail.com` or `INITIAL_ADMIN_EMAIL`) and immediately change the initial password from **Avatar → Profile & Password**.

---

## 2. Deployment Options

### Option A — Render Cloud (`render.yaml`)
1. Connect the repository (`https://github.com/vachaspatimishraa/Elvyntra-edu_cms`) to Render using [`render.yaml`](../render.yaml).
2. The blueprint configures:
   - `rootDir: backend`
   - `buildCommand: npm ci --include=dev && npm run build`
   - `startCommand: npm run migrate && npm start`
   - `healthCheckPath: /api/v1/health`
3. Populate secret env vars in the Render dashboard: `DATABASE_URL`, `CORS_ORIGIN`, `SMTP_USER`, `SMTP_PASS`, `SMTP_FROM` (`JWT_SECRET` auto-generates).
4. Point both Flutter apps (`frontend/` and `student_app/`) to `https://<your-render-service>.onrender.com/api/v1`.

### Option B — Docker Compose (API + Web)
```bash
# 1. Prepare backend/.env from backend/.env.example (set DATABASE_URL or PGLITE_DIR)
# 2. Build Flutter Web with same-origin /api/v1
cd frontend && flutter build web --release --dart-define=API_URL=/api/v1 && cd ..

# 3. Start backend + Nginx web proxy
docker compose up -d --build
curl -fsS http://127.0.0.1:8080/api/v1/health
```
Place a TLS reverse proxy (Nginx/Caddy/Cloudflare) in front of port `8080` so all customer traffic uses HTTPS.

### Option C — Ubuntu / Linux Server (systemd + Nginx)
1. Clone repository to `/opt/elvyntra-educrm`.
2. Build backend (`cd /opt/elvyntra-educrm/backend && npm ci --include=dev && npm run build`) and frontend Web (`flutter build web --release --dart-define=API_URL=/api/v1`).
3. Copy `frontend/build/web/*` to `/var/www/elvyntra-educrm/`.
4. Configure `/etc/nginx/sites-available/elvyntra-educrm` using [`deploy/nginx.conf.example`](../deploy/nginx.conf.example).
5. Install [`deploy/elvyntra-educrm.service`](../deploy/elvyntra-educrm.service) to `/etc/systemd/system/`, ensure `www-data` owns `/opt/elvyntra-educrm/backend/storage`, and enable:
   ```bash
   sudo systemctl daemon-reload
   sudo systemctl enable --now elvyntra-educrm
   ```

---

## 3. Customer Onboarding Walkthrough (Day 1)

1. **Super Admin Login & Password Reset:**
   - Sign in with the provisioned `super_admin` credentials and rotate the password via **Profile & Password**.
2. **Create Institution (`Org & Branding`):**
   - Enter institution name, short code (used for student IDs like `lps20260001`), white-label CRM title, and Institution Mode (`school`, `college`, or `both`).
   - Upload the institution logo, configure receipt footer text, primary color, **EDU-CSM** student app branding, branches, and active academic session.
3. **Configure Geofence, Operating Hours & WhatsApp (`WhatsApp & Geo`):**
   - Set each branch's campus GPS coordinates and allowed radius.
   - Enable **Operating Hours & Smart Attendance Rules** using a preset (**School 9–3**, **College 10–4**, **Batch 4–5**) or custom times, choose **Balanced** or **Strict Gate**, set grace period, and verify the live rule preview.
   - Add the institution's own WhatsApp Business API credentials (if used).
4. **Create Staff Accounts & Teaching Scopes (`Users & Access`):**
   - Create an **Org Admin** account for the school/college principal or administrator.
   - Add **Accountant**, **HR Manager**, **Teacher / Faculty**, and **Admissions Counselor** accounts.
   - Assign **Class Teacher** or **Subject Teacher** scopes for restricted class/section/subject access.
5. **Configure Academics, Students, Fees & Payroll:**
   - Add Programs/Classes, Cohorts/Sections, Subjects, Timetables, Academic Calendar events, Fee Structures, and Leave Types / Salary Structures.
   - Set each class's initial **common password** for `EDU-CSM` student login; instruct students to reset it on first sign-in.

---

## 4. Automated Backup & Recovery

[`scripts/backup-db.sh`](../scripts/backup-db.sh) and [`scripts/restore-db.sh`](../scripts/restore-db.sh) automatically support both **PostgreSQL** (`DATABASE_URL` + `pg_dump` / `pg_restore`) and embedded **PGlite** (`backend/storage/pgdata`).

### Take a Backup
```bash
# PostgreSQL production backup:
DATABASE_URL="postgresql://user:pass@host:5432/edu_crm" ./scripts/backup-db.sh

# Local PGlite backup:
./scripts/backup-db.sh
```
The script saves a database dump (`edu_crm.dump` or `pgdata/`) plus `uploads/`, writes a `.sha256` checksum under `backups/`, and prunes archives older than `KEEP_DAYS` (default `14`).

Example daily cron (`02:00 UTC`):
```cron
0 2 * * * DATABASE_URL="..." /opt/elvyntra-educrm/scripts/backup-db.sh >> /var/log/educrm-backup.log 2>&1
```

### Restore from Backup
```bash
sudo systemctl stop elvyntra-educrm   # or docker compose stop api
DATABASE_URL="postgresql://..." ./scripts/restore-db.sh backups/educrm-pg-backup-YYYYMMDDTHHMMSSZ.tar.gz --yes
sudo systemctl start elvyntra-educrm  # or docker compose start api
```
