import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/activity_page.dart';

import 'admin_dashboard_tab.dart';
import 'admin_lessons_tab.dart';
import 'admin_qualifications_tab.dart';
import 'admin_users_tab.dart';

/// Admin home: Dashboard, Lessons, Qualifications and Users, switched with a
/// bottom navigation bar. Each tab keeps its state while another is shown.
class AdminShell extends ConsumerStatefulWidget {
  const AdminShell({super.key});

  @override
  ConsumerState<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends ConsumerState<AdminShell> with RouteAware {
  int _index = 0;
  PageRoute<dynamic>? _route;
  static const _tabs = [
    'Admin Dashboard',
    'Admin Lessons',
    'Admin Qualifications',
    'Admin Users',
  ];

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
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: const [
          AdminDashboardTab(),
          AdminLessonsTab(),
          AdminQualificationsTab(),
          AdminUsersTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          if (i != _index) trackActivity(ref, _tabs[i], screen: true);
          setState(() => _index = i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined),
            selectedIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon: Icon(Icons.video_library),
            label: 'Lessons',
          ),
          NavigationDestination(
            icon: Icon(Icons.workspace_premium_outlined),
            selectedIcon: Icon(Icons.workspace_premium),
            label: 'Qualifications',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Users',
          ),
        ],
      ),
    );
  }
}
