<?php

namespace Tests\Feature;

use App\Mail\EmailOtpMail;
use App\Models\User;
use App\Services\EmailOtpService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Mail;
use Tests\TestCase;

class EmailVerificationTest extends TestCase
{
    use RefreshDatabase;

    /** Reads the code that was emailed, since only its hash is stored. */
    private function codeSentTo(string $email): string
    {
        $code = null;
        Mail::assertSent(EmailOtpMail::class, function (EmailOtpMail $mail) use (&$code, $email) {
            $code = $mail->code;

            return $mail->hasTo($email);
        });

        return $code;
    }

    private function register(string $name = 'Ann', string $email = 'ann@x.com')
    {
        return $this->postJson('/api/register', ['name' => $name, 'email' => $email]);
    }

    public function test_register_needs_no_password_and_sends_code(): void
    {
        Mail::fake();

        $this->register()->assertCreated()
            ->assertJsonPath('verification_required', true)
            ->assertJsonMissingPath('token');

        $user = User::where('email', 'ann@x.com')->first();
        $this->assertNull($user->email_verified_at);
        $this->assertNull($user->getRawOriginal('password'));
        $this->codeSentTo('ann@x.com');
    }

    public function test_correct_code_returns_setup_token_not_session(): void
    {
        Mail::fake();
        $this->register()->assertCreated();

        $this->postJson('/api/verify-email', ['email' => 'ann@x.com', 'code' => $this->codeSentTo('ann@x.com')])
            ->assertOk()
            ->assertJsonPath('password_required', true)
            ->assertJsonStructure(['setup_token'])
            ->assertJsonMissingPath('token');

        $this->assertNotNull(User::where('email', 'ann@x.com')->first()->email_verified_at);
    }

    public function test_full_flow_activates_account_with_password(): void
    {
        Mail::fake();
        $this->register()->assertCreated();

        $setup = $this->postJson('/api/verify-email', [
            'email' => 'ann@x.com', 'code' => $this->codeSentTo('ann@x.com'),
        ])->json('setup_token');

        $this->postJson('/api/set-password', [
            'email' => 'ann@x.com', 'setup_token' => $setup,
            'password' => 'password123', 'password_confirmation' => 'password123',
        ])->assertOk()->assertJsonStructure(['token', 'user']);

        $this->postJson('/api/login', ['email' => 'ann@x.com', 'password' => 'password123'])->assertOk();

        // The setup token is single use.
        $this->postJson('/api/set-password', [
            'email' => 'ann@x.com', 'setup_token' => $setup,
            'password' => 'another12345', 'password_confirmation' => 'another12345',
        ])->assertStatus(422);
    }

    public function test_password_cannot_be_set_without_valid_setup_token(): void
    {
        Mail::fake();
        $this->register()->assertCreated();

        $this->postJson('/api/set-password', [
            'email' => 'ann@x.com', 'setup_token' => 'nope',
            'password' => 'password123', 'password_confirmation' => 'password123',
        ])->assertStatus(422);
    }

    public function test_account_without_password_cannot_log_in(): void
    {
        Mail::fake();
        $this->register()->assertCreated();

        $this->postJson('/api/login', ['email' => 'ann@x.com', 'password' => 'password123'])
            ->assertStatus(422);
    }

    public function test_wrong_code_is_rejected_and_locks_after_max_attempts(): void
    {
        Mail::fake();
        $this->register()->assertCreated();

        $real = $this->codeSentTo('ann@x.com');
        $wrong = $real === '000000' ? '111111' : '000000';

        for ($i = 0; $i < EmailOtpService::MAX_ATTEMPTS; $i++) {
            $this->postJson('/api/verify-email', ['email' => 'ann@x.com', 'code' => $wrong])
                ->assertStatus(422)->assertJsonValidationErrors('code');
        }

        $this->postJson('/api/verify-email', ['email' => 'ann@x.com', 'code' => $real])
            ->assertStatus(422);
        $this->assertNull(User::where('email', 'ann@x.com')->first()->email_verified_at);
    }

    public function test_expired_code_is_rejected(): void
    {
        Mail::fake();
        $this->register()->assertCreated();

        $code = $this->codeSentTo('ann@x.com');
        DB::table('users')->where('email', 'ann@x.com')->update(['email_otp_expires_at' => now()->subMinute()]);

        $this->postJson('/api/verify-email', ['email' => 'ann@x.com', 'code' => $code])
            ->assertStatus(422);
    }

    public function test_resend_is_rate_limited_by_cooldown(): void
    {
        Mail::fake();
        $this->register()->assertCreated();

        $this->postJson('/api/resend-verification', ['email' => 'ann@x.com'])
            ->assertStatus(429);

        Mail::assertSentCount(1);
    }

    public function test_email_that_never_finished_setup_can_be_registered_again(): void
    {
        Mail::fake();
        $this->register()->assertCreated();

        User::where('email', 'ann@x.com')->update(['email_otp_sent_at' => now()->subMinutes(5)]);

        $this->register('Ann Two')->assertCreated();

        $this->assertDatabaseCount('users', 1);
        $this->assertDatabaseHas('users', ['email' => 'ann@x.com', 'name' => 'Ann Two']);
    }

    public function test_repeated_registration_during_cooldown_does_not_claim_to_send_a_code(): void
    {
        Mail::fake();
        $this->register()->assertCreated();

        $this->register()->assertStatus(429);
        Mail::assertSentCount(1);
    }

    public function test_repeated_registration_during_cooldown_preserves_password_setup(): void
    {
        Mail::fake();
        $this->register()->assertCreated();
        $setup = $this->postJson('/api/verify-email', [
            'email' => 'ann@x.com', 'code' => $this->codeSentTo('ann@x.com'),
        ])->assertOk()->json('setup_token');

        $this->register()->assertStatus(429);
        $this->postJson('/api/set-password', [
            'email' => 'ann@x.com', 'setup_token' => $setup,
            'password' => 'password123', 'password_confirmation' => 'password123',
        ])->assertOk();
    }

    public function test_one_hundred_users_on_one_ip_can_register_and_set_passwords(): void
    {
        Mail::fake();

        for ($i = 0; $i < 100; $i++) {
            $email = "learner{$i}@example.com";
            $this->register('Learner', $email)->assertCreated();

            $setup = $this->postJson('/api/verify-email', [
                'email' => $email, 'code' => $this->codeSentTo($email),
            ])->assertOk()->json('setup_token');

            $token = $this->postJson('/api/set-password', [
                'email' => $email, 'setup_token' => $setup,
                'password' => 'password123', 'password_confirmation' => 'password123',
            ])->assertOk()->assertJsonStructure(['token', 'user'])->json('token');

            $this->withToken($token)->getJson('/api/qualifications')->assertOk();
            $this->flushHeaders();
        }
    }

    public function test_verification_limits_are_per_email_and_separate_from_password_setup(): void
    {
        for ($i = 0; $i < 10; $i++) {
            $this->withServerVariables(['REMOTE_ADDR' => "192.0.2.$i"])->postJson('/api/verify-email', [
                'email' => 'ann@example.com', 'code' => '123456',
            ])->assertStatus(422);
        }

        $this->postJson('/api/verify-email', [
            'email' => 'ANN@example.com', 'code' => '123456',
        ])->assertStatus(429);
        $this->postJson('/api/verify-email', [
            'email' => 'other@example.com', 'code' => '123456',
        ])->assertStatus(422);
        $this->postJson('/api/set-password', [
            'email' => 'ann@example.com', 'setup_token' => 'invalid',
            'password' => 'password123', 'password_confirmation' => 'password123',
        ])->assertStatus(422);
    }

    public function test_registration_has_a_shared_ip_abuse_limit(): void
    {
        for ($i = 0; $i < 200; $i++) {
            $this->postJson('/api/register', ['email' => "learner{$i}@example.com"])
                ->assertStatus(422);
        }

        $this->postJson('/api/register', ['email' => 'another@example.com'])
            ->assertStatus(429);
    }

    public function test_active_email_cannot_be_registered_again(): void
    {
        User::factory()->create(['email' => 'ann@x.com']);

        $this->register()->assertStatus(422)->assertJsonValidationErrors('email');
    }
}
