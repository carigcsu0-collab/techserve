<?php

namespace App\Models;

use Carbon\CarbonInterface;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;

class UserActivityLog extends Model
{
    public $timestamps = false;

    protected $fillable = [
        'user_id', 'actor_id', 'user_name', 'action', 'source', 'client_event_id',
        'occurred_at', 'recorded_at',
    ];

    protected $dateFormat = 'Y-m-d H:i:s.u';

    protected function casts(): array
    {
        return ['occurred_at' => 'datetime', 'recorded_at' => 'datetime'];
    }

    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    public static function record(User $user, string $action, ?CarbonInterface $occurredAt = null, ?string $eventId = null): self
    {
        return static::create([
            'user_id' => $user->id,
            'actor_id' => $user->id,
            'user_name' => $user->name,
            'action' => $action,
            'source' => $occurredAt ? 'device' : 'server',
            'client_event_id' => $eventId,
            'occurred_at' => $occurredAt?->utc() ?? now(),
            'recorded_at' => now(),
        ]);
    }
}
