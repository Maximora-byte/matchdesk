import 'package:flutter/material.dart';

typedef MobileShellDestination = ({Widget icon, String label});

class MobileHomeShell extends StatelessWidget {
  const MobileHomeShell({
    super.key,
    required this.title,
    required this.destinations,
    required this.selectedIndex,
    required this.onSelected,
    required this.body,
    this.actions = const [],
    this.centerTitle = false,
  });

  final Widget title;
  final List<MobileShellDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget body;
  final List<Widget> actions;
  final bool centerTitle;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 720;
    final showNavigation = destinations.length > 1;
    return Scaffold(
      appBar: AppBar(
        centerTitle: centerTitle,
        title: title,
        actions: actions,
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      bottomNavigationBar: wide || !showNavigation
          ? null
          : NavigationBar(
              selectedIndex: selectedIndex,
              onDestinationSelected: onSelected,
              destinations: [
                for (final destination in destinations)
                  NavigationDestination(
                      icon: destination.icon, label: destination.label),
              ],
            ),
      body: SafeArea(
        top: false,
        bottom: wide || !showNavigation,
        child: Row(
          children: [
            if (wide && showNavigation)
              LayoutBuilder(builder: (context, constraints) {
                // The keyboard can leave less height than the destinations.
                final minimumHeight = destinations.length * 72.0 + 16;
                return SingleChildScrollView(
                  child: SizedBox(
                    height: constraints.maxHeight < minimumHeight
                        ? minimumHeight
                        : constraints.maxHeight,
                    child: NavigationRail(
                      selectedIndex: selectedIndex,
                      onDestinationSelected: onSelected,
                      destinations: [
                        for (final destination in destinations)
                          NavigationRailDestination(
                            icon: Tooltip(
                                message: destination.label,
                                child: destination.icon),
                            label: Text(destination.label),
                          ),
                      ],
                    ),
                  ),
                );
              }),
            if (wide && showNavigation)
              VerticalDivider(
                  width: 1, thickness: 1, color: colors.outlineVariant),
            Expanded(key: const ValueKey('mobile-page'), child: body),
          ],
        ),
      ),
    );
  }
}
