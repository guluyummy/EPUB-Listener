import 'package:material_ui/material_ui.dart';

import '../../models/app_state.dart';
import 'bookshelf_page.dart';
import 'settings_page.dart';

/// Material 3 响应式主导航壳：
/// - 手机端（width < 600）：底部标准 M3 NavigationBar（80dp，「书架 / 设置」）；
/// - 桌面/平板端（width >= 600）：左侧 NavigationRail 保留「书架 / 设置」两项。
class MainShellPage extends StatefulWidget {
  const MainShellPage({super.key, required this.appState});

  final AppState appState;

  @override
  State<MainShellPage> createState() => _MainShellPageState();
}

class _MainShellPageState extends State<MainShellPage> {
  static const double _wideBreakpoint = 600.0;

  final GlobalKey<BookshelfPageState> _bookshelfKey =
      GlobalKey<BookshelfPageState>();

  int _tabIndex = 0;

  void _importFromRail() {
    if (_tabIndex != 0) {
      setState(() => _tabIndex = 0);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bookshelfKey.currentState?.importBook();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isWide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final ColorScheme scheme = Theme.of(context).colorScheme;

    if (isWide) {
      final int railIndex = _tabIndex.clamp(0, 1);
      return Scaffold(
        body: Row(
          children: <Widget>[
            NavigationRail(
              selectedIndex: railIndex,
              onDestinationSelected: (int index) =>
                  setState(() => _tabIndex = index),
              labelType: NavigationRailLabelType.all,
              backgroundColor: scheme.surfaceContainerLow,
              leading: Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 16),
                child: FloatingActionButton(
                  heroTag: 'rail_import_fab',
                  elevation: 0,
                  onPressed: _importFromRail,
                  tooltip: '导入书籍',
                  child: const Icon(Icons.add),
                ),
              ),
              destinations: const <NavigationRailDestination>[
                NavigationRailDestination(
                  icon: Icon(Icons.library_books_outlined),
                  selectedIcon: Icon(Icons.library_books),
                  label: Text('书架'),
                ),
                NavigationRailDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings),
                  label: Text('设置'),
                ),
              ],
            ),
            const VerticalDivider(width: 1, thickness: 1),
            Expanded(
              child: IndexedStack(
                index: _tabIndex.clamp(0, 1),
                children: <Widget>[
                  BookshelfPage(
                    key: _bookshelfKey,
                    appState: widget.appState,
                    showSettingsAction: false,
                  ),
                  SettingsPage(appState: widget.appState),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final int activeIndex = _tabIndex.clamp(0, 1);
    return Scaffold(
      body: IndexedStack(
        index: activeIndex,
        children: <Widget>[
          BookshelfPage(
            key: _bookshelfKey,
            appState: widget.appState,
            showSettingsAction: false,
          ),
          SettingsPage(appState: widget.appState),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        height: 80,
        selectedIndex: activeIndex,
        onDestinationSelected: (int index) => setState(() => _tabIndex = index),
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.library_books_outlined),
            selectedIcon: Icon(Icons.library_books),
            label: '书架',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: '设置',
          ),
        ],
      ),
    );
  }
}
