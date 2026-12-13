import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/providers/api_provider.dart';
import 'package:nc2r/services/api_service.dart';
import 'package:nc2r/widgets/activity_page.dart';
import 'package:nc2r/widgets/app_page_route.dart';

class _ActivityApi extends ApiService {
  final screens = <String>[];

  @override
  Future<void> recordActivity(String description, {bool screen = false}) async {
    if (screen) screens.add(description);
  }
}

void main() {
  testWidgets('records opening and returning to named screens', (tester) async {
    final api = _ActivityApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiServiceProvider.overrideWithValue(api)],
        child: MaterialApp(
          navigatorObservers: [activityRouteObserver],
          home: ActivityPage(
            name: 'Home',
            child: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    SlidePageRoute(
                      activityName: 'Lesson #5',
                      builder: (_) => const Scaffold(body: Text('Lesson')),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(api.screens, ['Home', 'Lesson #5', 'Home']);
  });
}
