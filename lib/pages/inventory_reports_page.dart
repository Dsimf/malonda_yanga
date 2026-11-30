import 'package:flutter/material.dart';

import 'inventory_page.dart' show routeObserver;
import '../services/api_client.dart';
import '../services/stock_alert_settings.dart';
import '../widgets/shop_ui.dart';

const Color _kBg = Color(0xFFF7F9FD);
const Color _kPrimary = Color(0xFF002E7B);
const Color _kPrimaryContainer = Color(0xFF1244A2);
const Color _kPale = Color(0xFFF2F4F8);
const Color _kWhite = Colors.white;
const Color _kSurfaceContainer = Color(0xFFECEFF2);
const Color _kError = Color(0xFFBA1A1A);
const Color _kErrorContainer = Color(0xFFFADAD6);
const Color _kTertiary = Color(0xFF005539);
const Color _kPrimaryFixed = Color(0xFFDAE2FF);
const Color _kSecondaryContainer = Color(0xFFFE6B00);
const Color _kSecondaryFixed = Color(0xFFFFDBCC);
const Color _kOutline = Color(0xFF747684);
const Color _kOnSurfaceVariant = Color(0xFF434652);
const Color _kText = Color(0xFF191C1F);
const Color _kOnPrimaryContainer = Color(0xFFA0B8FF);
const Color _kOnSecondaryFixed = Color(0xFF351000);

class InventoryReportsPage extends StatefulWidget {
  const InventoryReportsPage({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<InventoryReportsPage> createState() => _InventoryReportsPageState();
}

class _InventoryReportsPageState extends State<InventoryReportsPage>
    with RouteAware {
  String _period = 'Day';
  bool _ledgerOpen = false;
  final Set<String> _openSubcategories = {'Men\'s T-Shirts'};
  bool _isLoading = true;
  String? _error;
  int _lowStockCount = 0;
  List<Map<String, dynamic>> _lowStockProducts = [];

  static const List<String> _periodLabels = ['Day', 'Week', 'Month', 'Year'];

  Map<String, _PeriodSnapshot> _periodSnapshots = {};
  List<_CategorySnapshot> _categories = [];

  _PeriodSnapshot get _snapshot {
    final s = _periodSnapshots[_period];
    if (s == null) {
      return _PeriodSnapshot(
        label: _period,
        range: 'Loading...',
        startNote: '',
        opening: 0,
        sold: 0,
        added: 0,
        remaining: 0,
        returns: 0,
        damaged: 0,
        promo: 0,
      );
    }
    return s;
  }

  @override
  void initState() {
    super.initState();
    _loadData();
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

  /// Re-fetch live stock/sales data whenever this page is revealed again
  /// (e.g. after completing a sale) so the low/zero-stock callout and the
  /// summary figures always reflect the current inventory.
  @override
  void didPopNext() => _loadData();

  Future<void> _loadData([String? period]) async {
    final p = period ?? _period;
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final now = DateTime.now();
      DateTime start;
      DateTime end;

      switch (p) {
        case 'Day':
          start = DateTime(now.year, now.month, now.day);
          end = now;
          break;
        case 'Week':
          start = now.subtract(const Duration(days: 6));
          start = DateTime(start.year, start.month, start.day);
          end = now;
          break;
        case 'Month':
          start = DateTime(now.year, now.month, 1);
          end = DateTime(now.year, now.month + 1, 0);
          break;
        case 'Year':
          start = DateTime(now.year, 1, 1);
          end = DateTime(now.year, 12, 31);
          break;
        default:
          start = DateTime(now.year, now.month, 1);
          end = DateTime(now.year, now.month + 1, 0);
      }

      final report = await ApiClient.reports(start: start, end: end);
      final products = await ApiClient.products();

      final totalStock = products.fold<int>(
        0, (sum, p) => sum + ((p['quantity'] as num?)?.toInt() ?? 0));
      final totalSold = (report['sale_count'] as num?)?.toInt() ?? 0;
      // Use the shop's configured low-stock threshold so this report stays
      // in sync with the home-page alerts.
      final threshold = stockAlertSettings.lowStockThreshold;
      bool isLowStock(Map<String, dynamic> p) {
        final q = p['quantity'];
        return q != null && (q as num) <= threshold;
      }

      _lowStockCount = products.where(isLowStock).length;
      _lowStockProducts = products.where(isLowStock).take(5).toList();

      _periodSnapshots = {
        'Day': _PeriodSnapshot(
          label: 'Today, ${_formatDate(now)}',
          range: _formatDate(now),
          startNote: 'At day start',
          opening: totalStock,
          sold: totalSold,
          added: 0,
          remaining: totalStock - totalSold,
          returns: 0,
          damaged: 0,
          promo: 0,
        ),
        'Week': _PeriodSnapshot(
          label: 'Week of ${_formatDate(now.subtract(const Duration(days: 6)))}–${_formatDate(now)}',
          range: '${_formatDate(now.subtract(const Duration(days: 6)))} – ${_formatDate(now)}',
          startNote: 'At week start',
          opening: totalStock,
          sold: totalSold,
          added: 0,
          remaining: totalStock - totalSold,
          returns: 0,
          damaged: 0,
          promo: 0,
        ),
        'Month': _PeriodSnapshot(
          label: '${_monthName(now.month)} ${now.year}',
          range: '${_formatDate(DateTime(now.year, now.month, 1))} – ${_formatDate(DateTime(now.year, now.month + 1, 0))}',
          startNote: 'At ${_monthName(now.month)} 1 balance',
          opening: totalStock,
          sold: totalSold,
          added: 0,
          remaining: totalStock - totalSold,
          returns: 0,
          damaged: 0,
          promo: 0,
        ),
        'Year': _PeriodSnapshot(
          label: 'Year ${now.year}',
          range: 'Jan 1 – Dec 31, ${now.year}',
          startNote: 'At year start',
          opening: totalStock,
          sold: totalSold,
          added: 0,
          remaining: totalStock - totalSold,
          returns: 0,
          damaged: 0,
          promo: 0,
        ),
      };

      final topProducts = (report['top_products'] as List? ?? [])
          .cast<Map<String, dynamic>>();

      final skuByProductId = <String, String>{};
      for (final product in products) {
        final id = product['id'] as String?;
        final sku = product['sku'] as String?;
        if (id != null && sku != null && sku.isNotEmpty) {
          skuByProductId[id] = sku;
        }
      }

      _categories = topProducts.map((p) {
        final name = (p['name'] as String? ?? 'Unknown').toString();
        final category = (p['category'] as String? ?? '').toString();
        final subCategory = (p['sub_category'] as String? ?? '').toString();
        final productId = (p['product_id'] as String? ?? '').toString();
        final stock = (p['stock'] as num?)?.toInt() ?? 0;
        final quantitySold = (p['quantity'] as num?)?.toInt() ?? 0;
        final sku = skuByProductId[productId] ?? subCategory;
        return _CategorySnapshot(
          name: category.isNotEmpty ? category : name,
          sku: sku.isNotEmpty ? sku : 'N/A',
          open: stock + quantitySold,
          sold: quantitySold,
          bal: stock,
          expanded: _openSubcategories.contains(name),
          variations: [],
          updatedAt: now,
        );
      }).toList();

      if (!mounted) return;
      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = e.toString();
      });
    }
  }

  String _formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

  String _formatDateTime(DateTime d) =>
      '${_formatDate(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  String _monthName(int m) {
    const names = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
                   'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return names[m - 1];
  }

  @override
  Widget build(BuildContext context) {
    final body = _bodyContent();
    if (widget.embedded) return body;
    return Scaffold(
      backgroundColor: _kBg,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(child: body),
            _buildBottomNav(),
          ],
        ),
      ),
    );
  }

  Widget _bodyContent() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 48, color: _kError),
            const SizedBox(height: 12),
            Text('$_error',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: _kError)),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _loadData,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    return ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 108),
        children: [
          _buildPeriodSelector(),
          const SizedBox(height: 16),
          _buildSummaryReport(),
          const SizedBox(height: 16),
          _buildPerformanceHighlights(),
          const SizedBox(height: 16),
          _buildCategoryBreakdown(),
          const SizedBox(height: 16),
          _buildActionsFooter(),
        ]);
  }

  // A card section matching the design's surface-container-lowest white cards.
  Widget _section(Widget child) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _kWhite,
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [
            BoxShadow(color: Color(0x0A192033), blurRadius: 6, offset: Offset(0, 2)),
          ],
        ),
        child: child,
      );

  // -----------------------------------------------------------------------
  // Header
  // -----------------------------------------------------------------------

  Widget _buildHeader() => Container(
        height: 112,
        color: _kPrimary,
        child: Column(
          children: [
            const SizedBox(height: 22),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('LUSAKA STORE INVENTORY',
                          style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: _kOnPrimaryContainer,
                              letterSpacing: .4)),
                      const SizedBox(height: 2),
                      const Text('MALONDA YANGA POS',
                          style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: _kWhite,
                              height: 1.1,
                              letterSpacing: -.4)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Row(
                  children: [
                    _headerAction(Icons.search),
                    _headerAction(Icons.notifications_none, badge: true),
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                          color: _kPrimaryContainer, shape: BoxShape.circle),
                      child: const Icon(Icons.person, color: _kWhite, size: 18),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 8),
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: .2),
                  borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  _tab('Sales Reports', '/reports', false),
                  _tab('Inventory Reports', null, true),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _headerAction(IconData icon, {bool badge = false}) => Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {},
          child: Container(
            width: 44,
            height: 44,
            alignment: Alignment.center,
            child: Stack(
              children: [
                Icon(icon, color: _kWhite.withValues(alpha: .9), size: 22),
                if (badge)
                  Positioned(
                    top: 10,
                    right: 10,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                          color: _kSecondaryContainer,
                          shape: BoxShape.circle,
                          border: Border.all(color: _kPrimary, width: 2)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );

  Widget _tab(String label, String? route, bool selected) => Expanded(
        child: Material(
          color: selected ? _kWhite : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: route == null
                ? null
                : () => Navigator.pushReplacementNamed(context, route),
            child: Container(
              height: 40,
              alignment: Alignment.center,
              child: Text(label.toUpperCase(),
                  style: TextStyle(
                      fontSize: 11,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected ? _kPrimary : _kWhite.withValues(alpha: .8))),
            ),
          ),
        ),
      );

  // -----------------------------------------------------------------------
  // Period selector
  // -----------------------------------------------------------------------

  Widget _buildPeriodSelector() => _section(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                  color: _kPale, borderRadius: BorderRadius.circular(12)),
              child: Row(
                mainAxisSize: MainAxisSize.max,
                children: [
                  for (final label in _periodLabels)
                    Expanded(
                      child: _periodChip(
                        label,
                        selected: _period == label,
                        onTap: () {
                          _period = label;
                          _loadData(label);
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
             Row(
               children: [
                 const Icon(Icons.calendar_month, size: 16, color: _kPrimary),
                 const SizedBox(width: 6),
                 Flexible(
                   child: Text(_snapshot.label,
                       overflow: TextOverflow.ellipsis,
                       style: const TextStyle(
                           fontSize: 16,
                           fontWeight: FontWeight.w700,
                           color: _kPrimary)),
                 ),
                 const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                      color: _kSecondaryFixed.withValues(alpha: .05),
                      borderRadius: BorderRadius.circular(20)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.fiber_manual_record,
                          size: 7, color: _kTertiary),
                      const SizedBox(width: 6),
                      const Text('Real-time ledger',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: _kTertiary)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                const Icon(Icons.info, size: 16, color: _kOutline),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Figures calculated from historical stock movements (cancelled sales excluded).',
                    style: TextStyle(
                        fontSize: 12,
                        color: _kOnSurfaceVariant,
                        height: 1.3),
                  ),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _periodChip(String label,
      {required bool selected, required VoidCallback onTap}) => Material(
        color: selected ? _kPrimary : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            height: 38,
            alignment: Alignment.center,
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: selected ? Colors.white : _kOnSurfaceVariant)),
          ),
        ),
      );

  // -----------------------------------------------------------------------
  // Summary report
  // -----------------------------------------------------------------------

  Widget _buildSummaryReport() => _section(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Inventory Summary Report',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700, color: _kText)),
                      const SizedBox(height: 2),
                      Text(_snapshot.range,
                          style: TextStyle(
                              fontSize: 12, color: _kOnSurfaceVariant)),
                    ],
                  ),
                ),
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                      color: _kPrimaryFixed.withValues(alpha: .4),
                      borderRadius: BorderRadius.circular(10)),
                  alignment: Alignment.center,
                  child: const Icon(Icons.warehouse, size: 20, color: _kPrimary),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.62,
              children: [
                _metricCard(
                    label: 'Opening',
                    icon: Icons.history,
                    value: '${_snapshot.opening}',
                    unit: 'units',
                    note: _snapshot.startNote,
                    valueColor: _kOnSurfaceVariant,
                    labelColor: _kOnSurfaceVariant),
                _metricCard(
                    label: 'Subtracted',
                    icon: Icons.trending_down,
                    value: '−${_snapshot.sold}',
                    unit: 'units',
                    note: 'Completed retail sales',
                    valueColor: _kError,
                    labelColor: _kError),
                _metricCard(
                    label: 'Stock Added',
                    icon: Icons.add_circle,
                    value: '+${_snapshot.added}',
                    unit: 'units',
                    note: 'Received shipments',
                    valueColor: _kTertiary,
                    labelColor: _kTertiary),
                _metricCard(
                    label: 'Remaining',
                    icon: Icons.inventory_2,
                    value: '${_snapshot.remaining}',
                    unit: 'units',
                    note: 'Verified current balance',
                    valueColor: _kPrimary,
                    labelColor: _kPrimary,
                    bg: _kPrimaryFixed.withValues(alpha: .2)),
              ],
            ),
            const SizedBox(height: 14),
            _buildReconciliationCard(),
          ],
        ),
      );

  Widget _metricCard({
    required String label,
    required IconData icon,
    required String value,
    required String unit,
    required String note,
    Color? valueColor,
    Color? labelColor,
    Color? bg,
  }) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: bg ?? _kPale, borderRadius: BorderRadius.circular(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(label.toUpperCase(),
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: labelColor ?? _kOnSurfaceVariant,
                          letterSpacing: .4)),
                ),
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  child: Icon(icon, size: 16, color: _kOutline),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: RichText(
                    overflow: TextOverflow.ellipsis,
                    text: TextSpan(
                      style: const TextStyle(fontSize: 13, color: _kOnSurfaceVariant),
                      children: [
                        TextSpan(
                          text: value,
                          style: TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: valueColor ?? _kText,
                              letterSpacing: -.5,
                              inherit: false),
                        ),
                        const TextSpan(text: ' '),
                        TextSpan(text: unit),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(note,
                style: const TextStyle(
                    fontSize: 11, color: _kOnSurfaceVariant, height: 1.2)),
          ],
        ),
      );

  Widget _buildReconciliationCard() => Container(
        decoration: BoxDecoration(
            color: _kSurfaceContainer, borderRadius: BorderRadius.circular(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                      color: _kPrimary.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(6)),
                  alignment: Alignment.center,
                  child: const Icon(Icons.calculate, size: 16, color: _kPrimary),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Reconciliation Formula',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: _kText)),
                ),
                const Spacer(),
                InkWell(
                  onTap: () => setState(() => _ledgerOpen = !_ledgerOpen),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Details',
                          style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: _kPrimary)),
                      const SizedBox(width: 4),
                      AnimatedRotation(
                          turns: _ledgerOpen ? 0.5 : 0,
                          duration: const Duration(milliseconds: 200),
                          child: const Icon(Icons.expand_more,
                              size: 16, color: _kPrimary)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: _kWhite.withValues(alpha: .8),
                  borderRadius: BorderRadius.circular(8)),
              child: Text(_snapshot.formula,
                  style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                      color: _kOnSurfaceVariant,
                      height: 1.4)),
            ),
            const SizedBox(height: 10),
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 200),
              crossFadeState: _ledgerOpen
                  ? CrossFadeState.showSecond
                  : CrossFadeState.showFirst,
              firstChild: const SizedBox.shrink(),
              secondChild: _buildLedgerDrawer(),
            ),
          ],
        ),
      );

  Widget _buildLedgerDrawer() => Column(
        children: [
          _ledgerRow(
              dot: _kTertiary,
              label: 'Customer Returns',
              value: '+${_snapshot.returns} units',
              valueColor: _kTertiary),
          _ledgerRow(
              dot: _kError,
              label: 'Damaged / Expired',
              value: '−${_snapshot.damaged} units',
              valueColor: _kError),
          _ledgerRow(
              dot: _kOutline,
              label: 'Promo & Samples',
              value: '−${_snapshot.promo} units',
              valueColor: _kOnSurfaceVariant),
        ],
      );

  Widget _ledgerRow({
    required Color dot,
    required String label,
    required String value,
    Color? valueColor,
  }) => Container(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
        decoration: BoxDecoration(
            color: _kWhite.withValues(alpha: .8), borderRadius: BorderRadius.circular(8)),
        child: Row(
          children: [
            Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle)),
            const SizedBox(width: 10),
            Expanded(
                child: Text(label,
                    style: TextStyle(
                        fontSize: 12, color: _kText, height: 1.3))),
            const SizedBox(width: 6),
            Expanded(
              child: Text(value,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: valueColor ?? _kOnSurfaceVariant)),
            ),
          ],
        ),
      );

  // -----------------------------------------------------------------------
  // Performance highlights
  // -----------------------------------------------------------------------

  Widget _buildPerformanceHighlights() => _section(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Performance Highlights',
                          style: TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w700, color: _kText)),
                      const SizedBox(height: 2),
                      const Text('Top movers & stock attention items',
                          style: TextStyle(
                              fontSize: 12, color: _kOnSurfaceVariant)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                      color: _kSecondaryFixed,
                      borderRadius: BorderRadius.circular(20)),
                  child: Text('$_lowStockCount Alerts',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: _kOnSecondaryFixed)),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: 2,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 1.8,
              children: [
                if (_categories.isNotEmpty) ...[
                  _highlightCard(
                      label: 'Top Category',
                      value: _categories.first.name,
                      sub: '−${_categories.first.sold} units sold · Updated ${_formatDateTime(_categories.first.updatedAt ?? DateTime.now())}',
                      icon: Icons.trending_down,
                      subColor: _kError),
                  if (_categories.length > 1)
                    _highlightCard(
                        label: 'Top Subcategory',
                        value: _categories[1].name,
                        sub: '−${_categories[1].sold} units sold · SKU ${_categories[1].sku}',
                        icon: Icons.stars,
                        subColor: _kPrimary),
                ] else ...[
                  _highlightCard(
                      label: 'Top Category',
                      value: '—',
                      sub: 'No data',
                      icon: Icons.trending_down,
                      subColor: _kError),
                  _highlightCard(
                      label: 'Top Subcategory',
                      value: '—',
                      sub: 'No data',
                      icon: Icons.stars,
                      subColor: _kPrimary),
                ],
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                  color: _kPale.withValues(alpha: .6),
                  borderRadius: BorderRadius.circular(10)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text('Top Variation',
                          style: TextStyle(
                              fontSize: 11, color: _kOnSurfaceVariant)),
                      const Spacer(),
                      Expanded(
                        child: Text(_categories.isNotEmpty
                            ? '${_categories.first.sku} (${_categories.first.sold} sold)'
                            : '—',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: _kPrimary)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Text('Highest Balance',
                          style: TextStyle(
                              fontSize: 11, color: _kOnSurfaceVariant)),
                      const Spacer(),
                      Expanded(
                        child: Text(_categories.isNotEmpty
                            ? '${_categories.first.name} Bal: ${_categories.first.bal}'
                            : '—',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11, color: _kText)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            _buildLowStockCallout(),
          ],
        ),
      );

  Widget _highlightCard({
    required String label,
    required String value,
    required String sub,
    required IconData icon,
    required Color subColor,
  }) => Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(color: _kPale, borderRadius: BorderRadius.circular(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(label.toUpperCase(),
                    style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: _kOnSurfaceVariant,
                        letterSpacing: .3)),
                const Spacer(),
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                      color: _kPrimary.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(4)),
                  alignment: Alignment.center,
                  child: Icon(icon, size: 10, color: _kPrimary),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(value,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w800, color: _kText)),
            const SizedBox(height: 1),
            Row(
              children: [
                Icon(icon, size: 10, color: subColor),
                const SizedBox(width: 3),
                Expanded(
                  child: Text(sub,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: subColor)),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _buildLowStockCallout() => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: _kErrorContainer.withValues(alpha: .4),
            borderRadius: BorderRadius.circular(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.warning, size: 18, color: _kError),
                const SizedBox(width: 8),
                Expanded(
                    child: Text('Low / Zero Stock Variations',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: _kError))),
              ],
            ),
            const SizedBox(height: 10),
            if (_lowStockProducts.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'No products currently need restocking.',
                  style: TextStyle(color: _kOnSurfaceVariant, fontSize: 12),
                ),
              )
            else
              ..._lowStockProducts.map((p) => _alertItem(
                    name: (p['name'] as String? ?? 'Unknown').toString(),
                    left: ((p['quantity'] as num?)?.toInt() ?? 0),
                    min: stockAlertSettings.lowStockThreshold,
                    out: ((p['quantity'] as num?)?.toInt() ?? 0) == 0,
                  )),
          ],
        ),
      );

  Widget _alertItem({
    required String name,
    required int left,
    required int min,
    required bool out,
  }) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
            color: _kWhite.withValues(alpha: .8), borderRadius: BorderRadius.circular(8)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700, color: _kText)),
                  const SizedBox(height: 2),
                  Text('Configured Min: $min units',
                      style: TextStyle(
                          fontSize: 11,
                          color: out ? _kError : _kOnSurfaceVariant)),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                  color: out ? _kError : _kSecondaryContainer,
                  borderRadius: BorderRadius.circular(20)),
              child: Text(out ? '0 left (Out)' : '$left left',
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
            ),
          ],
        ),
      );

  // -----------------------------------------------------------------------
  // Category breakdown
  // -----------------------------------------------------------------------

  Widget _buildCategoryBreakdown() {
    if (_categories.isEmpty) return const SizedBox.shrink();
    return _section(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                      color: _kPrimaryFixed.withValues(alpha: .4),
                      borderRadius: BorderRadius.circular(8)),
                  alignment: Alignment.center,
                  child: const Icon(Icons.checkroom, size: 18, color: _kPrimary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_categories.isNotEmpty
                          ? _categories.first.name
                          : 'Clothing',
                          style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: _kText)),
                      const SizedBox(height: 1),
                      Text(_categories.isNotEmpty
                          ? _categories.first.sku
                          : 'Primary Retail Dept',
                          style: TextStyle(
                              fontSize: 12, color: _kOnSurfaceVariant)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(_categories.isNotEmpty
                        ? '${_categories.first.bal} Left'
                        : '170 Left',
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: _kPrimary)),
                    const SizedBox(height: 1),
                    Text(_categories.isNotEmpty
                        ? 'Opening: ${_categories.first.open}'
                        : 'Opening: 250',
                        style: TextStyle(
                            fontSize: 11, color: _kOnSurfaceVariant)),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(color: _kPale, borderRadius: BorderRadius.circular(8)),
              child: Row(
                children: [
                  Text('Movement:',
                      style: TextStyle(fontSize: 11, color: _kOnSurfaceVariant)),
                  const SizedBox(width: 8),
                  Text(_categories.isNotEmpty
                      ? 'Start: ${_categories.first.open}'
                      : 'Start: 250',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _kText)),
                  const SizedBox(width: 10),
                  Text(_categories.isNotEmpty
                      ? 'Sold: −${_categories.first.sold}'
                      : 'Sold: −80',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _kError)),
                  const SizedBox(width: 10),
                  Text(_categories.isNotEmpty
                      ? 'Bal: ${_categories.first.bal}'
                      : 'Bal: 170',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _kPrimary)),
                ],
              ),
            ),
            const SizedBox(height: 14),
            ..._categories.map((cat) => _subcategoryTile(cat)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(color: _kPrimary, borderRadius: BorderRadius.circular(8)),
              child: Row(
                children: [
                  Text(_categories.isNotEmpty
                      ? 'Total ${_categories.first.name}'
                      : 'Total Clothing',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                  const Spacer(),
                  Row(
                    children: [
                      Text(_categories.isNotEmpty
                          ? 'Start: ${_categories.first.open}'
                          : 'Start: 250',
                          style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: Colors.white)),
                      const SizedBox(width: 6),
                      const Text('•',
                          style: TextStyle(fontSize: 11, color: Colors.white)),
                      const SizedBox(width: 6),
                      Text(_categories.isNotEmpty
                          ? 'Sold: ${_categories.first.sold}'
                          : 'Sold: 80',
                          style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: Colors.white)),
                      const SizedBox(width: 6),
                      const Text('•',
                          style: TextStyle(fontSize: 11, color: Colors.white)),
                      const SizedBox(width: 6),
                      Text(_categories.isNotEmpty
                          ? 'Bal: ${_categories.first.bal}'
                          : 'Bal: 170',
                          style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: _kOnPrimaryContainer,
                              decoration: TextDecoration.underline,
                              decorationColor: _kOnPrimaryContainer)),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
  }

  Widget _subcategoryTile(_CategorySnapshot cat) => Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => setState(() {
              if (_openSubcategories.contains(cat.name)) {
                _openSubcategories.remove(cat.name);
              } else {
                _openSubcategories.add(cat.name);
              }
            }),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                  color: _openSubcategories.contains(cat.name)
                      ? _kPrimaryFixed.withValues(alpha: .2)
                      : _kPale,
                  borderRadius: BorderRadius.circular(10)),
              child: Row(
                children: [
                  Icon(
                    _openSubcategories.contains(cat.name)
                        ? Icons.expand_less
                        : Icons.expand_more,
                    size: 16,
                    color: _openSubcategories.contains(cat.name)
                        ? _kPrimary
                        : _kOutline,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(cat.name,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight:
                                    cat.expanded ? FontWeight.w800 : FontWeight.w700,
                                color: _openSubcategories.contains(cat.name)
                                    ? _kPrimary
                                    : _kText)),
                        const SizedBox(height: 1),
                        Text('SKU: ${cat.sku}',
                            style: TextStyle(fontSize: 10, color: _kOutline)),
                      ],
                    ),
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${cat.bal} units',
                          style: TextStyle(
                              fontSize: 12, fontWeight: FontWeight.w700, color: _kText)),
                      Text('−${cat.sold} sold',
                          style: TextStyle(fontSize: 10, color: _kError)),
                    ],
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                        color: _kWhite,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: _kOutline.withValues(alpha: .3))),
                    child: Text('Open: ${cat.open}',
                        style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: _kOutline)),
                  ),
                ],
              ),
            ),
          ),
          if (_openSubcategories.contains(cat.name))
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
              child: _variationBreakdown(cat),
            ),
        ],
      );

  Widget _variationBreakdown(_CategorySnapshot cat) => Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: _kWhite, borderRadius: BorderRadius.circular(8)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('Variation Breakdown',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: _kOutline,
                        letterSpacing: .4)),
                const Spacer(),
                Text('${cat.sku} Catalog',
                    style: TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700, color: _kPrimary)),
              ],
            ),
            const SizedBox(height: 10),
            ...cat.variations.map((v) => _variationRow(v)),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Text('${cat.name} Total',
                      style: const TextStyle(
                          fontSize: 11, fontWeight: FontWeight.w700, color: _kPrimary)),
                  const Spacer(),
                  Expanded(
                    child: Text('Open: ${cat.open} | Sold: −${cat.sold} | Bal: ${cat.bal}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: _kPrimary)),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _variationRow(_VariationSnapshot v) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        decoration: BoxDecoration(
            color: v.bgColor ?? _kPale, borderRadius: BorderRadius.circular(8)),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (v.badge != null)
                    Row(
                      children: [
                        Text(v.name,
                            style: const TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w700, color: _kText)),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 5, vertical: 1),
                          decoration: BoxDecoration(
                              color: v.badgeBg,
                              borderRadius: BorderRadius.circular(4)),
                          child: Text(v.badge!,
                              style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                  color: v.badgeText,
                                  letterSpacing: .3)),
                        ),
                      ],
                    )
                  else
                    Text(v.name,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w700, color: _kText)),
                  const SizedBox(height: 1),
                  Text('Open: ${v.open}',
                      style: TextStyle(fontSize: 10, color: _kOnSurfaceVariant)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text('−${v.sold} sold',
                style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: v.bgColor == null ? _kText : _kError)),
            const SizedBox(width: 10),
            Text('${v.bal} bal',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: v.bgColor == null ? FontWeight.w700 : FontWeight.w900,
                    color: v.bgColor == null ? _kText : _kError)),
          ],
        ),
      );

  // -----------------------------------------------------------------------
  // Actions footer
  // -----------------------------------------------------------------------

  Widget _buildActionsFooter() => _section(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 40,
                    child: FilledButton.icon(
                      onPressed: () => showShopMessage(
                        context,
                        'Inventory Report for ${_snapshot.label} generated (Inventory_Report_${_period.toLowerCase()}_2026.pdf)',
                      ),
                      icon: const Icon(Icons.file_download, size: 18),
                      label: const Text('Export Report (PDF / Excel)'),
                      style: FilledButton.styleFrom(
                        backgroundColor: _kPrimary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Material(
                  color: _kPale,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => showShopMessage(
                        context,
                        'Printing ledger for ${_snapshot.label}...'),
                    child: const SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(Icons.print, size: 22, color: _kPrimary),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            const Text('Malonda Yanga Inventory Management Record • Lusaka Store',
                style: TextStyle(
                    fontSize: 11, fontWeight: FontWeight.w700, color: _kOnSurfaceVariant)),
            const SizedBox(height: 2),
            const Text('Historical Stock Ledger • ZRA Compliance Tracked • Generated Nov 30, 2026',
                style: TextStyle(fontSize: 11, color: _kOutline)),
          ],
        ),
      );

  // -----------------------------------------------------------------------
  // Bottom navigation
  // -----------------------------------------------------------------------

  Widget _buildBottomNav() => Container(
        height: 80,
        decoration: BoxDecoration(color: _kWhite, boxShadow: const [
          BoxShadow(color: Color(0x10192033), blurRadius: 12, offset: Offset(0, -3)),
        ]),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              _navItem(Icons.storefront, 'Home', '/home', false),
              _navItem(Icons.inventory_2_outlined, 'Inventory', '/inventory', false),
              _navItem(Icons.point_of_sale_outlined, 'Sales', '/sales', false),
              _navItem(Icons.bar_chart_rounded, 'Reports', null, true),
              _navItem(Icons.settings_outlined, 'Settings', '/settings', false),
            ],
          ),
        ),
      );

  Widget _navItem(IconData icon, String label, String? route, bool selected) =>
      Expanded(
        child: InkWell(
          onTap: route == null
              ? null
                  : () => Navigator.pushNamedAndRemoveUntil(
                      context, route, (route) => true),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 6),
              Icon(icon, size: 22, color: selected ? _kPrimaryContainer : _kOnSurfaceVariant),
              const SizedBox(height: 2),
              Text(label,
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                      color: selected ? _kPrimaryContainer : _kOnSurfaceVariant)),
              const SizedBox(height: 4),
            ],
          ),
        ),
      );
}

/// One reporting period's summary figures.
class _PeriodSnapshot {
  const _PeriodSnapshot({
    required this.label,
    required this.range,
    required this.startNote,
    required this.opening,
    required this.sold,
    required this.added,
    required this.remaining,
    required this.returns,
    required this.damaged,
    required this.promo,
  });

  final String label;
  final String range;
  final String startNote;
  final int opening;
  final int sold;
  final int added;
  final int remaining;
  final int returns;
  final int damaged;
  final int promo;

  int get deductions => damaged + promo;

  String get formula =>
      'Remaining ($remaining) = Opening ($opening) + Added (+$added) + Returns (+$returns) − Sold (−$sold) − Damaged/Adjusted (−$deductions)';
}

/// One subcategory with its variations.
class _CategorySnapshot {
  _CategorySnapshot({
    required this.name,
    required this.sku,
    required this.open,
    required this.sold,
    required this.bal,
    required this.expanded,
    required this.variations,
    this.updatedAt,
  });

  final String name;
  final String sku;
  final int open;
  final int sold;
  final int bal;
  final bool expanded;
  final List<_VariationSnapshot> variations;
  final DateTime? updatedAt;
}

/// One size/colour variation row.
class _VariationSnapshot {
  const _VariationSnapshot({
    required this.name,
    required this.open,
    required this.sold,
    required this.bal,
    this.badge,
    this.badgeBg,
    this.badgeText,
    this.bgColor,
  });

  final String name;
  final int open;
  final int sold;
  final int bal;
  final String? badge;
  final Color? badgeBg;
  final Color? badgeText;
  final Color? bgColor;
}
