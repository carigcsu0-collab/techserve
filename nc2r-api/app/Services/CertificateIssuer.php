<?php

namespace App\Services;

use App\Models\Qualification;
use App\Models\User;
class CertificateIssuer
{
    public function issue(User $user, ?Qualification $qualification = null): never
    {
        throw new \LogicException('Certificate generation is disabled.');
    }
}
