<p align="center"><a href="https://laravel.com" target="_blank"><img src="https://raw.githubusercontent.com/laravel/art/master/logo-lockup/5%20SVG/2%20CMYK/1%20Full%20Color/laravel-logolockup-cmyk-red.svg" width="400" alt="Laravel Logo"></a></p>

<p align="center">
<a href="https://github.com/laravel/framework/actions"><img src="https://github.com/laravel/framework/workflows/tests/badge.svg" alt="Build Status"></a>
<a href="https://packagist.org/packages/laravel/framework"><img src="https://img.shields.io/packagist/dt/laravel/framework" alt="Total Downloads"></a>
<a href="https://packagist.org/packages/laravel/framework"><img src="https://img.shields.io/packagist/v/laravel/framework" alt="Latest Stable Version"></a>
<a href="https://packagist.org/packages/laravel/framework"><img src="https://img.shields.io/packagist/l/laravel/framework" alt="License"></a>
</p>

## About Laravel

Laravel is a web application framework with expressive, elegant syntax. We believe development must be an enjoyable and creative experience to be truly fulfilling. Laravel takes the pain out of development by easing common tasks used in many web projects, such as:

- [Simple, fast routing engine](https://laravel.com/docs/routing).
- [Powerful dependency injection container](https://laravel.com/docs/container).
- Multiple back-ends for [session](https://laravel.com/docs/session) and [cache](https://laravel.com/docs/cache) storage.
- Expressive, intuitive [database ORM](https://laravel.com/docs/eloquent).
- Database agnostic [schema migrations](https://laravel.com/docs/migrations).
- [Robust background job processing](https://laravel.com/docs/queues).
- [Real-time event broadcasting](https://laravel.com/docs/broadcasting).

Laravel is accessible, powerful, and provides tools required for large, robust applications.

## Learning Laravel

Laravel has the most extensive and thorough [documentation](https://laravel.com/docs) and video tutorial library of all modern web application frameworks, making it a breeze to get started with the framework. You can also check out [Laravel Learn](https://laravel.com/learn), where you will be guided through building a modern Laravel application.

If you don't feel like reading, [Laracasts](https://laracasts.com) can help. Laracasts contains thousands of video tutorials on a range of topics including Laravel, modern PHP, unit testing, and JavaScript. Boost your skills by digging into our comprehensive video library.

## Laravel Sponsors

We would like to extend our thanks to the following sponsors for funding Laravel development. If you are interested in becoming a sponsor, please visit the [Laravel Partners program](https://partners.laravel.com).

### Premium Partners

- **[Vehikl](https://vehikl.com)**
- **[Tighten Co.](https://tighten.co)**
- **[Kirschbaum Development Group](https://kirschbaumdevelopment.com)**
- **[64 Robots](https://64robots.com)**
- **[Curotec](https://www.curotec.com/services/technologies/laravel)**
- **[DevSquad](https://devsquad.com/hire-laravel-developers)**
- **[Redberry](https://redberry.international/laravel-development)**
- **[Active Logic](https://activelogic.com)**

## Contributing

Thank you for considering contributing to the Laravel framework! The contribution guide can be found in the [Laravel documentation](https://laravel.com/docs/contributions).

## Code of Conduct

In order to ensure that the Laravel community is welcoming to all, please review and abide by the [Code of Conduct](https://laravel.com/docs/contributions#code-of-conduct).

## Security Vulnerabilities

If you discover a security vulnerability within Laravel, please send an e-mail to Taylor Otwell via [taylor@laravel.com](mailto:taylor@laravel.com). All security vulnerabilities will be promptly addressed.

## License

The Laravel framework is open-sourced software licensed under the [MIT license](https://opensource.org/licenses/MIT).

## Running the API as a service (auto-start + auto-restart)

- **Windows:** open PowerShell *as Administrator*, run `scripts\install-autostart-windows.ps1`. The API starts at boot (no login needed, also after a power cut) and `start-server.bat` restarts it forever if it dies. Without admin it starts at logon instead. Remove with `uninstall-autostart-windows.ps1`.
- **Linux:** edit and install `scripts/nc2r-api.service` (see header comments) with `systemctl enable --now`. systemd starts it at boot and uses `Restart=always`. `scripts/start-server.sh` is an equivalent supervisor for non-systemd setups.
- Restarts are logged to `storage/logs/server-restarts.log`. Host/port can be changed with `NC2R_HOST` / `NC2R_PORT`.

### Production deployment checklist

- `.env`: `APP_ENV=production`, `APP_DEBUG=false`, a real `APP_URL`, and `php artisan key:generate` done once.
- Run `composer install --no-dev --optimize-autoloader`, `php artisan migrate --force`, `php artisan config:cache route:cache`.
- `artisan serve` is PHP's built-in server: fine for a small private/LAN deployment. For public traffic use nginx/Apache + php-fpm (document root `public/`) and TLS.
- Make `storage/` and `bootstrap/cache/` writable by the service user, and back up `database/database.sqlite`.

### Registration capacity and OTP email

Registration and resend are limited to 200 requests per IP per minute;
verification and password setup are each limited to 300. Each endpoint also
limits requests per email address independently. These limits allow 100 learners
behind one shared IP to complete registration, while retaining per-address and
per-network abuse limits. Configure trusted proxies correctly so the API sees
the real client IP; do not blindly trust forwarded headers from the internet.
If running multiple API instances, use a shared cache store with atomic rate
limit operations, or the limits will be applied separately on each instance.

OTP email is sent synchronously: the registration API returns success only
after the configured mail transport accepts it. `MAIL_MAILER=log` does not
deliver email. Use a configured SMTP provider with capacity for the expected
signup bursts and verify actual inbox delivery and provider quotas. The code
expires after ten minutes. Load-test a production-like staging environment,
including the database, mail provider, proxy and course media, before assuming
that 100 simultaneous learners will be responsive. The Flutter client has a
15-second API receive timeout; monitor tail latency, errors and SMTP failures.

The Docker image is built from the GitHub `main` branch, so local changes do
not reach the server until they are deployed from that branch and the stack is
rebuilt. Do not use Laravel's single-process development server for a
production capacity test.

### Offline course synchronization

Deploy the offline API with the Android client and run `php artisan migrate --force`
before enabling downloads. Authenticated learners may download the complete
qualification, including locked media URLs and assessment answer keys; these
cannot remain confidential from a learner who controls the device. Offline
actions are replayed in order and deduplicated per user and action ID. The
server grades them again and issues certificates. If course content changes
and grading differs, the client retains the pending result and reports the
conflict rather than silently discarding it.

### Admin dashboard and certificates

The admin dashboard includes registrations over the past seven days and the
number of completed user-lesson records, alongside quiz statistics. The Users
tab shows individual lesson progress and quiz results.

Newly generated certificates include the supplied CSU logo. Existing PDFs are
not regenerated automatically.

### Reminders and notifications

Deploy the matching app and API and run `php artisan migrate --force`. The
notification inbox is available to signed-in learners and admins; admins can
send announcements to learners, admins, or everyone. Issuing a new
certificate notifies the learner and admins. Existing certificates do not
generate retroactive notifications.

Run Laravel's scheduler continuously and a database queue worker. The Docker
stack includes a scheduler and worker. For other deployments, run
`php artisan schedule:work` and `php artisan queue:work` as supervised services.
At 9:00 AM Asia/Manila, the scheduler sends admins a summary for the previous
local calendar day, and reminds learners with no lesson progress, quiz, or exam
activity in seven days. It does not repeat an inactivity reminder within seven
days. The summary counts updated completed-lesson records and quiz/exam attempts;
it is not a count of unique learners.

Email and Android push are disabled until configured. In-app notifications are
created regardless. Set `REMINDERS_EMAIL_ENABLED=true` and configure a working
SMTP mailer on the API and worker; `MAIL_MAILER=log` does not send email. Set
`REMINDERS_PUSH_ENABLED=true` on the API and scheduler only after configuring
the worker with Firebase credentials. Changes to these variables require
redeploying the affected services. Previously created notifications are not
retroactively delivered when a channel is enabled.

To set up Firebase push:

1. In Firebase Console, open the same project as the Android app, enable the
   Cloud Messaging API, and generate a service-account key under Project
   settings > Service accounts. Keep the JSON private and outside the
   repository and web root. The service account needs permission to send FCM
   messages for this project.
2. Mount that file read-only into the Docker worker, for example in a private
   `docker-compose.override.yml`:

   ```yaml
   services:
     worker:
       volumes:
         - type: bind
           source: ${FIREBASE_SERVICE_ACCOUNT_HOST_PATH:?Set the host key path}
           target: /run/secrets/firebase-service-account.json
           read_only: true
   ```

3. Set `FIREBASE_SERVICE_ACCOUNT_HOST_PATH` to the private host file and
   `FIREBASE_SERVICE_ACCOUNT=/run/secrets/firebase-service-account.json` in
   the stack environment. Ensure the worker's UID 33 can read the mounted key.
   Never commit or share the service-account key. For non-Docker deployments,
   set `FIREBASE_SERVICE_ACCOUNT` to a private readable path on the worker.
4. Configure SMTP, enable the desired reminder channels, and redeploy. Check
   `php artisan queue:failed` and worker logs for delivery errors. Push messages
   contain only a generic prompt; the details remain in the authenticated app.
   On Android, allow notification permission and sign in to register the device.

Android push registration failures are reported to the API container's stderr
as `Android push registration failed` with a registration stage and an
allowlisted error category. The report excludes device tokens, Firebase
credentials and raw exception messages. It requires a working authenticated API
connection; if reporting fails, the error is available only in the device logs.

## Google / Facebook login (alongside email + password)

The app signs in with the provider, sends the provider token to `POST /api/auth/google` (`id_token`) or `POST /api/auth/facebook` (`access_token`), and the server verifies it and returns the normal Sanctum token. A social login with the same email links to the existing account (Facebook never links to admin accounts). Buttons only appear in the app once configured.

**Google** (Google Cloud Console -> APIs & Services -> Credentials)
1. Configure the OAuth consent screen.
2. Create an OAuth client of type **Web application** (its ID is the *server client ID*) and one of type **Android** (package name + SHA-1 from `cd android; ./gradlew signingReport`).
3. `.env`: `GOOGLE_CLIENT_IDS=<web client id>` (comma-separate extra IDs if needed), then `php artisan config:clear`.
4. Run the app with `--dart-define=GOOGLE_SERVER_CLIENT_ID=<web client id>`.

**Facebook** (developers.facebook.com -> Create app -> Consumer -> add *Facebook Login*)
1. `.env`: `FACEBOOK_APP_ID=...` and `FACEBOOK_APP_SECRET=...`.
2. Android: add the App ID/Client Token to `android/app/src/main/res/values/strings.xml` and the manifest as described at https://facebook.meta.com/ (flutter_facebook_auth docs), and register the package name + key hash in the Facebook app.
3. Run the app with `--dart-define=FACEBOOK_ENABLED=true`. Facebook apps in Development mode only allow testers/admins until you switch to Live.

Google/Facebook buttons are mobile/web only (not Windows desktop).

## Docker (production server)

The stack in `docker-compose.yml` runs the API on Apache + PHP 8.4 with a read-only root filesystem, no Linux capabilities beyond what Apache needs, and `no-new-privileges`.

1. Copy the project to the server and place your real `.env` next to `docker-compose.yml`. It is git-ignored and is read at runtime through `env_file`, so it is never copied into the image.
2. Add the video folder on the HDD to `.env` (forward slashes work on Windows), e.g. `MEDIA_HOST_PATH=D:/nc2r/uploads`. Create that folder first. Docker Desktop must have the drive shared (Settings > Resources > File sharing).
3. `docker compose up -d --build`
4. The app is served at the `APP_URL` port (`http://localhost:8000` by default). Health: `docker compose ps`.
5. Migrations are not run automatically. Run them only when needed: `docker compose exec api php artisan migrate --force`.

### Video storage and upload limits

- Lesson media is saved to `MEDIA_HOST_PATH` on the HDD: videos under `lessons/`, temp uploads under `tmp/`.
- Every uploaded video is converted to MP4 (H.264/AAC, `faststart`) by the `worker` service using ffmpeg, so any input format plays. The upload is saved first and the lesson URL switches to the `.mp4` when conversion finishes. If conversion fails, the original file is kept and the error is logged (`docker compose logs worker`).
- Check the worker is running: `docker compose ps worker`. Queue tables are created by migration `2026_11_05_000000_create_jobs_tables`.
- Max video size is 2 GB (`LessonController::MAX_VIDEO_KB`). Max image size is 50 MB. PHP (`docker/php/hardening.ini`) and Apache (`docker/apache/zz-hardening.conf`) are set to match.
- If you change the video limit, update `MAX_VIDEO_KB`, `upload_max_filesize` and `post_max_size` together.

The compose file forces `APP_ENV=production`, `APP_DEBUG=false` and `LOG_LEVEL=error`, overriding `.env`. Set `SESSION_SECURE_COOKIE=true` in `.env` only when you serve over HTTPS.
