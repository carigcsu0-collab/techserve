<?php

namespace App\Models;

use Illuminate\Database\Eloquent\Model;

class NotificationDevice extends Model
{
    protected $fillable = ['user_id', 'access_token_id', 'token'];

    protected $hidden = ['token'];
}
