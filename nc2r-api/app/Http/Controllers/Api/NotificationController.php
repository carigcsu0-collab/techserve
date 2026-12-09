<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\NotificationDevice;
use Illuminate\Http\Request;

class NotificationController extends Controller
{
    public function index(Request $request)
    {
        $notifications = AppNotification::where('user_id', $request->user()->id)
            ->latest('id')->paginate(30);

        return response()->json($notifications);
    }

    public function markRead(Request $request, AppNotification $notification)
    {
        abort_unless($notification->user_id === $request->user()->id, 404);
        if ($notification->read_at === null) {
            $notification->forceFill(['read_at' => now()])->save();
        }

        return response()->json(['read_at' => $notification->read_at]);
    }

    public function registerDevice(Request $request)
    {
        $data = $request->validate(['token' => ['required', 'string', 'max:512']]);
        $accessToken = $request->user()->currentAccessToken();
        abort_unless($accessToken && $accessToken->id, 403, 'A device session is required.');

        NotificationDevice::updateOrCreate(['token' => $data['token']], [
            'user_id' => $request->user()->id,
            'access_token_id' => $accessToken->id,
        ]);

        return response()->json(['registered' => true]);
    }
}
