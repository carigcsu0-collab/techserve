# nc2r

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
