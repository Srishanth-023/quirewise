import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../state/app_providers.dart';
import '../theme/ink_paper_theme.dart';
import 'documents_screen.dart';
import 'home_screen.dart';
import 'jobs_screen.dart';
import 'settings_screen.dart';
import 'tools_screen.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  int _tab = 0;

  static const _tabs = [
    NavigationDestination(
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.grid_view_outlined),
      selectedIcon: Icon(Icons.grid_view),
      label: 'Tools',
    ),
    NavigationDestination(
      icon: Icon(Icons.folder_outlined),
      selectedIcon: Icon(Icons.folder),
      label: 'Documents',
    ),
    NavigationDestination(
      icon: Icon(Icons.work_history_outlined),
      selectedIcon: Icon(Icons.work_history),
      label: 'Jobs',
    ),
    NavigationDestination(
      icon: Icon(Icons.settings_outlined),
      selectedIcon: Icon(Icons.settings),
      label: 'Settings',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final sizeClass = WindowSizeClass.fromWidth(width);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final state = ref.watch(appControllerProvider);
    final c = context.inkColors;
    final runningJobs =
        state.jobs.where((j) => j.status.name == 'running').length;

    final body = switch (_tab) {
      0 => HomeScreen(onNavigateTab: (idx) => setState(() => _tab = idx)),
      1 => const ToolsScreen(),
      2 => const DocumentsScreen(),
      3 => const JobsScreen(),
      _ => const SettingsScreen(),
    };

    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          isDark ? Brightness.light : Brightness.dark,
    );

    final Widget shell = sizeClass != WindowSizeClass.compact
        ? Scaffold(
            body: SafeArea(
              child: Row(
                children: [
                  NavigationRail(
                    selectedIndex: _tab,
                    extended: sizeClass == WindowSizeClass.expanded,
                    labelType: sizeClass == WindowSizeClass.expanded
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all,
                    onDestinationSelected: (i) => setState(() => _tab = i),
                    leading: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Icon(Icons.menu_book_outlined, color: c.accent),
                    ),
                    destinations: [
                      for (var i = 0; i < _tabs.length; i++)
                        NavigationRailDestination(
                          icon: i == 3 && runningJobs > 0
                              ? Badge.count(
                                  count: runningJobs,
                                  child: _tabs[i].icon,
                                )
                              : _tabs[i].icon,
                          selectedIcon: _tabs[i].selectedIcon,
                          label: Text(_tabs[i].label),
                        ),
                    ],
                  ),
                  VerticalDivider(width: 1, thickness: 1, color: c.border),
                  Expanded(child: body),
                ],
              ),
            ),
          )
        : Scaffold(
            body: SafeArea(child: body),
            bottomNavigationBar: Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.border, width: 1)),
              ),
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (i) => setState(() => _tab = i),
                destinations: [
                  for (var i = 0; i < _tabs.length; i++)
                    NavigationDestination(
                      icon: i == 3 && runningJobs > 0
                          ? Badge.count(
                              count: runningJobs,
                              child: _tabs[i].icon,
                            )
                          : _tabs[i].icon,
                      selectedIcon: _tabs[i].selectedIcon,
                      label: _tabs[i].label,
                    ),
                ],
              ),
            ),
          );

    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _tab != 0) {
          setState(() => _tab = 0);
        }
      },
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayStyle,
        child: shell,
      ),
    );
  }
}
