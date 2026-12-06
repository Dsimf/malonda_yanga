import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../services/api_client.dart';
import '../widgets/shop_ui.dart';
import '../widgets/shop_dialogs.dart';
import 'inventory_page.dart' show routeObserver;

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, this.embedded = false});

  /// When true the page renders only its scrollable content (no header,
  /// bottom navigation or mode switcher) so it can be hosted inside the
  /// [ReportsHub] fluid switcher.
  final bool embedded;

  /// Notify any mounted ReportsPage that report data may have changed.
  static void notifyRefresh() => _ReportsPageState.notifyRefresh();

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> with RouteAware {
  String _period = 'Daily';
  String _selectedCategory = 'All Categories';
  DateTimeRange _dateRange = DateTimeRange(
    start: DateUtils.dateOnly(DateTime.now()),
    end: DateTime.now(),
  );
  Map<String, dynamic>? _report;
  String? _errorMessage;
  bool _loading = true;

  /// Real categories from the shop's sold products, not a hardcoded list.
  List<String> get _categories => [
    'All Categories',
    for (final product in _topProducts)
      if ((product['category'] as String? ?? '').trim().isNotEmpty)
        (product['category'] as String).trim(),
  ].toSet().toList();

  /// Callback registered by a mounted ReportsPage so that a sale completion
  /// elsewhere in the app can trigger a refresh of the report data.
  static VoidCallback? _onRefresh;

  /// Register a callback to refresh this page's report data.
  /// Returns an unregister function.
  static VoidCallback registerRefresh(VoidCallback callback) {
    _onRefresh = callback;
    return () {
      if (_onRefresh == callback) _onRefresh = null;
    };
  }

  /// Notify any mounted ReportsPage that report data may have changed.
  static void notifyRefresh() {
    _onRefresh?.call();
  }

  @override
  void initState() {
    super.initState();
    registerRefresh(() => _loadReport());
    _loadReport();
  }

  List<Map<String, dynamic>> get _topProducts {
    final products = _report?['top_products'];
    if (products is! List) return const [];
    return products.cast<Map<String, dynamic>>();
  }

  Map<String, dynamic> get _expenseBreakdown {
    final breakdown = _report?['expense_breakdown'];
    return breakdown is Map<String, dynamic> ? breakdown : const {};
  }

  Map<String, dynamic> get _paymentTotals {
    final totals = _report?['payment_totals'];
    return totals is Map<String, dynamic> ? totals : const {};
  }

  List<(String, int)> get _dailySales {
    final daily = _report?['daily_totals'];
    if (daily is! List) return const [];
    return daily.whereType<Map<String, dynamic>>().map((entry) {
      final date = DateTime.parse(entry['date'] as String);
      const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      return (weekdays[date.weekday - 1], (entry['total'] as num).round());
    }).toList();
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

  /// Called when this page is revealed again after a route is popped off it
  /// (e.g. user returns from the sale-success page).
  @override
  void didPopNext() => _loadReport();

  Future<void> _loadReport() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      final report = await ApiClient.reports(
        start: _dateRange.start,
        end: _dateRange.end,
      );
      if (mounted) {
        setState(() {
          _report = report;
          _loading = false;
        });
      }
    } on ApiException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          _loading = false;
        });
      }
    }
  }

  void _onSaleDeleted(String saleId) {
    final report = _report;
    if (report != null && report['sales'] is List) {
      setState(() {
        _report = {
          ...report,
          'sales': (report['sales'] as List)
              .where((sale) => sale is! Map || sale['id']?.toString() != saleId)
              .toList(),
        };
      });
    }
    _loadReport();
  }

  void _selectPeriod(String period) {
    // Employees only see the daily sales view.
    if (ApiClient.role == 'employee') period = 'Daily';
    final today = DateUtils.dateOnly(DateTime.now());
    setState(() {
      _period = period;
      switch (period) {
        case 'Daily':
          _dateRange = DateTimeRange(start: today, end: today);
        case 'Weekly':
          _dateRange = DateTimeRange(
            start: today.subtract(const Duration(days: 6)),
            end: today,
          );
        case 'Monthly':
          _dateRange = DateTimeRange(
            start: DateTime(today.year, today.month),
            end: today,
          );
        case 'Yearly':
          _dateRange = DateTimeRange(start: DateTime(today.year), end: today);
        case 'Custom':
          break;
      }
    });
    _loadReport();
  }

  Future<void> _selectDateRange() async {
    final selected = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _dateRange,
      helpText: 'Select report date range',
    );
    if (selected != null && mounted) {
      setState(() {
        _dateRange = selected;
        _period = 'Custom';
      });
      _loadReport();
    }
  }

  void _selectPreset(String preset) {
    final today = DateUtils.dateOnly(DateTime.now());
    setState(() {
      _period = 'Custom';
      switch (preset) {
        case 'Last 7 Days':
          _dateRange = DateTimeRange(
            start: today.subtract(const Duration(days: 6)),
            end: today,
          );
        case 'Last 30 Days':
          _dateRange = DateTimeRange(
            start: today.subtract(const Duration(days: 29)),
            end: today,
          );
        case 'This Month':
          _dateRange = DateTimeRange(
            start: DateTime(today.year, today.month),
            end: today,
          );
        default:
          break;
      }
    });
    _loadReport();
  }

  void _resetDateRange() {
    final today = DateUtils.dateOnly(DateTime.now());
    setState(() {
      _period = 'Custom';
      _dateRange = DateTimeRange(
        start: today.subtract(const Duration(days: 13)),
        end: today,
      );
    });
    _loadReport();
  }

  Future<void> _exportReport() async {
    final report = _report;
    if (report == null) {
      showShopMessage(context, 'Load a report before exporting.');
      return;
    }
    final rows = <List<Object?>>[
      ['Malonda Yanga sales report'],
      ['From', _dateRange.start.toIso8601String().substring(0, 10)],
      ['To', _dateRange.end.toIso8601String().substring(0, 10)],
      [],
      ['Metric', 'Value'],
      ['Total sales', report['total_sales']],
      ['Total cost (cost of goods sold)', report['total_cost']],
      ['Gross profit', report['gross_profit']],
      for (final entry in _expenseBreakdown.entries)
        ['Expense - ${entry.key}', entry.value],
      ['Total operating expenses', report['total_expenses']],
      ['Net profit', report['net_profit']],
      ['Number of sales', report['sale_count']],
      [],
      ['Payment method', 'Total'],
      for (final entry in _paymentTotals.entries) [entry.key, entry.value],
      [],
      ['Product', 'Category', 'Quantity sold', 'Revenue'],
      for (final product in _topProducts)
        [
          product['name'],
          product['category'],
          product['quantity'],
          product['revenue'],
        ],
    ];
    final csv = rows.map((row) => row.map(_csvCell).join(',')).join('\r\n');
    final filename =
        'sales-report-${_dateRange.start.toIso8601String().substring(0, 10)}-'
        '${_dateRange.end.toIso8601String().substring(0, 10)}.csv';
    try {
      await SharePlus.instance.share(
        ShareParams(
          title: 'Export sales report',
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
    if (widget.embedded) return _buildBody();
    return Scaffold(
      backgroundColor: ShopColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            _ReportsHeader(role: ApiClient.role),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
      bottomNavigationBar: _ReportsBottomNavigation(role: ApiClient.role),
    );
  }

  Widget _buildBody() => ListView(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
    children: [
      if (!widget.embedded) ...[
        const _ReportsModeSwitcher(),
        const SizedBox(height: 10),
      ],
      _PeriodSelector(
        selected: _period,
        onSelected: _selectPeriod,
        role: ApiClient.role,
      ),
      if (_period == 'Custom') ...[
        const SizedBox(height: 8),
        _CustomDateRangeCard(
          dateRange: _dateRange,
          onSelectRange: _selectDateRange,
          onPresetSelected: _selectPreset,
          onReset: _resetDateRange,
        ),
      ],
      const SizedBox(height: 10),
      if (_errorMessage != null)
        Text(
          'Could not load reports: $_errorMessage',
          style: const TextStyle(color: ShopColors.red, fontSize: 12),
        ),
      if (_loading) const LinearProgressIndicator(),
      _SummaryCard(
        period: _period,
        report: _report ?? const {},
        role: ApiClient.role,
      ),
      const SizedBox(height: 11),
      _ProfitLossCard(report: _report ?? const {}),
      const SizedBox(height: 11),

      _SalesChartCard(days: _dailySales),
      const SizedBox(height: 11),
      _SalesLogCard(
        sales: _report?['sales'] is List
            ? (_report!['sales'] as List)
                  .whereType<Map<String, dynamic>>()
                  .toList()
            : const <Map<String, dynamic>>[],
        onDeleted: _loadReport,
        onSaleDeleted: _onSaleDeleted,
      ),
      const SizedBox(height: 11),
      _ProductsSoldCard(
        selectedCategory: _selectedCategory,
        categories: _categories,
        reportProducts: _topProducts,
        onCategorySelected: (category) =>
            setState(() => _selectedCategory = category),
        onViewInventory: () => Navigator.pushNamed(context, '/inventory'),
      ),
      const SizedBox(height: 11),
      _PaymentDistributionCard(totals: _paymentTotals),
      const SizedBox(height: 14),
      if (ApiClient.role != 'employee') ...[
        SizedBox(
          height: 53,
          child: FilledButton.icon(
            onPressed: _exportReport,
            icon: const Icon(Icons.download_rounded, size: 20),
            label: const Text(
              'Export Report (CSV / Excel)',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: ShopColors.orange,
              foregroundColor: Colors.white,
              elevation: 3,
              shadowColor: ShopColors.orange.withValues(alpha: .25),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
              ),
            ),
          ),
        ),
        const SizedBox(height: 7),
        const Center(
          child: Text(
            'Exported CSV files open in spreadsheet apps.',
            style: TextStyle(color: ShopColors.muted, fontSize: 10),
          ),
        ),
      ],
    ],
  );
}

class _ReportsModeSwitcher extends StatelessWidget {
  const _ReportsModeSwitcher();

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
          child: _modeButton(
            icon: Icons.point_of_sale_outlined,
            label: 'Sales Reports',
            selected: true,
            onTap: () {},
          ),
        ),
        Expanded(
          child: _modeButton(
            icon: Icons.inventory_2_outlined,
            label: 'Inventory Reports',
            selected: false,
            onTap: () => Navigator.pushNamed(context, '/inventory/reports'),
          ),
        ),
      ],
    ),
  );

  Widget _modeButton({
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
          Icon(
            icon,
            size: 17,
            color: selected ? Colors.white : ShopColors.muted,
          ),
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
}

class _ReportsHeader extends StatelessWidget {
  const _ReportsHeader({this.role});

  final String? role;

  @override
  Widget build(BuildContext context) => Container(
    height: 67,
    padding: const EdgeInsets.symmetric(horizontal: 16),
    decoration: const BoxDecoration(
      color: ShopColors.primary,
      boxShadow: [
        BoxShadow(
          color: Color(0x0A192033),
          blurRadius: 8,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: Row(
      children: [
        const Expanded(
          child: ShopHeaderBrand(
            title: 'Reports',
            logoSize: 36,
            nameStyle: TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: .4,
            ),
            titleStyle: TextStyle(
              color: Colors.white,
              fontSize: 17,
              height: 1.15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (role != 'employee')
          _HeaderAction(
            icon: Icons.search_rounded,
            onPressed: () => Navigator.pushNamed(context, '/inventory'),
          ),
        _HeaderAction(
          icon: Icons.shopping_bag_outlined,
          onPressed: () => Navigator.pushNamed(context, '/sales'),
        ),
        const SizedBox(width: 4),
        if (role != 'employee')
          CircleAvatar(
            radius: 17,
            backgroundColor: ShopColors.primary,
            child: IconButton(
              padding: EdgeInsets.zero,
              onPressed: () => Navigator.pushNamed(context, '/settings'),
              icon: const Icon(
                Icons.person_outline_rounded,
                color: Colors.white,
                size: 19,
              ),
            ),
          ),
      ],
    ),
  );
}

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    visualDensity: VisualDensity.compact,
    icon: Icon(icon, color: Colors.white, size: 21),
  );
}

class _PeriodSelector extends StatelessWidget {
  const _PeriodSelector({
    required this.selected,
    required this.onSelected,
    this.role,
  });

  final String selected;
  final ValueChanged<String> onSelected;
  final String? role;

  @override
  Widget build(BuildContext context) => Container(
    height: 39,
    padding: const EdgeInsets.all(3),
    decoration: BoxDecoration(
      color: ShopColors.pale,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Row(
      children:
          (role == 'employee'
                  ? ['Daily']
                  : ['Daily', 'Weekly', 'Monthly', 'Yearly', 'Custom'])
              .map((period) {
                final isSelected = selected == period;
                return Expanded(
                  child: GestureDetector(
                    key: Key('reportPeriod$period'),
                    onTap: () => onSelected(period),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? ShopColors.primary
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(22),
                        boxShadow: isSelected
                            ? const [
                                BoxShadow(
                                  color: Color(0x1A002E7B),
                                  blurRadius: 4,
                                  offset: Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (period == 'Custom') ...[
                                Icon(
                                  Icons.calendar_today_rounded,
                                  size: 12,
                                  color: isSelected
                                      ? Colors.white
                                      : ShopColors.text,
                                ),
                                const SizedBox(width: 2),
                              ],
                              Text(
                                period,
                                style: TextStyle(
                                  color: isSelected
                                      ? Colors.white
                                      : ShopColors.text,
                                  fontSize: 10,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              })
              .toList(),
    ),
  );
}

class _CustomDateRangeCard extends StatelessWidget {
  const _CustomDateRangeCard({
    required this.dateRange,
    required this.onSelectRange,
    required this.onPresetSelected,
    required this.onReset,
  });

  final DateTimeRange dateRange;
  final VoidCallback onSelectRange;
  final ValueChanged<String> onPresetSelected;
  final VoidCallback onReset;

  String _formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${date.day.toString().padLeft(2, '0')} ${months[date.month - 1]} ${date.year}';
  }

  @override
  Widget build(BuildContext context) => _ReportCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(
              Icons.date_range_rounded,
              color: ShopColors.primary,
              size: 18,
            ),
            const SizedBox(width: 7),
            const Expanded(
              child: Text(
                'Active Filter Range',
                style: TextStyle(
                  color: ShopColors.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton.icon(
              key: const Key('reportResetDateRange'),
              onPressed: onReset,
              icon: const Icon(Icons.restart_alt_rounded, size: 15),
              label: const Text('Reset'),
              style: TextButton.styleFrom(
                foregroundColor: ShopColors.muted,
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
            ),
          ],
        ),
        InkWell(
          key: const Key('reportSelectDateRange'),
          onTap: onSelectRange,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_month_rounded,
                  color: ShopColors.primary,
                  size: 17,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '${_formatDate(dateRange.start)} – ${_formatDate(dateRange.end)}',
                    key: const Key('reportActiveDateRange'),
                    style: const TextStyle(
                      color: ShopColors.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Icon(
                  Icons.edit_calendar_rounded,
                  color: ShopColors.muted,
                  size: 17,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final preset in [
              'Last 7 Days',
              'Last 30 Days',
              'This Month',
              'Custom Range',
            ])
              ActionChip(
                key: Key('reportPreset$preset'),
                label: Text(preset),
                onPressed: preset == 'Custom Range'
                    ? onSelectRange
                    : () => onPresetSelected(preset),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                labelStyle: const TextStyle(
                  color: ShopColors.muted,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
                backgroundColor: ShopColors.pale,
                side: BorderSide.none,
              ),
          ],
        ),
      ],
    ),
  );
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.period, required this.report, this.role});

  final String period;
  final Map<String, dynamic> report;
  final String? role;

  String get _title => switch (period) {
    'Daily' => 'Today’s Summary',
    'Weekly' => 'This Week’s Summary',
    'Monthly' => 'This Month’s Summary',
    'Yearly' => 'Annual Summary',
    _ => 'Custom Range Summary',
  };

  @override
  Widget build(BuildContext context) {
    final sales = (report['total_sales'] as num?)?.toDouble() ?? 0;
    final cost = (report['total_cost'] as num?)?.toDouble() ?? 0;
    final discounts = (report['total_discounts'] as num?)?.toDouble() ?? 0;
    final grossProfit =
        (report['gross_profit'] as num?)?.toDouble() ?? (sales - cost);
    final expenses = (report['total_expenses'] as num?)?.toDouble() ?? 0;
    final netProfit =
        (report['net_profit'] as num?)?.toDouble() ?? (grossProfit - expenses);
    final invoices = (report['sale_count'] as num?)?.toInt() ?? 0;
    return _ReportCard(
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _title,
                  style: const TextStyle(
                    color: ShopColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF0F3),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.circle, color: Color(0xFF45D9A2), size: 7),
                    SizedBox(width: 4),
                    Text(
                      'Live Sync',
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
          _SummaryMetric(
            icon: Icons.shopping_cart_outlined,
            iconColor: ShopColors.primary,
            iconBackground: ShopColors.paleBlue,
            label: 'Total Sales (Revenue)',
            detail: '$invoices Invoices',
            value: 'K${sales.toStringAsFixed(0)}',
            note: 'For selected period',
            valueColor: ShopColors.primary,
            noteColor: ShopColors.green,
          ),
          if (role != 'employee') ...[
            const SizedBox(height: 8),
            _SummaryMetric(
              icon: Icons.local_offer_outlined,
              iconColor: const Color(0xFFB63F00),
              iconBackground: const Color(0xFFFFECD9),
              label: 'Total Discounts',
              detail: 'Amounts given as discounts',
              value: 'K${discounts.toStringAsFixed(0)}',
              note: 'For selected period',
              valueColor: ShopColors.text,
              noteColor: ShopColors.text,
            ),
            const SizedBox(height: 8),
            _SummaryMetric(
              icon: Icons.inventory_2_outlined,
              iconColor: const Color(0xFFB63F00),
              iconBackground: const Color(0xFFFFDBCC),
              label: 'Cost of Goods Sold',
              detail: 'Product purchase cost',
              value: 'K${cost.toStringAsFixed(0)}',
              note: 'For selected period',
              valueColor: ShopColors.text,
              noteColor: ShopColors.text,
            ),
            const SizedBox(height: 8),
            _SummaryMetric(
              icon: Icons.trending_up_rounded,
              iconColor: ShopColors.green,
              iconBackground: const Color(0xFF6FFBBE),
              label: 'Gross Profit',
              detail: 'Revenue minus cost of goods',
              value: 'K${grossProfit.toStringAsFixed(0)}',
              note: 'For selected period',
              valueColor: ShopColors.green,
              noteColor: ShopColors.green,
            ),
            const SizedBox(height: 8),
            _SummaryMetric(
              icon: Icons.account_balance_outlined,
              iconColor: const Color(0xFF7C4DFF),
              iconBackground: const Color(0xFFEDE7FF),
              label: 'Net Profit',
              detail: 'Gross profit minus expenses',
              value: 'K${netProfit.toStringAsFixed(0)}',
              note: 'After operating expenses',
              valueColor: const Color(0xFF7C4DFF),
              noteColor: const Color(0xFF7C4DFF),
            ),
          ],
        ],
      ),
    );
  }
}

class _ProfitLossCard extends StatelessWidget {
  const _ProfitLossCard({required this.report});

  final Map<String, dynamic> report;

  @override
  Widget build(BuildContext context) {
    final sales = (report['total_sales'] as num?)?.toDouble() ?? 0;
    final cost = (report['total_cost'] as num?)?.toDouble() ?? 0;
    final expenses = (report['total_expenses'] as num?)?.toDouble() ?? 0;
    final grossProfit = sales - cost;
    final netProfit =
        (report['net_profit'] as num?)?.toDouble() ?? grossProfit - expenses;
    final grossMargin = sales > 0 ? grossProfit / sales * 100 : 0.0;
    final netMargin = sales > 0 ? netProfit / sales * 100 : 0.0;
    final invoiceCount = (report['sale_count'] as num?)?.toInt() ?? 0;

    return _ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Financial Summary',
                  style: TextStyle(
                    color: ShopColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'Profit & Loss (Income Statement)',
                style: const TextStyle(color: ShopColors.muted, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Step 1: Gross Profit
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE0E3E9)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.calculate_rounded,
                      color: ShopColors.primary,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'STEP 1: GROSS PROFIT',
                      style: TextStyle(
                        color: ShopColors.primary,
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                      ),
                    ),
                    const Spacer(),
                    const Text(
                      'Revenue − COGS',
                      style: TextStyle(color: ShopColors.muted, fontSize: 9),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          children: [
                            const Text(
                              'Sales Revenue',
                              style: TextStyle(
                                color: ShopColors.muted,
                                fontSize: 9,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'K${sales.toStringAsFixed(0)}',
                              style: const TextStyle(
                                color: ShopColors.primary,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              '$invoiceCount Invoices',
                              style: const TextStyle(
                                color: ShopColors.green,
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        '−',
                        style: TextStyle(
                          color: ShopColors.muted,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(7),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Column(
                          children: [
                            const Text(
                              'COGS (Cost)',
                              style: TextStyle(
                                color: ShopColors.muted,
                                fontSize: 9,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'K${cost.toStringAsFixed(0)}',
                              style: const TextStyle(
                                color: ShopColors.red,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Text(
                              'Direct Items',
                              style: TextStyle(
                                color: ShopColors.muted,
                                fontSize: 9,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Row(
                  children: [
                    const Text(
                      '  =  Gross Profit',
                      style: TextStyle(
                        color: ShopColors.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      'K${grossProfit.toStringAsFixed(0)}',
                      style: const TextStyle(
                        color: ShopColors.primary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: ShopColors.paleBlue,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '${grossMargin.toStringAsFixed(1)}%',
                        style: const TextStyle(
                          color: ShopColors.primary,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          // Step 2: Operating Expenses
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE0E3E9)),
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFDBCC),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.receipt_long_rounded,
                    color: ShopColors.orange,
                    size: 18,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'OPERATING EXPENSES (OPEX)',
                        style: TextStyle(
                          color: ShopColors.muted,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        '-K${expenses.toStringAsFixed(0)}',
                        key: Key('reportValExpenses'),
                        style: TextStyle(
                          color: ShopColors.red,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () => Navigator.pushNamed(context, '/expenses'),
                  icon: const Text(
                    'Manage Expenses',
                    style: TextStyle(
                      color: ShopColors.primary,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  label: const Icon(
                    Icons.arrow_forward_rounded,
                    color: ShopColors.primary,
                    size: 14,
                  ),
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: ShopColors.primary,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 5,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: const BorderSide(color: Color(0xFFE0E3E9)),
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 9),
          // Final Net Profit tile
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF6FFBBE).withValues(alpha: .4),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFF6FFBBE)),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: ShopColors.green,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(
                    Icons.trending_up_rounded,
                    color: Colors.white,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Net Profit',
                            style: TextStyle(
                              color: ShopColors.text,
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF6FFBBE),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: const Text(
                              'Safe Target',
                              style: TextStyle(
                                color: ShopColors.green,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'Gross Profit (K${grossProfit.toStringAsFixed(0)}) − OPEX (K${expenses.toStringAsFixed(0)})',
                        style: const TextStyle(
                          color: ShopColors.muted,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      'K${netProfit.toStringAsFixed(0)}',
                      key: const Key('reportValNetProfit'),
                      style: TextStyle(
                        color: netProfit >= 0
                            ? ShopColors.green
                            : ShopColors.red,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      'Margin: ${netMargin.toStringAsFixed(1)}%',
                      style: const TextStyle(
                        color: ShopColors.green,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.label,
    required this.detail,
    required this.value,
    required this.note,
    required this.valueColor,
    required this.noteColor,
  });

  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final String label;
  final String detail;
  final String value;
  final String note;
  final Color valueColor;
  final Color noteColor;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: ShopColors.pale,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        Container(
          width: 39,
          height: 39,
          decoration: BoxDecoration(
            color: iconBackground,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: iconColor, size: 22),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(color: ShopColors.muted, fontSize: 10),
              ),
              Text(
                detail,
                style: const TextStyle(
                  color: ShopColors.text,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              value,
              style: TextStyle(
                color: valueColor,
                fontSize: 18,
                height: 1,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              note,
              style: TextStyle(
                color: noteColor,
                fontSize: 9,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _SalesLogCard extends StatefulWidget {
  const _SalesLogCard({
    required this.sales,
    required this.onDeleted,
    required this.onSaleDeleted,
  });

  final List<Map<String, dynamic>> sales;
  final VoidCallback onDeleted;
  final ValueChanged<String> onSaleDeleted;

  @override
  State<_SalesLogCard> createState() => _SalesLogCardState();
}

class _SalesLogCardState extends State<_SalesLogCard> {
  bool _deleting = false;
  String? _openingReturnSaleId;

  Future<void> _deleteSale(Map<String, dynamic> sale) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete sale?'),
        content: Text(
          'This removes the K${(sale['total'] as num?)?.toStringAsFixed(2) ?? '0'} '
          'record permanently. Sold stock will be returned to inventory.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: ShopColors.red),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      final saleId = sale['id'] as String;
      await ApiClient.deleteSale(saleId);
      if (!mounted) return;
      showShopMessage(context, 'Sale deleted.');
      widget.onSaleDeleted(saleId);
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _openReturnWorkflow(Map<String, dynamic> sale) async {
    // Only allow returns for completed sales (not layby with balance)
    final paymentMethod = sale['payment_method'] as String?;
    final laybyBalance = (sale['layby_balance'] as num?)?.toDouble() ?? 0;
    if (paymentMethod == 'Layby' && laybyBalance > 0) {
      showShopMessage(context, 'Cannot return items from an unpaid layby.');
      return;
    }

    setState(() => _openingReturnSaleId = sale['id'] as String);
    try {
      final eligibility = await ApiClient.getReturnEligibility(
        sale['id'] as String,
      );
      if (!mounted) return;

      // Check if there are any eligible items
      final items =
          (eligibility['items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      final hasEligible = items.any(
        (item) => (item['eligible_quantity'] as int? ?? 0) > 0,
      );

      if (!hasEligible) {
        showShopMessage(
          context,
          'All items from this sale have already been returned.',
        );
        return;
      }

      _showReturnDialog(sale, eligibility);
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _openingReturnSaleId = null);
    }
  }

  void _showSaleDetails(Map<String, dynamic> sale) {
    final items =
        (sale['items'] as List<dynamic>?)
            ?.whereType<Map<String, dynamic>>()
            .toList() ??
        const <Map<String, dynamic>>[];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.receipt_long_rounded,
                  color: ShopColors.primary,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Sale Details',
                    style: TextStyle(
                      color: ShopColors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  icon: const Icon(
                    Icons.close_rounded,
                    color: ShopColors.muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _DetailRow(label: 'Reference', value: sale['id']?.toString() ?? ''),
            _DetailRow(
              label: 'Date',
              value: sale['sold_at']?.toString().substring(0, 16) ?? '',
            ),
            _DetailRow(label: 'Payment', value: sale['payment_method'] ?? ''),
            _DetailRow(label: 'Type', value: sale['sale_type'] ?? 'Walk-in'),
            _DetailRow(
              label: 'Customer',
              value: sale['customer_name']?.isNotEmpty == true
                  ? sale['customer_name']
                  : 'Walk-in Customer',
            ),
            if (sale['customer_phone']?.isNotEmpty == true)
              _DetailRow(label: 'Phone', value: sale['customer_phone']),
            _DetailRow(
              label: 'Total',
              value: 'K${(sale['total'] as num?)?.toStringAsFixed(2) ?? '0'}',
            ),
            const SizedBox(height: 12),
            const Text(
              'Items',
              style: TextStyle(
                color: ShopColors.text,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.3,
              ),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: items.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, index) {
                  final item = items[index];
                  final categoryName = '${item['category'] ?? ''}'.trim();
                  final subCategoryName = '${item['sub_category'] ?? ''}'
                      .trim();
                  final categoryLine = subCategoryName.isEmpty
                      ? categoryName
                      : '$categoryName › $subCategoryName';
                  final quantity = (item['quantity'] as num?)?.toInt() ?? 0;
                  final name = '${item['product_name'] ?? ''}'.trim();
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (categoryLine.isNotEmpty)
                          Text(
                            categoryLine,
                            style: const TextStyle(
                              color: ShopColors.muted,
                              fontSize: 10,
                            ),
                          ),
                        Text(
                          name.isNotEmpty ? name : 'Unknown Product',
                          style: const TextStyle(
                            color: ShopColors.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Qty: $quantity  •  Unit: K${(item['unit_price'] as num?)?.toStringAsFixed(2) ?? '0'}',
                          style: const TextStyle(
                            color: ShopColors.primaryContainer,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                style: FilledButton.styleFrom(
                  backgroundColor: ShopColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: const Text('Close'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showReturnDialog(
    Map<String, dynamic> sale,
    Map<String, dynamic> eligibility,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => ReturnWorkflowDialog(
        sale: sale,
        eligibility: eligibility,
        onCompleted: widget.onDeleted,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Sales Log',
            style: TextStyle(
              color: ShopColors.text,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          const Text(
            'Tap the bin to void a mistaken sale',
            style: TextStyle(color: ShopColors.muted, fontSize: 10),
          ),
          const SizedBox(height: 8),
          if (_deleting) const LinearProgressIndicator(),
          if (widget.sales.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(
                child: Text(
                  'No sales recorded in this period.',
                  style: TextStyle(color: ShopColors.muted, fontSize: 11),
                ),
              ),
            ),
          for (final sale in widget.sales)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: ShopColors.pale)),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final items =
                      (sale['items'] as List<dynamic>?)
                          ?.whereType<Map<String, dynamic>>()
                          .toList() ??
                      const <Map<String, dynamic>>[];
                  final customerName = (sale['customer_name'] ?? '')
                      .toString()
                      .trim();
                  String itemLine(Map<String, dynamic> item) {
                    final categoryName = '${item['category'] ?? ''}'.trim();
                    final subCategoryName = '${item['sub_category'] ?? ''}'
                        .trim();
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

                  final saleId = sale['id']?.toString() ?? '';
                  final isOpeningReturn = _openingReturnSaleId == saleId;
                  final leadingIcon = Container(
                    width: 40,
                    height: 40,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      color: ShopColors.orange.withValues(alpha: .1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      (sale['sale_type'] ?? '').toString().toLowerCase() ==
                              'layby'
                          ? Icons.shopping_bag_outlined
                          : Icons.point_of_sale_outlined,
                      color: ShopColors.orange,
                      size: 20,
                    ),
                  );
                  final saleDetails = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${sale['payment_method'] ?? 'Sale'} • '
                        '${sale['sale_type'] ?? 'Walk-in'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ShopColors.text,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        customerName.isEmpty
                            ? 'Walk-in Customer'
                            : customerName,
                        key: Key('saleCustomer$saleId'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ShopColors.text,
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        sale['sold_at']?.toString().substring(0, 16) ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: ShopColors.muted,
                          fontSize: 9,
                        ),
                      ),
                      // What was sold: category › sub category • name • qty.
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
                  );
                  final amount = Text(
                    'K${(sale['total'] as num?)?.toStringAsFixed(2) ?? '0'}',
                    style: const TextStyle(
                      color: ShopColors.text,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  );
                  final viewButton = IconButton(
                    key: Key('viewSale$saleId'),
                    tooltip: 'View sale details',
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: _openingReturnSaleId != null
                        ? null
                        : () => _showSaleDetails(sale),
                    icon: const Icon(
                      Icons.visibility_rounded,
                      color: ShopColors.primary,
                      size: 19,
                    ),
                  );
                  final returnButton = IconButton(
                    key: Key('returnSale$saleId'),
                    tooltip: 'Return / Exchange',
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: _openingReturnSaleId != null
                        ? null
                        : () => _openReturnWorkflow(sale),
                    icon: isOpeningReturn
                        ? const SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.assignment_return_rounded,
                            color: ShopColors.orange,
                            size: 19,
                          ),
                  );
                  final deleteButton = IconButton(
                    key: Key('deleteSale$saleId'),
                    tooltip: 'Delete sale',
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: _deleting ? null : () => _deleteSale(sale),
                    icon: _deleting
                        ? const SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.delete_outline_rounded,
                            color: ShopColors.red,
                            size: 19,
                          ),
                  );
                  if (constraints.maxWidth < 600) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            leadingIcon,
                            Expanded(child: saleDetails),
                          ],
                        ),
                        Row(
                          children: [
                            amount,
                            const Spacer(),
                            viewButton,
                            returnButton,
                            deleteButton,
                          ],
                        ),
                      ],
                    );
                  }
                  // Wide layout: the action buttons must never be squeezed to
                  // zero width (they were rendered but invisible on Windows).
                  // Keep them fixed-size and let the details text shrink.
                  return Row(
                    children: [
                      leadingIcon,
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: saleDetails,
                        ),
                      ),
                      amount,
                      const SizedBox(width: 6),
                      viewButton,
                      returnButton,
                      deleteButton,
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _SalesChartCard extends StatefulWidget {
  const _SalesChartCard({required this.days});

  final List<(String, int)> days;

  @override
  State<_SalesChartCard> createState() => _SalesChartCardState();
}

class _SalesChartCardState extends State<_SalesChartCard> {
  int _selectedDay = 0;

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    if (days.isEmpty) {
      return const _ReportCard(
        child: Center(child: Text('No sales recorded in this period.')),
      );
    }
    final selectedIndex = _selectedDay.clamp(0, days.length - 1);
    final selected = days[selectedIndex];
    return _ReportCard(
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
                      'Sales Chart',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Daily Revenue Flow (ZMW)',
                      style: TextStyle(color: ShopColors.muted, fontSize: 10),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: ShopColors.pale,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.circle, color: ShopColors.primary, size: 8),
                    SizedBox(width: 5),
                    Text(
                      'Target: K1,000',
                      style: TextStyle(
                        color: ShopColors.primary,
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
          SizedBox(
            height: 184,
            child: _SalesChart(
              days: days,
              selectedIndex: selectedIndex,
              onSelected: (index) => setState(() => _selectedDay = index),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              '${selected.$1} Revenue: K${selected.$2}',
              key: const Key('reportChartSelection'),
              style: const TextStyle(
                color: ShopColors.primary,
                fontSize: 10,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SalesChart extends StatelessWidget {
  const _SalesChart({
    required this.days,
    required this.selectedIndex,
    required this.onSelected,
  });

  final List<(String, int)> days;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, _) {
      const top = 14.0;
      const bottom = 168.0;
      final maxValue = days.fold<int>(
        1,
        (maximum, day) => day.$2 > maximum ? day.$2 : maximum,
      );
      double y(double value) =>
          (bottom - value / maxValue * (bottom - top)).clamp(top, bottom);

      return Stack(
        children: [
          for (final value in [maxValue.toDouble(), maxValue / 2, 0.0])
            Positioned(
              left: 39,
              right: 0,
              top: y(value),
              child: const Divider(
                height: 1,
                thickness: 1,
                color: Color(0xFFE0E3E9),
              ),
            ),
          Positioned(
            left: 47,
            right: 4,
            top: 0,
            bottom: 0,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var index = 0; index < days.length; index++)
                  Expanded(
                    child: _ChartDay(
                      label: days[index].$1,
                      value: days[index].$2,
                      maxValue: maxValue,
                      selected: index == selectedIndex,
                      onTap: () => onSelected(index),
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _ChartDay extends StatelessWidget {
  const _ChartDay({
    required this.label,
    required this.value,
    required this.maxValue,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int value;
  final int maxValue;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    behavior: HitTestBehavior.opaque,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          '$value',
          style: TextStyle(
            color: selected ? ShopColors.primary : ShopColors.muted,
            fontSize: 9,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
        const SizedBox(height: 3),
        SizedBox(
          height: 145,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: 22,
              height: 145 * (value / maxValue),
              decoration: BoxDecoration(
                color: ShopColors.primaryContainer,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(5),
                ),
                boxShadow: selected
                    ? const [
                        BoxShadow(
                          color: Color(0x1A002E7B),
                          blurRadius: 4,
                          offset: Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: selected
                  ? const Align(
                      alignment: Alignment.topCenter,
                      child: Padding(
                        padding: EdgeInsets.only(top: 3),
                        child: Icon(
                          Icons.circle,
                          color: ShopColors.orange,
                          size: 7,
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        ),
        SizedBox(
          height: 18,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Text(
              label,
              style: TextStyle(
                color: selected ? ShopColors.primary : ShopColors.text,
                fontSize: 10,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _ProductSale {
  const _ProductSale({
    required this.name,
    required this.category,
    required this.stock,
    required this.quantity,
    required this.revenue,
    required this.performance,
    required this.icon,
    required this.color,
  });

  final String name;
  final String category;
  final int stock;
  final int quantity;
  final String revenue;
  final String performance;
  final IconData icon;
  final Color color;

  factory _ProductSale.fromJson(Map<String, dynamic> json, int rank) {
    final category = (json['category'] as String? ?? '').trim();
    final icon =
        category.toLowerCase().contains('shoe') ||
            category.toLowerCase().contains('footwear')
        ? Icons.directions_run_rounded
        : category.toLowerCase().contains('jean') ||
              category.toLowerCase().contains('trouser')
        ? Icons.straighten_rounded
        : category.toLowerCase().contains('hoodie') ||
              category.toLowerCase().contains('jacket')
        ? Icons.hiking_rounded
        : Icons.checkroom_rounded;
    return _ProductSale(
      name: json['name'] as String,
      category: category.isEmpty ? 'Uncategorized' : category,
      stock: (json['stock'] as num).toInt(),
      quantity: (json['quantity'] as num).toInt(),
      revenue: 'K${(json['revenue'] as num).toStringAsFixed(0)}',
      performance: rank == 1 ? 'Top Seller' : 'Steady',
      icon: icon,
      color: rank == 1 ? ShopColors.green : ShopColors.primary,
    );
  }
}

class _ProductsSoldCard extends StatelessWidget {
  const _ProductsSoldCard({
    required this.selectedCategory,
    required this.categories,
    required this.onCategorySelected,
    required this.onViewInventory,
    required this.reportProducts,
  });

  final String selectedCategory;
  final List<String> categories;
  final ValueChanged<String> onCategorySelected;
  final VoidCallback onViewInventory;
  final List<Map<String, dynamic>> reportProducts;

  @override
  Widget build(BuildContext context) {
    final products = reportProducts
        .asMap()
        .entries
        .map((entry) => _ProductSale.fromJson(entry.value, entry.key + 1))
        .where(
          (product) =>
              selectedCategory == 'All Categories' ||
              product.category == selectedCategory,
        )
        .toList();

    return _ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Products Sold',
                  style: TextStyle(
                    color: ShopColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFDBCC),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.local_fire_department_rounded,
                      color: ShopColors.orange,
                      size: 14,
                    ),
                    SizedBox(width: 3),
                    Text(
                      'Ranked by Sales',
                      style: TextStyle(
                        color: ShopColors.orange,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              key: const Key('reportProductCount'),
              onPressed: onViewInventory,
              style: TextButton.styleFrom(
                foregroundColor: ShopColors.primary,
                padding: const EdgeInsets.symmetric(vertical: 3),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text('Showing ${products.length} items'),
            ),
          ),
          const SizedBox(height: 3),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final category in categories)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      key: Key('reportCategory$category'),
                      label: Text(category),
                      selected: category == selectedCategory,
                      onSelected: (_) => onCategorySelected(category),
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      labelStyle: TextStyle(
                        color: category == selectedCategory
                            ? Colors.white
                            : ShopColors.muted,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                      backgroundColor: ShopColors.pale,
                      selectedColor: ShopColors.primary,
                      side: BorderSide.none,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(
              width: 510,
              child: Column(
                children: [
                  const _ProductTableHeader(),
                  for (var index = 0; index < products.length; index++)
                    _ProductTableRow(rank: index + 1, product: products[index]),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProductTableHeader extends StatelessWidget {
  const _ProductTableHeader();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 5),
    color: ShopColors.pale,
    child: const Row(
      children: [
        SizedBox(width: 30, child: Text('#', textAlign: TextAlign.center)),
        SizedBox(width: 190, child: Text('Product')),
        SizedBox(width: 65, child: Text('Qty Sold', textAlign: TextAlign.end)),
        SizedBox(width: 90, child: Text('Revenue', textAlign: TextAlign.end)),
        SizedBox(
          width: 110,
          child: Text('Performance', textAlign: TextAlign.end),
        ),
      ],
    ),
  );
}

class _ProductTableRow extends StatelessWidget {
  const _ProductTableRow({required this.rank, required this.product});

  final int rank;
  final _ProductSale product;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 55),
    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 5),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: ShopColors.pale)),
    ),
    child: Row(
      children: [
        SizedBox(
          width: 30,
          child: Center(
            child: CircleAvatar(
              radius: 10,
              backgroundColor: rank == 1 ? ShopColors.orange : ShopColors.pale,
              child: Text(
                '$rank',
                style: TextStyle(
                  color: rank == 1 ? Colors.white : ShopColors.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 190,
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: ShopColors.pale,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Icon(product.icon, color: product.color, size: 21),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: ShopColors.text,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      'Stock: ${product.stock} left',
                      style: const TextStyle(
                        color: ShopColors.muted,
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 65,
          child: Text(
            '${product.quantity}',
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 11),
          ),
        ),
        SizedBox(
          width: 90,
          child: Text(
            product.revenue,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: ShopColors.text,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        SizedBox(
          width: 110,
          child: Text(
            product.performance,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: product.color,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class _PaymentDistributionCard extends StatelessWidget {
  const _PaymentDistributionCard({required this.totals});

  final Map<String, dynamic> totals;

  @override
  Widget build(BuildContext context) {
    const methods = [
      ('Cash', ShopColors.primary),
      ('Airtel / MTN', ShopColors.orange),
      ('Card POS', ShopColors.green),
    ];
    final total = totals.values.fold<double>(
      0,
      (sum, value) => sum + (value as num).toDouble(),
    );
    final visibleMethods = methods
        .where((method) => (totals[method.$1] as num? ?? 0) > 0)
        .toList();
    return _ReportCard(
      child: Column(
        children: [
          const Row(
            children: [
              Expanded(
                child: Text(
                  'Payment Distribution',
                  style: TextStyle(
                    color: ShopColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'Lusaka Shop POS',
                style: TextStyle(
                  color: ShopColors.text,
                  fontSize: 9,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: SizedBox(
              height: 10,
              child: Row(
                children: [
                  for (final method in visibleMethods)
                    Expanded(
                      flex: ((totals[method.$1] as num) / total * 100)
                          .round()
                          .clamp(1, 100)
                          .toInt(),
                      child: ColoredBox(color: method.$2),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final method in visibleMethods)
                SizedBox(
                  width: 92,
                  child: _PaymentTile(
                    label: method.$1,
                    percent:
                        '${((totals[method.$1] as num) / total * 100).round()}%',
                    value: 'K${(totals[method.$1] as num).toStringAsFixed(0)}',
                    color: method.$2,
                  ),
                ),
              if (visibleMethods.isEmpty)
                const Text('No completed sales in this period.'),
            ],
          ),
        ],
      ),
    );
  }
}

class _PaymentTile extends StatelessWidget {
  const _PaymentTile({
    required this.label,
    required this.percent,
    required this.value,
    required this.color,
  });

  final String label;
  final String percent;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    decoration: BoxDecoration(
      color: ShopColors.pale,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.circle, color: color, size: 8),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: ShopColors.text,
                  fontSize: 9,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          percent,
          style: const TextStyle(
            color: ShopColors.text,
            fontSize: 15,
            height: 1,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(color: ShopColors.muted, fontSize: 10),
        ),
      ],
    ),
  );
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0A192033),
          blurRadius: 10,
          offset: Offset(0, 3),
        ),
      ],
    ),
    child: child,
  );
}

class _ReportsBottomNavigation extends StatelessWidget {
  const _ReportsBottomNavigation({this.role});

  final String? role;

  @override
  Widget build(BuildContext context) {
    final routes = <_NavInfo>[
      _NavInfo(
        icon: Icons.point_of_sale_outlined,
        label: 'Sales',
        route: '/sales',
      ),
      _NavInfo(
        icon: Icons.bar_chart_rounded,
        label: 'Reports',
        route: '/reports',
      ),
    ];
    if (role != 'employee') {
      routes.insertAll(0, [
        _NavInfo(icon: Icons.home_outlined, label: 'Home', route: '/home'),
        _NavInfo(
          icon: Icons.inventory_2_outlined,
          label: 'Inventory',
          route: '/inventory',
        ),
      ]);
      routes.add(
        _NavInfo(
          icon: Icons.settings_outlined,
          label: 'Settings',
          route: '/settings',
        ),
      );
    }
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Color(0x10192033),
            blurRadius: 12,
            offset: Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 58,
          child: Row(
            children: routes
                .map(
                  (info) => _ReportsNavItem(
                    icon: info.icon,
                    label: info.label,
                    route: info.route,
                    selected: info.route == '/reports',
                  ),
                )
                .toList(),
          ),
        ),
      ),
    );
  }
}

class _NavInfo {
  const _NavInfo({
    required this.icon,
    required this.label,
    required this.route,
  });
  final IconData icon;
  final String label;
  final String route;
}

class _ReportsNavItem extends StatelessWidget {
  const _ReportsNavItem({
    required this.icon,
    required this.label,
    this.route,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final String? route;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = selected ? ShopColors.primary : ShopColors.muted;
    return Expanded(
      child: InkWell(
        onTap: route == null
            ? null
            : () => Navigator.pushNamedAndRemoveUntil(
                context,
                route!,
                (route) => route.isFirst,
              ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(height: 1),
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                color: color,
                fontSize: 9,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Inventory overview shown on the main Reports page. Loads the live product
/// list and summarises stock levels and stock value. Tapping "View inventory"
/// opens the full inventory page.
class _InventorySummaryCard extends StatefulWidget {
  const _InventorySummaryCard();

  @override
  State<_InventorySummaryCard> createState() => _InventorySummaryCardState();
}

class _InventorySummaryCardState extends State<_InventorySummaryCard> {
  List<Map<String, dynamic>> _products = [];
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
      final products = await ApiClient.products();
      if (!mounted) return;
      setState(() {
        _products = products;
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

  int _qty(Map<String, dynamic> p) => (p['quantity'] as num?)?.toInt() ?? 0;
  double _price(Map<String, dynamic> p) =>
      (p['price'] as num?)?.toDouble() ?? 0;
  double _cost(Map<String, dynamic> p) => (p['cost'] as num?)?.toDouble() ?? 0;

  @override
  Widget build(BuildContext context) {
    final totalUnits = _products.fold<int>(0, (s, p) => s + _qty(p));
    final lowStock = _products.where((p) => _qty(p) <= 5).length;
    final outOfStock = _products.where((p) => _qty(p) <= 0).length;
    final costValue = _products.fold<double>(
      0,
      (s, p) => s + _cost(p) * _qty(p),
    );
    final retailValue = _products.fold<double>(
      0,
      (s, p) => s + _price(p) * _qty(p),
    );

    return _ReportCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Inventory Summary',
                  style: TextStyle(
                    color: ShopColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => Navigator.pushNamed(context, '/inventory'),
                icon: const Text(
                  'View inventory',
                  style: TextStyle(
                    color: ShopColors.primary,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                label: const Icon(
                  Icons.arrow_forward_rounded,
                  color: ShopColors.primary,
                  size: 14,
                ),
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (_loading)
            const LinearProgressIndicator()
          else if (_errorMessage != null)
            Text(
              'Could not load inventory: $_errorMessage',
              style: const TextStyle(color: ShopColors.red, fontSize: 11),
            )
          else ...[
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                _InventoryStat(
                  label: 'Products',
                  value: '${_products.length}',
                  color: ShopColors.primary,
                ),
                _InventoryStat(
                  label: 'Units in stock',
                  value: '$totalUnits',
                  color: ShopColors.green,
                ),
                _InventoryStat(
                  label: 'Low stock',
                  value: '$lowStock',
                  color: ShopColors.orange,
                ),
                _InventoryStat(
                  label: 'Out of stock',
                  value: '$outOfStock',
                  color: ShopColors.red,
                ),
                _InventoryStat(
                  label: 'Value at cost',
                  value: 'K${costValue.toStringAsFixed(0)}',
                  color: ShopColors.text,
                ),
                _InventoryStat(
                  label: 'Value at retail',
                  value: 'K${retailValue.toStringAsFixed(0)}',
                  color: ShopColors.primary,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _InventoryStat extends StatelessWidget {
  const _InventoryStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 100,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
    decoration: BoxDecoration(
      color: ShopColors.pale,
      borderRadius: BorderRadius.circular(11),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: ShopColors.muted, fontSize: 9),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    ),
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 80,
          child: Text(
            label,
            style: const TextStyle(
              color: ShopColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: ShopColors.text,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    ),
  );
}

// ============================================================================
// Return / Exchange Workflow Dialog
// ============================================================================

class ReturnWorkflowDialog extends StatefulWidget {
  const ReturnWorkflowDialog({
    super.key,
    required this.sale,
    required this.eligibility,
    required this.onCompleted,
  });

  final Map<String, dynamic> sale;
  final Map<String, dynamic> eligibility;
  final VoidCallback onCompleted;

  @override
  State<ReturnWorkflowDialog> createState() => _ReturnWorkflowDialogState();
}

class _ReturnWorkflowDialogState extends State<ReturnWorkflowDialog> {
  int _step = 1;
  bool _processing = false;

  // Step 1: Item selection
  final Map<String, _ReturnItemData> _itemData = {};
  final Map<String, String> _itemResolutions = {};

  // Step 2: Resolution details
  String _refundPaymentMethod = 'Cash';
  String _refundReference = '';

  // Step 2: Exchange details
  final Map<String, _ExchangeItemData> _exchangeData = {};

  @override
  void initState() {
    super.initState();
    final items =
        (widget.eligibility['items'] as List?)?.cast<Map<String, dynamic>>() ??
        [];
    for (final item in items) {
      final eligibleQty = item['eligible_quantity'] as int? ?? 0;
      if (eligibleQty > 0) {
        _itemData[item['sale_item_id'] as String] = _ReturnItemData(
          saleItemId: item['sale_item_id'] as String,
          productName: item['product_name'] as String? ?? '',
          category: item['category'] as String? ?? '',
          subCategory: item['sub_category'] as String? ?? '',
          size: item['size'] as String? ?? '',
          color: item['color'] as String? ?? '',
          originalQuantity: item['original_quantity'] as int? ?? 0,
          previouslyReturned: item['previously_returned'] as int? ?? 0,
          eligibleQuantity: eligibleQty,
          unitPrice: (item['unit_price'] as num?)?.toDouble() ?? 0,
          returnQuantity: 0,
          returnReason: 'wrong_size',
          returnReasonNote: '',
          itemCondition: 'good',
          stockDestination: 'available',
        );
        _itemResolutions[item['sale_item_id'] as String] = 'refund';
        _exchangeData[item['sale_item_id'] as String] = _ExchangeItemData();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _step == 1
                    ? Icons.assignment_return_rounded
                    : _step == 2
                    ? Icons.payment_rounded
                    : Icons.check_circle_rounded,
                color: ShopColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _step == 1
                      ? 'Select Items to Return'
                      : _step == 2
                      ? 'Resolution Details'
                      : 'Confirm Return',
                  style: const TextStyle(
                    color: ShopColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: _processing ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close_rounded, color: ShopColors.muted),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Progress indicator
          Row(
            children: [
              _StepIndicator(number: 1, label: 'Items', active: _step >= 1),
              _StepConnector(active: _step >= 2),
              _StepIndicator(
                number: 2,
                label: 'Resolution',
                active: _step >= 2,
              ),
              _StepConnector(active: _step >= 3),
              _StepIndicator(number: 3, label: 'Confirm', active: _step >= 3),
            ],
          ),
          const SizedBox(height: 16),
          Flexible(
            fit: FlexFit.loose,
            child: SingleChildScrollView(
              child: _step == 1
                  ? _buildItemSelectionStep()
                  : _step == 2
                  ? _buildResolutionStep()
                  : _buildConfirmationStep(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemSelectionStep() {
    final items = _itemData.values.toList();
    final hasSelection = items.any((item) => item.returnQuantity > 0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSaleHeader(),
        const SizedBox(height: 12),
        const Text(
          'Items to Return',
          style: TextStyle(
            color: ShopColors.text,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.4,
          ),
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: items.length,
            separatorBuilder: (_, __) => const Divider(height: 1),
            itemBuilder: (_, index) => _ReturnItemCard(
              data: items[index],
              onChanged: (updated) =>
                  setState(() => _itemData[updated.saleItemId] = updated),
            ),
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: hasSelection && !_processing ? _goToStep2 : null,
            style: FilledButton.styleFrom(
              backgroundColor: ShopColors.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
            child: const Text('Continue to Resolution'),
          ),
        ),
      ],
    );
  }

  Widget _buildSaleHeader() {
    final sale = widget.sale;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ShopColors.paleBlue,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.receipt_long_rounded,
                color: ShopColors.primary,
                size: 18,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Sale ${sale['id']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ShopColors.text,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                sale['sold_at']?.toString().substring(0, 16) ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: ShopColors.muted, fontSize: 10),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _SaleInfoItem(
                  label: 'Customer',
                  value: sale['customer_name']?.isNotEmpty == true
                      ? sale['customer_name']
                      : 'Walk-in Customer',
                ),
              ),
              Expanded(
                child: _SaleInfoItem(
                  label: 'Payment',
                  value: sale['payment_method'] ?? '',
                ),
              ),
            ],
          ),
          if (sale['customer_phone']?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _SaleInfoItem(
                label: 'Phone',
                value: sale['customer_phone'],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildResolutionStep() {
    final selectedItems = _selectedReturnItems;
    final hasRefund = selectedItems.any(
      (item) => _itemResolutions[item.saleItemId] == 'refund',
    );
    final hasExchange = selectedItems.any(
      (item) => _itemResolutions[item.saleItemId] == 'exchange',
    );
    final hasStoreCredit = selectedItems.any(
      (item) => _itemResolutions[item.saleItemId] == 'store_credit',
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Choose a resolution for each item',
          style: TextStyle(
            color: ShopColors.text,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        for (final item in selectedItems) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 4),
            child: Text(
              '${item.productName} (${item.size} • ${item.color}) '
              'x${item.returnQuantity}\n'
              'Reason: ${_returnReasonLabel(item.returnReason)}',
              style: const TextStyle(
                color: ShopColors.text,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          _ResolutionOption(
            value: 'refund',
            groupValue: _itemResolutions[item.saleItemId]!,
            icon: Icons.money_off_rounded,
            title: 'Refund',
            subtitle: 'Return money to customer',
            onChanged: (value) => _setItemResolution(item, value),
          ),
          _ResolutionOption(
            value: 'exchange',
            groupValue: _itemResolutions[item.saleItemId]!,
            icon: Icons.swap_horiz_rounded,
            title: 'Exchange',
            subtitle: 'Swap for another item',
            onChanged: (value) => _setItemResolution(item, value),
          ),
          _ResolutionOption(
            value: 'store_credit',
            groupValue: _itemResolutions[item.saleItemId]!,
            icon: Icons.credit_card_rounded,
            title: 'Store Credit',
            subtitle: 'Issue credit for future purchases',
            onChanged: (value) => _setItemResolution(item, value),
          ),
        ],
        const SizedBox(height: 16),
        if (hasRefund) _buildRefundDetails(),
        if (hasExchange) _buildExchangeDetails(),
        if (hasStoreCredit) _buildStoreCreditDetails(),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _processing ? null : () => setState(() => _step = 1),
                style: OutlinedButton.styleFrom(
                  foregroundColor: ShopColors.primary,
                  side: const BorderSide(color: ShopColors.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: const Text('Back'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _canProceedToConfirm() && !_processing
                    ? _goToStep3
                    : null,
                style: FilledButton.styleFrom(
                  backgroundColor: ShopColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: const Text('Continue to Confirm'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  List<_ReturnItemData> get _selectedReturnItems =>
      _itemData.values.where((item) => item.returnQuantity > 0).toList();

  void _setItemResolution(_ReturnItemData item, String? resolution) {
    if (resolution == null) return;
    setState(() => _itemResolutions[item.saleItemId] = resolution);
  }

  Widget _buildRefundDetails() {
    final refundItems = _selectedReturnItems
        .where((item) => _itemResolutions[item.saleItemId] == 'refund')
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Refund Details',
          style: TextStyle(
            color: ShopColors.text,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        ShopDropdown<String>(
          value: _refundPaymentMethod,
          label: 'Payment Method',
          icon: Icons.payments_rounded,
          options: const ['Cash', 'Airtel Money', 'MTN MoMo', 'Bank Transfer'],
          display: (m) => m,
          onChanged: (v) => setState(() => _refundPaymentMethod = v ?? 'Cash'),
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Payment Reference (optional)',
            border: OutlineInputBorder(),
            prefixIcon: Icon(Icons.receipt_rounded),
          ),
          onChanged: (v) => _refundReference = v,
        ),
        const SizedBox(height: 8),
        _RefundSummary(items: refundItems),
      ],
    );
  }

  Widget _buildExchangeDetails() {
    final selectedItems = _selectedReturnItems
        .where((item) => _itemResolutions[item.saleItemId] == 'exchange')
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Exchange Items',
          style: TextStyle(
            color: ShopColors.text,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        ...selectedItems.map(
          (item) => _ExchangeItemCard(
            returnItem: item,
            exchangeData: _exchangeData[item.saleItemId]!,
            replacementVariants:
                _exchangeData[item.saleItemId]!.replacementVariants,
            onSizeChanged: (size) =>
                _selectReplacementSize(_exchangeData[item.saleItemId]!, size),
            onColorChanged: (color) =>
                _selectReplacementColor(_exchangeData[item.saleItemId]!, color),
            onPickProduct: () => _pickReplacementProduct(item),
          ),
        ),
        const SizedBox(height: 12),
        _ExchangeSummary(items: selectedItems, exchangeData: _exchangeData),
      ],
    );
  }

  Widget _buildStoreCreditDetails() {
    final creditItems = _selectedReturnItems
        .where((item) => _itemResolutions[item.saleItemId] == 'store_credit')
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Store Credit Details',
          style: TextStyle(
            color: ShopColors.text,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: ShopColors.greenPale,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Store credit will be issued to the customer for future purchases.',
                style: TextStyle(color: ShopColors.green, fontSize: 11),
              ),
              const SizedBox(height: 8),
              _RefundSummary(items: creditItems, label: 'Total Store Credit'),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConfirmationStep() {
    final selectedItems = _selectedReturnItems;
    double totalRefund = 0;
    double totalExchange = 0;
    double totalStoreCredit = 0;

    for (final item in selectedItems) {
      final lineTotal = item.unitPrice * item.returnQuantity;
      final resolution = _itemResolutions[item.saleItemId];
      if (resolution == 'refund')
        totalRefund += lineTotal;
      else if (resolution == 'exchange')
        totalExchange += lineTotal;
      else if (resolution == 'store_credit')
        totalStoreCredit += lineTotal;
    }
    final resolutionTypes = selectedItems
        .map((item) => _itemResolutions[item.saleItemId])
        .toSet();
    final overallResolution = resolutionTypes.length == 1
        ? resolutionTypes.single!.toUpperCase()
        : 'MIXED';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Confirm Return',
          style: TextStyle(
            color: ShopColors.text,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: ShopColors.pale,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SaleInfoItem(
                label: 'Sale',
                value: widget.sale['id']?.toString() ?? '',
              ),
              _SaleInfoItem(
                label: 'Customer',
                value: widget.sale['customer_name']?.isNotEmpty == true
                    ? widget.sale['customer_name']
                    : 'Walk-in Customer',
              ),
              _SaleInfoItem(label: 'Type', value: overallResolution),
              if (totalRefund > 0)
                _SaleInfoItem(
                  label: 'Refund Method',
                  value: _refundPaymentMethod,
                ),
              const Divider(height: 16),
              for (final item in selectedItems)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${item.productName} (${item.size} • ${item.color}) '
                          'x${item.returnQuantity} · '
                          '${_returnReasonLabel(item.returnReason)} · '
                          '${_resolutionLabel(_itemResolutions[item.saleItemId]!)}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                      Text(
                        'K${(item.unitPrice * item.returnQuantity).toStringAsFixed(2)}',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              const Divider(height: 16),
              if (totalRefund > 0)
                _ConfirmationTotal(label: 'Refund total', amount: totalRefund),
              if (totalExchange > 0)
                _ConfirmationTotal(
                  label: 'Exchange total',
                  amount: totalExchange,
                ),
              if (totalStoreCredit > 0)
                _ConfirmationTotal(
                  label: 'Store credit total',
                  amount: totalStoreCredit,
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _processing ? null : () => setState(() => _step = 2),
                style: OutlinedButton.styleFrom(
                  foregroundColor: ShopColors.primary,
                  side: const BorderSide(color: ShopColors.primary),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: const Text('Back'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: !_processing ? _processReturn : null,
                style: FilledButton.styleFrom(
                  backgroundColor: ShopColors.green,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: _processing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Process Return'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  bool _canProceedToConfirm() {
    final selectedItems = _selectedReturnItems;
    if (selectedItems.isEmpty) return false;
    for (final item in selectedItems) {
      if (_itemResolutions[item.saleItemId] == 'exchange') {
        final exchange = _exchangeData[item.saleItemId];
        if (exchange?.replacementProductId == null ||
            (exchange!.replacementVariants.isNotEmpty &&
                exchange.replacementVariantId == null)) {
          return false;
        }
      }
    }
    return true;
  }

  void _goToStep2() => setState(() => _step = 2);
  void _goToStep3() => setState(() => _step = 3);

  Future<void> _processReturn() async {
    setState(() => _processing = true);
    try {
      final selectedItems = _selectedReturnItems;
      final returnItems = selectedItems
          .map(
            (item) => {
              'original_sale_item_id': item.saleItemId,
              'return_quantity': item.returnQuantity,
              'return_type': _itemResolutions[item.saleItemId],
              'return_reason': item.returnReason,
              'return_reason_note': item.returnReasonNote,
              'item_condition': item.itemCondition,
              'stock_destination': item.stockDestination,
            },
          )
          .toList();
      final returnTypes = selectedItems
          .map((item) => _itemResolutions[item.saleItemId])
          .toSet();
      final returnType = returnTypes.length == 1
          ? returnTypes.single!
          : 'mixed';

      final returnData = {
        'original_sale_id': widget.sale['id'],
        'return_type': returnType,
        'items': returnItems,
        'customer_name': widget.sale['customer_name'] ?? '',
        'customer_phone': widget.sale['customer_phone'] ?? '',
        'notes': '',
      };

      final result = await ApiClient.createReturn(returnData);
      if (!mounted) return;

      final createdReturnItems =
          (result['items'] as List?)?.cast<Map<String, dynamic>>() ?? [];
      final returnItemIds = {
        for (final returnItem in createdReturnItems)
          if (returnItem['id'] != null &&
              returnItem['original_sale_item_id'] != null)
            returnItem['original_sale_item_id'].toString(): returnItem['id']
                .toString(),
      };

      // Process the refund portion before finalizing the return.
      if (selectedItems.any(
        (item) => _itemResolutions[item.saleItemId] == 'refund',
      )) {
        final returnId = result['return_id'] as String;
        await ApiClient.processRefund(returnId, {
          'return_id': returnId,
          'amount': result['total_refund_amount'],
          'payment_method': _refundPaymentMethod,
          'payment_reference': _refundReference,
        });
      }
      for (final item in selectedItems.where(
        (item) => _itemResolutions[item.saleItemId] == 'exchange',
      )) {
        final returnId = result['return_id'] as String;
        final returnItemId = returnItemIds[item.saleItemId];
        if (returnItemId == null) {
          throw const ApiException(
            'Could not identify the returned item for exchange processing.',
          );
        }
        final exch = _exchangeData[item.saleItemId]!;
        await ApiClient.processExchange(returnId, {
          'return_id': returnId,
          'return_item_id': returnItemId,
          'replacement_product_id': exch.replacementProductId!,
          'replacement_variant_id': exch.replacementVariantId,
          'replacement_quantity': exch.replacementQuantity,
          'replacement_unit_price': exch.replacementUnitPrice,
        });
      }

      // Complete the return (updates stock)
      if (result['return_id'] != null) {
        await ApiClient.completeReturn(result['return_id'] as String);
      }

      if (!mounted) return;
      showShopMessage(context, 'Return processed successfully!');
      Navigator.pop(context);
      widget.onCompleted();
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _processing = false);
    }
  }

  Future<void> _pickReplacementProduct(_ReturnItemData returnItem) async {
    try {
      final products = await ApiClient.products();
      if (!mounted) return;
      final availableProducts = products
          .where(
            (product) => _hasReplacementStock(
              product,
              requiredQuantity: returnItem.returnQuantity,
            ),
          )
          .toList();
      if (availableProducts.isEmpty) {
        showShopMessage(
          context,
          'No products have enough stock for this exchange.',
        );
        return;
      }
      final selected = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (dialogContext) => SimpleDialog(
          title: const Text('Pick Replacement Product'),
          children: [
            for (final p in availableProducts)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(dialogContext, p),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p['name']?.toString() ?? 'Unknown product'),
                    Text(
                      _replacementAvailabilityLabel(
                        p,
                        requiredQuantity: returnItem.returnQuantity,
                      ),
                      style: const TextStyle(
                        color: ShopColors.muted,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      final ex = _exchangeData[returnItem.saleItemId]!;
      ex.replacementProductId = selected['id']?.toString();
      ex.replacementProductName = selected['name']?.toString();
      ex.replacementBasePrice =
          (selected['selling_price'] as num?)?.toDouble() ??
          (selected['price'] as num?)?.toDouble() ??
          0;
      ex.replacementUnitPrice = ex.replacementBasePrice;
      ex.replacementVariants = _availableReplacementVariants(
        selected,
        requiredQuantity: returnItem.returnQuantity,
      );
      if (ex.replacementVariants.isNotEmpty) {
        _setReplacementVariant(ex, ex.replacementVariants.first);
      } else {
        ex.replacementVariantId = selected['variant_id']?.toString();
        ex.replacementSize = selected['size']?.toString();
        ex.replacementColor = selected['color']?.toString();
      }
      ex.replacementQuantity = returnItem.returnQuantity;
      setState(() {});
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    }
  }

  List<Map<String, dynamic>> _availableReplacementVariants(
    Map<String, dynamic> product, {
    required int requiredQuantity,
  }) {
    final variants = product['variants'];
    if (variants is! List) return [];
    return variants.whereType<Map<String, dynamic>>().where((variant) {
      final id = variant['id']?.toString().trim() ?? '';
      final stock = (variant['stock'] as num?)?.toInt() ?? 0;
      return id.isNotEmpty && stock >= requiredQuantity;
    }).toList();
  }

  bool _hasReplacementStock(
    Map<String, dynamic> product, {
    required int requiredQuantity,
  }) {
    if (product['id']?.toString().trim().isNotEmpty != true) return false;
    final variants = product['variants'];
    if (variants is List && variants.isNotEmpty) {
      return _availableReplacementVariants(
        product,
        requiredQuantity: requiredQuantity,
      ).isNotEmpty;
    }
    final stock =
        (product['quantity'] as num?)?.toInt() ??
        (product['stock'] as num?)?.toInt() ??
        0;
    return stock >= requiredQuantity;
  }

  String _replacementAvailabilityLabel(
    Map<String, dynamic> product, {
    required int requiredQuantity,
  }) {
    final variants = _availableReplacementVariants(
      product,
      requiredQuantity: requiredQuantity,
    );
    if (variants.isEmpty) {
      final stock =
          (product['quantity'] as num?)?.toInt() ??
          (product['stock'] as num?)?.toInt() ??
          0;
      return '$stock in stock';
    }
    final variantStock = variants.fold<int>(
      0,
      (total, variant) => total + ((variant['stock'] as num?)?.toInt() ?? 0),
    );
    return '${variants.length} variants · $variantStock in stock';
  }

  void _selectReplacementSize(_ExchangeItemData exchangeData, String? size) {
    if (size == null) return;
    final sizeVariants = exchangeData.replacementVariants
        .where((variant) => variant['size']?.toString() == size)
        .toList();
    if (sizeVariants.isEmpty) return;
    final variant = sizeVariants.firstWhere(
      (option) => option['color']?.toString() == exchangeData.replacementColor,
      orElse: () => sizeVariants.first,
    );
    setState(() => _setReplacementVariant(exchangeData, variant));
  }

  void _selectReplacementColor(_ExchangeItemData exchangeData, String? color) {
    if (color == null) return;
    for (final variant in exchangeData.replacementVariants) {
      final selectedSize = exchangeData.replacementSize;
      if ((selectedSize == null ||
              selectedSize.isEmpty ||
              variant['size']?.toString() == selectedSize) &&
          variant['color']?.toString() == color) {
        setState(() => _setReplacementVariant(exchangeData, variant));
        return;
      }
    }
  }

  void _setReplacementVariant(
    _ExchangeItemData exchangeData,
    Map<String, dynamic> variant,
  ) {
    exchangeData.replacementVariantId = variant['id']?.toString();
    exchangeData.replacementSize = variant['size']?.toString();
    exchangeData.replacementColor = variant['color']?.toString();
    exchangeData.replacementUnitPrice =
        (variant['selling_price'] as num?)?.toDouble() ??
        (variant['price'] as num?)?.toDouble() ??
        exchangeData.replacementBasePrice;
  }
}

class _ReturnItemData {
  _ReturnItemData({
    required this.saleItemId,
    required this.productName,
    required this.category,
    required this.subCategory,
    required this.size,
    required this.color,
    required this.originalQuantity,
    required this.previouslyReturned,
    required this.eligibleQuantity,
    required this.unitPrice,
    required this.returnQuantity,
    required this.returnReason,
    required this.returnReasonNote,
    required this.itemCondition,
    required this.stockDestination,
  });

  final String saleItemId;
  final String productName;
  final String category;
  final String subCategory;
  final String size;
  final String color;
  final int originalQuantity;
  final int previouslyReturned;
  final int eligibleQuantity;
  final double unitPrice;
  int returnQuantity;
  String returnReason;
  String returnReasonNote;
  String itemCondition;
  String stockDestination;

  _ReturnItemData copyWith({
    int? returnQuantity,
    String? returnReason,
    String? returnReasonNote,
    String? itemCondition,
    String? stockDestination,
  }) => _ReturnItemData(
    saleItemId: saleItemId,
    productName: productName,
    category: category,
    subCategory: subCategory,
    size: size,
    color: color,
    originalQuantity: originalQuantity,
    previouslyReturned: previouslyReturned,
    eligibleQuantity: eligibleQuantity,
    unitPrice: unitPrice,
    returnQuantity: returnQuantity ?? this.returnQuantity,
    returnReason: returnReason ?? this.returnReason,
    returnReasonNote: returnReasonNote ?? this.returnReasonNote,
    itemCondition: itemCondition ?? this.itemCondition,
    stockDestination: stockDestination ?? this.stockDestination,
  );
}

class _ExchangeItemData {
  String? replacementProductId;
  String? replacementVariantId;
  String? replacementProductName;
  String? replacementSize;
  String? replacementColor;
  List<Map<String, dynamic>> replacementVariants = [];
  int replacementQuantity = 1;
  double replacementBasePrice = 0;
  double replacementUnitPrice = 0;
}

class _ReturnItemCard extends StatefulWidget {
  const _ReturnItemCard({required this.data, required this.onChanged});

  final _ReturnItemData data;
  final ValueChanged<_ReturnItemData> onChanged;

  @override
  State<_ReturnItemCard> createState() => _ReturnItemCardState();
}

class _ReturnItemCardState extends State<_ReturnItemCard> {
  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final maxQty = data.eligibleQuantity;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.productName,
                      style: const TextStyle(
                        color: ShopColors.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${data.size} • ${data.color}',
                      style: const TextStyle(
                        color: ShopColors.muted,
                        fontSize: 10,
                      ),
                    ),
                    Text(
                      'Orig: ${data.originalQuantity}  |  Prev returned: ${data.previouslyReturned}  |  Eligible: $maxQty',
                      style: const TextStyle(
                        color: ShopColors.primaryContainer,
                        fontSize: 9,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'K${data.unitPrice.toStringAsFixed(2)}',
                style: const TextStyle(
                  color: ShopColors.text,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Material(
            color: Colors.transparent,
            child: CheckboxListTile(
              key: Key('returnItemSelection-${data.saleItemId}'),
              contentPadding: EdgeInsets.zero,
              dense: true,
              visualDensity: VisualDensity.compact,
              controlAffinity: ListTileControlAffinity.leading,
              value: data.returnQuantity > 0,
              title: const Text(
                'Select for return or exchange',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              ),
              onChanged: (selected) {
                if (selected == null) return;
                widget.onChanged(
                  data.copyWith(
                    returnQuantity: selected
                        ? (data.returnQuantity > 0 ? data.returnQuantity : 1)
                        : 0,
                  ),
                );
              },
            ),
          ),
          // Return quantity
          Row(
            children: [
              const Text(
                'Return Qty: ',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
              ),
              _QuantitySelector(
                value: data.returnQuantity,
                min: 0,
                max: maxQty,
                onChanged: (v) =>
                    widget.onChanged(data.copyWith(returnQuantity: v)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // Return reason
          ShopDropdown<String>(
            value: data.returnReason,
            label: 'Reason',
            icon: Icons.help_outline_rounded,
            options: const [
              'wrong_size',
              'wrong_colour',
              'wrong_product',
              'defective',
              'damaged',
              'changed_mind',
              'other',
            ],
            display: _returnReasonLabel,
            onChanged: (v) {
              if (v == null) return;
              final updated = data.copyWith(returnReason: v);
              widget.onChanged(updated);
              if (v == 'other') _showReasonNoteDialog(updated);
            },
          ),
          if (data.returnReason == 'other' && data.returnReasonNote.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Note: ${data.returnReasonNote}',
                style: const TextStyle(fontSize: 10, color: ShopColors.muted),
              ),
            ),
          const SizedBox(height: 8),
          // Condition and stock destination
          Row(
            children: [
              Expanded(
                child: ShopDropdown<String>(
                  value: data.itemCondition,
                  label: 'Condition',
                  icon: Icons.verified_user_rounded,
                  options: const [
                    'good',
                    'needs_inspection',
                    'damaged',
                    'return_to_supplier',
                  ],
                  display: (c) =>
                      {
                        'good': 'Good (Resellable)',
                        'needs_inspection': 'Needs Inspection',
                        'damaged': 'Damaged',
                        'return_to_supplier': 'Return to Supplier',
                      }[c] ??
                      c,
                  onChanged: (v) {
                    if (v == null) return;
                    const destinationByCondition = {
                      'good': 'available',
                      'needs_inspection': 'inspection',
                      'damaged': 'damaged',
                      'return_to_supplier': 'supplier_return',
                    };
                    widget.onChanged(
                      data.copyWith(
                        itemCondition: v,
                        stockDestination:
                            destinationByCondition[v] ?? data.stockDestination,
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ShopDropdown<String>(
                  value: data.stockDestination,
                  label: 'Stock Destination',
                  icon: Icons.inventory_2_rounded,
                  options: const [
                    'available',
                    'inspection',
                    'damaged',
                    'supplier_return',
                  ],
                  display: (d) =>
                      {
                        'available': 'Available Stock',
                        'inspection': 'Inspection',
                        'damaged': 'Damaged Stock',
                        'supplier_return': 'Supplier Return',
                      }[d] ??
                      d,
                  onChanged: (v) {
                    if (v != null)
                      widget.onChanged(data.copyWith(stockDestination: v));
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showReasonNoteDialog(_ReturnItemData data) {
    String note = data.returnReasonNote;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Return Reason Note'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Enter details...'),
          onChanged: (v) => note = v,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              widget.onChanged(data.copyWith(returnReasonNote: note));
              Navigator.pop(dialogContext);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _ExchangeItemCard extends StatelessWidget {
  const _ExchangeItemCard({
    required this.returnItem,
    required this.exchangeData,
    required this.replacementVariants,
    required this.onSizeChanged,
    required this.onColorChanged,
    required this.onPickProduct,
  });

  final _ReturnItemData returnItem;
  final _ExchangeItemData exchangeData;
  final List<Map<String, dynamic>> replacementVariants;
  final ValueChanged<String?> onSizeChanged;
  final ValueChanged<String?> onColorChanged;
  final VoidCallback onPickProduct;

  @override
  Widget build(BuildContext context) {
    final selectedSize = exchangeData.replacementSize;
    final hasSelectedSize = selectedSize?.isNotEmpty == true;
    final sizes = replacementVariants
        .map((variant) => variant['size']?.toString() ?? '')
        .where((size) => size.isNotEmpty)
        .toSet()
        .toList();
    final colors = replacementVariants
        .where(
          (variant) =>
              !hasSelectedSize || variant['size']?.toString() == selectedSize,
        )
        .map((variant) => variant['color']?.toString() ?? '')
        .where((color) => color.isNotEmpty)
        .toSet()
        .toList();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Exchange for: ${returnItem.productName} (${returnItem.size} • ${returnItem.color}) x${returnItem.returnQuantity}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: onPickProduct,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  icon: const Icon(Icons.add_shopping_cart_rounded, size: 16),
                  label: const Text('Pick Product'),
                ),
              ],
            ),
            if (exchangeData.replacementProductName != null) ...[
              const SizedBox(height: 8),
              Text(
                'Replacement: ${exchangeData.replacementProductName}',
                style: const TextStyle(
                  color: ShopColors.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (replacementVariants.isNotEmpty) ...[
                const SizedBox(height: 8),
                if (sizes.isNotEmpty)
                  ShopDropdown<String>(
                    key: Key(
                      'returnReplacementSizeDropdown-'
                      '${returnItem.saleItemId}-'
                      '${exchangeData.replacementProductId}',
                    ),
                    value: sizes.contains(exchangeData.replacementSize)
                        ? exchangeData.replacementSize
                        : null,
                    label: 'Size',
                    icon: Icons.straighten_rounded,
                    options: sizes,
                    display: (size) => size,
                    onChanged: onSizeChanged,
                  ),
                if (colors.isNotEmpty) ...[
                  if (sizes.isNotEmpty) const SizedBox(height: 8),
                  ShopDropdown<String>(
                    key: Key(
                      'returnReplacementColorDropdown-'
                      '${returnItem.saleItemId}-'
                      '${exchangeData.replacementProductId}-'
                      '${hasSelectedSize ? selectedSize : 'all'}',
                    ),
                    value: colors.contains(exchangeData.replacementColor)
                        ? exchangeData.replacementColor
                        : null,
                    label: 'Colour',
                    icon: Icons.palette_outlined,
                    options: colors,
                    display: (color) => color,
                    onChanged: onColorChanged,
                  ),
                ],
              ] else
                Text(
                  'Size: ${exchangeData.replacementSize ?? '-'}  '
                  'Color: ${exchangeData.replacementColor ?? '-'}',
                  style: const TextStyle(fontSize: 10),
                ),
              const SizedBox(height: 6),
              Text(
                'Qty: ${exchangeData.replacementQuantity}  '
                'Price: K${exchangeData.replacementUnitPrice.toStringAsFixed(2)}',
                style: const TextStyle(fontSize: 10),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _resolutionLabel(String resolution) => switch (resolution) {
  'refund' => 'Refund',
  'exchange' => 'Exchange',
  'store_credit' => 'Store Credit',
  _ => resolution,
};

String _returnReasonLabel(String reason) =>
    {
      'wrong_size': 'Wrong Size',
      'wrong_colour': 'Wrong Colour',
      'wrong_product': 'Wrong Product',
      'defective': 'Defective',
      'damaged': 'Damaged',
      'changed_mind': 'Changed Mind',
      'other': 'Other',
    }[reason] ??
    reason;

class _ConfirmationTotal extends StatelessWidget {
  const _ConfirmationTotal({required this.label, required this.amount});

  final String label;
  final double amount;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
          ),
        ),
        Text(
          'K${amount.toStringAsFixed(2)}',
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            color: ShopColors.primary,
          ),
        ),
      ],
    ),
  );
}

class _RefundSummary extends StatelessWidget {
  const _RefundSummary({required this.items, this.label = 'Total Refund'});

  final List<_ReturnItemData> items;
  final String label;

  @override
  Widget build(BuildContext context) {
    double total = 0;
    for (final item in items) {
      total += item.unitPrice * item.returnQuantity;
    }
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ShopColors.paleBlue,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            'K${total.toStringAsFixed(2)}',
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w900,
              color: ShopColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _ExchangeSummary extends StatelessWidget {
  const _ExchangeSummary({required this.items, required this.exchangeData});

  final List<_ReturnItemData> items;
  final Map<String, _ExchangeItemData> exchangeData;

  @override
  Widget build(BuildContext context) {
    double totalOriginal = 0;
    double totalReplacement = 0;
    for (final item in items) {
      totalOriginal += item.unitPrice * item.returnQuantity;
      final exch = exchangeData[item.saleItemId];
      if (exch != null && exch.replacementUnitPrice > 0) {
        totalReplacement +=
            exch.replacementUnitPrice * exch.replacementQuantity;
      }
    }
    final diff = totalReplacement - totalOriginal;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: diff >= 0
            ? ShopColors.orange.withValues(alpha: .15)
            : ShopColors.greenPale,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Original Value',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                'K${totalOriginal.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Replacement Value',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                'K${totalReplacement.toStringAsFixed(2)}',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Difference',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      diff >= 0
                          ? '+K${diff.toStringAsFixed(2)} (Customer pays)'
                          : '-K${(-diff).toStringAsFixed(2)} (Refund/Credit)',
                      style: TextStyle(
                        fontWeight: FontWeight.w900,
                        color: diff >= 0 ? ShopColors.orange : ShopColors.green,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResolutionOption extends StatelessWidget {
  const _ResolutionOption({
    required this.value,
    required this.groupValue,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onChanged,
  });

  final String value;
  final String groupValue;
  final IconData icon;
  final String title;
  final String subtitle;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = groupValue == value;
    return Material(
      color: selected ? ShopColors.paleBlue : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () => onChanged(value),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(
              color: selected ? ShopColors.primary : ShopColors.outline,
            ),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: selected ? ShopColors.primary : Colors.transparent,
                  border: Border.all(
                    color: selected ? ShopColors.primary : ShopColors.outline,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: selected
                    ? const Icon(Icons.check, color: Colors.white, size: 16)
                    : null,
              ),
              const SizedBox(width: 12),
              Icon(
                icon,
                color: selected ? ShopColors.primary : ShopColors.muted,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: selected ? ShopColors.primary : ShopColors.text,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: selected
                            ? ShopColors.primary.withValues(alpha: .7)
                            : ShopColors.muted,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SaleInfoItem extends StatelessWidget {
  const _SaleInfoItem({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 70,
          child: Text(
            label,
            style: const TextStyle(
              color: ShopColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: ShopColors.text,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _StepIndicator extends StatelessWidget {
  const _StepIndicator({
    required this.number,
    required this.label,
    required this.active,
  });

  final int number;
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: active ? ShopColors.primary : ShopColors.pale,
              shape: BoxShape.circle,
              border: Border.all(
                color: active ? ShopColors.primary : ShopColors.outline,
                width: 2,
              ),
            ),
            child: Center(
              child: Text(
                '$number',
                style: TextStyle(
                  color: active ? Colors.white : ShopColors.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: active ? ShopColors.primary : ShopColors.muted,
              fontSize: 9,
              fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _StepConnector extends StatelessWidget {
  const _StepConnector({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      height: 2,
      margin: const EdgeInsets.only(top: 13),
      color: active ? ShopColors.primary : ShopColors.outline,
    ),
  );
}

class _QuantitySelector extends StatelessWidget {
  const _QuantitySelector({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Container(
    height: 36,
    decoration: BoxDecoration(
      color: const Color(0xFFF0F1F4),
      border: Border.all(color: const Color(0xFFE6E8ED), width: 1.5),
      borderRadius: BorderRadius.circular(9),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          onPressed: value > min ? () => onChanged(value - 1) : null,
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.remove_rounded,
            color: value > min ? ShopColors.primary : ShopColors.muted,
            size: 18,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Text(
            '$value',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          onPressed: value < max ? () => onChanged(value + 1) : null,
          padding: EdgeInsets.zero,
          visualDensity: VisualDensity.compact,
          icon: Icon(
            Icons.add_rounded,
            color: value < max ? ShopColors.primary : ShopColors.muted,
            size: 18,
          ),
        ),
      ],
    ),
  );
}
