# nc2r

## User activity and printing

Administrators can open **Dashboard > Activity log** to see all users' recorded
activity, load older entries, and print the complete report. Administrators can
also assign the **Viewer** role to accounts that should only monitor users,
profiles, and activity and print reports, without managing accounts or studying.
The report includes the current profile name, email, role and avatar, the recorded name if it changed, the
user's ID, action, occurrence time, and clock source. Dates are
shown in the viewing or printing device's local time zone, with its UTC offset.
Characters unavailable in the report font are printed as Unicode code points.

The app records successful sign-ins, sign-outs, screen views, supported video
controls, local download and appearance changes, and successful authenticated
API changes. Passwords, answers, and request bodies are not included. Other
individual taps, failed requests, and background device registration are not
recorded. Existing admin audit entries are imported during the database
migration; other activity before this feature cannot be reconstructed.

Offline screen views and local actions are saved on the device and retried
when the same account reconnects. Offline lesson, quiz, and exam actions appear
after progress is synced. Device-recorded times are unverified and can be
wrong if the device clock is wrong; the report also shows when the server
received them. Older queued learning actions without a device time show the
server sync time. Keep server and device clocks synchronized with a reliable
time service. Deleting app data or uninstalling before synchronization can
discard pending activity.

Deploy the updated API and run its database migrations outside any SQLite
transaction before distributing the rebuilt app. A role change takes effect
on the server immediately; sign in again to update the app's navigation. An
already downloaded offline course can remain accessible until reconnecting.
Certificate generation and certificate links in the app are disabled for all
roles. Existing certificate files are not deleted or revoked.

Activity history has no automatic retention limit, and user names
and IDs are retained even after an account is deleted. Restrict administrator
access and protect printed reports and database backups accordingly.

## Android Firebase configuration

For Firebase-enabled Android builds, register the Android application ID
`com.cagayanstateuniversity.techserve` in Firebase and place its `google-services.json` in
`android/app/`. The file is local and ignored by Git. The Google Services
Gradle plugin is applied when this file is present; builds without it retain
their existing behavior. Android users can allow notification permission after
signing in. Push delivery also requires the API's Firebase service account and
worker configuration described in the API README. In-app notifications work
on all supported platforms when the matching API is deployed.
Android push uses Firebase installation ID registration, enabled in the app
manifest; it must remain enabled when using `register()` and `onRegistered`.

### Android release signing

Create an upload key and `key.properties` in the local `.techserve-signing`
folder under your home directory (or set `TECHSERVE_SIGNING_DIR` to another
private directory). For example, in PowerShell:

```powershell
New-Item -ItemType Directory -Force "$env:USERPROFILE\.techserve-signing"
keytool -genkeypair -v `
  -keystore "$env:USERPROFILE\.techserve-signing\upload-keystore.jks" `
  -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

Create `key.properties` in that same folder with these values, using the
passwords and alias chosen when creating the key:

```properties
storeFile=upload-keystore.jks
storePassword=YOUR_KEYSTORE_PASSWORD
keyAlias=upload
keyPassword=YOUR_KEY_PASSWORD
```

Keep both files private and securely backed up; never commit or share them.
Enroll in Play App Signing when creating the Play Console release. Build an
Android App Bundle with `flutter build appbundle --release`; the output is
`build/app/outputs/bundle/release/app-release.aab`. Upload that bundle to Play
Console. Google Play distributes signed installs and updates, subject to each
user's Play Store auto-update settings. Android also offers **Settings > Check
for updates**, which checks the latest GitHub release and opens the Google Play
listing when a newer version is found. The matching version must be published
on Google Play before it can be installed there; APK installation from GitHub
is not performed by the app.

The Android application ID changed from `com.example.nc2r` to
`com.cagayanstateuniversity.techserve`. Register the new ID in Firebase and
replace `android/app/google-services.json` with the matching configuration
before building. Existing installs using the old ID are separate apps and
cannot be updated in place; sync offline progress before uninstalling one.

## Android offline learning

Sign in online, open a qualification, and use the download icon to save its
lessons, media, quizzes and exams. Reopen the app on the same account to study
offline. The app queues assessment results and progress and retries syncing
while open.
Course and individual video downloads continue when you navigate away or
minimize the Android app. Their per-file progress appears in the app and, if
notification permission is granted, in an Android notification. Only one
download can run at a time. If the app is closed, force-stopped, or interrupted
by Android, start the download again; completed files are reused.
Use the sync button or check the offline warning if a result cannot be synced.
Updating a download requires all pending results to sync first.
The remove icon deletes the offline copy; removing it with pending results
requires confirmation because those results will be discarded locally.

The download includes locked media and answer keys on the device so that
offline grading and progression can work. They cannot be kept secret from
someone who controls that device. Offline session expiry uses the device clock:
after three days of inactivity, signing in online is required. Server-side
account revocation cannot be detected until the app reconnects.

Deploy the matching API changes and run its database migrations before using
offline course downloads. Directly downloadable HTTP(S) media is required;
streaming playlists and HTML pages are not supported.

A new Flutter project.

## Windows lesson video

Windows lesson videos use Windows Media Foundation and require a video format
supported by the device. Direct MP4 videos can be played; HLS (`.m3u8`)
streams are not supported. If an MP4 fails, check that its codecs are
available in Windows and that the video URL is reachable from the device.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
