<?php

namespace App\Http\Middleware;

use Closure;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

class RestrictViewer
{
    public function handle(Request $request, Closure $next): Response
    {
        if ($request->user()?->role === 'viewer') {
            $allowed = ($request->isMethod('GET') && $request->is('api/user'))
                || ($request->isMethod('POST') && $request->is('api/logout', 'api/activity/screens'));
            abort_unless($allowed, 403, 'Viewers have read-only monitoring access.');
        }

        return $next($request);
    }
}
