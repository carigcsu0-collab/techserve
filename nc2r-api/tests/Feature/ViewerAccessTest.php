<?php

namespace Tests\Feature;

use App\Models\User;
use App\Models\Lesson;
use App\Models\Quiz;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Auth;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class ViewerAccessTest extends TestCase
{
    use RefreshDatabase;

    public function test_admin_can_create_and_assign_viewer_role(): void
    {
        Sanctum::actingAs(User::factory()->create(['role' => 'admin']));
        $id = $this->postJson('/api/admin/users', [
            'name' => 'Monitor', 'email' => 'monitor@example.test',
            'password' => 'password123', 'role' => 'viewer',
        ])->assertCreated()->assertJsonPath('user.role', 'viewer')->json('user.id');
        $this->putJson('/api/admin/users/'.$id.'/role', ['role' => 'user'])->assertOk();
        $this->putJson('/api/admin/users/'.$id.'/role', ['role' => 'viewer'])
            ->assertOk()->assertJsonPath('user.role', 'viewer');
    }

    public function test_viewer_can_monitor_and_log_activity_but_cannot_modify_or_study(): void
    {
        $viewer = User::factory()->create(['role' => 'viewer']);
        $learner = User::factory()->create();
        $lesson = Lesson::factory()->create();
        $quiz = Quiz::factory()->for($lesson)->create();
        Sanctum::actingAs($viewer);
        $this->getJson('/api/user')->assertOk();
        $this->getJson('/api/admin/users')->assertOk()
            ->assertJsonFragment(['id' => $learner->id, 'email' => $learner->email]);
        $this->getJson('/api/admin/users/'.$learner->id)->assertOk();
        $this->postJson('/api/activity/screens', ['events' => [[
            'id' => str_repeat('b', 32), 'kind' => 'screen',
            'description' => 'Viewer users', 'occurred_at' => '2026-12-13T04:05:06.123Z',
        ]]])->assertOk();
        $this->getJson('/api/admin/activity-logs')->assertOk()
            ->assertJsonPath('logs.0.profile.email', $viewer->email)
            ->assertJsonPath('logs.0.profile.role', 'viewer');

        $this->postJson('/api/admin/users', [])->assertForbidden();
        $this->putJson('/api/admin/users/'.$learner->id.'/role', ['role' => 'admin'])->assertForbidden();
        $this->deleteJson('/api/admin/users/'.$learner->id)->assertForbidden();
        $this->getJson('/api/admin/dashboard')->assertForbidden();
        $this->getJson('/api/qualifications')->assertForbidden();
        $this->getJson('/api/lessons/'.$lesson->id.'/quiz')->assertForbidden();
        $this->postJson('/api/quizzes/'.$quiz->id.'/submit', ['answers' => []])->assertForbidden();
        $this->putJson('/api/user/profile', ['name' => 'Changed'])->assertForbidden();
    }

    public function test_learner_cannot_access_monitoring_routes(): void
    {
        Sanctum::actingAs(User::factory()->create());
        $this->getJson('/api/admin/users')->assertForbidden();
        $this->getJson('/api/admin/activity-logs')->assertForbidden();
    }

    public function test_avatar_access_and_role_changes_apply_to_existing_tokens(): void
    {
        Storage::fake('public');
        Storage::disk('public')->put('avatars/profile.png', 'image data');
        $target = User::factory()->create(['avatar_path' => 'avatars/profile.png']);
        $viewer = User::factory()->create(['role' => 'viewer']);
        $token = $viewer->createToken('test')->plainTextToken;

        $response = $this->withToken($token)->get('/api/admin/users/'.$target->id.'/avatar')->assertOk();
        $this->assertSame('image data', $response->streamedContent());
        $viewer->forceFill(['role' => 'user'])->save();
        Auth::forgetGuards();
        $this->withToken($token)->getJson('/api/admin/users')->assertForbidden();
        $this->withToken($token)->get('/api/admin/users/'.$target->id.'/avatar')->assertForbidden();
    }

    public function test_viewer_role_migration_refuses_an_active_sqlite_transaction(): void
    {
        $user = User::factory()->create();
        $migration = require database_path('migrations/2026_12_13_010000_add_viewer_role.php');
        try {
            $migration->up();
            $this->fail('The migration should refuse an active SQLite transaction.');
        } catch (\RuntimeException $error) {
            $this->assertStringContainsString('outside a SQLite transaction', $error->getMessage());
        }
        $this->assertDatabaseHas('users', ['id' => $user->id]);
    }
}
