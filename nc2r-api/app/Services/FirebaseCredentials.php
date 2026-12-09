<?php

namespace App\Services;

use Google\Auth\Credentials\ServiceAccountCredentials;
use RuntimeException;

class FirebaseCredentials
{
    /** @return array{token: string, project: string} */
    public function access(): array
    {
        $path = config('reminders.firebase_credentials');
        if (! is_string($path) || ! is_readable($path)) {
            throw new RuntimeException('Firebase service-account file is not readable.');
        }

        $credentials = new ServiceAccountCredentials(
            'https://www.googleapis.com/auth/firebase.messaging',
            $path,
        );
        $token = $credentials->fetchAuthToken()['access_token'] ?? null;
        $project = $credentials->getProjectId();
        if (! is_string($token) || ! is_string($project) || $project === '') {
            throw new RuntimeException('Firebase service-account authentication failed.');
        }

        return ['token' => $token, 'project' => $project];
    }
}
