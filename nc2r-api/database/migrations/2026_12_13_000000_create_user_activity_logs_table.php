<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('user_activity_logs', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->nullable()->constrained()->nullOnDelete();
            $table->unsignedBigInteger('actor_id');
            $table->string('user_name');
            $table->string('action', 255);
            $table->string('source', 16);
            $table->string('client_event_id', 32)->nullable();
            $table->dateTime('occurred_at', 6);
            $table->dateTime('recorded_at', 6);
            $table->unique(['user_id', 'client_event_id']);
            $table->index('occurred_at');
        });

        DB::table('admin_audit_logs')->orderBy('admin_audit_logs.id')
            ->leftJoin('users', 'users.id', '=', 'admin_audit_logs.admin_id')
            ->select('admin_audit_logs.*', 'users.name as user_name')
            ->chunk(500, function ($logs) {
                foreach ($logs as $log) {
                    DB::table('user_activity_logs')->insert([
                        'user_id' => $log->admin_id,
                        'actor_id' => $log->admin_id,
                        'user_name' => $log->user_name ?? 'Deleted user',
                        'action' => $log->summary,
                        'source' => 'server',
                        'occurred_at' => $log->created_at,
                        'recorded_at' => $log->created_at,
                    ]);
                }
            });
    }

    public function down(): void
    {
        Schema::dropIfExists('user_activity_logs');
    }
};
