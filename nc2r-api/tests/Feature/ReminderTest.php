<?php

namespace Tests\Feature;

use App\Models\AppNotification;
use App\Jobs\SendReminderPush;
use App\Jobs\SendReminderEmail;
use App\Models\Lesson;
use App\Models\NotificationDevice;
use App\Models\User;
use App\Models\UserProgress;
use App\Services\FirebaseCredentials;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Http\Client\Request;
use Illuminate\Http\Client\RequestException;
use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Http;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Mail;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class ReminderTest extends TestCase
{
    use RefreshDatabase;

    public function test_admin_announcements_target_audience_and_inbox_is_private(): void
    {
        $admin = User::factory()->create(['role' => 'admin']);
        $learner = User::factory()->create(['role' => 'user']);
        $other = User::factory()->create(['role' => 'user']);

        Sanctum::actingAs($learner);
        $this->postJson('/api/admin/announcements', [
            'title' => 'Hello', 'body' => 'Study today', 'audience' => 'users',
        ])->assertForbidden();

        Sanctum::actingAs($admin);
        $this->postJson('/api/admin/announcements', [
            'title' => 'Hello', 'body' => 'Study today', 'audience' => 'users',
        ])->assertCreated()->assertJsonPath('recipients', 2);
        $this->assertDatabaseMissing('app_notifications', ['user_id' => $admin->id]);
        $otherNotification = AppNotification::where('user_id', $other->id)->firstOrFail();

        Sanctum::actingAs($learner);
        $this->getJson('/api/notifications')->assertOk()->assertJsonCount(1, 'data')
            ->assertJsonPath('data.0.body', 'Study today');
        $this->postJson("/api/notifications/{$otherNotification->id}/read")->assertNotFound();
        $own = AppNotification::where('user_id', $learner->id)->firstOrFail();
        $this->postJson("/api/notifications/{$own->id}/read")->assertOk();
        $this->assertNotNull($own->fresh()->read_at);
    }

    public function test_daily_reminders_respect_activity_interval_and_are_idempotent(): void
    {
        $this->travelTo(now()->startOfDay()->addHours(1));
        $admin = User::factory()->create(['role' => 'admin']);
        $inactive = User::factory()->create(['role' => 'user', 'created_at' => now()->subDays(8)]);
        $active = User::factory()->create(['role' => 'user', 'created_at' => now()->subDays(8)]);
        $new = User::factory()->create(['role' => 'user', 'created_at' => now()->subDays(6)]);
        $lesson = Lesson::factory()->create();
        UserProgress::create(['user_id' => $active->id, 'lesson_id' => $lesson->id, 'is_completed' => true]);

        Artisan::call('reminders:daily');
        Artisan::call('reminders:daily');
        $this->assertSame(1, AppNotification::where('user_id', $inactive->id)->where('kind', 'inactivity')->count());
        $this->assertSame(0, AppNotification::whereIn('user_id', [$active->id, $new->id])->where('kind', 'inactivity')->count());
        $this->assertSame(1, AppNotification::where('user_id', $admin->id)->where('kind', 'progress')->count());

        $this->travel(7)->days();
        Artisan::call('reminders:daily');
        $this->assertSame(2, AppNotification::where('user_id', $inactive->id)->where('kind', 'inactivity')->count());
    }

    public function test_device_is_associated_with_session_and_removed_on_logout(): void
    {
        $user = User::factory()->create();
        $token = $user->createToken('device')->plainTextToken;
        $this->withToken($token)->postJson('/api/notification-devices', ['token' => 'installation-id'])
            ->assertOk();
        $this->assertDatabaseHas('notification_devices', ['user_id' => $user->id, 'token' => 'installation-id']);
        $this->withToken($token)->postJson('/api/logout')->assertOk();
        $this->assertDatabaseMissing('notification_devices', ['token' => 'installation-id']);
    }

    public function test_push_diagnostics_require_authentication_and_log_only_allowed_values(): void
    {
        $this->postJson('/api/notification-diagnostics', [
            'stage' => 'register', 'code' => 'service_unavailable',
        ])->assertUnauthorized();

        Sanctum::actingAs(User::factory()->create());
        $this->postJson('/api/notification-diagnostics', [
            'stage' => 'register', 'code' => 'private-token',
        ])->assertUnprocessable();
        $this->postJson('/api/notification-diagnostics', [
            'stage' => 'private-token', 'code' => 'other',
        ])->assertUnprocessable();

        $logger = \Mockery::mock(\Psr\Log\LoggerInterface::class);
        $logger->shouldReceive('error')->once()->with(
            'Android push registration failed',
            ['stage' => 'register', 'code' => 'service_unavailable'],
        );
        Log::shouldReceive('channel')->once()->with('stderr')->andReturn($logger);

        $this->postJson('/api/notification-diagnostics', [
            'stage' => 'register',
            'code' => 'service_unavailable',
            'token' => 'private-token',
            'message' => 'private-message',
        ])->assertOk()->assertJsonPath('reported', true);
    }

    public function test_daily_summary_uses_previous_manila_day_and_excludes_admin_activity(): void
    {
        $this->travelTo(\Carbon\Carbon::parse('2026-12-09 01:00:00', 'UTC'));
        $admin = User::factory()->create(['role' => 'admin']);
        $learner = User::factory()->create(['role' => 'user']);
        $lesson = Lesson::factory()->create();
        $inside = UserProgress::create(['user_id' => $learner->id, 'lesson_id' => $lesson->id, 'is_completed' => true]);
        $adminProgress = UserProgress::create(['user_id' => $admin->id, 'lesson_id' => $lesson->id, 'is_completed' => true]);
        DB::table('user_progress')->whereIn('id', [$inside->id, $adminProgress->id])
            ->update(['updated_at' => '2026-12-08 15:59:59']);
        $outside = UserProgress::create([
            'user_id' => $learner->id, 'lesson_id' => Lesson::factory()->create()->id, 'is_completed' => true,
        ]);
        DB::table('user_progress')->where('id', $outside->id)->update(['updated_at' => '2026-12-08 16:00:00']);

        Artisan::call('reminders:daily');
        $summary = AppNotification::where('user_id', $admin->id)->where('kind', 'progress')->firstOrFail();
        $this->assertStringContainsString('1 completed lesson records updated', $summary->body);
        $this->assertSame('progress:2026-12-08', $summary->deduplication_key);
    }

    public function test_push_uses_firebase_installation_id_and_removes_unregistered_devices(): void
    {
        $user = User::factory()->create();
        $accessToken = $user->createToken('device')->accessToken;
        $notification = AppNotification::create([
            'user_id' => $user->id, 'title' => 'Private title',
            'body' => 'Private body', 'kind' => 'announcement',
        ]);
        NotificationDevice::create(['user_id' => $user->id, 'access_token_id' => $accessToken->id, 'token' => 'installation-id']);
        $credentials = $this->mock(FirebaseCredentials::class);
        $credentials->shouldReceive('access')->once()->andReturn(['token' => 'access-token', 'project' => 'project-id']);
        Http::fake(['fcm.googleapis.com/*' => Http::response([
            'error' => ['details' => [['errorCode' => 'UNREGISTERED']]],
        ], 404)]);

        (new SendReminderPush($notification->id))->handle($credentials);

        Http::assertSent(fn (Request $request) => $request['message']['fid'] === 'installation-id'
            && $request['message']['notification']['title'] === 'TechServe'
            && ! str_contains($request->body(), 'Private body'));
        $this->assertDatabaseMissing('notification_devices', ['token' => 'installation-id']);
    }

    public function test_email_job_sends_the_notification_to_its_recipient(): void
    {
        $user = User::factory()->create();
        $notification = AppNotification::create([
            'user_id' => $user->id, 'title' => 'Course update',
            'body' => 'Please continue studying.', 'kind' => 'announcement',
        ]);
        (new SendReminderEmail($notification->id))->handle();
        $email = Mail::mailer()->getSymfonyTransport()->messages()->sole()->getOriginalMessage();
        $this->assertSame($user->email, $email->getTo()[0]->getAddress());
        $this->assertSame('Course update', $email->getSubject());
        $this->assertSame('Please continue studying.', $email->getTextBody());
    }

    public function test_push_failure_is_not_silently_discarded(): void
    {
        $user = User::factory()->create();
        $accessToken = $user->createToken('device')->accessToken;
        $notification = AppNotification::create([
            'user_id' => $user->id, 'title' => 'Title', 'body' => 'Body', 'kind' => 'announcement',
        ]);
        NotificationDevice::create(['user_id' => $user->id, 'access_token_id' => $accessToken->id, 'token' => 'installation-id']);
        $credentials = $this->mock(FirebaseCredentials::class);
        $credentials->shouldReceive('access')->once()->andReturn(['token' => 'access-token', 'project' => 'project-id']);
        Http::fake(['fcm.googleapis.com/*' => Http::response([], 503)]);

        $this->expectException(RequestException::class);
        (new SendReminderPush($notification->id))->handle($credentials);
    }
}
