import 'package:bootstrap_icons/bootstrap_icons.dart';
import 'package:ui/src/core/extensions/context_theme_ext.dart';
import 'package:flutter/material.dart';

class BottomTabBar extends StatelessWidget {
  const BottomTabBar({super.key, required this.tabController});
  final TabController tabController;

  @override
  Widget build(BuildContext context) {
    int index = tabController.index;
    // Keep the tabs clear of Android's 3-button / gesture navigation bar
    // (BUG-014): without this inset the labels are drawn underneath it.
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    return Container(
      height: 70 + bottomInset,
      padding: EdgeInsets.only(bottom: bottomInset),
      width: MediaQuery.sizeOf(context).width,
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.grey.shade300,
            blurRadius: 5,
            offset: const Offset(0, -1),
          ),
        ],
      ),
      child: TabBar(
        controller: tabController,
        labelColor: context.colorScheme.primary,
        unselectedLabelColor: Colors.black.withOpacity(.99),
        labelStyle: context.textTheme.labelMedium?.copyWith(fontSize: 9),
        indicatorColor: Colors.transparent,
        tabs: [
          Tab(
            icon: Icon(
              index == 0 ? BootstrapIcons.house_fill : BootstrapIcons.house,
              size: 22,
            ),
            iconMargin: const EdgeInsets.only(bottom: 3),
            text: 'Home',
          ),
          Tab(
            icon: Icon(
              index == 1
                  ? BootstrapIcons.bar_chart_fill
                  : BootstrapIcons.bar_chart,
              size: 22,
            ),
            iconMargin: const EdgeInsets.only(bottom: 3),
            text: 'My Economy',
          ),
          Tab(
            icon: Image.asset(
              'assets/images/open-menu.png',
              width: 23,
              color: tabController.index == 2
                  ? context.colorScheme.primary
                  : Colors.black,
            ),
            iconMargin: const EdgeInsets.only(bottom: 2),
            text: 'Menu',
          ),
        ],
      ),
    );
  }
}
