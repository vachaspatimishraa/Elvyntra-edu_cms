# Elvyntra EDU-CMS — Admin & Staff App

Flutter multi-platform client (`Web`, `Android`, `Linux`, `Windows`) for **Super Admins**, **Org Admins**, **Accountants**, **HR Managers**, **Admissions Counselors**, and **Teachers**.

## Key Capabilities

- Responsive drawer (mobile) and sidebar (desktop) navigation with Light/Dark themes and white-label branding.
- **Dashboard & Employee Workspace:** Role-based KPIs plus personal geofenced self-attendance (`Org Hours`, live punch zone badge, `Late` counts, yearly absent KPI, manual timeline filter, and QR ID).
- **WhatsApp & Geo (`/integrations`):** Per-branch GPS geofencing, **Operating Hours & Smart Attendance Rules** (`School 9–3` / `College 10–4` / `Batch 4–5` presets, Balanced/Strict modes, grace chips, live preview, optional cutoff tuning), and org-owned WhatsApp API config.
- **Users & Access (`/users-access`):** Granular RBAC plus Class Teacher & Subject Teacher scopes with multi-scope switching.
- **Full Campus Operations:** Leads CRM, Admissions, Academics & Calendar, Homework/PDF Notes (direct PDF opener), Results & Marks Entry, Exams & Admit Cards, Students & Docs, Fees & Receipts, Attendance (quick-mark + monthly matrix + backdated/future reason prompts), HR/Leaves/Payroll, Broadcasts, and Profile & Password (`/profile`).

## Run Locally

```bash
flutter pub get
flutter run -d web-server --web-hostname localhost --web-port 8080 --dart-define=API_URL=http://localhost:4000/api/v1
```

## Build Release

```bash
# Same-origin Web
flutter build web --release --dart-define=API_URL=/api/v1

# Android APK (pointing to deployed API)
flutter build apk --release --dart-define=API_URL=https://api.yourdomain.com/api/v1
```
