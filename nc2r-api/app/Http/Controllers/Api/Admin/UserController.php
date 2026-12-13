<?php

namespace App\Http\Controllers\Api\Admin;

use App\Http\Controllers\Controller;
use App\Models\AdminAuditLog;
use App\Models\ExamAttempt;
use App\Models\Lesson;
use App\Models\QuizSubmission;
use App\Models\User;
use App\Models\UserProgress;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Storage;

class UserController extends Controller
{
    public function index(Request $request)
    {
        $search = trim((string) $request->query('q', ''));

        $users = User::query()
            ->when($search !== '', function ($query) use ($search) {
                $query->where(function ($q) use ($search) {
                    $q->where('name', 'like', "%{$search}%")
                        ->orWhere('email', 'like', "%{$search}%");
                });
            })
            ->orderBy('name')
            ->paginate(20);

        return response()->json([
            'users' => collect($users->items())->map(fn (User $user) => $this->summary($user))->values(),
            'next_page' => $users->hasMorePages() ? $users->currentPage() + 1 : null,
        ]);
    }

    public function show(User $user)
    {
        $completedLessons = $user->completedLessons()
            ->orderBy('order_index')
            ->get(['lessons.id', 'lessons.title', 'lessons.order_index'])
            ->map(fn (Lesson $lesson) => [
                'id' => $lesson->id,
                'title' => $lesson->title,
                'order_index' => $lesson->order_index,
            ])
            ->values();

        $submissions = QuizSubmission::with('quiz.lesson:id,title')
            ->where('user_id', $user->id)
            ->latest('id')
            ->limit(50)
            ->get()
            ->map(fn (QuizSubmission $submission) => [
                'id' => $submission->id,
                'lesson_title' => $submission->quiz?->lesson?->title,
                'score' => $submission->score,
                'passed' => $submission->passed,
                'created_at' => $submission->created_at?->toISOString(),
            ])
            ->values();

        return response()->json([
            'user' => $this->summary($user),
            'progress' => [
                'total_lessons' => Lesson::count(),
                'completed_count' => $completedLessons->count(),
                'completed_lessons' => $completedLessons,
            ],
            'quiz_submissions' => $submissions,
        ]);
    }

    public function avatar(User $user)
    {
        abort_unless($user->avatar_path && Storage::disk('public')->exists($user->avatar_path), 404);

        return Storage::disk('public')->response($user->avatar_path);
    }

    public function updateRole(Request $request, User $user)
    {
        $validated = $request->validate([
            'role' => ['required', 'in:admin,user,viewer'],
        ]);

        $admin = $request->user();

        if ($user->id === $admin->id && $validated['role'] !== 'admin') {
            return response()->json(['message' => 'You cannot remove your own admin role.'], 422);
        }

        if ($user->role !== $validated['role']) {
            $user->forceFill(['role' => $validated['role']])->save();

            AdminAuditLog::record(
                $admin,
                'user.role_changed',
                "Set {$user->email} role to {$validated['role']}",
                $user,
            );
        }

        return response()->json(['user' => $this->summary($user->fresh())]);
    }

    public function store(Request $request)
    {
        $validated = $request->validate([
            'name' => ['required', 'string', 'max:255'],
            'email' => ['required', 'email', 'max:255', 'unique:users,email'],
            'password' => ['required', 'string', 'min:8'],
            'role' => ['required', 'in:admin,user,viewer'],
        ]);

        $admin = $request->user();

        $user = new User([
            'name' => $validated['name'],
            'email' => $validated['email'],
            'password' => Hash::make($validated['password']),
        ]);
        $user->forceFill([
            'role' => $validated['role'],
            'email_verified_at' => now(),
        ])->save();

        AdminAuditLog::record(
            $admin,
            'user.created',
            "Created user {$user->email} as {$user->role}",
            $user,
        );

        return response()->json(['user' => $this->summary($user)], 201);
    }

    public function update(Request $request, User $user)
    {
        $validated = $request->validate([
            'name' => ['sometimes', 'required', 'string', 'max:255'],
            'email' => ['sometimes', 'required', 'email', 'max:255', 'unique:users,email,'.$user->id],
            'password' => ['sometimes', 'nullable', 'string', 'min:8'],
            'role' => ['sometimes', 'required', 'in:admin,user,viewer'],
        ]);

        $admin = $request->user();

        if ($user->id === $admin->id && isset($validated['role']) && $validated['role'] !== 'admin') {
            return response()->json(['message' => 'You cannot remove your own admin role.'], 422);
        }

        $changes = [];
        foreach (['name', 'email'] as $field) {
            if (isset($validated[$field])) {
                $user->{$field} = $validated[$field];
            }
        }
        if (! empty($validated['password'])) {
            $user->password = Hash::make($validated['password']);
            $changes[] = 'password';
        }
        if (isset($validated['role'])) {
            $user->role = $validated['role'];
        }
        $user->save();

        AdminAuditLog::record(
            $admin,
            'user.updated',
            "Updated user {$user->email}".($changes ? ' ('.implode(', ', $changes).' changed)' : ''),
            $user,
        );

        return response()->json(['user' => $this->summary($user->fresh())]);
    }

    public function resetLearning(Request $request, User $user)
    {
        $admin = $request->user();
        $certificatePath = "certificates/certificate-{$user->id}.pdf";

        $version = DB::transaction(function () use ($admin, $user, $certificatePath) {
            $lockedUser = User::whereKey($user->id)->lockForUpdate()->firstOrFail();

            UserProgress::where('user_id', $lockedUser->id)->delete();
            QuizSubmission::where('user_id', $lockedUser->id)->delete();
            ExamAttempt::where('user_id', $lockedUser->id)->delete();
            DB::table('app_notifications')
                ->where('user_id', $lockedUser->id)
                ->where('kind', 'certificate')
                ->delete();

            if (Storage::disk('public')->exists($certificatePath)
                && ! Storage::disk('public')->delete($certificatePath)) {
                throw new \RuntimeException('Could not remove the learner certificate file.');
            }

            $lockedUser->certificate_url = null;
            $lockedUser->learning_reset_version++;
            $lockedUser->save();

            AdminAuditLog::record(
                $admin,
                'user.learning_reset',
                "Reset learning data for {$lockedUser->email}",
                $lockedUser,
            );

            return $lockedUser->learning_reset_version;
        });

        return response()->json([
            'message' => 'Learner progress, attempts, and certificate were reset.',
            'learning_reset_version' => $version,
        ]);
    }

    public function destroy(Request $request, User $user)
    {
        $admin = $request->user();

        if ($user->id === $admin->id) {
            return response()->json(['message' => 'You cannot delete your own account.'], 422);
        }

        $email = $user->email;
        $user->delete();

        AdminAuditLog::record($admin, 'user.deleted', "Deleted user {$email}");

        return response()->json(['message' => 'User deleted.']);
    }

    private function summary(User $user): array
    {
        return [
            'id' => $user->id,
            'name' => $user->name,
            'email' => $user->email,
            'role' => $user->role,
            'avatar_url' => $user->avatar_url,
            'email_verified' => $user->email_verified_at !== null,
            'created_at' => $user->created_at?->toISOString(),
        ];
    }
}
