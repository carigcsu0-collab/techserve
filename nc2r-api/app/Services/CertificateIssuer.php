<?php

namespace App\Services;

use App\Models\User;
use Barryvdh\DomPDF\Facade\Pdf;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;

class CertificateIssuer
{
    public function __construct(private ReminderService $reminders) {}

    /**
     * Generate the learner's certificate once; returns the existing URL if present.
     */
    public function issue(User $user): string
    {
        $url = DB::transaction(function () use ($user) {
            $locked = User::whereKey($user->id)->lockForUpdate()->firstOrFail();
            if ($locked->certificate_url !== null) {
                return $locked->certificate_url;
            }

            $path = "certificates/certificate-{$locked->id}.pdf";

            $pdf = Pdf::loadView('certificate', [
                'name' => $locked->name,
                'course' => 'NC II Reviewer — Computer Systems Servicing',
                'date' => now()->format('F d, Y'),
                'certificateId' => sprintf('NC2R-%06d-%s', $locked->id, now()->format('Y')),
            ])->setPaper('a4', 'landscape');

            if (! Storage::disk('public')->put($path, $pdf->output())) {
                throw new \RuntimeException('Could not save the certificate.');
            }

            $url = asset("storage/{$path}");
            $locked->update(['certificate_url' => $url]);
            $this->reminders->create($locked, 'Certificate available', 'Congratulations! Your certificate of completion is available in TechServe.', 'certificate');
            User::where('role', 'admin')->orderBy('id')->chunkById(100, function ($admins) use ($locked) {
                foreach ($admins as $admin) {
                    $this->reminders->create($admin, 'Learner completed the course', "{$locked->name} earned a certificate of completion.", 'certificate');
                }
            });

            return $url;
        });
        $user->certificate_url = $url;
        return $url;
    }
}
