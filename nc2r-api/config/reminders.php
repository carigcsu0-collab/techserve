<?php

return [
    'email_enabled' => env('REMINDERS_EMAIL_ENABLED', false),
    'push_enabled' => env('REMINDERS_PUSH_ENABLED', false),
    'firebase_credentials' => env('FIREBASE_SERVICE_ACCOUNT'),
];
