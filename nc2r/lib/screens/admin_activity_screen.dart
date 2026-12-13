import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/admin_models.dart';
import '../providers/api_provider.dart';
import '../services/error_messages.dart';
import '../widgets/activity_page.dart';
import '../widgets/profile_avatar.dart';
import 'admin_users_tab.dart';

String activityTime(DateTime value) {
  final time = value.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  final offset = time.timeZoneOffset;
  final sign = offset.isNegative ? '-' : '+';
  final minutes = offset.inMinutes.abs();
  return '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}.'
      '${time.millisecond.toString().padLeft(3, '0')}'
      '${time.microsecond.toString().padLeft(3, '0')} '
      'UTC$sign${two(minutes ~/ 60)}:${two(minutes % 60)}';
}

String printableActivityText(String value, TtfParser font) =>
    value.runes.map((rune) {
      if (rune == 10 || font.charToGlyphIndexMap.containsKey(rune)) {
        return String.fromCharCode(rune);
      }
      return '[U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}]';
    }).join();

class AdminActivityScreen extends ConsumerStatefulWidget {
  const AdminActivityScreen({super.key});

  @override
  ConsumerState<AdminActivityScreen> createState() =>
      _AdminActivityScreenState();
}

class _AdminActivityScreenState extends ConsumerState<AdminActivityScreen> {
  final List<UserActivityEntry> _logs = [];
  int? _nextBefore;
  bool _loading = false;
  bool _loaded = false;
  bool _printing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref
          .read(apiServiceProvider)
          .fetchUserActivity(before: reset ? null : _nextBefore);
      if (!mounted) return;
      setState(() {
        if (reset) _logs.clear();
        _logs.addAll(page.logs);
        _nextBefore = page.nextBefore;
        _loaded = true;
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _print() async {
    setState(() => _printing = true);
    try {
      final api = ref.read(apiServiceProvider);
      final entries = <UserActivityEntry>[];
      int? before;
      do {
        final page = await api.fetchUserActivity(before: before);
        entries.addAll(page.logs);
        before = page.nextBefore;
      } while (before != null);

      final avatars = <int, pw.MemoryImage>{};
      for (final entry in entries) {
        if (entry.profile?.avatarUrl != null &&
            !avatars.containsKey(entry.actorId)) {
          avatars[entry.actorId] = pw.MemoryImage(
            await api.fetchUserAvatar(entry.actorId),
          );
        }
      }
      final fontData = await rootBundle.load('assets/fonts/roboto-regular.ttf');
      final glyphs = TtfParser(fontData);
      final font = pw.Font.ttf(fontData);
      final printed = await Printing.layoutPdf(
        name: 'user-activity-report.pdf',
        onLayout: (format) async {
          final document = pw.Document();
          document.addPage(
            pw.MultiPage(
              pageFormat: format,
              maxPages: 100000,
              theme: pw.ThemeData.withFont(base: font, bold: font),
              build: (_) => [
                pw.Text(
                  'User activity report',
                  style: const pw.TextStyle(fontSize: 18),
                ),
                pw.SizedBox(height: 6),
                pw.Text(
                  'Generated ${activityTime(DateTime.now())}. '
                  'Times use the printing device time zone. '
                  'Device clock times are unverified; received times use the server clock. '
                  'Unsupported characters are shown as Unicode codes.',
                ),
                pw.SizedBox(height: 12),
                if (entries.isEmpty) pw.Text('No activity recorded.'),
                for (final entry in entries)
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(vertical: 5),
                    decoration: const pw.BoxDecoration(
                      border: pw.Border(bottom: pw.BorderSide(width: 0.3)),
                    ),
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        if (avatars[entry.actorId] != null) ...[
                          pw.SizedBox(
                            width: 32,
                            height: 32,
                            child: pw.Image(
                              avatars[entry.actorId]!,
                              fit: pw.BoxFit.cover,
                            ),
                          ),
                          pw.SizedBox(width: 8),
                        ],
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                printableActivityText(
                                  '${entry.profile?.name ?? entry.userName} (#${entry.actorId}) - ${entry.action}',
                                  glyphs,
                                ),
                              ),
                              if (entry.profile != null)
                                pw.Text(
                                  printableActivityText(
                                    '${roleLabel(entry.profile!.role)} - ${entry.profile!.email} (current profile)',
                                    glyphs,
                                  ),
                                )
                              else
                                pw.Text('Profile unavailable'),
                              if (entry.profile != null &&
                                  entry.profile!.name != entry.userName)
                                pw.Text(
                                  printableActivityText(
                                    'Name when recorded: ${entry.userName}',
                                    glyphs,
                                  ),
                                ),
                              pw.Text(
                                'Occurred: ${activityTime(entry.occurredAt)} '
                                '(${entry.source} clock)',
                              ),
                              if (entry.source == 'device')
                                pw.Text(
                                  'Received: ${activityTime(entry.recordedAt)} (server clock)',
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
          return document.save();
        },
      );
      if (printed && mounted) {
        trackActivity(ref, 'Printed user activity report');
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Could not print activity: ${friendlyError(error)}'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('User activity'),
      actions: [
        IconButton(
          tooltip: 'Print all activity',
          onPressed: _printing ? null : _print,
          icon: _printing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(),
                )
              : const Icon(Icons.print),
        ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Newest recorded first. Device clock times are unverified.',
          ),
          if (_error != null)
            ListTile(
              title: Text(_error!),
              trailing: TextButton(
                onPressed: () => _load(reset: !_loaded),
                child: const Text('Retry'),
              ),
            ),
          if (_loaded && _logs.isEmpty && !_loading)
            const ListTile(title: Text('No activity recorded yet.')),
          for (final entry in _logs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: ProfileAvatar(
                name: entry.profile?.name ?? entry.userName,
                url: entry.profile?.avatarUrl,
              ),
              title: Text(entry.action),
              subtitle: Text(
                '${entry.profile?.name ?? entry.userName} (#${entry.actorId})\n'
                '${entry.profile == null ? 'Profile unavailable' : '${roleLabel(entry.profile!.role)} · ${entry.profile!.email} (current profile)'}\n'
                '${entry.profile != null && entry.profile!.name != entry.userName ? 'Name when recorded: ${entry.userName}\n' : ''}'
                'Occurred: ${activityTime(entry.occurredAt)} (${entry.source} clock)'
                '${entry.source == 'device' ? '\nReceived: ${activityTime(entry.recordedAt)} (server clock)' : ''}',
              ),
              isThreeLine: true,
              onTap: entry.profile == null
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => ActivityPage(
                          name: 'User #${entry.actorId}',
                          child: AdminUserDetailScreen(userId: entry.actorId),
                        ),
                      ),
                    ),
            ),
          if (_loading) const Center(child: CircularProgressIndicator()),
          if (!_loading && _nextBefore != null)
            TextButton(
              onPressed: () => _load(),
              child: const Text('Load more'),
            ),
        ],
      ),
    ),
  );
}
