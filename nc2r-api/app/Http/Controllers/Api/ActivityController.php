<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\UserActivityLog;
use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Validation\Rule;

class ActivityController extends Controller
{
    public function store(Request $request)
    {
        $data = $request->validate([
            'events' => ['required', 'array', 'min:1', 'max:100'],
            'events.*.id' => ['required', 'string', 'regex:/\A[a-f0-9]{32}\z/'],
            'events.*.kind' => ['required', Rule::in(['screen', 'action'])],
            'events.*.description' => ['required', 'string', 'max:100', 'regex:/\A[a-zA-Z0-9 _#-]+\z/'],
            'events.*.occurred_at' => ['required', 'date_format:Y-m-d\TH:i:s.u\Z,Y-m-d\TH:i:s.v\Z'],
        ]);
        $user = $request->user();
        DB::transaction(function () use ($data, $user) {
            foreach ($data['events'] as $event) {
                $occurredAt = Carbon::parse($event['occurred_at'])->utc();
                $action = ($event['kind'] === 'screen' ? 'Viewed ' : '').$event['description'];
                DB::table('user_activity_logs')->insertOrIgnore([
                    'user_id' => $user->id,
                    'actor_id' => $user->id,
                    'user_name' => $user->name,
                    'action' => $action,
                    'source' => 'device',
                    'client_event_id' => $event['id'],
                    'occurred_at' => $occurredAt->format('Y-m-d H:i:s.u'),
                    'recorded_at' => now()->format('Y-m-d H:i:s.u'),
                ]);
                $stored = DB::table('user_activity_logs')
                    ->where('user_id', $user->id)
                    ->where('client_event_id', $event['id'])
                    ->first();
                abort_unless($stored && $stored->action === $action
                    && Carbon::parse($stored->occurred_at, 'UTC')->equalTo($occurredAt),
                    409, 'Activity event does not match the previous submission.');
            }
        });

        return response()->json(['message' => 'Activity recorded.']);
    }

    public function index(Request $request)
    {
        $data = $request->validate([
            'before' => ['sometimes', 'integer', 'min:1'],
            'limit' => ['sometimes', 'integer', Rule::in([100])],
        ]);
        $logs = UserActivityLog::with('user:id,name,email,role,avatar_path')
            ->when(isset($data['before']), fn ($q) => $q->where('id', '<', $data['before']))
            ->latest('id')->limit(100)->get();

        return response()->json([
            'logs' => $logs->map(fn (UserActivityLog $log) => [
                'id' => $log->id,
                'actor_id' => (int) $log->actor_id,
                'user_name' => $log->user_name,
                'profile' => $log->user ? [
                    'name' => $log->user->name,
                    'email' => $log->user->email,
                    'role' => $log->user->role,
                    'avatar_url' => $log->user->avatar_url,
                ] : null,
                'action' => $log->action,
                'source' => $log->source,
                'occurred_at' => $log->occurred_at->toISOString(),
                'recorded_at' => $log->recorded_at->toISOString(),
            ]),
            'next_before' => $logs->count() === 100 ? $logs->last()->id : null,
        ]);
    }
}
