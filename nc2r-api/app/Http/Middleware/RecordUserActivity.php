<?php

namespace App\Http\Middleware;

use App\Models\UserActivityLog;
use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

class RecordUserActivity
{
    public function handle(Request $request, Closure $next): Response
    {
        $user = $request->user();
        $response = $next($request);

        if ($user && $response->isSuccessful()
            && in_array($request->method(), ['POST', 'PUT', 'PATCH', 'DELETE'], true)
            && ! $request->is('api/activity/*')
            && ! $request->is('api/offline/actions')
            && ! $request->is('api/notification-devices')
            && ! $request->is('api/notification-diagnostics')
            && ! $request->is('api/admin/uploads/*/chunk')) {
            UserActivityLog::record($user, $this->description($request));
        }

        return $response;
    }

    private function description(Request $request): string
    {
        $path = $request->path();
        $method = $request->method();
        if ($path === 'api/logout') {
            return 'Signed out';
        }
        foreach ([
            'POST api/lessons/(\d+)/complete' => 'Completed lesson',
            'POST api/quizzes/(\d+)/submit' => 'Submitted quiz',
            'POST api/exams/(\d+)/submit' => 'Submitted exam',
            'POST api/notifications/(\d+)/read' => 'Read notification',
            'POST api/admin/users/(\d+)/reset-learning' => 'Reset learning for user',
            'PUT api/admin/users/(\d+)/role' => 'Changed role for user',
            'PUT api/admin/users/(\d+)' => 'Updated user',
            'DELETE api/admin/users/(\d+)' => 'Deleted user',
            'PUT api/admin/qualifications/(\d+)' => 'Updated qualification',
            'DELETE api/admin/qualifications/(\d+)' => 'Deleted qualification',
            'PUT api/admin/lessons/(\d+)' => 'Updated lesson',
            'DELETE api/admin/lessons/(\d+)' => 'Deleted lesson',
            'POST api/admin/lessons/(\d+)/quiz' => 'Created quiz for lesson',
            'PUT api/admin/quizzes/(\d+)' => 'Updated quiz',
            'DELETE api/admin/quizzes/(\d+)' => 'Deleted quiz',
            'POST api/admin/quizzes/(\d+)/questions' => 'Added question to quiz',
            'POST api/admin/exams/(\d+)/questions' => 'Added question to exam',
            'POST api/admin/exams/(\d+)/questions/bulk' => 'Imported questions to exam',
            'PUT api/admin/exams/(\d+)' => 'Updated exam',
            'PUT api/admin/questions/(\d+)' => 'Updated quiz question',
            'DELETE api/admin/questions/(\d+)' => 'Deleted quiz question',
            'PUT api/admin/exam-questions/(\d+)' => 'Updated exam question',
            'DELETE api/admin/exam-questions/(\d+)' => 'Deleted exam question',
        ] as $pattern => $description) {
            if (preg_match('~\A'.$pattern.'\z~', $method.' '.$path, $match)) {
                return $description.' #'.$match[1];
            }
        }

        return match ($method.' '.$path) {
            'PUT api/user/profile' => 'Updated profile',
            'PUT api/user/password' => 'Changed password',
            'POST api/user/avatar' => 'Updated profile photo',
            'DELETE api/user/avatar' => 'Removed profile photo',
            'POST api/admin/users' => 'Created user',
            'POST api/admin/qualifications' => 'Created qualification',
            'PUT api/admin/qualifications/reorder' => 'Reordered qualifications',
            'POST api/admin/lessons' => 'Created lesson',
            'PUT api/admin/lessons/reorder' => 'Reordered lessons',
            'POST api/admin/announcements' => 'Sent announcement',
            'POST api/admin/uploads' => 'Started media upload',
            default => $method.' /'.$path,
        };
    }
}
