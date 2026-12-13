import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_provider.dart';
import '../widgets/activity_page.dart';
import 'admin_activity_screen.dart';
import 'admin_users_tab.dart';

class ViewerShell extends ConsumerStatefulWidget {
  const ViewerShell({super.key});

  @override
  ConsumerState<ViewerShell> createState() => _ViewerShellState();
}

class _ViewerShellState extends ConsumerState<ViewerShell> with RouteAware {
  static const _tabs = ['Viewer users', 'Viewer activity'];
  int _index = 0;
  PageRoute<dynamic>? _route;

  @override
  void initState() {
    super.initState();
    trackActivity(ref, _tabs[_index], screen: true);
  }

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
  void didPopNext() => trackActivity(ref, _tabs[_index], screen: true);

  @override
  void dispose() {
    activityRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Monitoring'),
      actions: [
        IconButton(
          tooltip: 'Log out',
          icon: const Icon(Icons.logout),
          onPressed: () => ref.read(authProvider.notifier).logout(),
        ),
      ],
    ),
    body: IndexedStack(
      index: _index,
      children: const [AdminUsersTab(), AdminActivityScreen()],
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _index,
      onDestinationSelected: (index) {
        if (index != _index) trackActivity(ref, _tabs[index], screen: true);
        setState(() => _index = index);
      },
      destinations: const [
        NavigationDestination(icon: Icon(Icons.people_outline), label: 'Users'),
        NavigationDestination(icon: Icon(Icons.history), label: 'Activity'),
      ],
    ),
  );
}
