import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/app_notification.dart';
import '../providers/api_provider.dart';
import '../services/error_messages.dart';
import '../widgets/activity_page.dart';

class NotificationsButton extends StatelessWidget {
  const NotificationsButton({super.key, this.isAdmin = false});

  final bool isAdmin;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Notifications',
    icon: const Icon(Icons.notifications_outlined),
    onPressed: () => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            ActivityPage(name: 'Notifications', child: NotificationsScreen(isAdmin: isAdmin)),
      ),
    ),
  );
}

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key, required this.isAdmin});

  final bool isAdmin;

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  final _items = <AppNotification>[];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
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
      final next = reset ? 1 : _page + 1;
      final result = await ref
          .read(apiServiceProvider)
          .fetchNotifications(next);
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(result.notifications);
        _page = next;
        _hasMore = result.hasMore;
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _markRead(AppNotification item) async {
    if (item.isRead) return;
    try {
      await ref.read(apiServiceProvider).markNotificationRead(item.id);
      if (mounted) await _load(reset: true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Notifications'),
      actions: [
        if (widget.isAdmin)
          IconButton(
            tooltip: 'New announcement',
            icon: const Icon(Icons.campaign_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) =>
                    const ActivityPage(name: 'New announcement', child: _AnnouncementScreen()),
              ),
            ),
          ),
      ],
    ),
    body: RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          if (_loading && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null)
            ListTile(
              title: Text(_error!),
              trailing: TextButton(
                onPressed: () => _load(reset: _items.isEmpty),
                child: const Text('Retry'),
              ),
            ),
          if (!_loading && _error == null && _items.isEmpty)
            const ListTile(title: Text('No notifications yet.')),
          for (final item in _items)
            ListTile(
              leading: Icon(
                item.isRead
                    ? Icons.notifications_none
                    : Icons.notifications_active,
              ),
              title: Text(item.title),
              subtitle: Text(
                '${item.body}\n${MaterialLocalizations.of(context).formatMediumDate(item.createdAt)}',
              ),
              trailing: item.isRead ? null : const Text('New'),
              onTap: () => _markRead(item),
            ),
          if (_hasMore && _items.isNotEmpty)
            TextButton(
              onPressed: _loading ? null : () => _load(),
              child: Text(_loading ? 'Loading…' : 'Load more'),
            ),
        ],
      ),
    ),
  );
}

class _AnnouncementScreen extends ConsumerStatefulWidget {
  const _AnnouncementScreen();

  @override
  ConsumerState<_AnnouncementScreen> createState() =>
      _AnnouncementScreenState();
}

class _AnnouncementScreenState extends ConsumerState<_AnnouncementScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _audience = 'users';
  bool _sending = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _sending = true);
    try {
      final count = await ref
          .read(apiServiceProvider)
          .sendAnnouncement(_title.text.trim(), _body.text.trim(), _audience);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Announcement created for $count users.')),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyError(error))));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('New announcement')),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            controller: _title,
            maxLength: 120,
            decoration: const InputDecoration(labelText: 'Title'),
            validator: (value) =>
                value == null || value.trim().isEmpty ? 'Enter a title.' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _body,
            maxLength: 2000,
            minLines: 3,
            maxLines: 8,
            decoration: const InputDecoration(labelText: 'Message'),
            validator: (value) => value == null || value.trim().isEmpty
                ? 'Enter a message.'
                : null,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _audience,
            decoration: const InputDecoration(labelText: 'Audience'),
            items: const [
              DropdownMenuItem(value: 'users', child: Text('Learners')),
              DropdownMenuItem(value: 'admins', child: Text('Admins')),
              DropdownMenuItem(value: 'all', child: Text('Everyone')),
            ],
            onChanged: _sending
                ? null
                : (value) {
                    if (value != null) setState(() => _audience = value);
                  },
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _sending ? null : _send,
            child: Text(_sending ? 'Sending…' : 'Send announcement'),
          ),
        ],
      ),
    ),
  );
}
