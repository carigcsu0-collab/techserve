import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/api_provider.dart';

final activityRouteObserver = RouteObserver<PageRoute<dynamic>>();

void trackActivity(WidgetRef ref, String description, {bool screen = false}) {
  unawaited(
    ref
        .read(apiServiceProvider)
        .recordActivity(description, screen: screen)
        .catchError((Object error, StackTrace stack) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stack,
              library: 'activity recording',
            ),
          );
        }),
  );
}

class ActivityPage extends ConsumerStatefulWidget {
  const ActivityPage({super.key, required this.child, required this.name});

  final Widget child;
  final String name;

  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends ConsumerState<ActivityPage> with RouteAware {
  PageRoute<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      if (_route != null) activityRouteObserver.unsubscribe(this);
      _route = route;
      activityRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPush() => trackActivity(ref, widget.name, screen: true);

  @override
  void didPopNext() => trackActivity(ref, widget.name, screen: true);

  @override
  void dispose() {
    activityRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
