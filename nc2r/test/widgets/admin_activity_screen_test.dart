import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nc2r/models/admin_models.dart';
import 'package:nc2r/models/app_user.dart';
import 'package:nc2r/providers/api_provider.dart';
import 'package:nc2r/providers/auth_provider.dart';
import 'package:nc2r/screens/admin_activity_screen.dart';
import 'package:nc2r/screens/viewer_shell.dart';
import 'package:nc2r/services/api_service.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';
// The printing package exposes its replaceable platform interface here.
// ignore: implementation_imports
import 'package:printing/src/interface.dart';

class _ActivityApi extends ApiService {
  final calls = <int?>[];
  final recorded = <String>[];
  final avatarCalls = <int>[];

  @override
  Future<Uint8List> fetchUserAvatar(int userId) async {
    avatarCalls.add(userId);
    return (await rootBundle.load('assets/logo.jpg')).buffer.asUint8List();
  }

  @override
  Future<({List<UserActivityEntry> logs, int? nextBefore})> fetchUserActivity({
    int? before,
  }) async {
    calls.add(before);
    final ids = before == null
        ? List.generate(100, (index) => 101 - index)
        : [1];
    return (
      logs: ids
          .map(
            (id) => UserActivityEntry(
              id: id,
              actorId: 7,
              userName: 'Test user',
              action: 'Action $id',
              source: id == 1 ? 'device' : 'server',
              occurredAt: DateTime.utc(2026, 12, 13, 4, 5, 6, 123, 456),
              recordedAt: DateTime.utc(2026, 12, 13, 5),
              profile: const ActivityProfile(
                name: 'Current user',
                email: 'current@example.test',
                role: 'viewer',
                avatarUrl: 'https://example.test/avatar.png',
              ),
            ),
          )
          .toList(),
      nextBefore: before == null ? 2 : null,
    );
  }

  @override
  Future<void> recordActivity(String description, {bool screen = false}) async {
    recorded.add(description);
  }

  @override
  Future<List<ManagedUser>> fetchUsers({String query = ''}) async => [
    const ManagedUser(
      id: 7,
      name: 'Current user',
      email: 'current@example.test',
      role: 'viewer',
      emailVerified: true,
    ),
  ];

  @override
  Future<UserDetail> fetchUserDetail(int id) async => UserDetail(
    user: (await fetchUsers()).single,
    totalLessons: 0,
    completedCount: 0,
    completedTitles: const [],
    attempts: const [],
  );
}

class _ViewerAuth extends AuthNotifier {
  @override
  Future<AppUser?> build() async => const AppUser(
    id: 2,
    name: 'Monitor',
    email: 'monitor@example.test',
    role: 'viewer',
    certificateUrl: null,
  );
}

class _Printing extends PrintingPlatform {
  Uint8List? bytes;

  @override
  Future<bool> layoutPdf(
    Printer? printer,
    LayoutCallback onLayout,
    String name,
    PdfPageFormat format,
    bool dynamicLayout,
    bool usePrinterSettings,
    OutputType outputType,
    bool forceCustomPrintPaper,
  ) async {
    bytes = await onLayout(format);
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('unsupported characters remain identifiable in reports', (
    tester,
  ) async {
    final font = TtfParser(
      await rootBundle.load('assets/fonts/roboto-regular.ttf'),
    );
    expect(printableActivityText('A 😀', font), 'A [U+1F600]');
  });

  testWidgets('prints all pages of activity as a PDF', (tester) async {
    final api = _ActivityApi();
    final printing = _Printing();
    final original = PrintingPlatform.instance;
    PrintingPlatform.instance = printing;
    addTearDown(() => PrintingPlatform.instance = original);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiServiceProvider.overrideWithValue(api)],
        child: const MaterialApp(home: AdminActivityScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('current@example.test'), findsWidgets);
    await tester.tap(find.byTooltip('Print all activity'));
    await tester.pumpAndSettle();

    expect(api.calls, [null, null, 2]);
    expect(api.avatarCalls, [7]);
    expect(printing.bytes, isNotNull);
    expect(String.fromCharCodes(printing.bytes!.take(5)), '%PDF-');
    expect(api.recorded, contains('Printed user activity report'));
  });

  testWidgets('viewer can inspect users and logs without management controls', (
    tester,
  ) async {
    final api = _ActivityApi();
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(_ViewerAuth.new),
        apiServiceProvider.overrideWithValue(api),
      ],
    );
    await container.read(authProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ViewerShell()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Add user'), findsNothing);
    expect(find.byTooltip('More'), findsNothing);
    await tester.tap(find.text('Current user').first);
    await tester.pumpAndSettle();
    expect(find.text('Progress'), findsOneWidget);
    expect(find.text('Reset learning data'), findsNothing);
    expect(find.text('Role'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(find.text('User activity'), findsOneWidget);
    expect(find.byTooltip('Print all activity'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });
}
