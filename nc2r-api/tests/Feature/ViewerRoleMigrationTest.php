<?php

namespace Tests\Feature;

use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
use Tests\TestCase;

class ViewerRoleMigrationTest extends TestCase
{
    public function test_sqlite_migration_preserves_related_records_and_guards_rollback(): void
    {
        $original = DB::getDefaultConnection();
        config(['database.connections.viewer_migration_test' => [
            'driver' => 'sqlite',
            'database' => ':memory:',
            'prefix' => '',
            'foreign_key_constraints' => true,
        ]]);
        DB::setDefaultConnection('viewer_migration_test');
        try {
            Schema::create('users', function (Blueprint $table) {
                $table->id();
                $table->enum('role', ['admin', 'user'])->default('user');
            });
            Schema::create('related_records', function (Blueprint $table) {
                $table->id();
                $table->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            });
            DB::table('users')->insert(['id' => 1, 'role' => 'user']);
            DB::table('related_records')->insert(['user_id' => 1]);
            $migration = require database_path('migrations/2026_12_13_010000_add_viewer_role.php');
            $migration->up();
            $this->assertSame(1, DB::table('related_records')->count());
            DB::table('users')->where('id', 1)->update(['role' => 'viewer']);
            try {
                $migration->down();
                $this->fail('Rollback must refuse existing viewer accounts.');
            } catch (\RuntimeException $error) {
                $this->assertStringContainsString('Reassign viewer accounts', $error->getMessage());
            }
            DB::table('users')->where('id', 1)->update(['role' => 'user']);
            $migration->down();
            $this->assertSame(1, DB::table('related_records')->count());
            $this->assertSame([], DB::select('PRAGMA foreign_key_check'));
        } finally {
            DB::setDefaultConnection($original);
            DB::purge('viewer_migration_test');
        }
    }
}
