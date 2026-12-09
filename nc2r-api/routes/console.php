<?php

use Illuminate\Foundation\Inspiring;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Schedule;
use App\Services\DailyReminders;

Artisan::command('inspire', function () {
    $this->comment(Inspiring::quote());
})->purpose('Display an inspiring quote');

Artisan::command('reminders:daily', function (DailyReminders $reminders) {
    $reminders->run();
})->purpose('Send inactivity reminders and daily admin progress summaries');

Schedule::command('reminders:daily')->dailyAt('09:00')->timezone('Asia/Manila')->withoutOverlapping();
