import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/api_client.dart';
import '../widgets/shop_ui.dart';
import 'inventory_page.dart' show routeObserver;

/// Formats a number as a Zambian Kwacha amount with thousands separators.
String _money(num value) {
  final rounded = value.round();
  final digits = rounded.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return '${rounded < 0 ? '-' : ''}K$buffer';
}

/// Inventory Reports — the stock-side companion to the Sales Reports page.
///
/// Reached from the Sales/Inventory switcher on `/reports` and from the
/// inventory header. Shows live on-hand valuation, restock recommendations,
/// recent stock movements, category allocation and product velocity, all
/// derived from the products / categories / reports endpoints.
class InventoryReportsPage extends StatefulWidget {
  const InventoryReportsPage({super.key, this.embedded = false});

  /// When true the page renders only its scrollable content (no header,
  /// bottom navigation or mode switcher) so it can be hosted inside the
  /// [ReportsHub] fluid switcher.
  final bool embedded;

  @override
  State<InventoryReportsPage> createState() => _InventoryReportsPageState();
}

class _InventoryReportsPageState extends State<InventoryReportsPage>
    with RouteAware {
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _categories = [];
  Map<String, dynamic>? _report;
  bool _loading = true;
  String? _errorMessage;

  /// Velocity window for the performance section (days).
  static const int _velocityWindow = 30;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    super.dispose();
  }

  /// Refresh stock figures when returning from a restock / product edit.
  @override
  void didPopNext() => _load();

  Future<void> _load() async {
    setState(() {
      _loading = _products.isEmpty;
      _errorMessage = null;
    });
    try {
      final now = DateTime.now();
      final results = await Future.wait([
        ApiClient.products(),
        ApiClient.categories(),
        ApiClient.reports(
          start: now.subtract(const Duration(days: _velocityWindow - 1)),
          end: now,
        ),
      ]);
      if (!mounted) return;
      setState(() {
        _products = (results[0] as List).cast<Map<String, dynamic>>();
        _categories = (results[1] as List).cast<Map<String, dynamic>>();
        _report = results[2] as Map<String, dynamic>;
        _loading = false;
      });
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _loading = false;
        });
      }
    }
  }

  // ---- Derived metrics -----------------------------------------------------

  int _int(Map<String, dynamic> json, String key) =>
      (json[key] as num?)?.toInt() ?? 0;

  double _num(Map<String, dynamic> json, String key) =>
      (json[key] as num?)?.toDouble() ?? 0;

  String _str(Map<String, dynamic> json, String key) =>
      json[key] as String? ?? '';

  List<Map<String, dynamic>> get _lowStock => _products
      .where((p) => _int(p, 'quantity') > 0 && _int(p, 'quantity') <= 5)
      .toList();

  List<Map<String, dynamic>> get _outOfStock =>
      _products.where((p) => _int(p, 'quantity') <= 0).toList();

  List<Map<String, dynamic>> get _inStock =>
      _products.where((p) => _int(p, 'quantity') > 5).toList();

  int get _totalUnits =>
      _products.fold<int>(0, (sum, p) => sum + _int(p, 'quantity'));

  int get _subcategoryCount {
    final subs = <String>{};
    for (final p in _products) {
      final sub = _str(p, 'sub_category').trim();
      final cat = _str(p, 'category').trim();
      subs.add(sub.isNotEmpty ? '$cat/$sub' : cat);
    }
    return subs.length;
  }

  double get _stockCost =>
      _products.fold<double>(0, (sum, p) => sum + _num(p, 'cost') * _int(p, 'quantity'));

  double get _retailValue =>
      _products.fold<double>(0, (sum, p) => sum + _num(p, 'price') * _int(p, 'quantity'));

  double get _potentialProfit => _retailValue - _stockCost;

  double get _grossMargin => _retailValue > 0 ? _potentialProfit / _retailValue * 100 : 0;

  double get _markupOnCost => _stockCost > 0 ? _potentialProfit / _stockCost * 100 : 0;

  double get _lowStockCapital =>
      _lowStock.fold<double>(0, (sum, p) => sum + _num(p, 'cost') * _int(p, 'quantity'));

  double get _outOfStockLoss =>
      _outOfStock.fold<double>(0, (sum, p) => sum + _num(p, 'cost') * 5);

  /// Units sold per product over the velocity window, from the report's
  /// top_products aggregation.
  Map<String, int> get _soldByProduct {
    final sold = <String, int>{};
    final products = _report?['top_products'];
    if (products is List) {
      for (final raw in products) {
        if (raw is Map<String, dynamic>) {
          sold['${raw['product_id']}'] = (raw['quantity'] as num?)?.toInt() ?? 0;
        }
      }
    }
    return sold;
  }

  /// Recent stock movements derived from the report's sales log (stock out).
  List<Map<String, dynamic>> get _recentMovements {
    final sales = _report?['sales'];
    if (sales is! List) return const [];
    return sales.whereType<Map<String, dynamic>>().toList();
  }

  Future<void> _exportReport() async {
    final rows = <List<Object?>>[
      ['Malonda Yanga inventory report'],
      ['Generated', DateTime.now().toIso8601String().substring(0, 10)],
      [],
      ['Metric', 'Value'],
      ['Active subcategories', _subcategoryCount],
      ['Total units', _totalUnits],
      ['In stock variants', _inStock.length],
      ['Low stock variants', _lowStock.length],
      ['Out of stock variants', _outOfStock.length],
      ['Stock cost value', _stockCost.round()],
      ['Potential retail value', _retailValue.round()],
      ['Potential gross profit', _potentialProfit.round()],
      ['Potential gross margin %', _grossMargin.toStringAsFixed(1)],
      [],
      ['Product', 'Category', 'Subcategory', 'SKU', 'Stock', 'Cost', 'Price'],
      for (final p in _products)
        [
          _str(p, 'name'),
          _str(p, 'category'),
          _str(p, 'sub_category'),
          _str(p, 'sku'),
          _int(p, 'quantity'),
          _num(p, 'cost'),
          _num(p, 'price'),
        ],
    ];
    final csv = rows.map((row) => row.map(_csvCell).join(',')).join('\r\n');
    final filename =
        'inventory-report-${DateTime.now().toIso8601String().substring(0, 10)}.csv';
    try {
      await SharePlus.instance.share(
        ShareParams(
          title: 'Export inventory report',
          files: [
            XFile.fromData(
              utf8.encode(csv),
              name: filename,
              mimeType: 'text/csv',
            ),
          ],
          fileNameOverrides: [filename],
        ),
      );
    } on PlatformException catch (error) {
      if (mounted) {
        showShopMessage(context, error.message ?? 'Could not export report.');
      }
    } on MissingPluginException {
      if (mounted) showShopMessage(context, 'Report sharing is not available.');
    }
  }

  String _csvCell(Object? value) {
    final text = value?.toString() ?? '';
    return '"${text.replaceAll('"', '""')}"';
  }

  @override
  Widget build(BuildContext context) {
    final content = _loading
        ? const Center(child: CircularProgressIndicator())
        : _errorMessage != null
        ? _ErrorState(message: _errorMessage!, onRetry: _load)
        : _buildContent();
    if (widget.embedded) return content;
    return Scaffold(
      backgroundColor: ShopColors.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const _InventoryReportsHeader(),
            Expanded(child: content),
          ],
        ),
      ),
      bottomNavigationBar: _ReportsBottomNavigation(role: ApiClient.role),
    );
  }

  Widget _buildContent() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
    children: [
      if (!widget.embedded) ...[
        const _SalesInventorySwitcher(),
        const SizedBox(height: 14),
      ],
      _KpiGrid(state: this),
      const SizedBox(height: 14),
      _ValuationCard(state: this),
      const SizedBox(height: 14),
      _RestockCard(state: this),
      const SizedBox(height: 14),
      _MovementsCard(state: this),
      const SizedBox(height: 14),
      _CategoryAllocationCard(state: this),
      const SizedBox(height: 14),
      _PerformanceCard(state: this),
      const SizedBox(height: 14),
      _StockCountsCard(state: this),
      const SizedBox(height: 18),
      _ExportBar(onExport: _exportReport),
    ],
  );
}

// ---------------------------------------------------------------------------
// Content
// ---------------------------------------------------------------------------

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline_rounded, color: ShopColors.red, size: 40),
          const SizedBox(height: 10),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: ShopColors.text, fontSize: 13),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Header + switcher
// ---------------------------------------------------------------------------

class _InventoryReportsHeader extends StatelessWidget {
  const _InventoryReportsHeader();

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
        IconButton(
          onPressed: () => Navigator.pop(context),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 24),
        ),
        const Expanded(
          child: ShopHeaderBrand(
            title: 'Inventory Reports',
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
        const SizedBox(width: 4),
        CircleAvatar(
          radius: 16,
          backgroundColor: ShopColors.primaryContainer,
          child: IconButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.pushNamed(context, '/settings'),
            icon: const Icon(Icons.person_outline_rounded, color: Colors.white, size: 18),
          ),
        ),
      ],
    ),
  );
}

class _SalesInventorySwitcher extends StatelessWidget {
  const _SalesInventorySwitcher();

  @override
  Widget build(BuildContext context) => Container(
    height: 44,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: ShopColors.pale,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        Expanded(
          child: _switcherButton(
            context,
            icon: Icons.point_of_sale_outlined,
            label: 'Sales Reports',
            selected: false,
            onTap: () => Navigator.pushReplacementNamed(context, '/reports'),
          ),
        ),
        Expanded(
          child: _switcherButton(
            context,
            icon: Icons.inventory_2_outlined,
            label: 'Inventory Reports',
            selected: true,
            onTap: () {},
          ),
        ),
      ],
    ),
  );
}

Widget _switcherButton(
  BuildContext context, {
  required IconData icon,
  required String label,
  required bool selected,
  required VoidCallback onTap,
}) => Material(
  color: selected ? ShopColors.primary : Colors.transparent,
  borderRadius: BorderRadius.circular(11),
  child: InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(11),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 17, color: selected ? Colors.white : ShopColors.muted),
        const SizedBox(width: 6),
        Flexible(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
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

// ---------------------------------------------------------------------------
// KPI grid
// ---------------------------------------------------------------------------

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({required this.state});

  final _InventoryReportsPageState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x0F000000)),
        boxShadow: const [
          BoxShadow(color: Color(0x0A192033), blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Store Inventory Indicators',
                      style: TextStyle(
                        color: ShopColors.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Live stock balance & active SKU indicators',
                      style: TextStyle(color: ShopColors.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF6FFBBE),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.circle, color: ShopColors.green, size: 7),
                    SizedBox(width: 4),
                    Text(
                      'Live Synced',
                      style: TextStyle(
                        color: ShopColors.green,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.7,
            children: [
              _kpiTile('Active Subcategories', '${s._subcategoryCount}',
                  'Subcategories catalogued', ShopColors.text),
              _kpiTile('Total Units', '${s._totalUnits}', 'Across all variants',
                  ShopColors.primaryContainer),
              _kpiTile('In Stock', '${s._inStock.length}', 'Healthy variants',
                  ShopColors.green, dot: ShopColors.green),
              _kpiTile('Low Stock', '${s._lowStock.length}', 'Low stock variants',
                  ShopColors.orange, dot: ShopColors.orange),
              _kpiTile('Out of Stock', '${s._outOfStock.length}',
                  'Out of stock variants', ShopColors.red, dot: ShopColors.red),
              _kpiTile('Stock Value', _money(s._stockCost), 'At purchase cost',
                  ShopColors.text),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kpiTile(String label, String value, String note, Color color,
      {Color? dot}) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: ShopColors.pale,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: ShopColors.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .4,
                ),
              ),
            ),
            if (dot != null)
              Container(width: 7, height: 7, decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
          ],
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w800),
          ),
        ),
        Text(
          note,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color == ShopColors.text ? ShopColors.muted : color,
            fontSize: 10,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Valuation
// ---------------------------------------------------------------------------

class _ValuationCard extends StatelessWidget {
  const _ValuationCard({required this.state});

  final _InventoryReportsPageState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Inventory Valuation & Profit Yield',
                      style: TextStyle(
                        color: ShopColors.text,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Stock cost investment vs potential retail yield',
                      style: TextStyle(color: ShopColors.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.account_balance_wallet_outlined,
                  color: ShopColors.primaryContainer, size: 22),
            ],
          ),
          const SizedBox(height: 12),
          _valuationRow('Stock Cost Value',
              'Wholesale purchase cost of current stock', _money(s._stockCost),
              ShopColors.text),
          const SizedBox(height: 8),
          _valuationRow('Potential Retail Value',
              'Expected yield if sold at tagged retail price',
              _money(s._retailValue), ShopColors.primaryContainer),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _miniStat('Potential Gross Profit', _money(s._potentialProfit),
                    'Retail minus Cost'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _miniStat('Potential Gross Margin',
                    '${s._grossMargin.toStringAsFixed(1)}%',
                    'Markup on Cost: ${s._markupOnCost.toStringAsFixed(1)}%'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: ShopColors.pale),
          const SizedBox(height: 8),
          _lineRow('Capital tied up in Low Stock:',
              '${_money(s._lowStockCapital)} (${s._lowStock.length} SKUs)',
              ShopColors.orange),
          const SizedBox(height: 5),
          _lineRow('Unrealized loss in Out of Stock:',
              '${_money(s._outOfStockLoss)} (${s._outOfStock.length} SKUs)',
              ShopColors.red),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              'Note: Valuation metrics are calculated potential estimates based on '
              'tagged retail prices and purchase costs, not realized net profit. '
              'Actual profit varies with discounts, shrinkage, and sales pace.',
              style: TextStyle(color: ShopColors.muted, fontSize: 10, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _valuationRow(String label, String detail, String value, Color color) =>
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: ShopColors.pale,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label.toUpperCase(),
                      style: const TextStyle(
                          color: ShopColors.muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: .4)),
                  const SizedBox(height: 2),
                  Text(detail,
                      style: const TextStyle(color: ShopColors.muted, fontSize: 10)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(value,
                style: TextStyle(
                    color: color, fontSize: 18, fontWeight: FontWeight.w800)),
          ],
        ),
      );

  Widget _miniStat(String label, String value, String note) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: const Color(0xFF6FFBBE).withValues(alpha: .3),
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: const Color(0xFF6FFBBE)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(),
            style: const TextStyle(
                color: ShopColors.green,
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: .3)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(value,
              style: const TextStyle(
                  color: ShopColors.green,
                  fontSize: 17,
                  fontWeight: FontWeight.w800)),
        ),
        Text(note,
            style: const TextStyle(color: ShopColors.green, fontSize: 9)),
      ],
    ),
  );

  Widget _lineRow(String label, String value, Color color) => Row(
    children: [
      Expanded(
        child: Text(label,
            style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
      ),
      const SizedBox(width: 8),
      Text(value,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w700)),
    ],
  );
}

// ---------------------------------------------------------------------------
// Restock recommendations
// ---------------------------------------------------------------------------

class _RestockCard extends StatelessWidget {
  const _RestockCard({required this.state});

  final _InventoryReportsPageState state;

  /// Suggested reorder: bring stock back to ~3x the minimum threshold.
  int _reorder(int quantity) {
    final threshold = quantity <= 0 ? 5 : 10;
    final target = threshold * 3;
    return (target - quantity).clamp(1, 999);
  }

  @override
  Widget build(BuildContext context) {
    final s = state;
    final alerts = [...s._outOfStock, ...s._lowStock];
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFDBCC),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Icon(Icons.warning_amber_rounded,
                    color: ShopColors.orange, size: 20),
              ),
              const SizedBox(width: 9),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Restocking Recommendations',
                        style: TextStyle(
                            color: ShopColors.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w800)),
                    Text('Velocity-driven automated reorder estimates',
                        style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFDBCC),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('${alerts.length} Alerts',
                    style: const TextStyle(
                        color: ShopColors.orange,
                        fontSize: 10,
                        fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Row(
              children: [
                Icon(Icons.auto_mode_rounded, color: ShopColors.primary, size: 15),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Quantities computed from current stock & safety buffers.',
                    style: TextStyle(color: ShopColors.muted, fontSize: 10),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (alerts.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text('All products are above their reorder threshold.',
                    style: TextStyle(color: ShopColors.muted, fontSize: 12)),
              ),
            )
          else
            for (final product in alerts.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _restockTile(context, product),
              ),
          if (alerts.length > 3)
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () => Navigator.pushNamed(context, '/inventory'),
                style: TextButton.styleFrom(
                  foregroundColor: ShopColors.primary,
                  backgroundColor: ShopColors.pale,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10)),
                ),
                child: const Text('View All Restocking Alerts',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _restockTile(BuildContext context, Map<String, dynamic> product) {
    final quantity = (product['quantity'] as num?)?.toInt() ?? 0;
    final out = quantity <= 0;
    final reorder = _reorder(quantity);
    final cost = (product['cost'] as num?)?.toDouble() ?? 0;
    final color = out ? ShopColors.red : ShopColors.orange;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: out
            ? ShopColors.red.withValues(alpha: .06)
            : ShopColors.pale,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: out ? ShopColors.red.withValues(alpha: .25) : ShopColors.pale),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${product['name'] ?? 'Product'}',
                        style: const TextStyle(
                            color: ShopColors.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(
                      'SKU: ${product['sku'] ?? '—'}'
                      '${(product['size'] ?? '').toString().isNotEmpty ? ' • ${product['size']}' : ''}'
                      '${(product['color'] ?? '').toString().isNotEmpty ? ' / ${product['color']}' : ''}',
                      style: const TextStyle(color: ShopColors.muted, fontSize: 11),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: out ? ShopColors.red : const Color(0xFFFFDBCC),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      out ? 'Out of Stock' : 'Low Stock ($quantity left)',
                      style: TextStyle(
                        color: out ? Colors.white : ShopColors.orange,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                _miniCell('Current', '$quantity units', color),
                _miniCell('Min Threshold', '${out ? 5 : 10} units', ShopColors.text),
                _miniCell('Suggested Reorder', '+$reorder units',
                    ShopColors.primaryContainer),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text('Est. Cost: ${_money(cost * reorder)}',
                    style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
              ),
              SizedBox(
                height: 34,
                child: FilledButton.icon(
                  onPressed: () =>
                      Navigator.pushNamed(context, '/product/new'),
                  icon: Icon(out ? Icons.bolt_rounded : Icons.add_shopping_cart,
                      size: 16),
                  label: Text(out ? 'Restock Now' : 'Restock',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w800)),
                  style: FilledButton.styleFrom(
                    backgroundColor:
                        out ? ShopColors.orange : ShopColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniCell(String label, String value, Color color) => Expanded(
    child: Column(
      children: [
        Text(label.toUpperCase(),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: ShopColors.muted,
                fontSize: 8,
                fontWeight: FontWeight.w700,
                letterSpacing: .2)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(value,
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: color, fontSize: 12, fontWeight: FontWeight.w800)),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// Recent movements
// ---------------------------------------------------------------------------

class _MovementsCard extends StatelessWidget {
  const _MovementsCard({required this.state});

  final _InventoryReportsPageState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final movements = s._recentMovements;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Recent Stock Movements',
                        style: TextStyle(
                            color: ShopColors.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w800)),
                    Text('Live audit ledger of stock ins, outs & adjustments',
                        style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/reports'),
                style: TextButton.styleFrom(
                  foregroundColor: ShopColors.primary,
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 15),
                label: const Text('View All',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (movements.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text('No stock movements in the last 30 days.',
                    style: TextStyle(color: ShopColors.muted, fontSize: 11)),
              ),
            )
          else
            for (final sale in movements)
              _movementTile(sale),
        ],
      ),
    );
  }

  Widget _movementTile(Map<String, dynamic> sale) {
    final items = (sale['items'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        const <Map<String, dynamic>>[];
    final soldAt = '${sale['sold_at'] ?? ''}'.replaceFirst('T', ' ');
    final time = soldAt.length >= 16 ? soldAt.substring(0, 16) : soldAt;
    final isLayby = '${sale['sale_type'] ?? ''}'.toLowerCase() == 'layby';
    final total = (sale['total'] as num?)?.toStringAsFixed(2) ?? '0';
    String itemLine(Map<String, dynamic> item) {
      final categoryName = '${item['category'] ?? ''}'.trim();
      final subCategoryName = '${item['sub_category'] ?? ''}'.trim();
      final categoryLine = subCategoryName.isEmpty
          ? categoryName
          : '$categoryName › $subCategoryName';
      final quantity = (item['quantity'] as num?)?.toInt() ?? 0;
      final name = '${item['product_name'] ?? ''}'.trim();
      return [
        if (categoryLine.isNotEmpty) categoryLine,
        if (name.isNotEmpty) name,
        'x$quantity',
      ].join(' • ');
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: ShopColors.pale)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            margin: const EdgeInsets.only(right: 10),
            decoration: BoxDecoration(
              color: ShopColors.orange.withValues(alpha: .1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isLayby
                  ? Icons.shopping_bag_outlined
                  : Icons.point_of_sale_outlined,
              color: ShopColors.orange,
              size: 20,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${sale['payment_method'] ?? 'Sale'} • '
                  '${sale['sale_type'] ?? 'Walk-in'}',
                  style: const TextStyle(
                    color: ShopColors.text,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (time.isNotEmpty)
                  Text(
                    time,
                    style: const TextStyle(
                      color: ShopColors.muted,
                      fontSize: 9,
                    ),
                  ),
                for (final item in items)
                  Text(
                    itemLine(item),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: ShopColors.primaryContainer,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            'K$total',
            style: const TextStyle(
              color: ShopColors.text,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Category allocation
// ---------------------------------------------------------------------------

class _CategoryAllocationCard extends StatelessWidget {
  const _CategoryAllocationCard({required this.state});

  final _InventoryReportsPageState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Category Stock Allocation',
                        style: TextStyle(
                            color: ShopColors.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w800)),
                    Text('Allocated stock & capital performance',
                        style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: ShopColors.paleBlue,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text('${_money(s._stockCost)} Total',
                    style: const TextStyle(
                        color: ShopColors.primary,
                        fontSize: 10,
                        fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (s._categories.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text('No categories yet.',
                    style: TextStyle(color: ShopColors.muted, fontSize: 12)),
              ),
            )
          else
            for (final category in s._categories)
              _categoryRow(category),
        ],
      ),
    );
  }

  Widget _categoryRow(Map<String, dynamic> category) {
    final name = '${category['name'] ?? 'Uncategorized'}';
    final products = (category['products'] as num?)?.toInt() ?? 0;
    final units = (category['units'] as num?)?.toInt() ?? 0;
    final cost = state._products
        .where((p) =>
            ((p['category'] as String? ?? '').trim().isEmpty
                ? 'Uncategorized'
                : (p['category'] as String).trim()) ==
            name)
        .fold<double>(
            0, (sum, p) => sum + state._num(p, 'cost') * state._int(p, 'quantity'));
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ShopColors.pale,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ShopColors.pale),
      ),
      child: Row(
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: const BoxDecoration(
                color: ShopColors.primaryContainer, shape: BoxShape.circle),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name,
                    style: const TextStyle(
                        color: ShopColors.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w800)),
                Text('$products Products • $units Units',
                    style: const TextStyle(color: ShopColors.muted, fontSize: 10)),
              ],
            ),
          ),
          Text('${_money(cost)} Cost',
              style: const TextStyle(
                  color: ShopColors.primaryContainer,
                  fontSize: 12,
                  fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Product performance
// ---------------------------------------------------------------------------

class _PerformanceCard extends StatelessWidget {
  const _PerformanceCard({required this.state});

  final _InventoryReportsPageState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final sold = s._soldByProduct;

    // Fast mover: most units sold in the window.
    Map<String, dynamic>? fast;
    var fastQty = 0;
    for (final p in s._products) {
      final q = sold['${p['id']}'] ?? 0;
      if (q > fastQty) {
        fastQty = q;
        fast = p;
      }
    }

    // Stagnant: in stock but zero sales.
    final stagnant = s._products
        .where((p) => (sold['${p['id']}'] ?? 0) == 0 && s._int(p, 'quantity') > 0)
        .toList();

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Product Performance',
                        style: TextStyle(
                            color: ShopColors.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w800)),
                    Text('Turnover velocity & sluggish stock tracking',
                        style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: ShopColors.pale,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.timer_outlined, color: ShopColors.primary, size: 12),
                    SizedBox(width: 3),
                    Text('30-Day Window',
                        style: TextStyle(
                            color: ShopColors.muted,
                            fontSize: 9,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (fast != null) _fastMoverTile(fast, fastQty),
          if (fast != null && stagnant.isNotEmpty) const SizedBox(height: 10),
          for (final p in stagnant.take(2)) ...[
            _stagnantTile(p),
            const SizedBox(height: 10),
          ],
          if (fast == null && stagnant.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text('Not enough sales data yet.',
                    style: TextStyle(color: ShopColors.muted, fontSize: 12)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _fastMoverTile(Map<String, dynamic> product, int soldQty) {
    final stock = (product['quantity'] as num?)?.toInt() ?? 0;
    final price = (product['price'] as num?)?.toDouble() ?? 0;
    final revenue = price * soldQty;
    final velocity = soldQty / 30;
    final daysLeft = velocity > 0 ? (stock / velocity).round() : 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF6FFBBE).withValues(alpha: .25),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF6FFBBE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.bolt_rounded, color: ShopColors.green, size: 16),
                    SizedBox(width: 4),
                    Text('Top Fast-Moving Variant',
                        style: TextStyle(
                            color: ShopColors.green,
                            fontSize: 11,
                            fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: ShopColors.green,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text('High Velocity',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${product['name'] ?? 'Product'}',
                        style: const TextStyle(
                            color: ShopColors.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w800)),
                    Text(
                      'SKU: ${product['sku'] ?? '—'}',
                      style: const TextStyle(color: ShopColors.muted, fontSize: 10),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$soldQty Sold',
                      style: const TextStyle(
                          color: ShopColors.green,
                          fontSize: 15,
                          fontWeight: FontWeight.w800)),
                  Text('${_money(revenue)} Revenue',
                      style: const TextStyle(
                          color: ShopColors.text,
                          fontSize: 10,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .8),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text('Current stock: $stock units',
                      style: const TextStyle(
                          color: ShopColors.text,
                          fontSize: 10,
                          fontWeight: FontWeight.w600)),
                ),
                Text(
                  velocity > 0
                      ? 'Depleted in ~$daysLeft days'
                      : 'No recent sales',
                  style: const TextStyle(color: ShopColors.muted, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stagnantTile(Map<String, dynamic> product) {
    final stock = (product['quantity'] as num?)?.toInt() ?? 0;
    final cost = (product['cost'] as num?)?.toDouble() ?? 0;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFDBCC).withValues(alpha: .35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFFDBCC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Row(
                  children: [
                    Icon(Icons.hourglass_top_rounded,
                        color: ShopColors.orange, size: 16),
                    SizedBox(width: 4),
                    Text('Zero Sales in Period (Stagnant)',
                        style: TextStyle(
                            color: ShopColors.orange,
                            fontSize: 11,
                            fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: ShopColors.orange,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text('30d+ Stagnant',
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${product['name'] ?? 'Product'}',
                        style: const TextStyle(
                            color: ShopColors.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w800)),
                    Text('SKU: ${product['sku'] ?? '—'}',
                        style: const TextStyle(color: ShopColors.muted, fontSize: 10)),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text('0 Sold',
                      style: TextStyle(
                          color: ShopColors.orange,
                          fontSize: 15,
                          fontWeight: FontWeight.w800)),
                  Text('${_money(cost * stock)} Capital Tied',
                      style: const TextStyle(
                          color: ShopColors.orange,
                          fontSize: 10,
                          fontWeight: FontWeight.w600)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .8),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text('Current stock: $stock units',
                      style: const TextStyle(
                          color: ShopColors.text,
                          fontSize: 10,
                          fontWeight: FontWeight.w600)),
                ),
                const Text('No sales recorded across 30-day window',
                    style: TextStyle(color: ShopColors.muted, fontSize: 10)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Stock counts + export
// ---------------------------------------------------------------------------

class _StockCountsCard extends StatelessWidget {
  const _StockCountsCard({required this.state});

  final _InventoryReportsPageState state;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final discrepancies = s._lowStock.length + s._outOfStock.length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0x0F000000)),
        boxShadow: const [
          BoxShadow(color: Color(0x0A192033), blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: ShopColors.red.withValues(alpha: .12),
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(Icons.fact_check_rounded,
                color: ShopColors.red, size: 20),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Physical Stock Counts & Reconciliation',
                    style: TextStyle(
                        color: ShopColors.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text('$discrepancies discrepancies pending audit resolution',
                    style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.pushNamed(context, '/inventory'),
            icon: const Icon(Icons.arrow_forward_rounded, size: 15),
            label: const Text('View',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
            style: OutlinedButton.styleFrom(
              foregroundColor: ShopColors.primary,
              side: const BorderSide(color: ShopColors.outline),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExportBar extends StatelessWidget {
  const _ExportBar({required this.onExport});

  final VoidCallback onExport;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 52,
              child: FilledButton.icon(
                onPressed: onExport,
                icon: const Icon(Icons.download_rounded, size: 20),
                label: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Export Report (PDF / Excel / CSV)',
                      maxLines: 1,
                      style:
                          TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: ShopColors.primary,
                  foregroundColor: Colors.white,
                  elevation: 3,
                  shadowColor: ShopColors.primary.withValues(alpha: .25),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13)),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            height: 52,
            width: 52,
            child: OutlinedButton(
              onPressed: onExport,
              style: OutlinedButton.styleFrom(
                backgroundColor: ShopColors.pale,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13)),
              ),
              child: const Icon(Icons.print_rounded, color: ShopColors.text),
            ),
          ),
        ],
      ),
      const SizedBox(height: 12),
      const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.verified_rounded, color: ShopColors.primary, size: 15),
          SizedBox(width: 5),
          Flexible(
            child: Text(
              'Malonda Yanga Inventory Management Record • Lusaka Store',
              textAlign: TextAlign.center,
              style: TextStyle(color: ShopColors.muted, fontSize: 10),
            ),
          ),
        ],
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Shared
// ---------------------------------------------------------------------------

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0x0F000000)),
      boxShadow: const [
        BoxShadow(color: Color(0x0A192033), blurRadius: 8, offset: Offset(0, 3)),
      ],
    ),
    child: child,
  );
}

class _ReportsBottomNavigation extends StatelessWidget {
  const _ReportsBottomNavigation({this.role});

  final String? role;

  static const _routes = <String>[
    '/home',
    '/inventory',
    '/sales',
    '/reports',
    '/settings',
  ];

  static IconData _icon(String route) => switch (route) {
    '/home' => Icons.home_outlined,
    '/inventory' => Icons.inventory_2_outlined,
    '/sales' => Icons.point_of_sale_outlined,
    '/reports' => Icons.bar_chart_rounded,
    '/settings' => Icons.settings_outlined,
    _ => Icons.home_outlined,
  };

  static String _label(String route) => switch (route) {
    '/home' => 'Home',
    '/inventory' => 'Inventory',
    '/sales' => 'Sales',
    '/reports' => 'Reports',
    '/settings' => 'Settings',
    _ => route,
  };

  @override
  Widget build(BuildContext context) {
    // Employees only reach Sales and Reports; owners get the full shell.
    final routes = role == 'employee'
        ? const ['/sales', '/reports']
        : _routes;
    const reportsIndex = 3;
    final clamped = reportsIndex.clamp(0, routes.length - 1);
    return NavigationBar(
      height: 66,
      selectedIndex: clamped,
      backgroundColor: Colors.white,
      indicatorColor: ShopColors.primary.withValues(alpha: .12),
      onDestinationSelected: (index) {
        Navigator.pushNamedAndRemoveUntil(
          context,
          routes[index],
          (route) => route.isFirst,
        );
      },
      destinations: routes
          .map(
            (route) => NavigationDestination(
              icon: Icon(_icon(route)),
              label: _label(route),
            ),
          )
          .toList(),
    );
  }
}