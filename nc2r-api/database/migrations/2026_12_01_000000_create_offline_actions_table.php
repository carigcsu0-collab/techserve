<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('offline_actions', function (Blueprint $table) {
            $table->id();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->string('action_id', 32);
            $table->string('payload_hash', 64);
            $table->json('response')->nullable();
            $table->timestamps();
            $table->unique(['user_id', 'action_id']);
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('offline_actions');
    }
};
