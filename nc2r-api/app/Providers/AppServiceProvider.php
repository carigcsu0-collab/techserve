<?php

namespace App\Providers;

use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\ServiceProvider;
use Illuminate\Support\Str;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        //
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        foreach ([
            'registration' => [200, 5],
            'email-verification' => [300, 10],
            'password-setup' => [300, 10],
            'verification-resend' => [200, 5],
        ] as $name => [$ipLimit, $emailLimit]) {
            RateLimiter::for($name, function (Request $request) use ($ipLimit, $emailLimit) {
                $limits = [Limit::perMinute($ipLimit)->by('ip:'.$request->ip())];
                $email = $request->input('email');
                if (is_string($email) && trim($email) !== '') {
                    $limits[] = Limit::perMinute($emailLimit)
                        ->by('email:'.hash('sha256', Str::lower(trim($email))));
                }

                return $limits;
            });
        }
    }
}
