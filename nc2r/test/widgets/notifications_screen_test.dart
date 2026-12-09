import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/models/app_notification.dart';
import 'package:nc2r/providers/api_provider.dart';
import 'package:nc2r/screens/notifications_screen.dart';
import 'package:nc2r/services/api_service.dart';

class _FakeApi extends ApiService {
  bool read = false;
  String? audience;

  @override
  Future<({List<AppNotification> notifications, bool hasMore})>
  fetchNotifications(int page) async => (
    notifications: [
      AppNotification(
        id: 1,
        title: 'Continue learning',
        body: 'Return to your lessons.',
        createdAt: DateTime(2026, 12, 9),
        isRead: read,
      ),
    ],
    hasMore: false,
  );

  @override
  Future<void> markNotificationRead(int id) async {
    read = true;
  }

  @override
  Future<int> sendAnnouncement(String title, String body, String audience) async {
    this.audience = audience;
    return 2;
  }
}

void main() {
  testWidgets('a learner can read an inbox reminder', (tester) async {
    final api = _FakeApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [apiServiceProvider.overrideWithValue(api)],
      child: const MaterialApp(home: NotificationsScreen(isAdmin: false)),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Continue learning'), findsOneWidget);
    expect(find.text('New'), findsOneWidget);
    await tester.tap(find.text('Continue learning'));
    await tester.pumpAndSettle();
    expect(find.text('New'), findsNothing);
    expect(find.byTooltip('New announcement'), findsNothing);
  });

  testWidgets('an admin can send an announcement to admins', (tester) async {
    final api = _FakeApi();
    await tester.pumpWidget(ProviderScope(
      overrides: [apiServiceProvider.overrideWithValue(api)],
      child: const MaterialApp(home: NotificationsScreen(isAdmin: true)),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('New announcement'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Update');
    await tester.enterText(find.byType(TextFormField).at(1), 'Please review.');
    await tester.tap(find.text('Learners').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Admins').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send announcement'));
    await tester.pumpAndSettle();
    expect(api.audience, 'admins');
    expect(find.text('Announcement created for 2 users.'), findsOneWidget);
  });
}
