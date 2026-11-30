# AvilonX member app (Flutter)

The native Android app for members. It uses the same accounts, data and database rules as
www.avilonx.site: everything goes through the AvilonX Supabase project.

- **My races**: welcome, Clock a pigeon, counters, Show up reminders, open races, and the
  "Update to 1.0.x" button when a newer APK is on Releases.
- **Clocking**:
  - Sticker: type the scratch code or scan it with the camera. The race comes from the sticker.
  - Eclock: Start scanning opens the "Ready to Scan" sheet. The phone's NFC reads each bird's
    tag and clocks it.
- **History**: every clocking receipt.
- **Results**: a club's public results on a day.
- **Settings**: My clubs On / Off, change password, sign out.

Club admins, staff and the Super Admin keep using the website. The app sends them there.

## Build

GitHub Actions (`.github/workflows/android.yml`) checks, tests and builds the APK on each
push that touches `mobile/`.

- On `main`, with the signing secrets set, it publishes `AvilonX.apk` on Releases.
- The application ID (`site.avilonx.app`) and signing key are the same as the old
  web-wrapper app in `android/`, so phones update in place.
- For a new APK, raise `versionCode` and `versionName` in `/android-app.json`.

Locally (Flutter 3.50):

```bash
cd mobile
flutter pub get
flutter analyze
flutter test
flutter build apk --release   # needs the Android SDK
```

Coming next: Firebase notifications (needs `android/app/google-services.json`) and the club
admin screens.
