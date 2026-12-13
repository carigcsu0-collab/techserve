<?php

namespace Tests\Feature;

use App\Models\Qualification;
use App\Models\User;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\DB;
use Laravel\Sanctum\Sanctum;
use Tests\TestCase;

class OfflineLearningTest extends TestCase
{
    use RefreshDatabase;

    private function course(): array
    {
        $qualification = Qualification::create([
            'title' => 'Course',
            'description' => 'Description',
            'order_index' => 1,
        ]);
        $first = $qualification->lessons()->create([
            'title' => 'First',
            'description' => 'Body',
            'media_type' => 'video',
            'media_url' => 'https://example.test/first.mp4',
            'order_index' => 1,
        ]);
        $second = $qualification->lessons()->create([
            'title' => 'Second',
            'description' => 'Body',
            'media_type' => 'video',
            'media_url' => 'https://example.test/second.mp4',
            'order_index' => 2,
        ]);
        $quiz = $first->quiz()->create(['passing_score' => 75]);
        $question = $quiz->questions()->create([
            'question_text' => 'Question',
            'question_type' => 'multiple_choice',
            'options' => ['a', 'b'],
            'correct_answer' => 'a',
        ]);

        return [$qualification, $first, $second, $quiz, $question];
    }

    public function test_download_requires_authentication_and_contains_offline_data(): void
    {
        [$qualification, , $second, $quiz] = $this->course();
        $this->getJson("/api/qualifications/{$qualification->id}/offline")->assertUnauthorized();
        $user = User::factory()->create();
        Sanctum::actingAs($user);

        $this->getJson("/api/qualifications/{$qualification->id}")
            ->assertJsonPath('lessons.1.media_url', null);
        $this->getJson("/api/qualifications/{$qualification->id}/offline")
            ->assertOk()
            ->assertJsonPath('detail.lessons.1.id', $second->id)
            ->assertJsonPath('detail.lessons.1.is_unlocked', false)
            ->assertJsonPath('detail.lessons.1.media_url', 'https://example.test/second.mp4')
            ->assertJsonPath("quizzes.{$quiz->lesson_id}.questions.0.correct_answer", 'a')
            ->assertJsonPath('learning_reset_version', $user->learning_reset_version);
    }

    public function test_offline_action_is_idempotent_and_rejects_changed_payload(): void
    {
        [, $lesson, , $quiz, $question] = $this->course();
        $user = User::factory()->create();
        Sanctum::actingAs($user);
        $action = [
            'action_id' => str_repeat('a', 32),
            'type' => 'quiz',
            'target_id' => $quiz->id,
            'answers' => [(string) $question->id => 'a'],
            'occurred_at' => '2026-12-13T04:05:06.123Z',
        ];

        $first = $this->postJson('/api/offline/actions', $action)
            ->assertOk()->assertJsonPath('result.passed', true);
        $second = $this->postJson('/api/offline/actions', $action)
            ->assertOk()->assertJsonPath('result.passed', true);
        $this->assertSame($first->json(), $second->json());
        $this->assertDatabaseCount('quiz_submissions', 1);
        $this->assertDatabaseCount('user_activity_logs', 1);
        $this->assertDatabaseHas('user_activity_logs', [
            'user_id' => $user->id,
            'action' => 'Synced offline quiz #'.$quiz->id,
            'source' => 'device',
        ]);
        $this->assertDatabaseHas('user_progress', [
            'user_id' => $user->id,
            'lesson_id' => $lesson->id,
            'is_completed' => true,
        ]);
        $action['answers'][(string) $question->id] = 'b';
        $this->postJson('/api/offline/actions', $action)->assertStatus(409);
    }

    public function test_offline_actions_from_before_learning_reset_are_rejected(): void
    {
        [, , , $quiz, $question] = $this->course();
        $user = User::factory()->create();
        $user->forceFill(['learning_reset_version' => 1])->save();
        Sanctum::actingAs($user);

        $this->postJson('/api/offline/actions', [
            'action_id' => str_repeat('c', 32),
            'type' => 'quiz',
            'target_id' => $quiz->id,
            'answers' => [(string) $question->id => 'a'],
            'learning_reset_version' => 0,
        ])
            ->assertStatus(409)
            ->assertJsonPath('message', 'An administrator reset your learning data. Remove this offline download, discard its pending actions, and download it again before syncing.');

        $this->assertDatabaseCount('offline_actions', 0);
        $this->assertDatabaseCount('quiz_submissions', 0);
    }

    public function test_sync_does_not_allow_completing_a_locked_lesson(): void
    {
        [, , $second] = $this->course();
        Sanctum::actingAs(User::factory()->create());

        $this->postJson('/api/offline/actions', [
            'action_id' => str_repeat('b', 32),
            'type' => 'lesson',
            'target_id' => $second->id,
        ])->assertForbidden();
        $this->assertDatabaseCount('offline_actions', 0);
    }

    public function test_ordered_offline_attempts_unlock_without_issuing_certificate(): void
    {
        Storage::fake('public');
        [$qualification, , $second, $quiz, $question] = $this->course();
        $pre = $qualification->exams()->create(['type' => 'pre', 'passing_score' => 75]);
        $post = $qualification->exams()->create(['type' => 'post', 'passing_score' => 75]);
        $preQuestion = $pre->questions()->create([
            'question_text' => 'Pre',
            'question_type' => 'multiple_choice',
            'options' => ['a', 'b'],
            'correct_answer' => 'a',
        ]);
        $postQuestion = $post->questions()->create([
            'question_text' => 'Post',
            'question_type' => 'multiple_choice',
            'options' => ['a', 'b'],
            'correct_answer' => 'a',
        ]);
        $user = User::factory()->create();
        Sanctum::actingAs($user);

        $package = $this->getJson("/api/qualifications/{$qualification->id}/offline")->assertOk();
        $package->assertJsonPath('exams.pre.questions.0.correct_answer', 'a')
            ->assertJsonPath('exams.post.question_count', 1);
        $actions = [
            ['action_id' => str_repeat('1', 32), 'type' => 'exam', 'target_id' => $pre->id, 'answers' => [(string) $preQuestion->id => 'a']],
            ['action_id' => str_repeat('2', 32), 'type' => 'quiz', 'target_id' => $quiz->id, 'answers' => [(string) $question->id => 'a']],
            ['action_id' => str_repeat('3', 32), 'type' => 'lesson', 'target_id' => $second->id],
            ['action_id' => str_repeat('4', 32), 'type' => 'exam', 'target_id' => $post->id, 'answers' => [(string) $postQuestion->id => 'a']],
        ];
        $this->postJson('/api/offline/actions', $actions[3])->assertForbidden();
        foreach ($actions as $index => $action) {
            $actions[$index]['occurred_at'] = '2020-01-02T03:04:05.123Z';
        }
        foreach ($actions as $action) {
            $this->postJson('/api/offline/actions', $action)->assertOk();
        }
        $this->assertDatabaseCount('exam_attempts', 2);
        $this->assertDatabaseCount('quiz_submissions', 1);
        $this->postJson('/api/offline/actions', $actions[3])->assertOk()
            ->assertJsonPath('result.passed', true);
        $this->assertDatabaseCount('exam_attempts', 2);
        $logs = DB::table('user_activity_logs')->where('user_id', $user->id)->orderBy('id')->get();
        $this->assertCount(4, $logs);
        foreach ($actions as $index => $action) {
            $this->assertSame("Synced offline {$action['type']} #{$action['target_id']}", $logs[$index]->action);
            $this->assertSame('device', $logs[$index]->source);
            $this->assertTrue(\Carbon\Carbon::parse($logs[$index]->occurred_at, 'UTC')
                ->equalTo(\Carbon\Carbon::parse($action['occurred_at'])));
            $this->assertTrue(\Carbon\Carbon::parse($logs[$index]->recorded_at, 'UTC')
                ->greaterThan(\Carbon\Carbon::parse($action['occurred_at'])));
        }
        $this->assertNull($user->fresh()->certificate_url);
    }

    public function test_legacy_certificate_is_preserved_but_not_exposed_on_offline_retry(): void
    {
        Storage::fake('public');
        [, , , $quiz, $question] = $this->course();
        $user = User::factory()->create(['certificate_url' => 'https://example.test/old.pdf']);
        $path = "certificates/certificate-{$user->id}.pdf";
        Storage::disk('public')->put($path, 'old certificate');
        Sanctum::actingAs($user);
        $action = [
            'action_id' => str_repeat('d', 32),
            'type' => 'quiz',
            'target_id' => $quiz->id,
            'answers' => [(string) $question->id => 'a'],
        ];
        $this->postJson('/api/offline/actions', $action)->assertOk();
        DB::table('offline_actions')->where('action_id', $action['action_id'])->update([
            'response' => json_encode(['completed' => true, 'certificate_url' => 'https://example.test/old.pdf']),
        ]);

        $this->postJson('/api/offline/actions', $action)->assertOk()
            ->assertJsonPath('result.completed', true)
            ->assertJsonPath('result.certificate_url', null);
        $this->getJson('/api/user')->assertOk()->assertJsonMissingPath('certificate_url');
        Storage::disk('public')->assertExists($path);
        $this->assertSame('https://example.test/old.pdf', $user->fresh()->certificate_url);
    }
}
