<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\Exam;
use App\Models\Lesson;
use App\Models\Qualification;
use App\Models\Quiz;
use App\Models\User;
use App\Models\UserActivityLog;
use Carbon\Carbon;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;

class OfflineController extends Controller
{
    /**
     * A learner explicitly downloads the whole qualification, including
     * locked media and answer keys, for local progression and grading.
     */
    public function download(Request $request, Qualification $qualification)
    {
        $detail = app(QualificationController::class)
            ->show($request, $qualification)->getData(true);
        $detail['qualification']['order_index'] = $qualification->order_index;
        $lessons = $qualification->lessons()->with('quiz.questions')->get();
        $media = $lessons->mapWithKeys(fn (Lesson $lesson) => [
            $lesson->id => $lesson->media_url,
        ]);
        foreach ($detail['lessons'] as &$lesson) {
            $lesson['media_url'] = $media[$lesson['id']];
        }
        unset($lesson);

        $questions = fn ($items) => $items->map(fn ($question) => [
            'id' => $question->id,
            'question_text' => $question->question_text,
            'question_type' => $question->question_type,
            'options' => $question->options ?? [],
            'correct_answer' => $question->correct_answer,
        ])->values();

        $quizzes = $lessons->mapWithKeys(function (Lesson $lesson) use ($questions) {
            $quiz = $lesson->quiz;
            if ($quiz === null || $quiz->questions->isEmpty()) {
                return [];
            }

            return [$lesson->id => [
                'id' => $quiz->id,
                'lesson_id' => $lesson->id,
                'passing_score' => $quiz->passing_score,
                'questions' => $questions($quiz->questions),
            ]];
        });
        $exams = collect([Exam::TYPE_PRE, Exam::TYPE_POST])
            ->mapWithKeys(function (string $type) use ($qualification, $questions) {
                $exam = $qualification->activeExam($type);
                if ($exam === null) {
                    return [];
                }
                $bank = $exam->questions()->get();

                return [$type => [
                    'id' => $exam->id,
                    'type' => $type,
                    'passing_score' => $exam->passing_score,
                    'question_count' => $exam->itemsFor($bank->count()),
                    'questions' => $questions($bank),
                ]];
            });

        return response()->json([
            'detail' => $detail,
            'quizzes' => (object) $quizzes->all(),
            'exams' => (object) $exams->all(),
            'learning_reset_version' => $request->user()->learning_reset_version,
        ])->header('Cache-Control', 'no-store');
    }

    /**
     * Retrying an action after a lost response must not create another attempt.
     */
    public function sync(Request $request)
    {
        $data = $request->validate([
            'action_id' => ['required', 'string', 'regex:/\A[a-f0-9]{32}\z/'],
            'type' => ['required', 'in:lesson,quiz,exam'],
            'target_id' => ['required', 'integer', 'min:1'],
            'learning_reset_version' => ['sometimes', 'integer', 'min:0'],
            'occurred_at' => ['sometimes', 'date_format:Y-m-d\TH:i:s.u\Z,Y-m-d\TH:i:s.v\Z'],
            'answers' => ['required_if:type,quiz,exam', 'array'],
            'answers.*' => ['nullable', 'string'],
        ]);
        $learningResetVersion = (int) ($data['learning_reset_version'] ?? 0);
        $hash = hash('sha256', json_encode([
            $data['type'],
            $data['target_id'],
            $data['answers'] ?? null,
        ], JSON_THROW_ON_ERROR));
        $user = $request->user();

        $result = DB::transaction(function () use ($data, $hash, $user, $request, $learningResetVersion) {
            $lockedUser = User::whereKey($user->id)->lockForUpdate()->firstOrFail();
            abort_unless(
                $learningResetVersion === $lockedUser->learning_reset_version,
                409,
                'An administrator reset your learning data. Remove this offline download, discard its pending actions, and download it again before syncing.',
            );
            $request->setUserResolver(fn () => $lockedUser);

            DB::table('offline_actions')->insertOrIgnore([
                'user_id' => $user->id,
                'action_id' => $data['action_id'],
                'payload_hash' => $hash,
                'created_at' => now(),
                'updated_at' => now(),
            ]);
            $action = DB::table('offline_actions')
                ->where('user_id', $user->id)
                ->where('action_id', $data['action_id'])
                ->lockForUpdate()
                ->first();
            abort_unless($action !== null && hash_equals($action->payload_hash, $hash), 409, 'Offline action does not match the previous submission.');
            if ($action->response !== null) {
                return json_decode($action->response, true, flags: JSON_THROW_ON_ERROR);
            }

            $response = match ($data['type']) {
                'lesson' => app(ExamController::class)->completeLesson(
                    $request, Lesson::findOrFail($data['target_id'])
                ),
                'quiz' => $this->submitQuiz($request, Quiz::findOrFail($data['target_id'])),
                'exam' => app(ExamController::class)->submit(
                    $request, Exam::findOrFail($data['target_id'])
                ),
            };
            $payload = $response->getData(true);
            UserActivityLog::record(
                $lockedUser,
                'Synced offline '.$data['type'].' #'.$data['target_id'],
                isset($data['occurred_at']) ? Carbon::parse($data['occurred_at']) : null,
            );
            DB::table('offline_actions')->where('id', $action->id)->update([
                'response' => json_encode($payload, JSON_THROW_ON_ERROR),
                'updated_at' => now(),
            ]);

            return $payload;
        });

        if (array_key_exists('certificate_url', $result)) {
            $result['certificate_url'] = null;
        }

        return response()->json(['result' => $result]);
    }

    private function submitQuiz(Request $request, Quiz $quiz)
    {
        $user = $request->user();
        abort_unless($user->isAdmin() || $quiz->lesson->isUnlockedFor($user), 403, 'This lesson is locked.');

        return app(QuizController::class)->submit($request, $quiz);
    }
}
