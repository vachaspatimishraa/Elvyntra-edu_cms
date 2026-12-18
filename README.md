# Elvyntra EDU-CMS

White-label, multi-organization **School & College CRM** powered by **Elvyntra**, built with a **Node.js + TypeScript + SQLite (WAL)** backend and a responsive **Flutter** frontend targeting **Web Browser**, **Android**, **Linux Desktop**, and **Windows** (with iOS/macOS layout support).

## Quick Rebrand (Single Config + Assets)

To deliver a custom-branded CRM for a paying school or college:

1. Edit [`brand.config.json`](./brand.config.json) (`appName`, `shortName`, `companyName`, `showPoweredBy`, `poweredByText`, `primaryColor`, `accentColor`, `bundleId`, `defaultOrgCode`).
2. Replace images inside [`branding/assets/`](./branding/assets/) (`logo.png`, `app_icon.png`, `login_banner.png`, `favicon.png`).
3. Run the sync command from the project root or `backend/`:
   ```bash
   node scripts/apply-brand.mjs
   ```
This updates Flutter constants (`frontend/lib/core/config/brand_config.g.dart`), Flutter bundled assets (`frontend/assets/branding/`), Web (`index.html`, `manifest.json`, icons), Android (`AndroidManifest.xml`, `build.gradle.kts`, mipmap icons), Linux (`CMakeLists.txt`, app metadata), Windows (`Runner.rc`, `main.cpp`, `CMakeLists.txt`), and backend branding defaults (`backend/src/config/brand.generated.json`).

## Clean Bootstrap vs Demo Data

- **Production / Clean Startup (`npm start`):** Runs migrations and provisions **only** the initial `super_admin` user if the `users` table is empty (`INITIAL_ADMIN_EMAIL` / `INITIAL_ADMIN_PASSWORD`, defaulting to `elvyntra@gmail.com` / `Admin123`). Zero demo organizations, students, or invoices are inserted.
- **Immediate Password Rotation:** Sign in, open the top-right **User Avatar** menu, click **Reset Password**, and rotate the initial password immediately.
- **Optional Demo Fixtures (Development Only):** Set `SEED_DEMO_DATA=true` or run `npm run seed` on an empty database if you want sample School/College data for testing.

## Local Development

### 1. Backend
```bash
cd backend
cp .env.example .env   # set JWT_SECRET (>= 32 chars) and local CORS_ORIGIN=*
npm install
npm run build
npm start              # or npm run dev
```
API listens on `http://localhost:4000` (`GET /api/v1/health`).

### 2. Frontend (Flutter)
```bash
cd frontend
flutter pub get
flutter run -d linux      # Linux Desktop
flutter run -d web-server # Browser
```
For a connected Android tablet (debug testing over USB):
```bash
adb reverse tcp:4000 tcp:4000
flutter run -d <device-id>
```

## Production Build & Deployment

1. **Configure Backend Environment:** Copy [`backend/.env.example`](./backend/.env.example) to `backend/.env` and set `NODE_ENV=production`, a strong `JWT_SECRET`, `TRUST_PROXY=true`, and an explicit `CORS_ORIGIN`.
2. **Configure Android Signing (if distributing APK):** Copy [`frontend/android/key.properties.example`](./frontend/android/key.properties.example) to `frontend/android/key.properties` with your private `.jks` keystore. Release APKs disable cleartext HTTP traffic automatically.
3. **Build Frontend Deliverables:**
   ```bash
   cd frontend
   # Same-origin Nginx / Docker Web deployment:
   flutter build web --release --dart-define=API_URL=/api/v1

   # Standalone clients targeting an HTTPS API domain:
   flutter build apk --release --dart-define=API_URL=https://crm.yourdomain.com/api/v1
   flutter build linux --release --dart-define=API_URL=https://crm.yourdomain.com/api/v1
   ```
4. **Deploy Server:** Use [`docker-compose.yml`](./docker-compose.yml) (`docker compose up -d --build`) or [`deploy/nginx.conf.example`](./deploy/nginx.conf.example) + [`deploy/elvyntra-educrm.service`](./deploy/elvyntra-educrm.service).
5. **Backups & Handover:** See [`docs/CUSTOMER_HANDOVER_GUIDE.md`](./docs/CUSTOMER_HANDOVER_GUIDE.md) and [`scripts/backup-db.sh`](./scripts/backup-db.sh) / [`scripts/restore-db.sh`](./scripts/restore-db.sh).
