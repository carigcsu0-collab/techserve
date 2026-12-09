<?php

namespace App\Services;

use App\Jobs\SendReminderEmail;
use App\Jobs\SendReminderPush;
use App\Models\AppNotification;
use App\Models\User;

class ReminderService
{
    public function create(User $user, string $title, string $body, string $kind, ?string $key = null): AppNotification
    {
        $notification = AppNotification::create([
            'user_id' => $user->id,
            'title' => $title,
            'body' => $body,
            'kind' => $kind,
            'deduplication_key' => $key,
        ]);

        if (config('reminders.email_enabled')) {
            SendReminderEmail::dispatch($notification->id)->afterCommit();
        }
        if (config('reminders.push_enabled')) {
            SendReminderPush::dispatch($notification->id)->afterCommit();
        }

        return $notification;
    }
}
