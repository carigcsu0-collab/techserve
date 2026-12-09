<?php

namespace App\Services;

use App\Models\AppNotification;
use App\Models\ExamAttempt;
use App\Models\QuizSubmission;
use App\Models\User;
use App\Models\UserProgress;
use Carbon\Carbon;
use Illuminate\Support\Facades\DB;

class DailyReminders
{
    public function __construct(private ReminderService $reminders) {}

    public function run(): void
    {
        $now = now();
        $cutoff = $now->copy()->subDays(7);
        User::query()->where('role', 'user')
            ->where('created_at', '<=', $cutoff)
            ->select('users.*')
            ->selectSub(UserProgress::selectRaw('MAX(updated_at)')->whereColumn('user_id', 'users.id'), 'last_progress')
            ->selectSub(QuizSubmission::selectRaw('MAX(created_at)')->whereColumn('user_id', 'users.id'), 'last_quiz')
            ->selectSub(ExamAttempt::selectRaw('MAX(created_at)')->whereColumn('user_id', 'users.id'), 'last_exam')
            ->orderBy('id')
            ->chunkById(100, function ($users) use ($cutoff) {
                foreach ($users as $user) {
                    $lastActivity = collect([$user->last_progress, $user->last_quiz, $user->last_exam])
                        ->filter()
                        ->map(fn ($date) => Carbon::parse($date))
                        ->max();
                    if ($lastActivity !== null && $lastActivity->greaterThan($cutoff)) {
                        continue;
                    }
                    DB::transaction(function () use ($user, $cutoff) {
                        $locked = User::whereKey($user->id)->lockForUpdate()->firstOrFail();
                        $recent = AppNotification::where('user_id', $locked->id)
                            ->where('kind', 'inactivity')
                            ->where('created_at', '>', $cutoff)->exists();
                        if (! $recent) {
                            $this->reminders->create($locked, 'Continue learning', 'It has been seven days since your last learning activity. Return to TechServe to continue your progress.', 'inactivity');
                        }
                    });
                }
            });

        $end = $now->copy()->setTimezone('Asia/Manila')->startOfDay();
        $start = $end->copy()->subDay();
        $key = 'progress:'.$start->format('Y-m-d');
        $startUtc = $start->copy()->utc();
        $endUtc = $end->copy()->utc();
        $learner = fn ($query) => $query->where('role', 'user');
        $completed = UserProgress::whereHas('user', $learner)->where('is_completed', true)->where('updated_at', '>=', $startUtc)->where('updated_at', '<', $endUtc)->count();
        $quizzes = QuizSubmission::whereHas('user', $learner)->where('created_at', '>=', $startUtc)->where('created_at', '<', $endUtc)->count();
        $exams = ExamAttempt::whereHas('user', $learner)->where('created_at', '>=', $startUtc)->where('created_at', '<', $endUtc)->count();
        User::where('role', 'admin')->orderBy('id')->chunkById(100, function ($admins) use ($completed, $quizzes, $exams, $key) {
            foreach ($admins as $admin) {
                DB::transaction(function () use ($admin, $completed, $quizzes, $exams, $key) {
                    $locked = User::whereKey($admin->id)->lockForUpdate()->firstOrFail();
                    if (! AppNotification::where('user_id', $locked->id)->where('deduplication_key', $key)->exists()) {
                        $this->reminders->create($locked, 'Daily learning summary', "Yesterday: {$completed} completed lesson records updated, {$quizzes} quiz attempts, and {$exams} exam attempts.", 'progress', $key);
                    }
                });
            }
        });
    }
}
