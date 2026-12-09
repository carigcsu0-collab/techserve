<?php

namespace App\Jobs;

use App\Models\AppNotification;
use App\Models\NotificationDevice;
use App\Services\FirebaseCredentials;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;
use Illuminate\Support\Facades\Http;

class SendReminderPush implements ShouldQueue
{
    use Queueable;

    public int $tries = 3;

    public function __construct(public int $notificationId) {}

    public function handle(FirebaseCredentials $credentials): void
    {
        $notification = AppNotification::find($this->notificationId);
        if ($notification === null) {
            return;
        }
        $devices = NotificationDevice::where('user_id', $notification->user_id)->get();
        if ($devices->isEmpty()) {
            return;
        }

        ['token' => $token, 'project' => $project] = $credentials->access();

        foreach ($devices as $device) {
            $response = Http::timeout(15)->withToken($token)->post(
                "https://fcm.googleapis.com/v1/projects/{$project}/messages:send",
                ['message' => [
                    'fid' => $device->token,
                    'notification' => [
                        'title' => 'TechServe',
                        'body' => 'You have a new notification. Open the app to view it.',
                    ],
                ]],
            );
            $details = $response->json('error.details', []);
            if ($response->status() === 404 && collect($details)->contains(
                fn ($detail) => ($detail['errorCode'] ?? null) === 'UNREGISTERED'
            )) {
                $device->delete();
                continue;
            }
            $response->throw();
        }
    }
}
