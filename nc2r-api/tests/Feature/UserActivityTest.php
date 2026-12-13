<?php

namespace Tests\Feature;

use App\Models\AdminAuditLog;
use App\Models\User;
use App\Models\UserActivityLog;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Schema;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class UserActivityTest extends TestCase
{
    use RefreshDatabase;

    public function test_sign_in_change_and_sign_out_are_logged_without_secrets(): void
    {
        $user = User::factory()->create(['password' => 'password123']);
        $token = $this->postJson('/api/login', [
            'email' => $user->email, 'password' => 'password123',
        ])->assertOk()->json('token');

        $this->withToken($token)->putJson('/api/user/profile', ['name' => 'New name'])
            ->assertOk();
        $this->withToken($token)->postJson('/api/logout')->assertOk();

        $this->assertDatabaseHas('user_activity_logs', ['user_id' => $user->id, 'action' => 'Signed in with password']);
        $this->assertDatabaseHas('user_activity_logs', ['user_id' => $user->id, 'action' => 'Updated profile']);
        $this->assertDatabaseHas('user_activity_logs', ['user_id' => $user->id, 'action' => 'Signed out']);
        $this->assertStringNotContainsString('password123', json_encode(\DB::table('user_activity_logs')->get()));
    }

    public function test_screen_events_are_idempotent_and_reports_are_admin_only(): void
    {
        $user = User::factory()->create();
        Sanctum::actingAs($user);
        $event = [
            'id' => str_repeat('a', 32),
            'kind' => 'screen',
            'description' => 'Lesson Detail',
            'occurred_at' => '2026-12-13T04:05:06.123Z',
        ];
        $this->postJson('/api/activity/screens', ['events' => [$event]])->assertOk();
        $this->postJson('/api/activity/screens', ['events' => [$event]])->assertOk();
        $changed = $event;
        $changed['description'] = 'Different screen';
        $this->postJson('/api/activity/screens', ['events' => [$changed]])->assertStatus(409);
        $this->assertDatabaseCount('user_activity_logs', 1);
        $this->getJson('/api/admin/activity-logs')->assertForbidden();

        Sanctum::actingAs(User::factory()->create(['role' => 'admin']));
        $this->getJson('/api/admin/activity-logs')->assertOk()
            ->assertJsonPath('logs.0.user_name', $user->name)
            ->assertJsonPath('logs.0.actor_id', $user->id)
            ->assertJsonPath('logs.0.action', 'Viewed Lesson Detail')
            ->assertJsonPath('logs.0.source', 'device')
            ->assertJsonPath('logs.0.occurred_at', '2026-12-13T04:05:06.123000Z');

        $user->delete();
        $this->assertDatabaseHas('user_activity_logs', ['user_id' => null, 'actor_id' => $user->id, 'user_name' => $user->name]);
    }

    public function test_rejects_invalid_device_timestamp(): void
    {
        Sanctum::actingAs(User::factory()->create());
        $this->postJson('/api/activity/screens', ['events' => [[
            'id' => str_repeat('a', 32),
            'kind' => 'screen',
            'description' => 'Home',
            'occurred_at' => 'not a timestamp',
        ]]])->assertUnprocessable();
        $this->assertDatabaseCount('user_activity_logs', 0);
    }

    public function test_report_uses_current_profile_and_preserves_deleted_actor(): void
    {
        $user = User::factory()->create(['name' => 'Original name']);
        UserActivityLog::record($user, 'Opened a page');
        $user->forceFill([
            'name' => 'Current name',
            'email' => 'current@example.test',
            'role' => 'viewer',
            'avatar_path' => 'avatars/current.png',
        ])->save();
        Sanctum::actingAs(User::factory()->create(['role' => 'admin']));

        $report = $this->getJson('/api/admin/activity-logs')->assertOk()
            ->assertJsonPath('logs.0.user_name', 'Original name')
            ->assertJsonPath('logs.0.profile.name', 'Current name')
            ->assertJsonPath('logs.0.profile.email', 'current@example.test')
            ->assertJsonPath('logs.0.profile.role', 'viewer');
        $this->assertStringContainsString('avatars/current.png', $report->json('logs.0.profile.avatar_url'));

        $user->delete();
        $this->getJson('/api/admin/activity-logs')->assertOk()
            ->assertJsonPath('logs.0.actor_id', $user->id)
            ->assertJsonPath('logs.0.user_name', 'Original name')
            ->assertJsonPath('logs.0.profile', null);
    }

    public function test_report_pagination_does_not_skip_entries(): void
    {
        $user = User::factory()->create();
        for ($i = 0; $i < 101; $i++) {
            UserActivityLog::record($user, 'Event '.$i);
        }
        Sanctum::actingAs(User::factory()->create(['role' => 'admin']));
        $first = $this->getJson('/api/admin/activity-logs')->assertOk();
        $this->assertCount(100, $first->json('logs'));
        $next = $first->json('next_before');
        $second = $this->getJson('/api/admin/activity-logs?before='.$next)->assertOk();
        $this->assertCount(1, $second->json('logs'));
        $this->assertNull($second->json('next_before'));
        $this->assertLessThan($next, $second->json('logs.0.id'));
    }

    public function test_admin_changes_are_described_in_the_activity_report(): void
    {
        $admin = User::factory()->create(['role' => 'admin']);
        Sanctum::actingAs($admin);
        $qualification = $this->postJson('/api/admin/qualifications', [
            'title' => 'Training', 'description' => 'Course',
        ])->assertCreated()->json('qualification.id');
        $this->putJson('/api/admin/qualifications/'.$qualification, [
            'title' => 'Updated training',
        ])->assertOk();

        $this->assertDatabaseHas('user_activity_logs', ['actor_id' => $admin->id, 'action' => 'Created qualification']);
        $this->assertDatabaseHas('user_activity_logs', ['actor_id' => $admin->id, 'action' => 'Updated qualification #'.$qualification]);
    }

    public function test_existing_admin_audit_history_is_imported(): void
    {
        $admin = User::factory()->create(['role' => 'admin']);
        AdminAuditLog::record($admin, 'lesson.updated', 'Updated a lesson');

        Schema::drop('user_activity_logs');
        $migration = require database_path('migrations/2026_12_13_000000_create_user_activity_logs_table.php');
        $migration->up();

        $this->assertDatabaseHas('user_activity_logs', [
            'actor_id' => $admin->id,
            'user_name' => $admin->name,
            'action' => 'Updated a lesson',
            'source' => 'server',
        ]);
    }
}
