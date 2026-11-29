import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../widgets/shop_ui.dart';
import 'inventory_reports_page.dart';
import 'reports_page.dart';

/// Hosts the Sales and Inventory reports in a single route so switching
/// between them is a fluid in-place cross-fade instead of a full page push.
///
/// Both pages are kept mounted (via a [Stack]) so their scroll position and
/// loaded data survive a switch, and only the content opacity animates.
class ReportsHub extends StatefulWidget {
  const ReportsHub({super.key, this.initialMode = 0});

  /// 0 = Sales reports, 1 = Inventory reports.
  final int initialMode;

  @override
  State<ReportsHub> createState() => _ReportsHubState();
}

class _ReportsHubState extends State<ReportsHub>
    with SingleTickerProviderStateMixin {
  late int _mode;
  late final AnimationController _controller;
  late final Animation<double> _salesOpacity;
  late final Animation<double> _inventoryOpacity;

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode.clamp(0, 1);
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      value: _mode == 0 ? 0 : 1,
    );
    _salesOpacity = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    _inventoryOpacity = Tween<double>(begin: 1, end: 0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _select(int mode) {
    if (mode == _mode) return;
    setState(() => _mode = mode);
    _controller.animateTo(mode == 0 ? 0 : 1);
  }

  @override
  Widget build(BuildContext context) {
    final role = ApiClient.role;
    return Scaffold(
      backgroundColor: ShopColors.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _HubHeader(mode: _mode),
            _ModeSwitcher(mode: _mode, onSelect: _select),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    child: FadeTransition(
                      opacity: _salesOpacity,
                      child: IgnorePointer(
                        ignoring: _mode != 0,
                        child: const ReportsPage(embedded: true),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: FadeTransition(
                      opacity: _inventoryOpacity,
                      child: IgnorePointer(
                        ignoring: _mode != 1,
                        child: const InventoryReportsPage(embedded: true),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: ShopBottomNavigation(
        selectedIndex: _reportsIndex(role),
        role: role,
      ),
    );
  }

  int _reportsIndex(String? role) {
    final routes = navRoutesForRole(role);
    final index = routes.indexOf('/reports');
    return index < 0 ? 0 : index;
  }
}

class _HubHeader extends StatelessWidget {
  const _HubHeader({required this.mode});

  final int mode;

  @override
  Widget build(BuildContext context) => Container(
    height: 64,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: const BoxDecoration(
      color: ShopColors.primary,
      boxShadow: [
        BoxShadow(color: Color(0x0A192033), blurRadius: 8, offset: Offset(0, 3)),
      ],
    ),
    child: Row(
      children: [
        const Expanded(
          child: ShopHeaderBrand(
            title: 'Reports',
            logoSize: 34,
            nameStyle: TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: .4,
            ),
            titleStyle: TextStyle(
              color: Colors.white,
              fontSize: 17,
              height: 1.1,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        IconButton(
          onPressed: () => Navigator.pushNamed(context, '/inventory'),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.search_rounded, color: Colors.white, size: 22),
        ),
        IconButton(
          onPressed: () => Navigator.pushNamed(context, '/sales'),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.shopping_cart_outlined,
              color: Colors.white, size: 22),
        ),
        const SizedBox(width: 4),
        CircleAvatar(
          radius: 16,
          backgroundColor: ShopColors.primaryContainer,
          child: IconButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.pushNamed(context, '/settings'),
            icon: const Icon(Icons.person_outline_rounded,
                color: Colors.white, size: 18),
          ),
        ),
      ],
    ),
  );
}

class _ModeSwitcher extends StatelessWidget {
  const _ModeSwitcher({required this.mode, required this.onSelect});

  final int mode;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
    child: Container(
      height: 46,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: ShopColors.pale,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Expanded(
            child: _button(
              icon: Icons.point_of_sale_outlined,
              label: 'Sales Reports',
              selected: mode == 0,
              onTap: () => onSelect(0),
            ),
          ),
          Expanded(
            child: _button(
              icon: Icons.inventory_2_outlined,
              label: 'Inventory Reports',
              selected: mode == 1,
              onTap: () => onSelect(1),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _button({
    required IconData icon,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) =>
      Material(
        color: selected ? ShopColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(11),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 17,
                  color: selected ? Colors.white : ShopColors.muted),
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      color: selected ? Colors.white : ShopColors.muted,
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}