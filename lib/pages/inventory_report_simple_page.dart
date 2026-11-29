import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../widgets/shop_ui.dart';

class InventoryReportSimplePage extends StatefulWidget {
  const InventoryReportSimplePage({super.key, this.embedded = false});

  final bool embedded;

  @override
  State<InventoryReportSimplePage> createState() => _InventoryReportSimplePageState();
}

class _InventoryReportSimplePageState extends State<InventoryReportSimplePage> {
  String _period = 'Monthly';
  DateTimeRange _dateRange = DateTimeRange(
    start: DateUtils.dateOnly(DateTime.now()).subtract(const Duration(days: 29)),
    end: DateTime.now(),
  );

  List<Map<String, dynamic>> _products = [];
  Map<String, dynamic>? _report;
  bool _loading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      final results = await Future.wait([
        ApiClient.products(),
        ApiClient.reports(start: _dateRange.start, end: _dateRange.end),
      ]);
      if (!mounted) return;
      setState(() {
        _products = (results[0] as List).cast<Map<String, dynamic>>();
        _report = results[1] as Map<String, dynamic>;
        _loading = false;
      });
      _loadAllStockMovements();
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _loading = false;
        });
      }
    }
  }

  Map<String, List<Map<String, dynamic>>> _stockMovementsByProduct = {};
  bool _movementsLoading = false;

  Future<void> _loadAllStockMovements() async {
    setState(() => _movementsLoading = true);
    try {
      final movementsMap = <String, List<Map<String, dynamic>>>{};
      for (final product in _products) {
        final id = product['id'] as String;
        final movements = await ApiClient.stockMovements(id);
        movementsMap[id] = movements.whereType<Map<String, dynamic>>().toList();
      }
      if (mounted) {
        setState(() {
          _stockMovementsByProduct = movementsMap;
          _movementsLoading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _movementsLoading = false);
    }
  }

  void _selectPeriod(String period) {
    final today = DateUtils.dateOnly(DateTime.now());
    setState(() {
      _period = period;
      switch (period) {
        case 'Daily':
          _dateRange = DateTimeRange(start: today, end: today);
          break;
        case 'Weekly':
          _dateRange = DateTimeRange(
            start: today.subtract(const Duration(days: 6)),
            end: today,
          );
          break;
        case 'Monthly':
          _dateRange = DateTimeRange(
            start: DateTime(today.year, today.month),
            end: today,
          );
          break;
        case 'Yearly':
          _dateRange = DateTimeRange(start: DateTime(today.year), end: today);
          break;
      }
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _buildReportView();
    return Scaffold(
      backgroundColor: ShopColors.surface,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(),
            _buildPeriodSelector(),
            Expanded(child: _buildReportView()),
          ],
        ),
      ),
      bottomNavigationBar: ShopBottomNavigation(
        selectedIndex: 3,
        role: ApiClient.role,
      ),
    );
  }

  Widget _buildReportView() {
    return _loading
        ? const Center(child: CircularProgressIndicator())
        : _errorMessage != null
        ? _ErrorState(message: _errorMessage!, onRetry: _load)
        : _buildReport();
  }

  Widget _buildHeader() => Container(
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
            title: 'Inventory Report',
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

  Widget _buildPeriodSelector() => Container(
    height: 44,
    margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: ShopColors.pale,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: ['Daily', 'Weekly', 'Monthly', 'Yearly'].map((period) {
        final isSelected = _period == period;
        return Expanded(
          child: GestureDetector(
            onTap: () => _selectPeriod(period),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              decoration: BoxDecoration(
                color: isSelected ? ShopColors.primary : Colors.transparent,
                borderRadius: BorderRadius.circular(11),
                boxShadow: isSelected
                    ? const [BoxShadow(color: Color(0x1A002E7B), blurRadius: 4, offset: Offset(0, 2))]
                    : null,
              ),
              child: Center(
                child: Text(
                  period,
                  style: TextStyle(
                    color: isSelected ? Colors.white : ShopColors.text,
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    ),
  );

  Widget _buildReport() {
    final hierarchy = _buildHierarchy();
    final summary = _computeSummary(hierarchy);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _buildSummaryCard(summary),
        const SizedBox(height: 14),
        ...hierarchy.map((cat) => _CategoryCard(category: cat)),
      ],
    );
  }

  Map<String, dynamic> _computeSummary(List<Map<String, dynamic>> hierarchy) {
    int totalOpening = 0;
    int totalSold = 0;
    int totalReceived = 0;
    int totalRemaining = 0;

    String bestCategory = '';
    int bestCategorySold = 0;
    String bestSubcategory = '';
    int bestSubcategorySold = 0;
    Map<String, dynamic>? bestVariation;
    int bestVariationSold = 0;
    Map<String, dynamic>? mostRemainingVariation;
    int mostRemaining = 0;
    List<Map<String, dynamic>> lowStockVariations = [];

    void traverse(dynamic node, {String? catName, String? subName}) {
      if (node is Map && node['variations'] != null) {
        for (final v in node['variations'] as List) {
          final opening = v['opening'] as int;
          final sold = v['sold'] as int;
          final received = v['received'] as int;
          final remaining = v['remaining'] as int;

          totalOpening += opening;
          totalSold += sold;
          totalReceived += received;
          totalRemaining += remaining;

          if (sold > bestVariationSold) {
            bestVariationSold = sold;
            bestVariation = {
              'name': v['sku'] ?? 'Unknown',
              'variation': [v['size'], v['color']].where((s) => (s as String).isNotEmpty).join(' / '),
              'sold': sold,
              'category': catName ?? '',
              'subcategory': subName ?? '',
            };
          }
          if (remaining > mostRemaining) {
            mostRemaining = remaining;
            mostRemainingVariation = {
              'name': v['sku'] ?? 'Unknown',
              'variation': [v['size'], v['color']].where((s) => (s as String).isNotEmpty).join(' / '),
              'remaining': remaining,
              'category': catName ?? '',
              'subcategory': subName ?? '',
            };
          }
          if (remaining <= 5 && remaining > 0) {
            lowStockVariations.add({
              'name': v['sku'] ?? 'Unknown',
              'variation': [v['size'], v['color']].where((s) => (s as String).isNotEmpty).join(' / '),
              'remaining': remaining,
              'category': catName ?? '',
              'subcategory': subName ?? '',
            });
          } else if (remaining <= 0) {
            lowStockVariations.insert(0, {
              'name': v['sku'] ?? 'Unknown',
              'variation': [v['size'], v['color']].where((s) => (s as String).isNotEmpty).join(' / '),
              'remaining': remaining,
              'category': catName ?? '',
              'subcategory': subName ?? '',
            });
          }
        }
      } else if (node is Map && node['subcategories'] != null) {
        for (final sub in node['subcategories'] as List) {
          final subSold = sub['sold'] as int;
          if (subSold > bestSubcategorySold) {
            bestSubcategorySold = subSold;
            bestSubcategory = sub['name'] as String;
          }
          traverse(sub, catName: catName ?? node['name'] as String, subName: sub['name'] as String);
        }
      }
      if (node is Map && node['name'] != null && node['sold'] != null) {
        final catSold = node['sold'] as int;
        if (catSold > bestCategorySold) {
          bestCategorySold = catSold;
          bestCategory = node['name'] as String;
        }
      }
    }

    for (final cat in hierarchy) traverse(cat);

    return {
      'opening': totalOpening,
      'sold': totalSold,
      'received': totalReceived,
      'remaining': totalRemaining,
      'bestCategory': bestCategory.isEmpty ? '—' : bestCategory,
      'bestSubcategory': bestSubcategory.isEmpty ? '—' : bestSubcategory,
      'bestVariation': bestVariation ?? {'name': '—', 'variation': '', 'sold': 0, 'category': '', 'subcategory': ''},
      'mostRemainingVariation': mostRemainingVariation ?? {'name': '—', 'variation': '', 'remaining': 0, 'category': '', 'subcategory': ''},
      'lowStockVariations': lowStockVariations.take(5).toList(),
    };
  }

  Widget _buildSummaryCard(Map<String, dynamic> summary) => ShopCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Inventory Summary Report',
          style: TextStyle(color: ShopColors.text, fontSize: 15, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 2),
        Text('$_period period', style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _SummaryMetric('Opening Stock', '${summary['opening']}', Icons.inventory_2_outlined, ShopColors.text)),
            Expanded(child: _SummaryMetric('Stock Subtracted', '−${summary['sold']}', Icons.remove_shopping_cart_outlined, ShopColors.red)),
            Expanded(child: _SummaryMetric('Stock Received', '+${summary['received']}', Icons.add_shopping_cart_outlined, ShopColors.green)),
            Expanded(child: _SummaryMetric('Remaining Stock', '${summary['remaining']}', Icons.check_circle_outline, ShopColors.primary)),
          ],
        ),
        const SizedBox(height: 16),
        const Divider(height: 1, color: ShopColors.pale),
        const SizedBox(height: 12),
        const Text(
          'Performance Highlights',
          style: TextStyle(color: ShopColors.text, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        _HighlightRow('Best-selling Category', summary['bestCategory']),
        _HighlightRow('Best-selling Subcategory', summary['bestSubcategory']),
        _HighlightRow('Best-selling Variation', '${summary['bestVariation']['name']} ${summary['bestVariation']['variation']}'.trim(), sub: 'Sold: ${summary['bestVariation']['sold']}'),
        _HighlightRow('Most Remaining Stock', '${summary['mostRemainingVariation']['name']} ${summary['mostRemainingVariation']['variation']}'.trim(), sub: 'Remaining: ${summary['mostRemainingVariation']['remaining']}'),
        if ((summary['lowStockVariations'] as List).isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 6),
              _HighlightRow('Low/Zero Stock Variations', ''),
              ...(summary['lowStockVariations'] as List).map((v) => Padding(
                padding: const EdgeInsets.only(left: 16, top: 2, bottom: 2),
                child: Text(
                  '${v['name']} ${v['variation']} — ${v['remaining'] <= 0 ? "Out of Stock" : "${v['remaining']} left"}',
                  style: TextStyle(color: v['remaining'] <= 0 ? ShopColors.red : ShopColors.orange, fontSize: 11, fontWeight: FontWeight.w600),
                ),
              )),
            ],
          ),
      ],
    ),
  );

  Widget _HighlightRow(String label, String value, {String? sub}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 140,
          child: Text(label, style: const TextStyle(color: ShopColors.muted, fontSize: 11, fontWeight: FontWeight.w600)),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(value.isEmpty ? '—' : value, style: const TextStyle(color: ShopColors.text, fontSize: 11, fontWeight: FontWeight.w700)),
              if (sub != null) Text(sub, style: const TextStyle(color: ShopColors.muted, fontSize: 10)),
            ],
          ),
        ),
      ],
    ),
  );

  List<Map<String, dynamic>> _buildHierarchy() {
    final categoriesMap = <String, Map<String, dynamic>>{};

    for (final product in _products) {
      final catName = (product['category'] as String? ?? '').trim();
      final subCatName = (product['sub_category'] as String? ?? '').trim();
      final category = catName.isEmpty ? 'Uncategorized' : catName;
      final subCategory = subCatName.isEmpty ? 'General' : subCatName;
      final productId = product['id'] as String;
      final sku = (product['sku'] as String? ?? '').trim();
      final size = (product['size'] as String? ?? '').trim();
      final color = (product['color'] as String? ?? '').trim();
      final currentStock = (product['quantity'] as num? ?? 0).toInt();

      final movements = _stockMovementsByProduct[productId] ?? [];
      final periodMovements = movements.where((m) {
        final dateStr = m['date'] as String?;
        if (dateStr == null) return false;
        final date = DateTime.tryParse(dateStr);
        if (date == null) return false;
        return date.isAfter(_dateRange.start.subtract(const Duration(days: 1))) && date.isBefore(_dateRange.end.add(const Duration(days: 1)));
      }).toList();

      int sold = 0;
      int received = 0;
      int adjustments = 0;

      for (final m in periodMovements) {
        final type = (m['type'] as String? ?? '').toLowerCase();
        final qty = (m['quantity'] as num? ?? 0).toInt();
        if (type == 'sale' || type == 'sold') {
          sold += qty;
        } else if (type == 'restock' || type == 'received' || type == 'purchase') {
          received += qty;
        } else if (type == 'adjustment' || type == 'return') {
          adjustments += qty;
        }
      }

      final opening = currentStock + sold - received - adjustments;
      final remaining = opening - sold + received + adjustments;

      categoriesMap.putIfAbsent(category, () => {
        'name': category,
        'subcategories': <String, Map<String, dynamic>>{},
        'opening': 0,
        'sold': 0,
        'received': 0,
        'remaining': 0,
      });

      final cat = categoriesMap[category]!;
      final subs = cat['subcategories'] as Map<String, Map<String, dynamic>>;

      subs.putIfAbsent(subCategory, () => {
        'name': subCategory,
        'variations': <Map<String, dynamic>>[],
        'opening': 0,
        'sold': 0,
        'received': 0,
        'remaining': 0,
      });

      final sub = subs[subCategory]!;
      final variations = sub['variations'] as List<Map<String, dynamic>>;

      variations.add({
        'productId': productId,
        'sku': sku,
        'size': size,
        'color': color,
        'opening': opening,
        'sold': sold,
        'received': received,
        'adjustments': adjustments,
        'remaining': remaining,
      });

      sub['opening'] = (sub['opening'] as int) + opening;
      sub['sold'] = (sub['sold'] as int) + sold;
      sub['received'] = (sub['received'] as int) + received;
      sub['remaining'] = (sub['remaining'] as int) + remaining;

      cat['opening'] = (cat['opening'] as int) + opening;
      cat['sold'] = (cat['sold'] as int) + sold;
      cat['received'] = (cat['received'] as int) + received;
      cat['remaining'] = (cat['remaining'] as int) + remaining;
    }

    return categoriesMap.values.map((cat) {
      final subs = cat['subcategories'] as Map<String, Map<String, dynamic>>;
      return {
        'name': cat['name'],
        'opening': cat['opening'],
        'sold': cat['sold'],
        'received': cat['received'],
        'remaining': cat['remaining'],
        'subcategories': subs.values.toList(),
      };
    }).toList();
  }
}

class _CategoryCard extends StatefulWidget {
  const _CategoryCard({required this.category});
  final Map<String, dynamic> category;

  @override
  State<_CategoryCard> createState() => _CategoryCardState();
}

class _CategoryCardState extends State<_CategoryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final cat = widget.category;
    final name = cat['name'] as String;
    final opening = cat['opening'] as int;
    final sold = cat['sold'] as int;
    final received = cat['received'] as int;
    final remaining = cat['remaining'] as int;
    final subcategories = cat['subcategories'] as List;

    return Container(
        margin: const EdgeInsets.only(bottom: 12),
        child: ShopCard(
          child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Icon(_expanded ? Icons.expand_less : Icons.expand_more, color: ShopColors.muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, style: const TextStyle(color: ShopColors.text, fontSize: 16, fontWeight: FontWeight.w800)),
                        const SizedBox(height: 2),
                        Text('Opening: $opening  •  Sold: $sold  •  Received: $received  •  Remaining: $remaining',
                            style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
                      ],
                    ),
                  ),
                  _buildMetricColumn('Opening', opening.toString(), ShopColors.text),
                  const SizedBox(width: 16),
                  _buildMetricColumn('Sold', sold.toString(), ShopColors.red, prefix: '−'),
                  const SizedBox(width: 16),
                  _buildMetricColumn('Received', received.toString(), ShopColors.green, prefix: '+'),
                  const SizedBox(width: 16),
                  _buildMetricColumn('Remaining', remaining.toString(), ShopColors.primary),
                ],
              ),
            ),
          ),
          if (_expanded) ...[
            const Divider(height: 1, color: ShopColors.pale),
            const SizedBox(height: 8),
            ...subcategories.map((sub) => _SubcategoryCard(subcategory: sub)).toList(),
          ],
        ],
      ),
    ),
  );
  }

  Widget _buildMetricColumn(String label, String value, Color color, {String prefix = ''}) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(label, style: const TextStyle(color: ShopColors.muted, fontSize: 9, fontWeight: FontWeight.w700)),
      Text('$prefix$value', style: TextStyle(color: color, fontSize: 13, fontWeight: FontWeight.w800)),
    ],
  );
}

class _SubcategoryCard extends StatefulWidget {
  const _SubcategoryCard({required this.subcategory});
  final Map<String, dynamic> subcategory;

  @override
  State<_SubcategoryCard> createState() => _SubcategoryCardState();
}

class _SubcategoryCardState extends State<_SubcategoryCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final sub = widget.subcategory;
    final name = sub['name'] as String;
    final opening = sub['opening'] as int;
    final sold = sub['sold'] as int;
    final received = sub['received'] as int;
    final remaining = sub['remaining'] as int;
    final variations = sub['variations'] as List;

    return Column(
      children: [
        InkWell(
          onTap: () => setState(() => _expanded = !_expanded),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            child: Row(
              children: [
                Icon(_expanded ? Icons.expand_less : Icons.expand_more, color: ShopColors.muted, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: const TextStyle(color: ShopColors.text, fontSize: 14, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text('Opening: $opening  •  Sold: $sold  •  Received: $received  •  Remaining: $remaining',
                          style: const TextStyle(color: ShopColors.muted, fontSize: 10)),
                    ],
                  ),
                ),
                _buildMetricColumn('Opening', opening.toString(), ShopColors.text),
                const SizedBox(width: 12),
                _buildMetricColumn('Sold', sold.toString(), ShopColors.red, prefix: '−'),
                const SizedBox(width: 12),
                _buildMetricColumn('Received', received.toString(), ShopColors.green, prefix: '+'),
                const SizedBox(width: 12),
                _buildMetricColumn('Remaining', remaining.toString(), ShopColors.primary),
              ],
            ),
          ),
        ),
        if (_expanded) ...[
          const SizedBox(height: 6),
          _VariationsTable(variations: variations),
        ],
      ],
    );
  }

  Widget _buildMetricColumn(String label, String value, Color color, {String prefix = ''}) => Column(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(label, style: const TextStyle(color: ShopColors.muted, fontSize: 8, fontWeight: FontWeight.w700)),
      Text('$prefix$value', style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w800)),
    ],
  );
}

class _VariationsTable extends StatelessWidget {
  const _VariationsTable({required this.variations});
  final List variations;

  @override
  Widget build(BuildContext context) {
    if (variations.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(child: Text('No variations', style: TextStyle(color: ShopColors.muted, fontSize: 11))),
      );
    }

    int totalOpening = 0, totalSold = 0, totalReceived = 0, totalRemaining = 0;
    for (final v in variations) {
      totalOpening += v['opening'] as int;
      totalSold += v['sold'] as int;
      totalReceived += v['received'] as int;
      totalRemaining += v['remaining'] as int;
    }

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowColor: WidgetStateProperty.all(ShopColors.pale),
            columnSpacing: 16,
            dataRowMinHeight: 36,
            dataRowMaxHeight: 44,
            columns: const [
              DataColumn(label: Text('Variation', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ShopColors.muted))),
              DataColumn(label: Text('SKU', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ShopColors.muted)), numeric: false),
              DataColumn(label: Text('Opening', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ShopColors.muted)), numeric: true),
              DataColumn(label: Text('Sold', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ShopColors.muted)), numeric: true),
              DataColumn(label: Text('Received', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ShopColors.muted)), numeric: true),
              DataColumn(label: Text('Remaining', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ShopColors.muted)), numeric: true),
            ],
            rows: variations.map((v) {
              final size = (v['size'] as String? ?? '').trim();
              final color = (v['color'] as String? ?? '').trim();
              final variationLabel = [size, color].where((s) => s.isNotEmpty).join(' / ');
              final opening = v['opening'] as int;
              final sold = v['sold'] as int;
              final received = v['received'] as int;
              final remaining = v['remaining'] as int;

              return DataRow(
                cells: [
                  DataCell(Text(variationLabel.isEmpty ? 'Default' : variationLabel, style: const TextStyle(fontSize: 11, color: ShopColors.text))),
                  DataCell(Text(v['sku'] as String? ?? '—', style: const TextStyle(fontSize: 10, color: ShopColors.muted))),
                  DataCell(Text('$opening', style: const TextStyle(fontSize: 11, color: ShopColors.text, fontWeight: FontWeight.w700))),
                  DataCell(Text('−$sold', style: const TextStyle(fontSize: 11, color: ShopColors.red, fontWeight: FontWeight.w700))),
                  DataCell(Text('+$received', style: const TextStyle(fontSize: 11, color: ShopColors.green, fontWeight: FontWeight.w700))),
                  DataCell(Text('$remaining', style: const TextStyle(fontSize: 11, color: ShopColors.primary, fontWeight: FontWeight.w800))),
                ],
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: ShopColors.pale, borderRadius: BorderRadius.circular(8)),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text('TOTAL', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ShopColors.text)),
              const SizedBox(width: 24),
              Text('$totalOpening', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: ShopColors.text)),
              const SizedBox(width: 24),
              Text('−$totalSold', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: ShopColors.red)),
              const SizedBox(width: 24),
              Text('+$totalReceived', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: ShopColors.green)),
              const SizedBox(width: 24),
              Text('$totalRemaining', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: ShopColors.primary)),
            ],
          ),
        ),
      ],
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric(this.label, this.value, this.icon, this.color);
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(color: color.withValues(alpha: .12), shape: BoxShape.circle),
        child: Icon(icon, color: color, size: 18),
      ),
      const SizedBox(height: 6),
      Text(value, style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w800)),
      Text(label, style: const TextStyle(color: ShopColors.muted, fontSize: 9, fontWeight: FontWeight.w600), textAlign: TextAlign.center),
    ],
  );
}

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
          Text(message, textAlign: TextAlign.center, style: const TextStyle(color: ShopColors.text, fontSize: 13)),
          if (onRetry != null) ...[
            const SizedBox(height: 8),
            TextButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ],
      ),
    ),
  );
}