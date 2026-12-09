<?php

namespace App\Jobs;

use App\Models\AppNotification;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;
use Illuminate\Support\Facades\Mail;

class SendReminderEmail implements ShouldQueue
{
    use Queueable;

    public int $tries = 3;

    public function __construct(public int $notificationId) {}

    public function handle(): void
    {
        $notification = AppNotification::with('user')->find($this->notificationId);
        if ($notification === null || $notification->user === null) {
            return;
        }

        Mail::raw($notification->body, function ($message) use ($notification) {
            $message->to($notification->user->email)->subject($notification->title);
        });
    }
}
