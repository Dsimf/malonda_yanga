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
      final targetId = widget.productId.trim();
      Map<String, dynamic>? product;
      for (final candidate in products) {
        if ((candidate['id'] as String? ?? '').toString().trim() == targetId) {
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

  List<Map<String, dynamic>> get _variants {
    final raw = ((_product?['variants'] as List?) ?? const [])
        .cast<Map<String, dynamic>>();
    final targetId = widget.productId.trim();
    return raw.where((variant) {
      final owner = (variant['product_id'] as String? ?? '').toString().trim();
      return owner.isEmpty || owner == targetId;
    }).toList();
  }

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
            _AppBar(
              title: product?['name'] as String? ?? 'Variant Stock',
              sku: product?['sku'] as String? ?? '',
            ),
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
                        _ContextBar(
                          variantCount: _variants.length,
                          onShare: () => showShopMessage(
                              context, 'Share report for ${product['name'] ?? 'product'}.'),
                          onEdit: () =>
                              showShopMessage(context, 'Edit subcategory options.'),
                        ),
                        const SizedBox(height: 10),
                        _ProfileCard(
                          product: product,
                          totalUnits: _totalUnits,
                          variantCount: _variants.length,
                        ),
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
                          price: _price,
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
                          price: _price,
                          cost: _cost,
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
                        _MovementHistory(
                          movements: _movements,
                          variants: _variants,
                        ),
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
  const _AppBar({required this.title, required this.sku});
  final String title;
  final String sku;

  @override
  Widget build(BuildContext context) => Container(
    height: 60,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    color: ShopColors.primaryContainer,
    child: Row(
      children: [
        IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 24),
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 2),
        const ShopBrandLogo(size: 30, backgroundColor: Colors.white),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            sku.isEmpty ? title : '$title ($sku)',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
                color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          onPressed: () => Navigator.pushNamed(context, '/sales'),
          icon: const Icon(Icons.shopping_cart_outlined, color: Colors.white, size: 22),
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 2),
        CircleAvatar(
          radius: 15,
          backgroundColor: ShopColors.primary,
          child: IconButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.pushNamed(context, '/settings'),
            icon: const Icon(Icons.person_outline_rounded, color: Colors.white, size: 17),
          ),
        ),
      ],
    ),
  );
}

class _ContextBar extends StatelessWidget {
  const _ContextBar({
    required this.variantCount,
    required this.onShare,
    required this.onEdit,
  });
  final int variantCount;
  final VoidCallback onShare;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Row(
          children: [
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: ShopColors.green.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: const BoxDecoration(
                          color: ShopColors.green, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text('Active Subcategory • $variantCount Variants',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: ShopColors.green,
                              fontSize: 11,
                              fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: ShopColors.pale,
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Text('POS Synced',
                  style: TextStyle(color: ShopColors.muted, fontSize: 11)),
            ),
          ],
        ),
      ),
      _circleAction(Icons.share_rounded, onShare),
      const SizedBox(width: 6),
      _circleAction(Icons.edit_rounded, onEdit),
    ],
  );

  Widget _circleAction(IconData icon, VoidCallback onTap) => Material(
        color: ShopColors.pale,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, size: 20, color: ShopColors.primaryContainer),
          ),
        ),
      );
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.product,
    required this.totalUnits,
    required this.variantCount,
  });
  final Map<String, dynamic> product;
  final int totalUnits;
  final int variantCount;

  @override
  Widget build(BuildContext context) {
    final name = (product['name'] as String? ?? '').toString();
    final sku = (product['sku'] as String? ?? '').toString();
    final category = (product['category'] as String? ?? '').toString();
    final imageUrl = (product['image_url'] as String? ?? '').toString();
    final price = (product['price'] as num?)?.toDouble() ?? 0;
    final cost = (product['cost'] as num?)?.toDouble() ?? 0;
    final margin = price - cost;
    final marginPct = price > 0 ? (margin / price * 100) : 0;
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
            children: [
              const Text('Inventory',
                  style: TextStyle(color: ShopColors.muted, fontSize: 11)),
              const Icon(Icons.chevron_right_rounded,
                  color: ShopColors.muted, size: 14),
              Flexible(
                child: Text(category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
              ),
              const Icon(Icons.chevron_right_rounded,
                  color: ShopColors.muted, size: 14),
              Flexible(
                child: Text(name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: ShopColors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 112,
                      height: 128,
                      color: ShopColors.pale,
                      child: imageUrl.isNotEmpty
                          ? Image.network(imageUrl,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const Icon(
                                  Icons.checkroom_rounded,
                                  color: ShopColors.muted,
                                  size: 40))
                          : const Icon(Icons.checkroom_rounded,
                              color: ShopColors.muted, size: 40),
                    ),
                  ),
                  Positioned(
                    right: 4,
                    bottom: 4,
                    child: Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: ShopColors.text.withValues(alpha: .8),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text('$variantCount Variants',
                          style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: ShopColors.primary.withValues(alpha: .10),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(sku.toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: ShopColors.primaryContainer,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800)),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: ShopColors.green.withValues(alpha: .12),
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
                      width: double.infinity,
                      padding:
                          const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: ShopColors.pale,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.qr_code_scanner_rounded,
                              color: ShopColors.primary, size: 16),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(sku,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: ShopColors.text,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 3),
                    const Text('Shared barcode for all sizes/colours',
                        style: TextStyle(color: ShopColors.muted, fontSize: 10)),
                    const SizedBox(height: 8),
                    const Text('RETAIL PRICE',
                        style: TextStyle(
                            color: ShopColors.muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: .5)),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text('K${price.toStringAsFixed(2)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: ShopColors.primaryContainer,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800)),
                        ),
                        const SizedBox(width: 4),
                        const Text('/ unit',
                            style: TextStyle(
                                color: ShopColors.muted, fontSize: 12)),
                      ],
                    ),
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
                      const Text('Cost Price',
                          style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                      Text('K${cost.toStringAsFixed(2)}',
                          style: const TextStyle(
                              color: ShopColors.text,
                              fontSize: 15,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text('Profit Margin',
                          style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          const Icon(Icons.trending_up_rounded,
                              color: ShopColors.green, size: 16),
                          const SizedBox(width: 3),
                          Text('K${margin.toStringAsFixed(2)}',
                              style: const TextStyle(
                                  color: ShopColors.green,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800)),
                          Text(' (${marginPct.toStringAsFixed(1)}%)',
                              style: const TextStyle(
                                  color: ShopColors.muted, fontSize: 11)),
                        ],
                      ),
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
        Row(
          children: [
            const Expanded(
              child: Text('Inventory & Capital Valuation',
                  style: TextStyle(
                      color: ShopColors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w800)),
            ),
            const Text('ZMW Audit',
                style: TextStyle(color: ShopColors.muted, fontSize: 11)),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _tile('Total Subcategory Stock', '$totalUnits pcs',
                  '$variantCount active variants', Icons.inventory_2_outlined,
                  ShopColors.primary, ShopColors.primary, true),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _tile('Potential Revenue', 'K${_fmt(retail)}',
                  '$totalUnits × K${_fmt(price)} retail', Icons.payments_outlined,
                  ShopColors.orange, ShopColors.orange, false),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _tile('Tied Capital (Cost)', 'K${_fmt(capital)}',
                  '$totalUnits pcs × K${_fmt(cost)} cost',
                  Icons.account_balance_wallet_outlined, ShopColors.muted,
                  ShopColors.muted, false),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _tile('Projected Profit', 'K${_fmt(profit)}',
                  'Gross upon complete sell', Icons.savings_outlined,
                  ShopColors.green, ShopColors.green, false),
            ),
          ],
        ),
      ],
    );
  }

  Widget _tile(String label, String value, String note, IconData icon, Color color,
          Color valueColor, bool bigValue) =>
      Container(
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
                Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: ShopColors.muted, fontSize: 11)),
                ),
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: .12),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: color, size: 16),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value,
                  maxLines: 1,
                  style: TextStyle(
                      color: valueColor,
                      fontSize: bigValue ? 24 : 18,
                      fontWeight: FontWeight.w800)),
            ),
            const SizedBox(height: 2),
            Text(note,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: ShopColors.muted, fontSize: 10)),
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
    required this.price,
    required this.onAdjust,
    required this.onEdit,
    required this.onDelete,
  });
  final List<Map<String, dynamic>> variants;
  final String? selectedId;
  final int Function(Map<String, dynamic>) stockOf;
  final double price;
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
        Row(
          children: [
            const Expanded(
              child: Text('Variant Inventory Breakdown',
                  style: TextStyle(
                      color: ShopColors.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w800)),
            ),
            _smallAddButton('Size'),
            const SizedBox(width: 6),
            _smallAddButton('Colour'),
          ],
        ),
        const SizedBox(height: 2),
        const Text('All active size & colour combinations',
            style: TextStyle(color: ShopColors.muted, fontSize: 11)),
        const SizedBox(height: 10),
        if (variants.isEmpty)
          const Text('No variants yet.',
              style: TextStyle(color: ShopColors.muted, fontSize: 12))
        else
          for (final variant in variants)
            _row(context, variant),
      ],
    ),
  );

  Widget _smallAddButton(String label) => Material(
        color: ShopColors.primary.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: () {},
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.add_rounded, size: 14, color: ShopColors.primaryContainer),
                const SizedBox(width: 3),
                Text(label,
                    style: const TextStyle(
                        color: ShopColors.primaryContainer,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );

  static String _sizeName(String size) {
    switch (size.toUpperCase()) {
      case 'S':
        return 'Small';
      case 'M':
        return 'Medium';
      case 'L':
        return 'Large';
      case 'XL':
        return 'Extra Large';
      default:
        return size;
    }
  }

  Widget _row(BuildContext context, Map<String, dynamic> variant) {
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
    return GestureDetector(
      onLongPress: () => _showVariantActions(context, variant),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: ShopColors.pale,
          borderRadius: BorderRadius.circular(10),
          border: selected
              ? Border.all(color: ShopColors.primary.withValues(alpha: .45), width: 1.5)
              : null,
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: selected ? ShopColors.primaryContainer : ShopColors.pale,
                borderRadius: BorderRadius.circular(9),
              ),
              alignment: Alignment.center,
              child: Text(size,
                  style: TextStyle(
                      color: selected ? Colors.white : ShopColors.text,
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
                      Flexible(
                        child: Text(_sizeName(size),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                color: ShopColors.text,
                                fontSize: 13,
                                fontWeight:
                                    selected ? FontWeight.w700 : FontWeight.w600)),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: ShopColors.pale,
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(colour,
                            style: const TextStyle(
                                color: ShopColors.muted,
                                fontSize: 10,
                                fontWeight: FontWeight.w600)),
                      ),
                      if (selected) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: ShopColors.green.withValues(alpha: .12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text('Selected',
                              style: TextStyle(
                                  color: ShopColors.green,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text('Retail: K${price.toStringAsFixed(2)}',
                      style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('$stock pcs',
                    style: TextStyle(
                        color: status == 'Low Stock' ? ShopColors.orange : ShopColors.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w800)),
                Text(status,
                    style: TextStyle(
                        color: statusColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(width: 8),
            Material(
              color: selected ? ShopColors.primaryContainer : ShopColors.pale,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                onTap: () => onAdjust(variant['id'] as String),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  child: Text('Adjust',
                      style: TextStyle(
                          color: selected ? Colors.white : ShopColors.primaryContainer,
                          fontSize: 11,
                          fontWeight: FontWeight.w700)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showVariantActions(BuildContext context, Map<String, dynamic> variant) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_rounded, color: ShopColors.primary),
              title: const Text('Edit variant'),
              onTap: () {
                Navigator.pop(sheetContext);
                onEdit(variant);
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, color: ShopColors.red),
              title: const Text('Delete variant'),
              onTap: () {
                Navigator.pop(sheetContext);
                onDelete(variant);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AdjustmentPanel extends StatelessWidget {
  const _AdjustmentPanel({
    super.key,
    required this.variant,
    required this.currentStock,
    required this.price,
    required this.cost,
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
  final double price;
  final double cost;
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Flexible(
                          child: Text('Manual Stock Adjustment',
                              style: TextStyle(
                                  color: ShopColors.text,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800)),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: ShopColors.primary.withValues(alpha: .10),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(label,
                              style: const TextStyle(
                                  color: ShopColors.primaryContainer,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    const Text('Update inventory count with cashier audit log',
                        style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: ShopColors.primary.withValues(alpha: .10),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.tune_rounded,
                    color: ShopColors.primaryContainer, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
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
                      const Text('Current Variant Stock',
                          style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                      Text('$currentStock pcs',
                          style: const TextStyle(
                              color: ShopColors.primaryContainer,
                              fontSize: 22,
                              fontWeight: FontWeight.w800)),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    const Text('Unit Cost / Retail',
                        style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                    Text('K${cost.toStringAsFixed(0)} / K${price.toStringAsFixed(0)}',
                        style: const TextStyle(
                            color: ShopColors.text,
                            fontSize: 13,
                            fontWeight: FontWeight.w700)),
                  ],
                ),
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
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  decoration:
                      shopInputDecoration(mode == 'set' ? 'e.g. 50' : 'e.g. -2 or +10'),
                ),
              ),
              const SizedBox(width: 8),
              _stepButton(Icons.remove_rounded, () => _step(-1)),
              const SizedBox(width: 6),
              _stepButton(Icons.add_rounded, () => _step(1)),
            ],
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

  void _step(int delta) {
    final current = int.tryParse(controller.text.trim()) ?? currentStock;
    final next = (current + delta).clamp(0, 1000000);
    controller.text = '$next';
    controller.selection =
        TextSelection.collapsed(offset: controller.text.length);
  }

  Widget _stepButton(IconData icon, VoidCallback onTap) => Material(
        color: ShopColors.pale,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(icon, color: ShopColors.primaryContainer, size: 20),
          ),
        ),
      );
}

class _MovementHistory extends StatelessWidget {
  const _MovementHistory({required this.movements, required this.variants});
  final List<Map<String, dynamic>> movements;
  final List<Map<String, dynamic>> variants;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text('Stock Movement History',
                style: TextStyle(
                    color: ShopColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800)),
          ),
          TextButton(
            onPressed: () {},
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text('View All Log',
                style: TextStyle(
                    color: ShopColors.primaryContainer,
                    fontSize: 11,
                    fontWeight: FontWeight.w700)),
          ),
        ],
      ),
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
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Center(
                  child: Text('No stock movements yet.',
                      style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                ),
              )
            : Column(
                children: [
                  for (final movement in movements) _row(movement),
                ],
              ),
      ),
    ],
  );

  String _typeLabel(String type) {
    switch (type) {
      case 'sale':
        return 'Sale';
      case 'restock':
        return 'Restock';
      case 'intake':
        return 'Stock Intake';
      case 'adjustment':
        return 'Stock Adjustment';
      default:
        return type.isEmpty ? 'Movement' : type;
    }
  }

  String _variantLabel(String variantId) {
    if (variantId.isEmpty) return '';
    for (final variant in variants) {
      if ((variant['id'] as String? ?? '').toString() == variantId) {
        final size = (variant['size'] as String? ?? '').toString();
        final colour = (variant['color'] as String? ?? '').toString();
        return [size, colour].where((part) => part.isNotEmpty).join(' • ');
      }
    }
    return '';
  }

  String _whenLabel(String when) {
    if (when.isEmpty) return '';
    return when.length >= 16 ? when.substring(0, 16) : when;
  }

  Widget _row(Map<String, dynamic> movement) {
    final delta = (movement['quantity_delta'] as num?)?.toInt() ?? 0;
    final type = (movement['movement_type'] as String? ?? 'adjustment').toString();
    final reason = (movement['reason'] as String? ?? '').toString().trim();
    final note = (movement['note'] as String? ?? '').toString().trim();
    final actor = (movement['actor'] as String? ?? '').toString().trim();
    final when = (movement['created_at'] as String? ?? '').toString();
    final variantId = (movement['variant_id'] as String? ?? '').toString();

    final isSale = type == 'sale';
    final color = isSale
        ? ShopColors.orange
        : (delta >= 0 ? ShopColors.green : ShopColors.primaryContainer);
    final icon = isSale
        ? Icons.point_of_sale_outlined
        : (delta >= 0 ? Icons.local_shipping_outlined : Icons.tune_rounded);
    final sign = delta >= 0 ? '+' : '';

    final title =
        isSale ? 'Sale' : (reason.isNotEmpty ? reason : _typeLabel(type));
    final variantLabel = _variantLabel(variantId);
    final detail = [
      if (variantLabel.isNotEmpty) variantLabel,
      if (actor.isNotEmpty) actor,
    ].join(' • ');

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
              color: color.withValues(alpha: .1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: ShopColors.text,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
                if (when.isNotEmpty)
                  Text(_whenLabel(when),
                      style: const TextStyle(
                          color: ShopColors.muted, fontSize: 9)),
                if (detail.isNotEmpty)
                  Text(detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: ShopColors.primaryContainer,
                          fontSize: 10,
                          fontWeight: FontWeight.w600)),
                if (note.isNotEmpty)
                  Text(note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: ShopColors.muted, fontSize: 9)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text('$sign$delta pcs',
              style: TextStyle(
                  color: color, fontSize: 12, fontWeight: FontWeight.w800)),
        ],
      ),
    );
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
            height: 52,
            child: FilledButton.icon(
              onPressed: onAdjust,
              icon: const Icon(Icons.tune_rounded, size: 20),
              label: const Text('Adjust Stock',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              style: FilledButton.styleFrom(
                backgroundColor: ShopColors.pale,
                foregroundColor: ShopColors.primaryContainer,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: onRestock,
              icon: const Icon(Icons.add_shopping_cart_rounded, size: 20),
              label: const Text('Order Restock',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(
                backgroundColor: ShopColors.orange,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}