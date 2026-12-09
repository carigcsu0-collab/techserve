<?php

namespace App\Http\Controllers\Api\Admin;

use App\Http\Controllers\Controller;
use App\Models\AdminAuditLog;
use App\Models\User;
use App\Services\ReminderService;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class AnnouncementController extends Controller
{
    public function store(Request $request, ReminderService $reminders)
    {
        $data = $request->validate([
            'title' => ['required', 'string', 'max:120'],
            'body' => ['required', 'string', 'max:2000'],
            'audience' => ['required', 'in:users,admins,all'],
        ]);

        $count = DB::transaction(function () use ($data, $request, $reminders) {
            $count = 0;
            User::query()
                ->when($data['audience'] !== 'all', fn ($query) => $query->where(
                    'role', $data['audience'] === 'admins' ? 'admin' : 'user'
                ))
                ->orderBy('id')
                ->chunkById(100, function ($users) use ($data, $reminders, &$count) {
                    foreach ($users as $user) {
                        $reminders->create($user, $data['title'], $data['body'], 'announcement');
                        $count++;
                    }
                });
            AdminAuditLog::record($request->user(), 'announcement.created', "Sent announcement to {$data['audience']} ({$count} recipients)");

            return $count;
        });

        return response()->json(['recipients' => $count], 201);
    }
}
