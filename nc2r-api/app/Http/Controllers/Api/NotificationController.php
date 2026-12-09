<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\AppNotification;
use App\Models\NotificationDevice;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Log;
use Illuminate\Validation\Rule;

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

    public function reportDiagnostic(Request $request)
    {
        $data = $request->validate([
            'stage' => ['required', Rule::in([
                'initialize', 'permission', 'register', 'device_registration',
                'registration_events', 'message_events',
            ])],
            'code' => ['required', Rule::in([
                'service_unavailable', 'firebase_auth', 'invalid_api_key',
                'missing_sender_id', 'missing_service', 'permission_denied',
                'network', 'api_unauthorized', 'api_forbidden', 'api_not_found',
                'api_invalid', 'api_throttled', 'api_server_error', 'other',
            ])],
        ]);

        Log::channel('stderr')->error('Android push registration failed', $data);

        return response()->json(['reported' => true]);
    }
}
