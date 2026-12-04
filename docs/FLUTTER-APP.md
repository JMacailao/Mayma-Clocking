# AvilonX Android app (Flutter)

The AvilonX Android app is a native Flutter app in [`flutter-app/`](../flutter-app). One app for
**members**, **club administrators** and **staff**: after sign-in it shows the screens for the
account's role. The **Super Admin works only on the website**. When the Super Admin signs in to
the app, the app signs them out at once, before it loads any data, and shows a button that opens
www.avilonx.site.

Members, admins and staff can turn on **Sign in with fingerprint or face**. They are offered it
after a normal sign-in, or can use the switch in Settings or More. The username and password
are kept in the phone's encrypted storage (Android Keystore) and opened only after the
fingerprint or face matches. If the password is changed, fingerprint sign-in turns itself off
until it is turned on again.

The app uses the same accounts, data and database rules as the website. Everything goes
through the AvilonX Supabase project, through the same tables and functions (RPCs), so no
SQL is needed for the app.

## What is in the app

| Screen | What it does |
| --- | --- |
| Sign in | Member username and password. One device per account, when the club uses it. |
| My races | Welcome, **Clock a pigeon**, counters, Show up reminders, open races and the **Update** button. |
| Clocking → Sticker | Type the scratch code or scan it with the camera. The race comes from the sticker (`submit_member_sticker_clock`). |
| Clocking → Eclock | **Start scanning** opens the *Ready to Scan* sheet. The phone's NFC reads each bird's tag (`submit_member_nfc_clock`). The sheet then shows *Scan Complete* or *Not clocked*, with **Scan next** / **Done**. |
| History | Every clocking receipt (Verified / Provisional, Sticker / Eclock). |
| Results | A club's public results on a chosen day (`public_race_results`). |
| Settings | My clubs (Racing / No race now, automatic), change password, open the website, sign out. |

Times are shown in Philippine time (UTC+8), the same as the website.

## One sticker, many clubs (1.1.2)

A member in several clubs can have the **same sticker** entered in each club's race.
One scan of the scratch code clocks **every** open race with that sticker at the
**same arrival time**; the receipt shows one section per club (✓ clocked, – already
clocked, ✗ not clocked and why). Each club gets its own clocking, notification and
Clock log line. A sticker that was clocked cannot be entered in a new race. Clubs are
*Racing* while they have the member's bird in a race that is not closed (no switch).
Apps 1.1.1 and older still clock every club; their receipt shows the first one.
Details: `sticker-many-clubs.sql` and `docs/superpowers/specs/2026-12-04-one-sticker-many-clubs-design.md`.

## Club screens (administrators and staff)

| Screen | What it does |
| --- | --- |
| Race day | Pick an open race. Shows the release and flying time, birds clocked of entered, and the live arrivals, fastest first, refreshing every 20 seconds. |
| Clocking | Clock a pigeon for a member (`admin_record_clock`, server time, provisional). Use **NFC** with the Ready to Scan sheet, or type or scan the **sticker** or **ring** number. |
| More | Race results, fingerprint sign-in, open the website (entries, imports, printing, billing, settings), sign out. |

A closed club account shows the lock screen, as on the website. Members can still clock.

## Folder layout

```
flutter-app/
  pubspec.yaml               packages and assets
  assets/images/             pigeon photos, logo, app icon
  lib/
    main.dart                start-up, sign-in gate, one device per account
    config.dart              Supabase URL and publishable key (public), website address
    api.dart                 every Supabase call the app makes
    format.dart              PH time, flight time, speed, km, NFC tag IDs
    theme.dart               blue / orange colours and the Material theme
    update.dart              "Update available" from GitHub Releases
    widgets/common.dart      blue header with pigeon, orange button, notes, cards
    screens/                 login, shell (bottom bar), dashboard, clock, history, results, settings
  android/                   Android project (app ID site.avilonx.app)
  test/widget_test.dart      unit tests and Ready to Scan sheet tests
```

The old web-wrapper app (a Trusted Web Activity) is still in [`android/`](../android) for
reference. It is no longer built.

## Building the APK

The workflow [`.github/workflows/android.yml`](../.github/workflows/android.yml) runs on every
push that changes `flutter-app/` or `android-app.json`. It runs `flutter analyze`,
`flutter test` and `flutter build apk --release`. The APK can be downloaded from the run's
**avilonx-apk** artifact.

On `main`, when the repository secrets `ANDROID_KEYSTORE_BASE64` and
`ANDROID_KEYSTORE_PASSWORD` are set, the workflow publishes **AvilonX.apk** on Releases, with
the tag `android-<versionName>`.

### A new version

1. Raise `versionCode` and `versionName` in [`/android-app.json`](../android-app.json), for
   example `6` and `1.0.6`. Gradle reads both from this file.
2. Merge to `main`. The workflow publishes the release.
3. Phones see **Update to 1.0.6** on *My races*. The button downloads the APK, which installs
   over the old app. Sign-ins are kept.

The application ID `site.avilonx.app` and the signing key (alias `avilonx`) are the same as the
old web-wrapper app. Phones that have the old app therefore update to this one in place: the
old app's Update button offers this release. Never change the ID or the key, or every member
would have to uninstall and reinstall.

## Working on it locally

Use Flutter 3.50 (stable).

```bash
cd flutter-app
flutter pub get
flutter analyze
flutter test
flutter run            # on a connected phone (needs the Android SDK)
```

A local `flutter build apk --release` without the keystore is signed with the debug key. It
cannot update an installed release.

## Permissions

| Permission | Why |
| --- | --- |
| Internet | Supabase and update checks |
| NFC | Reading the bird's tag (Eclock) |
| Camera | Scanning the sticker code |

Phones without NFC or a camera can still install the app. They use the other clocking method.

## Next

- **Notifications (Firebase Cloud Messaging):** needs a Firebase project and its
  `flutter-app/android/app/google-services.json`, plus a service account secret in Supabase for
  sending.
- **Club admin and staff screens** in the app.
