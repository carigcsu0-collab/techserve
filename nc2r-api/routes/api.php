<?php

use App\Http\Controllers\Api\Admin\AuditLogController as AdminAuditLogController;
use App\Http\Controllers\Api\Admin\AnnouncementController as AdminAnnouncementController;
use App\Http\Controllers\Api\Admin\DashboardController as AdminDashboardController;
use App\Http\Controllers\Api\Admin\ExamController as AdminExamController;
use App\Http\Controllers\Api\Admin\LessonController as AdminLessonController;
use App\Http\Controllers\Api\Admin\UploadController as AdminUploadController;
use App\Http\Controllers\Api\Admin\QualificationController as AdminQualificationController;
use App\Http\Controllers\Api\Admin\QuestionController as AdminQuestionController;
use App\Http\Controllers\Api\Admin\QuizController as AdminQuizController;
use App\Http\Controllers\Api\Admin\UserController as AdminUserController;
use App\Http\Controllers\Api\AuthController;
use App\Http\Controllers\Api\ActivityController;
use App\Http\Controllers\Api\ExamController;
use App\Http\Controllers\Api\LessonController;
use App\Http\Controllers\Api\OfflineController;
use App\Http\Controllers\Api\NotificationController;
use App\Http\Controllers\Api\QualificationController;
use App\Http\Controllers\Api\QuizController;
use App\Http\Controllers\Api\SocialAuthController;
use App\Http\Controllers\Api\UserController;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Route;

Route::post('/register', [AuthController::class, 'register'])->middleware('throttle:registration');
Route::post('/login', [AuthController::class, 'login']);
Route::post('/verify-email', [AuthController::class, 'verifyEmail'])->middleware('throttle:email-verification');
Route::post('/set-password', [AuthController::class, 'setPassword'])->middleware('throttle:password-setup');
Route::post('/resend-verification', [AuthController::class, 'resendVerification'])->middleware('throttle:verification-resend');
Route::post('/auth/google', [SocialAuthController::class, 'google'])->middleware('throttle:20,1');
Route::post('/auth/facebook', [SocialAuthController::class, 'facebook'])->middleware('throttle:20,1');

Route::middleware(['auth:sanctum', 'viewer.scope', 'activity'])->group(function () {
    Route::post('/activity/screens', [ActivityController::class, 'store']);
    Route::get('/user', function (Request $request) {
        return $request->user();
    });
    Route::post('/logout', [AuthController::class, 'logout']);
    Route::get('/notifications', [NotificationController::class, 'index']);
    Route::post('/notifications/{notification}/read', [NotificationController::class, 'markRead']);
    Route::post('/notification-devices', [NotificationController::class, 'registerDevice']);
    Route::post('/notification-diagnostics', [NotificationController::class, 'reportDiagnostic'])->middleware('throttle:10,1');
    Route::put('/user/profile', [UserController::class, 'updateProfile']);
    Route::put('/user/password', [UserController::class, 'updatePassword']);
    Route::post('/user/avatar', [UserController::class, 'updateAvatar']);
    Route::delete('/user/avatar', [UserController::class, 'destroyAvatar']);

    Route::get('/lessons', [LessonController::class, 'index']);
    Route::get('/qualifications', [QualificationController::class, 'index']);
    Route::get('/qualifications/{qualification}', [QualificationController::class, 'show']);
    Route::get('/qualifications/{qualification}/offline', [OfflineController::class, 'download']);
    Route::post('/offline/actions', [OfflineController::class, 'sync']);
    Route::get('/lessons/{lesson}/quiz', [QuizController::class, 'show']);
    Route::post('/quizzes/{quiz}/submit', [QuizController::class, 'submit']);
    Route::post('/lessons/{lesson}/complete', [ExamController::class, 'completeLesson']);
    Route::get('/qualifications/{qualification}/exams/{type}', [ExamController::class, 'show']);
    Route::post('/exams/{exam}/submit', [ExamController::class, 'submit']);
});

Route::middleware(['auth:sanctum', 'monitor', 'activity'])->prefix('admin')->group(function () {
    Route::get('/activity-logs', [ActivityController::class, 'index']);
    Route::get('/users', [AdminUserController::class, 'index']);
    Route::get('/users/{user}/avatar', [AdminUserController::class, 'avatar']);
    Route::get('/users/{user}', [AdminUserController::class, 'show']);
});

Route::middleware(['auth:sanctum', 'admin', 'activity'])->prefix('admin')->group(function () {
    Route::get('/dashboard', [AdminDashboardController::class, 'index']);
    Route::get('/audit-logs', [AdminAuditLogController::class, 'index']);
    Route::post('/announcements', [AdminAnnouncementController::class, 'store']);

    Route::post('/users', [AdminUserController::class, 'store']);
    Route::put('/users/{user}', [AdminUserController::class, 'update']);
    Route::post('/users/{user}/reset-learning', [AdminUserController::class, 'resetLearning']);
    Route::delete('/users/{user}', [AdminUserController::class, 'destroy']);
    Route::put('/users/{user}/role', [AdminUserController::class, 'updateRole']);

    Route::get('/qualifications', [AdminQualificationController::class, 'index']);
    Route::post('/qualifications', [AdminQualificationController::class, 'store']);
    Route::put('/qualifications/reorder', [AdminQualificationController::class, 'reorder']);
    Route::put('/qualifications/{qualification}', [AdminQualificationController::class, 'update']);
    Route::delete('/qualifications/{qualification}', [AdminQualificationController::class, 'destroy']);

    Route::post('/uploads', [AdminUploadController::class, 'start']);
    Route::post('/uploads/{id}/chunk', [AdminUploadController::class, 'chunk']);
    Route::post('/lessons', [AdminLessonController::class, 'store']);
    Route::put('/lessons/reorder', [AdminLessonController::class, 'reorder']);
    Route::put('/lessons/{lesson}', [AdminLessonController::class, 'update']);
    Route::delete('/lessons/{lesson}', [AdminLessonController::class, 'destroy']);

    Route::post('/lessons/{lesson}/quiz', [AdminQuizController::class, 'store']);
    Route::put('/quizzes/{quiz}', [AdminQuizController::class, 'update']);
    Route::delete('/quizzes/{quiz}', [AdminQuizController::class, 'destroy']);
    Route::get('/quizzes/{quiz}/submissions', [AdminQuizController::class, 'submissions']);
    Route::delete('/quizzes/{quiz}/submissions/{submission}', [AdminQuizController::class, 'destroySubmission']);

    Route::post('/quizzes/{quiz}/questions', [AdminQuestionController::class, 'store']);
    Route::get('/qualifications/{qualification}/exams', [AdminExamController::class, 'index']);
    Route::put('/exams/{exam}', [AdminExamController::class, 'update']);
    Route::post('/exams/{exam}/questions', [AdminExamController::class, 'storeQuestion']);
    Route::post('/exams/{exam}/questions/bulk', [AdminExamController::class, 'bulkStore']);
    Route::put('/exam-questions/{question}', [AdminExamController::class, 'updateQuestion']);
    Route::delete('/exam-questions/{question}', [AdminExamController::class, 'destroyQuestion']);
    Route::put('/questions/{question}', [AdminQuestionController::class, 'update']);
    Route::delete('/questions/{question}', [AdminQuestionController::class, 'destroy']);
});
