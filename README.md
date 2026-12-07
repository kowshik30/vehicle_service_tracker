# MyGarage

MyGarage is an Android-only, offline personal vehicle maintenance diary for bikes, scooters and cars. It remembers services, maintenance tasks, fuel/charging stops, manually recorded kilometres, issues and documents. It has no account, cloud sync, expense dashboard or financial analytics. New installations contain no sample vehicles.

## Main flows

The four bottom destinations are **My Garage**, **Reminders**, **Reports** and **Settings**. The first screen shows vehicle cards, next-service status and important renewal alerts. Current odometer readings appear only inside the vehicle.

Each vehicle provides Overview, Service History, Parts History, Fuel History, Documents, Odometer History, Issues and Activity Timeline. The overview includes next-service distance/date and progress, last completed service and its actual checklist, latest fuel/charging entry, the last manually recorded reading, unresolved issues and renewals. Quick actions support complete forms and a one-tap “Filled petrol today” / charging record.

Vehicle details require only type, nickname and registration. Other fields and maintenance intervals are optional. Vehicles can be edited, archived, restored or permanently deleted. Archiving preserves history and pauses reminders. The existing Midnight Cobalt light/dark theme, Android adaptive icon and optional PIN/biometric lock remain in use.

## Maintenance and reading rules

- Only a **Completed** service explicitly selected to reset the regular maintenance schedule changes its baseline. Saving a completed service asks whether to reset it. Planned, given, collected, cancelled and non-qualifying minor repairs do not reset regular service reminders.
- The last qualifying service's recorded kilometres plus the vehicle's configured interval determine the next service distance. An explicit next-service distance/date takes precedence. Before the first qualifying service, a known initial reading/date or purchase/creation date can supply the baseline. A qualifying service without recorded kilometres does not invent a distance baseline.
- Time intervals use calendar months, clamping to the final day of a shorter month. Date and distance thresholds are evaluated together; either can make maintenance due. Defaults are 500 km upcoming, 200 km approaching, zero due and a negative remainder overdue. The two positive thresholds are configurable.
- Readings are manual, not live vehicle telemetry. Initial readings and kilometres recorded with completed services, standalone part work and fuel entries contribute linked odometer logs. Editing or deleting a source updates its log. Editing unrelated notes preserves its reading order. New readings conflicting with adjacent historical readings require an explicit correction reason.
- Each part/task action has an independent schedule. Replaced, inspected, cleaned, repaired, adjusted, lubricated and not-changed checklist states remain distinct. A matching completed task advances its own schedule; unrelated tasks stay due. Without an interval or explicit next threshold, the app retains history without inventing a maintenance estimate.
- Part histories show the latest actual replacement, elapsed time, distance used where known, warranty validity, configured schedules and all earlier maintenance actions. Intervals are owner/manual/mechanic recommendations, not a guarantee of mechanical condition or safety.
- A reading older than 14 days, or no reading, produces an outdated-estimate warning; its age threshold is configurable. Daily odometer updates are not required.

Service forms include bike/car maintenance checklists and custom tasks. Unresolved issues appear as a checklist to discuss with the mechanic. Selected issues link to the service and can optionally be marked resolved on completion. The personal service-centre directory includes contact details, mechanic, notes and previous visits.

## Local data and compatibility

Data lives in a versioned SQLite database in application support storage. Record envelopes have stable IDs and vehicle associations; service tasks are nested in their parent service. Separate persisted record kinds cover part schedules, fuel, odometer logs, issues, notifications, activity and export/backup history. Effective local dates display as DD/MM/YYYY; quantities use kilometres, litres or optional kWh for charging. Attachments are copied into private storage and can be previewed, saved or shared.

Database version 2 normalizes previous service records and seeds odometer history from their recorded service kilometres. Existing records and original attachments are preserved. Previous financial fields and standalone expense records remain available only within the local data and full backups to avoid deleting user information; they are excluded from the maintenance interface and newly generated PDF/XLSX reports.

Activity timelines combine persisted activity logs with historical source records and service checklist tasks, grouped by month/year with type and date filters. Records without a known historical date are labelled accordingly.

## Notifications

Grant Android notification permission in Settings. Pending and missed alerts remain visible in the central Reminders screen if permission is denied or notifications are turned off. Reminders are grouped into Overdue, Due Soon, Upcoming and Completed, and identify their vehicle. Maintenance completion opens the appropriate service/task form; acknowledgement, snoozing and rescheduling are available for other reminders.

Weekly odometer reminders default to **Sunday at 6 PM**. Each vehicle can override its day/time or disable the reminder; Settings provides global enablement and new-vehicle defaults. A weekly period covers the seven calendar days ending on the configured reminder day. A reading recorded in that period suppresses the reminder, and a later update satisfies an outstanding reminder. Notification actions support Update Now, Remind Me Tomorrow and Skip This Week. All active vehicles can be updated from one screen.

Distance-based service and part alerts are evaluated after local record changes and application launch/resume. Notification history prevents repeated alerts for the same schedule cycle and distance threshold. Advancing a maintenance cycle or archiving a vehicle cancels superseded distance alerts. Snoozing delays the affected reminder without resetting unrelated schedules.

Date-based service notifications default to **15, 7, 1 and 0 days** before due. Document renewals default to **30, 15, 7 and 1 days** before expiry. Both lead-day lists are configurable. Part maintenance, RC, insurance, PUC and warranties use their stored schedules/expiry dates. New policies and applicable newer renewal documents supersede older expiry alerts while preserving their history.

Monthly export reminders default to the **first at 9 AM** for the previous completed month. Opening the notification selects that period in Reports; PDF, Excel, full backup and Export All are available. Android notification buttons expose the primary PDF, Export All and tomorrow actions; the other export choices are in Reports. Successful exports are tracked by resolved period, format and all-vehicle selection. Empty months can be exported or skipped. Regeneration uses the original resolved date range.

Android scheduling uses inexact alarms and can be delayed by Doze or manufacturer battery restrictions. The plugin restores pending alarms after device restart. Schedules refresh on launch, resume and record/settings changes, and use a rolling 16-week weekly/24-month monthly horizon plus up to 200 date reminders. Reopen the app periodically to refresh future schedules. Force-stopping the app can prevent notification delivery until it is reopened. Changing a maintenance record does not establish live kilometre tracking.

## Exports and recovery

PDF reports use A4 pages with embedded fonts, headings, detail tables and page numbers. Report options cover monthly/yearly maintenance, complete services, individual parts, fuel, odometer readings, documents/insurance and upcoming maintenance. Preview, save, print and share are available. Identifying document numbers and contact details are excluded by default unless explicitly enabled; free-form notes are included as entered.

Actual `.xlsx` workbooks contain exactly these worksheets: Vehicles, Service History, Parts Replacement History, Fuel Refill History, Odometer History, Insurance, Documents, Maintenance Reminders, Vehicle Issues and Activity Timeline. Worksheets include vehicle identification, date formats, filters, frozen headers and readable column widths. There are no financial summaries. Reporting periods filter historical activity; vehicle context and current reminder schedules are retained for reference.

Full ZIP backups contain versioned structured records, settings, notification state, schedules, original attachments and SHA-256 metadata. Both v1 and v2 backups can be restored. Encrypted backups contain an AES-256-GCM encrypted inner ZIP in `encrypted.json`, with a random nonce and a key derived through PBKDF2-HMAC-SHA256 (210,000 iterations and a random salt). This is a MyGarage-restorable format; generic ZIP password dialogs do not decrypt it. Forgotten backup passwords cannot be recovered.

Restore validates schema versions, required fields, IDs, vehicle links, settings, safe archive paths, attachments and checksums, then displays a preview before confirmed replacement. Files are staged under fresh names and database replacement is transactional. Existing attachments remain available until commit. Restore replaces rather than merges records and preserves the current device's PIN/biometric credentials. Maximum backup size is 512 MB; attachment imports are limited to 50 MB.

Export history metadata is backed up, but previously generated PDF/XLSX/ZIP files are not duplicated inside backups. Regenerate missing historical reports after restoring on another device. PIN credentials are excluded from backups. Save backup copies outside the app to protect against uninstall or device loss. Reset requires typing `RESET` and deletes local records, attachments, exports, settings and the app lock.

## Development and verification

Use Flutter 3.47+ matching `pubspec.yaml` (Dart 3.13+), Android SDK 37, JDK 17 and the checked-in Gradle wrapper. Minimum Android SDK is 24. Built-in Kotlin remains enabled; Kotlin 2.3.20 is resolved alongside AGP with `apply false` in settings, and the app module does not apply the legacy Kotlin plugin. Resolve dependencies with `flutter pub get` and use `dart analyze` for static verification.

No unit tests, app build, APK assembly or emulator run were performed for this update, as requested. Runtime behavior, rendering of exported files, native permissions, alarms, biometric integration and on-device migrations remain unverified.

Device acceptance checks to perform separately:

- Open a previous installation and confirm services, attachments and historical readings remain intact without financial screens. Try a v1 backup and a v2 encrypted backup.
- Configure a service interval; verify explicit recommendations, 500/200/0/overdue states, date thresholds, missing readings and stale estimates. Complete a minor repair with “Keep schedule”, then a qualifying service with “Reset schedule”.
- Record different actions for the same part, independent part schedules and unrelated tasks. Confirm only the matching action's schedule advances.
- Record fuel/charging entries and initial/manual odometer readings. Try a lower reading with and without a correction reason, a backdated reading, a same-day reading and a source-record edit/deletion.
- Check weekly updated-period suppression, tomorrow/skip actions, notification permissions, archived vehicles, device restart, time-zone changes, monthly skip/empty exports and duplicate-threshold prevention.
- Link and resolve issues through a completed service; inspect the service-centre directory, replacement history and grouped timeline.
- Preview/share/save PDFs and all ten Excel worksheets. Check date filtering, privacy defaults, empty reports, restoring attachments, wrong backup passwords, corrupt backups and cancelled restoration.
