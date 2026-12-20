# EDU-CSM — Standalone Student App

Dedicated Flutter student portal app (`Android`, `Web`, `Desktop`) paired with the **Elvyntra EDU-CMS** backend.

## Features

- **Unified Branding:** School/college-specific logo, title, and theme controlled by `super_admin`.
- **Student ID Login:** Sign in using auto-generated `<ORG_CODE><YEAR><SEQ>` ID and class common password, with prompted personal password reset.
- **Student Portal Sections:**
  - **Home:** Profile summary, password reset banner, quick access, and latest broadcasts.
  - **Homework & Notes:** Subject-filtered homework and PDF notes with direct PDF viewing and per-student personal delete/clear (does not affect classmates).
  - **Attendance:** Personal daily and summary attendance records.
  - **Fees:** Due dates, invoices, payment history, and receipts.
  - **Exams & Calendar:** Exam schedules, published results, admit cards, and academic calendar events.
  - **Notifications:** Synced broadcasts/alerts with persistent unread badge clearing, detail modal, and delete.

## Run Locally

```bash
flutter pub get
flutter run -d web-server --web-hostname localhost --web-port 8081 --dart-define=API_URL=http://localhost:4000/api/v1
```

## Build Release

```bash
# Android APK (pointing to deployed API)
flutter build apk --release --dart-define=API_URL=https://api.yourdomain.com/api/v1

# Web
flutter build web --release --dart-define=API_URL=/api/v1
```
