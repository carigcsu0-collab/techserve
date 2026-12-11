# nc2r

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
user's Play Store auto-update settings. Android no longer downloads APK updates
directly from GitHub.

The Android application ID changed from `com.example.nc2r` to
`com.cagayanstateuniversity.techserve`. Register the new ID in Firebase and
replace `android/app/google-services.json` with the matching configuration
before building. Existing installs using the old ID are separate apps and
cannot be updated in place; sync offline progress before uninstalling one.

## Android offline learning

Sign in online, open a qualification, and use the download icon to save its
lessons, media, quizzes and exams. Reopen the app on the same account to study
offline. The app queues assessment results and progress and retries syncing
while open; certificates are issued by the server after synchronization.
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

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
