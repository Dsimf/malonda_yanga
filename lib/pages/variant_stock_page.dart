import 'package:flutter/material.dart';

import '../services/api_client.dart';
import '../widgets/shop_ui.dart';

/// Subcategory & variant stock management: profile, valuation, per-variant
/// breakdown, manual adjustment with audit reason, and movement history.
class VariantStockPage extends StatefulWidget {
  const VariantStockPage({super.key, required this.productId});

  final String productId;

  @override
  State<VariantStockPage> createState() => _VariantStockPageState();
}

class _VariantStockPageState extends State<VariantStockPage> {
  final _adjustController = TextEditingController();
  final _scrollController = ScrollController();
  final _adjustKey = GlobalKey();

  Map<String, dynamic>? _product;
  List<Map<String, dynamic>> _movements = [];
  bool _loading = true;
  String? _errorMessage;
  bool _saving = false;

  String? _selectedVariantId;
  String _mode = 'set'; // 'set' or 'delta'
  String _reason = 'Restock from Lusaka Wholesaler';

  static const _reasons = [
    'Restock from Lusaka Wholesaler',
    'Physical count audit',
    'Damaged write-off',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _adjustController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      final results = await Future.wait([
        ApiClient.products(),
        ApiClient.stockMovements(widget.productId),
      ]);
      if (!mounted) return;
      final products = (results[0] as List).cast<Map<String, dynamic>>();
      Map<String, dynamic>? product;
      for (final candidate in products) {
        if (candidate['id'] == widget.productId) {
          product = candidate;
          break;
        }
      }
      setState(() {
        _product = product;
        _movements = (results[1] as List).cast<Map<String, dynamic>>();
        _loading = false;
        final variants = _variants;
        if (_selectedVariantId == null && variants.isNotEmpty) {
          _selectedVariantId = variants.first['id'] as String?;
        }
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

  List<Map<String, dynamic>> get _variants => ((_product?['variants'] as List?) ?? const [])
      .cast<Map<String, dynamic>>();

  Map<String, dynamic>? get _selectedVariant {
    if (_selectedVariantId == null) return null;
    for (final variant in _variants) {
      if (variant['id'] == _selectedVariantId) return variant;
    }
    return null;
  }

  int _stockOf(Map<String, dynamic> variant) =>
      (variant['stock'] as num?)?.toInt() ?? 0;

  int get _totalUnits => _variants.fold<int>(0, (sum, v) => sum + _stockOf(v));

  double get _price => ( _product?['price'] as num?)?.toDouble() ?? 0;
  double get _cost => (_product?['cost'] as num?)?.toDouble() ?? 0;

  void _selectVariant(String variantId) {
    setState(() => _selectedVariantId = variantId);
    _adjustController.clear();
    _scrollToAdjust();
  }

  void _scrollToAdjust() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _adjustKey.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(target,
            duration: const Duration(milliseconds: 300), curve: Curves.easeInOut);
      }
    });
  }

  Future<void> _saveAdjustment() async {
    final variant = _selectedVariant;
    if (variant == null) {
      showShopMessage(context, 'Select a variant to adjust.');
      return;
    }
    final parsed = int.tryParse(_adjustController.text.trim());
    if (parsed == null) {
      showShopMessage(context, 'Enter a valid quantity.');
      return;
    }
    final body = <String, Object?>{
      'reason': _reason,
      'actor': 'Cashier',
    };
    if (_mode == 'set') {
      body['stock'] = parsed < 0 ? 0 : parsed;
    } else {
      body['delta'] = parsed;
    }
    setState(() => _saving = true);
    try {
      await ApiClient.adjustVariantStock(
        widget.productId,
        variant['id'] as String,
        body,
      );
      if (!mounted) return;
      _adjustController.clear();
      await _load();
      if (mounted) showShopMessage(context, 'Stock adjustment saved.');
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editVariant(Map<String, dynamic> variant) async {
    final id = (variant['id'] as String? ?? '').toString();
    if (id.isEmpty) return;
    final sizeCtrl =
        TextEditingController(text: (variant['size'] as String? ?? '').toString());
    final colourCtrl =
        TextEditingController(text: (variant['color'] as String? ?? '').toString());
    final stockCtrl = TextEditingController(text: '${_stockOf(variant)}');

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Edit variant',
            style: TextStyle(fontWeight: FontWeight.w800, color: ShopColors.text)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: sizeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: shopInputDecoration('Size'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: colourCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: shopInputDecoration('Colour'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: stockCtrl,
                keyboardType: TextInputType.number,
                decoration: shopInputDecoration('Stock (pcs)'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: FilledButton.styleFrom(backgroundColor: ShopColors.primary),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    final size = sizeCtrl.text.trim();
    final colour = colourCtrl.text.trim();
    final stock = int.tryParse(stockCtrl.text.trim());
    sizeCtrl.dispose();
    colourCtrl.dispose();
    stockCtrl.dispose();

    if (confirmed != true || !mounted) return;
    if (size.isEmpty || colour.isEmpty) {
      showShopMessage(context, 'Enter both a size and a colour.');
      return;
    }
    if (stock == null || stock < 0) {
      showShopMessage(context, 'Enter a valid stock count of 0 or more.');
      return;
    }
    try {
      await ApiClient.adjustVariantStock(
        widget.productId,
        id,
        {
          'size': size,
          'color': colour,
          'stock': stock,
          'reason': 'Variant details updated',
          'actor': 'Owner',
        },
      );
      if (!mounted) return;
      await _load();
      if (mounted) showShopMessage(context, 'Variant updated.');
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    }
  }

  Future<void> _deleteVariant(Map<String, dynamic> variant) async {
    final id = (variant['id'] as String? ?? '').toString();
    if (id.isEmpty) return;
    final label =
        'Size ${variant['size'] ?? ''} • ${variant['color'] ?? ''}'.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete variant',
            style: TextStyle(fontWeight: FontWeight.w800, color: ShopColors.text)),
        content: Text(
          'Delete $label? This removes the variant and its stock. '
          'This action cannot be undone.',
          style: const TextStyle(color: ShopColors.text),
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
    try {
      await ApiClient.deleteProductVariant(widget.productId, id);
      if (!mounted) return;
      if (_selectedVariantId == id) _selectedVariantId = null;
      await _load();
      if (mounted) showShopMessage(context, 'Variant deleted.');
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = _product;
    return Scaffold(
      backgroundColor: ShopColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            _AppBar(title: product?['name'] as String? ?? 'Variant Stock'),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _errorMessage != null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_errorMessage!, textAlign: TextAlign.center),
                          TextButton(onPressed: _load, child: const Text('Try again')),
                        ],
                      ),
                    )
                  : product == null
                  ? const Center(child: Text('Product not found.'))
                  : ListView(
                      controller: _scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      children: [
                        _Breadcrumb(category: product['category'] as String? ?? ''),
                        const SizedBox(height: 10),
                        _ProfileCard(product: product, totalUnits: _totalUnits),
                        const SizedBox(height: 16),
                        _ValuationGrid(
                          totalUnits: _totalUnits,
                          price: _price,
                          cost: _cost,
                          variantCount: _variants.length,
                        ),
                        const SizedBox(height: 16),
                        _VariantBreakdown(
                          variants: _variants,
                          selectedId: _selectedVariantId,
                          stockOf: _stockOf,
                          onAdjust: _selectVariant,
                          onEdit: _editVariant,
                          onDelete: _deleteVariant,
                        ),
                        const SizedBox(height: 16),
                        _AdjustmentPanel(
                          key: _adjustKey,
                          variant: _selectedVariant,
                          currentStock:
                              _selectedVariant == null ? 0 : _stockOf(_selectedVariant!),
                          controller: _adjustController,
                          mode: _mode,
                          reasons: _reasons,
                          reason: _reason,
                          saving: _saving,
                          onModeChanged: (value) => setState(() => _mode = value),
                          onReasonChanged: (value) => setState(() => _reason = value),
                          onSave: _saveAdjustment,
                        ),
                        const SizedBox(height: 16),
                        _MovementHistory(movements: _movements),
                      ],
                    ),
            ),
            _BottomActions(
              onAdjust: _scrollToAdjust,
              onRestock: () => showShopMessage(
                  context, 'Restock order draft started for ${product?['name'] ?? 'product'}.'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppBar extends StatelessWidget {
  const _AppBar({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => Container(
    height: 56,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    color: ShopColors.primary,
    child: Row(
      children: [
        IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 23),
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        IconButton(
          onPressed: () => Navigator.pushNamed(context, '/sales'),
          icon: const Icon(Icons.shopping_cart_outlined, color: Colors.white, size: 22),
          visualDensity: VisualDensity.compact,
        ),
      ],
    ),
  );
}

class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({required this.category});
  final String category;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Text('Inventory', style: TextStyle(color: ShopColors.muted, fontSize: 11)),
      const Icon(Icons.chevron_right_rounded, color: ShopColors.muted, size: 14),
      Text(category,
          style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
      const Icon(Icons.chevron_right_rounded, color: ShopColors.muted, size: 14),
      const Text('Variants',
          style: TextStyle(
              color: ShopColors.primary, fontSize: 11, fontWeight: FontWeight.w700)),
    ],
  );
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.product, required this.totalUnits});
  final Map<String, dynamic> product;
  final int totalUnits;

  @override
  Widget build(BuildContext context) {
    final name = (product['name'] as String? ?? '').toString();
    final sku = (product['sku'] as String? ?? '').toString();
    final imageUrl = (product['image_url'] as String? ?? '').toString();
    final price = (product['price'] as num?)?.toDouble() ?? 0;
    final cost = (product['cost'] as num?)?.toDouble() ?? 0;
    final variants = ((product['variants'] as List?) ?? const []).length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(color: Color(0x0A192033), blurRadius: 7, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: 92,
                  height: 104,
                  color: ShopColors.pale,
                  child: imageUrl.isNotEmpty
                      ? Image.network(imageUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => const Icon(Icons.checkroom_rounded,
                              color: ShopColors.muted, size: 40))
                      : const Icon(Icons.checkroom_rounded,
                          color: ShopColors.muted, size: 40),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: ShopColors.paleBlue,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(sku,
                              style: const TextStyle(
                                  color: ShopColors.primary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800)),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: ShopColors.greenPale,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text('$totalUnits pcs Total',
                              style: const TextStyle(
                                  color: ShopColors.green,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: ShopColors.text,
                            fontSize: 18,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: ShopColors.pale,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.qr_code_scanner_rounded,
                              color: ShopColors.primary, size: 16),
                          const SizedBox(width: 6),
                          Text(sku,
                              style: const TextStyle(
                                  color: ShopColors.text,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('Shared barcode for all sizes/colours · $variants variants',
                        style: const TextStyle(color: ShopColors.muted, fontSize: 10)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Retail Price',
                          style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                      Text('K${price.toStringAsFixed(2)}',
                          style: const TextStyle(
                              color: ShopColors.primary,
                              fontSize: 16,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Cost Price',
                          style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                      Text('K${cost.toStringAsFixed(2)}',
                          style: const TextStyle(
                              color: ShopColors.text,
                              fontSize: 16,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Profit / Item',
                          style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                      Text('+K${(price - cost).toStringAsFixed(2)}',
                          style: const TextStyle(
                              color: ShopColors.green,
                              fontSize: 16,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ValuationGrid extends StatelessWidget {
  const _ValuationGrid({
    required this.totalUnits,
    required this.price,
    required this.cost,
    required this.variantCount,
  });
  final int totalUnits;
  final double price;
  final double cost;
  final int variantCount;

  @override
  Widget build(BuildContext context) {
    final retail = totalUnits * price;
    final capital = totalUnits * cost;
    final profit = retail - capital;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Inventory & Capital Valuation',
            style: TextStyle(color: ShopColors.text, fontSize: 15, fontWeight: FontWeight.w800)),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _tile('Total Stock', '$totalUnits pcs',
                  '$variantCount active variants', Icons.inventory_2_outlined, ShopColors.primary),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _tile('Potential Revenue', 'K${_fmt(retail)}',
                  '$totalUnits × K${_fmt(price)} retail', Icons.payments_outlined, ShopColors.orange),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _tile('Tied Capital (Cost)', 'K${_fmt(capital)}',
                  '$totalUnits pcs × K${_fmt(cost)} cost', Icons.account_balance_wallet_outlined,
                  ShopColors.muted),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _tile('Projected Profit', 'K${_fmt(profit)}',
                  'Gross upon complete sell', Icons.savings_outlined, ShopColors.green),
            ),
          ],
        ),
      ],
    );
  }

  Widget _tile(String label, String value, String note, IconData icon, Color color) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: ShopColors.outline.withValues(alpha: .3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, color: color, size: 16),
            const Spacer(),
          ],
        ),
        const SizedBox(height: 8),
        Text(value,
            style: TextStyle(color: color, fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
        const SizedBox(height: 4),
        Text(note, style: const TextStyle(color: ShopColors.outline, fontSize: 10)),
      ],
    ),
  );

  String _fmt(double value) {
    final rounded = value.roundToDouble();
    final isWhole = (rounded - value).abs() < 0.005;
    return isWhole
        ? rounded.toStringAsFixed(0)
        : value.toStringAsFixed(2);
  }
}

class _VariantBreakdown extends StatelessWidget {
  const _VariantBreakdown({
    required this.variants,
    required this.selectedId,
    required this.stockOf,
    required this.onAdjust,
    required this.onEdit,
    required this.onDelete,
  });
  final List<Map<String, dynamic>> variants;
  final String? selectedId;
  final int Function(Map<String, dynamic>) stockOf;
  final ValueChanged<String> onAdjust;
  final ValueChanged<Map<String, dynamic>> onEdit;
  final ValueChanged<Map<String, dynamic>> onDelete;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(color: Color(0x0A192033), blurRadius: 7, offset: Offset(0, 2)),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Variant Inventory Breakdown',
            style: TextStyle(color: ShopColors.text, fontSize: 15, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        const Text('All active size & colour combinations',
            style: TextStyle(color: ShopColors.muted, fontSize: 11)),
        const SizedBox(height: 10),
        if (variants.isEmpty)
          const Text('No variants yet.',
              style: TextStyle(color: ShopColors.muted, fontSize: 12))
        else
          for (final variant in variants)
            _row(variant),
      ],
    ),
  );

  Widget _row(Map<String, dynamic> variant) {
    final stock = stockOf(variant);
    final selected = variant['id'] == selectedId;
    final size = (variant['size'] as String? ?? '').toString();
    final colour = (variant['color'] as String? ?? '').toString();
    String status = 'In Stock';
    Color statusColor = ShopColors.green;
    if (stock <= 5) {
      status = 'Low Stock';
      statusColor = ShopColors.orange;
    } else if (stock >= 40) {
      status = 'High Demand';
      statusColor = ShopColors.green;
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: ShopColors.pale,
        borderRadius: BorderRadius.circular(10),
        border: selected
            ? Border.all(color: ShopColors.primary.withValues(alpha: .4), width: 1.5)
            : null,
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: selected ? ShopColors.primary : ShopColors.paleBlue,
              borderRadius: BorderRadius.circular(9),
            ),
            alignment: Alignment.center,
            child: Text(size,
                style: TextStyle(
                    color: selected ? Colors.white : ShopColors.primary,
                    fontSize: 14,
                    fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text('Size $size',
                        style: const TextStyle(
                            color: ShopColors.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w700)),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: ShopColors.paleBlue,
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(colour,
                          style: const TextStyle(
                              color: ShopColors.primary,
                              fontSize: 10,
                              fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(status,
                    style: TextStyle(
                        color: statusColor, fontSize: 11, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
          Text('$stock pcs',
              style: const TextStyle(
                  color: ShopColors.text, fontSize: 14, fontWeight: FontWeight.w800)),
          const SizedBox(width: 6),
          PopupMenuButton<String>(
            tooltip: 'Variant actions',
            icon: Icon(Icons.more_vert_rounded,
                color: selected ? ShopColors.primary : ShopColors.muted, size: 20),
            onSelected: (value) {
              final id = variant['id'] as String;
              if (value == 'adjust') onAdjust(id);
              if (value == 'edit') onEdit(variant);
              if (value == 'delete') onDelete(variant);
            },
            itemBuilder: (_) => const [
              PopupMenuItem<String>(
                value: 'adjust',
                child: Row(
                  children: [
                    Icon(Icons.tune_rounded, size: 18, color: ShopColors.primary),
                    SizedBox(width: 8),
                    Text('Adjust stock'),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'edit',
                child: Row(
                  children: [
                    Icon(Icons.edit_rounded, size: 18, color: ShopColors.primary),
                    SizedBox(width: 8),
                    Text('Edit'),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(Icons.delete_outline_rounded, size: 18, color: ShopColors.red),
                    SizedBox(width: 8),
                    Text('Delete'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AdjustmentPanel extends StatelessWidget {
  const _AdjustmentPanel({
    super.key,
    required this.variant,
    required this.currentStock,
    required this.controller,
    required this.mode,
    required this.reasons,
    required this.reason,
    required this.saving,
    required this.onModeChanged,
    required this.onReasonChanged,
    required this.onSave,
  });

  final Map<String, dynamic>? variant;
  final int currentStock;
  final TextEditingController controller;
  final String mode;
  final List<String> reasons;
  final String reason;
  final bool saving;
  final ValueChanged<String> onModeChanged;
  final ValueChanged<String> onReasonChanged;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final label = variant == null
        ? 'No variant selected'
        : 'Size ${variant!['size'] ?? ''} • ${variant!['color'] ?? ''}';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: ShopColors.primary.withValues(alpha: .25), width: 1.5),
        boxShadow: const [
          BoxShadow(color: Color(0x0A192033), blurRadius: 7, offset: Offset(0, 2)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text('Manual Stock Adjustment',
                    style: TextStyle(
                        color: ShopColors.text, fontSize: 15, fontWeight: FontWeight.w800)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: ShopColors.paleBlue,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(label,
                    style: const TextStyle(
                        color: ShopColors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 4),
          const Text('Update inventory count with cashier audit log',
              style: TextStyle(color: ShopColors.muted, fontSize: 11)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Current Variant Stock',
                          style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                      SizedBox(height: 2),
                      Text('Unit Cost / Retail shown in profile',
                          style: TextStyle(color: ShopColors.outline, fontSize: 10)),
                    ],
                  ),
                ),
                Text('$currentStock pcs',
                    style: const TextStyle(
                        color: ShopColors.primary,
                        fontSize: 18,
                        fontWeight: FontWeight.w800)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _modeButton('Set Quantity (=)', 'set'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _modeButton('Adjust Delta (+/-)', 'delta'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('New Stock Count (pcs)',
              style: TextStyle(color: ShopColors.muted, fontSize: 11)),
          const SizedBox(height: 6),
          TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: shopInputDecoration(mode == 'set' ? 'e.g. 50' : 'e.g. -2 or +10'),
          ),
          const SizedBox(height: 12),
          const Text('Adjustment Reason',
              style: TextStyle(color: ShopColors.muted, fontSize: 11)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(10),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: reason,
                isExpanded: true,
                icon: const Icon(Icons.arrow_drop_down_rounded, color: ShopColors.muted),
                style: const TextStyle(color: ShopColors.text, fontSize: 13),
                items: [
                  for (final option in reasons)
                    DropdownMenuItem(value: option, child: Text(option)),
                ],
                onChanged: (value) {
                  if (value != null) onReasonChanged(value);
                },
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Row(
              children: [
                Icon(Icons.history_toggle_off_rounded, color: ShopColors.green, size: 15),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                      'Audit note: recorded with timestamp, cashier & reason.',
                      style: TextStyle(color: ShopColors.muted, fontSize: 10)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 46,
            child: FilledButton.icon(
              onPressed: saving ? null : onSave,
              icon: saving
                  ? const SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.check_rounded, size: 18),
              label: Text(saving ? 'Saving...' : 'Save Adjustment',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(
                backgroundColor: ShopColors.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _modeButton(String label, String value) => Material(
    color: mode == value ? ShopColors.primaryContainer : ShopColors.pale,
    borderRadius: BorderRadius.circular(9),
    child: InkWell(
      onTap: () => onModeChanged(value),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        alignment: Alignment.center,
        child: Text(label,
            textAlign: TextAlign.center,
            style: TextStyle(
                color: mode == value ? Colors.white : ShopColors.muted,
                fontSize: 12,
                fontWeight: FontWeight.w700)),
      ),
    ),
  );
}

class _MovementHistory extends StatelessWidget {
  const _MovementHistory({required this.movements});
  final List<Map<String, dynamic>> movements;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Stock Movement History',
          style: TextStyle(color: ShopColors.text, fontSize: 15, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(color: Color(0x0A192033), blurRadius: 7, offset: Offset(0, 2)),
          ],
        ),
        child: movements.isEmpty
            ? const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No stock movements recorded yet.',
                    style: TextStyle(color: ShopColors.muted, fontSize: 12)),
              )
            : Column(
                children: [
                  for (var i = 0; i < movements.length; i++) ...[
                    if (i > 0)
                      const Divider(height: 1, color: ShopColors.pale),
                    _movementRow(movements[i]),
                  ],
                ],
              ),
      ),
    ],
  );

  Widget _movementRow(Map<String, dynamic> movement) {
    final delta = (movement['quantity_delta'] as num?)?.toInt() ?? 0;
    final type = (movement['movement_type'] as String? ?? 'adjustment').toString();
    final reason = (movement['reason'] as String? ?? '').toString();
    final actor = (movement['actor'] as String? ?? '').toString();
    final when = (movement['created_at'] as String? ?? '').toString();
    final isSale = type == 'sale';
    final color = delta >= 0 ? ShopColors.green : ShopColors.orange;
    final sign = delta >= 0 ? '+' : '';
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: delta >= 0 ? ShopColors.greenPale : ShopColors.pale,
              shape: BoxShape.circle,
            ),
            child: Icon(
              isSale
                  ? Icons.point_of_sale_rounded
                  : delta >= 0
                  ? Icons.local_shipping_rounded
                  : Icons.tune_rounded,
              color: delta >= 0 ? ShopColors.green : ShopColors.orange,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(reason.isEmpty ? type : reason,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: ShopColors.text, fontSize: 13, fontWeight: FontWeight.w700)),
                Text(_whenLabel(when, actor),
                    style: const TextStyle(color: ShopColors.muted, fontSize: 10)),
              ],
            ),
          ),
          Text('$sign$delta pcs',
              style: TextStyle(color: color, fontSize: 14, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  String _whenLabel(String iso, String actor) {
    if (iso.isEmpty) return actor;
    final dt = DateTime.tryParse(iso);
    final when = dt == null ? iso : '${dt.toLocal()}';
    return actor.isEmpty ? when : '$when · $actor';
  }
}

class _BottomActions extends StatelessWidget {
  const _BottomActions({required this.onAdjust, required this.onRestock});
  final VoidCallback onAdjust;
  final VoidCallback onRestock;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
    decoration: const BoxDecoration(
      color: Colors.white,
      boxShadow: [
        BoxShadow(color: Color(0x0A192033), blurRadius: 10, offset: Offset(0, -3)),
      ],
    ),
    child: Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 50,
            child: OutlinedButton.icon(
              onPressed: onAdjust,
              icon: const Icon(Icons.tune_rounded, size: 18),
              label: const Text('Adjust Stock',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              style: OutlinedButton.styleFrom(
                foregroundColor: ShopColors.primary,
                side: const BorderSide(color: ShopColors.primary),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: onRestock,
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
              label: const Text('Order Restock',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(
                backgroundColor: ShopColors.orange,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}