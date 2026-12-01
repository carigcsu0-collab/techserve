import 'package:flutter/material.dart';

import '../providers/offline_download_provider.dart';

class OfflineDownloadStatusTile extends StatelessWidget {
  const OfflineDownloadStatusTile({
    super.key,
    required this.status,
    required this.onDismiss,
  });

  final OfflineDownloadStatus status;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(
      status.running
          ? Icons.downloading
          : status.error == null
          ? Icons.download_done
          : Icons.error_outline,
    ),
    title: Text(status.description),
    subtitle: status.running
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: status.filePercent == null
                    ? null
                    : status.filePercent! / 100,
              ),
              if (!status.notificationsEnabled)
                const Text(
                  'Enable notifications to see progress outside the app.',
                ),
            ],
          )
        : null,
    trailing: status.running
        ? null
        : IconButton(
            tooltip: 'Dismiss download status',
            onPressed: onDismiss,
            icon: const Icon(Icons.close),
          ),
  );
}
