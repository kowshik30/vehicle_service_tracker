# MyGarage

An Android-only, offline personal vehicle service diary built with Flutter. There is no account, cloud sync, vehicle photo collection, or current odometer tracking. The app starts empty.

## Features

- Multiple bikes/scooters and cars; optional vehicle details beyond type, nickname and registration.
- Service timelines, itemised parts, replacement histories, historical insurance policies and claims, document vault, manual expenses and maintenance reminders.
- SQLite persistence, private PDF/image attachment copies, searchable records, date/category/vehicle filters, calculated dashboard totals, and light/dark themes.
- A4 PDF reports with embedded fonts, preview, printing and sharing; real Excel workbooks with nine worksheets, totals, rupee/date formatting, filters and frozen headers.
- Complete portable ZIP backups, optional password protection, checksums, validation and a preview before confirmed replacement restoration.
- Local date-based notifications, monthly export reminders and actions, completion status, configurable frequency and snooze, and an in-app pending reminder.
- Optional PIN and biometric lock. PIN credentials remain in Android secure storage and are excluded from backups. Screenshots/app-switcher previews are blocked by Android's secure-window flag.

## Development

Use Flutter 3.47 or newer matching `pubspec.yaml` (Dart 3.13 or newer), Android SDK 37, JDK 17 and the checked-in Gradle wrapper. Android minimum SDK is 24. AGP 9 uses built-in Kotlin (`android.builtInKotlin=true`); keep the separate legacy Kotlin Android plugin disabled. The settings plugin block declares Kotlin 2.3.20 with `apply false` alongside AGP so its shared plugin classpath uses a compiler above Flutter's required 2.2.20; AGP 9.1 otherwise defaults to 2.2.10. The app module does not apply the legacy Kotlin plugin. Resolve dependencies with `flutter pub get`; static verification is `dart analyze`.

No unit tests, emulator sessions, or APK builds were run for this implementation, as requested. Native integration, visual layouts, notification delivery, generated file rendering and device acceptance remain unverified at runtime. The unused Flutter counter test was removed.

## Data and accounting

Records live in a versioned SQLite database in application support storage; attachments are copied into its private `attachments` directory. Stored monetary values are integer paise. Dates use local calendar dates and display as DD/MM/YYYY.

A service total is labour + itemised parts + other parts charges + additional charges + tax − discount. The “other spare parts charges” field excludes items already entered in the itemised list. Service-linked parts appear in replacement history but contribute to expenses through the service invoice only. Standalone replacements and insurance premiums contribute separately. Manual expense entries are additional expenses; do not re-enter a service invoice manually.

## Reports and recovery

PDF and XLSX files are readable reports, not restorable backups. Period boundaries include the selected start and end dates. Vehicles and service centre context and upcoming reminders remain visible alongside period-filtered activity. Export history records the resolved period so regeneration does not drift to another month. Successful file generation precedes success history updates.

A complete backup contains `records.json`, original attachments, and `metadata.json` with SHA-256 checksums and schema version. It includes export history metadata but not previously generated report/backup files. After restoring on another device, regenerate historical reports whose files are unavailable.

Encrypted backups are ZIP containers holding `encrypted.json`: an AES-256-GCM encrypted inner ZIP with a random nonce and a key derived through PBKDF2-HMAC-SHA256 (210,000 iterations, random salt). This is the MyGarage backup format; a generic ZIP password prompt cannot decrypt it. Restore through MyGarage and keep the password safe. Passwords cannot be recovered.

Restore rejects unsupported versions, invalid records, duplicate IDs, unsafe paths, broken vehicle references, missing attachments and checksum failures before changing live data. Attachments are staged under fresh names; the database replacement is transactional. Existing files are removed only after commit. Restore replaces data rather than merging it, preserves the current device's app lock, and rebuilds notification schedules. Backups are limited to 512 MB; individual attachment imports are limited to 50 MB. Save backups outside the app to protect against uninstall or device loss.

## Notifications

Enable notification permission in Settings. Date reminders are scheduled seven days before, one day before, and on the due date at 9 AM where still in the future. The default export reminder is the first of each month at 9 AM for the previous completed month. Dates beyond a month's length use its final day. Frequency is anchored to the installation month. A completed export for all vehicles suppresses its matching period/format; “All” requires PDF, Excel and a backup. Skip and snooze are stored locally.

Scheduling uses Android inexact alarms, so delivery can be delayed by Doze, battery restrictions or manufacturer policies. The plugin restores scheduled alarms after restart; schedules refresh on application launch, resume and record/settings changes. The app maintains a rolling 24-month export schedule and up to 200 maintenance reminders. Open the app periodically to refresh future schedules. Android force-stop can prevent delivery until the app is opened again. Pending monthly export reminders remain on Home when notifications are denied.

## Device acceptance checklist (not executed)

- Add multiple vehicles and every record type; relaunch and verify persistence, searches, filters, edits and confirmed deletions.
- Create a service with two priced parts, labour, tax and discount. Verify its total and ensure parts appear in history while expense accounting counts the invoice once. Edit and delete the source and check totals again.
- Import PDF/images, delete the original picked files, and verify private copies preview, save and share correctly.
- Export empty and populated monthly/yearly/custom reports for one/all vehicles. Check A4 pagination, rupee glyphs, individual part prices, sensitive-number toggles and all nine Excel worksheets, formulas, filters and frozen headers in a spreadsheet viewer.
- Create plain and encrypted backups. Verify restore preview, cancellation, replacement, attachments and settings. Verify wrong passwords, corrupt archives and invalid references leave existing records intact.
- Grant/deny notification permission; verify restart recovery, changed time zones, monthly actions, end-of-month dates, snooze, completion, skipped empty months and the Home fallback.
- Enable PIN/biometrics, check incorrect-PIN throttling, lock now and background locking, then restore a backup and verify device credentials remain unchanged.
