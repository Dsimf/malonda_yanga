import 'package:flutter/material.dart';

import '../pages/inventory_page.dart' show routeObserver;
import '../services/api_client.dart';
import '../widgets/shop_ui.dart';

/// Inventory redesigned as a Category -> Subcategory/Product hierarchy with
/// shared-SKU cards and variant previews. Tapping a card opens the variant
/// stock management screen.
class InventoryGroupedPage extends StatefulWidget {
  const InventoryGroupedPage({super.key});

  @override
  State<InventoryGroupedPage> createState() => _InventoryGroupedPageState();
}

class _InventoryGroupedPageState extends State<InventoryGroupedPage> with RouteAware {
  final _searchController = TextEditingController();
  String _query = '';
  String _category = 'All Items';
  List<Map<String, dynamic>> _products = [];
  List<Map<String, dynamic>> _categories = [];
  bool _loading = true;
  String? _errorMessage;
  bool _reloadInFlight = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ApiClient.isEmployee) {
        Navigator.pushNamedAndRemoveUntil(context, '/sales', (route) => false);
      }
    });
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
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didPopNext() {
    if (_reloadInFlight) return;
    _reloadInFlight = true;
    _load().whenComplete(() => _reloadInFlight = false);
  }

  Future<void> _load() async {
    setState(() {
      _loading = _products.isEmpty;
      _errorMessage = null;
    });
    try {
      final results = await Future.wait([
        ApiClient.products(),
        ApiClient.categories(),
      ]);
      if (!mounted) return;
      setState(() {
        _products = (results[0] as List).cast<Map<String, dynamic>>();
        _categories = (results[1] as List).cast<Map<String, dynamic>>();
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

  String _categoryOf(Map<String, dynamic> product) {
    final category = (product['category'] as String? ?? '').trim();
    return category.isEmpty ? 'Uncategorized' : category;
  }

  List<Map<String, dynamic>> get _filtered {
    final query = _query.trim().toLowerCase();
    return _products.where((product) {
      final matchesCategory =
          _category == 'All Items' || _categoryOf(product) == _category;
      final name = (product['name'] as String? ?? '').toLowerCase();
      final sku = (product['sku'] as String? ?? '').toLowerCase();
      final matchesQuery =
          query.isEmpty || name.contains(query) || sku.contains(query);
      return matchesCategory && matchesQuery;
    }).toList();
  }

  Map<String, List<Map<String, dynamic>>> get _grouped {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final product in _filtered) {
      grouped.putIfAbsent(_categoryOf(product), () => []).add(product);
    }
    return grouped;
  }

  static double? _parseAmount(String input) {
    final value = input.trim().replaceAll(',', '.');
    if (value.isEmpty) return null;
    return double.tryParse(value);
  }

  static String _amountText(Object? value) {
    if (value is num) return value.toString();
    return (value as String? ?? '').toString();
  }

  Future<void> _editProduct(Map<String, dynamic> product) async {
    final id = (product['id'] as String? ?? '').toString();
    if (id.isEmpty) return;
    final nameCtrl =
        TextEditingController(text: (product['name'] as String? ?? '').toString());
    final categoryCtrl =
        TextEditingController(text: (product['category'] as String? ?? '').toString());
    final skuCtrl =
        TextEditingController(text: (product['sku'] as String? ?? '').toString());
    final costCtrl = TextEditingController(text: _amountText(product['cost']));
    final priceCtrl = TextEditingController(text: _amountText(product['price']));

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Edit product',
            style: TextStyle(fontWeight: FontWeight.w800, color: ShopColors.text)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: shopInputDecoration('Product name'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: categoryCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: shopInputDecoration('Category'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: skuCtrl,
                decoration: shopInputDecoration('SKU / Barcode'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: costCtrl,
                      keyboardType: TextInputType.number,
                      decoration: shopInputDecoration('Cost'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: priceCtrl,
                      keyboardType: TextInputType.number,
                      decoration: shopInputDecoration('Price'),
                    ),
                  ),
                ],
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

    final name = nameCtrl.text.trim();
    final category = categoryCtrl.text.trim();
    final sku = skuCtrl.text.trim();
    final cost = _parseAmount(costCtrl.text);
    final price = _parseAmount(priceCtrl.text);
    nameCtrl.dispose();
    categoryCtrl.dispose();
    skuCtrl.dispose();
    costCtrl.dispose();
    priceCtrl.dispose();

    if (confirmed != true || !mounted) return;
    if (name.isEmpty) {
      showShopMessage(context, 'Enter a product name.');
      return;
    }
    if (sku.isEmpty) {
      showShopMessage(context, 'Enter a SKU or barcode.');
      return;
    }
    if (price == null || price <= 0) {
      showShopMessage(context, 'Enter a valid price greater than 0.');
      return;
    }
    final body = <String, Object?>{
      'name': name,
      'category': category,
      'sku': sku,
      'price': price,
    };
    if (cost != null && cost >= 0) body['cost'] = cost;
    try {
      await ApiClient.updateProduct(id, body);
      if (!mounted) return;
      showShopMessage(context, 'Product updated.');
      await _load();
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    }
  }

  Future<void> _deleteProduct(Map<String, dynamic> product) async {
    final id = (product['id'] as String? ?? '').toString();
    if (id.isEmpty) return;
    final name = (product['name'] as String? ?? '').toString();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete product',
            style: TextStyle(fontWeight: FontWeight.w800, color: ShopColors.text)),
        content: Text(
          'Delete "$name"? This removes the product and all of its variants. '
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
      await ApiClient.deleteProduct(id);
      if (!mounted) return;
      showShopMessage(context, 'Product deleted.');
      await _load();
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) => ShopScaffold(
    selectedIndex: 1,
    role: ApiClient.role,
    body: Column(
      children: [
        const _InventoryAppBar(),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: 'Search categories, products, or SKU...',
                  prefixIcon: const Icon(Icons.search_rounded, color: ShopColors.muted),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.close_rounded, color: ShopColors.muted),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: ShopColors.primary, width: 1.3),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _CategoryPills(
                categories: _categories,
                selected: _category,
                onSelect: (value) => setState(() => _category = value),
              ),
              const SizedBox(height: 14),
              if (!_loading && _errorMessage == null && _products.isNotEmpty) ...[
                _MetricStrip(products: _products),
                const SizedBox(height: 8),
              ],
              if (_loading)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: CircularProgressIndicator(),
                  ),
                )
              else if (_errorMessage != null)
                Column(
                  children: [
                    Text(_errorMessage!, textAlign: TextAlign.center),
                    TextButton(onPressed: _load, child: const Text('Try again')),
                  ],
                )
              else if (_filtered.isEmpty)
                const _EmptyState()
              else
                ..._grouped.entries.map(
                  (entry) => _CategoryGroup(
                    category: entry.key,
                    products: entry.value,
                    onTapProduct: (product) => Navigator.pushNamed(
                      context,
                      '/inventory/variant',
                      arguments: product['id'],
                    ),
                    onEditProduct: _editProduct,
                    onDeleteProduct: _deleteProduct,
                  ),
                ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
          decoration: const BoxDecoration(
            color: ShopColors.surface,
            boxShadow: [
              BoxShadow(color: Color(0x0A192033), blurRadius: 10, offset: Offset(0, -3)),
            ],
          ),
          child: SizedBox(
            height: 52,
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: () => Navigator.pushNamed(context, '/product/new'),
              icon: const Icon(Icons.add_rounded, size: 22),
              label: const Text('Add Product / Subcategory',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              style: FilledButton.styleFrom(
                backgroundColor: ShopColors.primary,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _InventoryAppBar extends StatelessWidget {
  const _InventoryAppBar();

  @override
  Widget build(BuildContext context) => Container(
    height: 56,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    color: ShopColors.primary,
    child: Row(
      children: [
        const Expanded(
          child: ShopHeaderBrand(
            title: 'Inventory',
            logoSize: 34,
            nameStyle: TextStyle(
                color: ShopColors.paleBlue,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                letterSpacing: .5),
            titleStyle: TextStyle(
                color: Colors.white, fontSize: 16, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          onPressed: () {},
          icon: const Icon(Icons.notifications_none_rounded, color: Colors.white, size: 22),
          visualDensity: VisualDensity.compact,
        ),
        IconButton(
          onPressed: () => Navigator.pushNamed(context, '/sales'),
          icon: const Icon(Icons.shopping_cart_outlined, color: Colors.white, size: 22),
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 4),
        CircleAvatar(
          radius: 17,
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

class _CategoryPills extends StatelessWidget {
  const _CategoryPills({
    required this.categories,
    required this.selected,
    required this.onSelect,
  });
  final List<Map<String, dynamic>> categories;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final totalProducts =
        categories.fold<int>(0, (sum, c) => sum + ((c['products'] as num?)?.toInt() ?? 0));
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _pill('All Items ($totalProducts)', 'All Items'),
          for (final category in categories)
            _pill((category['name'] as String? ?? '').toString(),
                (category['name'] as String? ?? '').toString()),
        ],
      ),
    );
  }

  Widget _pill(String label, String value) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Material(
      color: selected == value ? ShopColors.primary : Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: () => onSelect(value),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Text(label,
              style: TextStyle(
                  color: selected == value ? Colors.white : ShopColors.muted,
                  fontSize: 12,
                  fontWeight: FontWeight.w700)),
        ),
      ),
    ),
  );
}

class _CategoryGroup extends StatelessWidget {
  const _CategoryGroup({
    required this.category,
    required this.products,
    required this.onTapProduct,
    required this.onEditProduct,
    required this.onDeleteProduct,
  });
  final String category;
  final List<Map<String, dynamic>> products;
  final ValueChanged<Map<String, dynamic>> onTapProduct;
  final ValueChanged<Map<String, dynamic>> onEditProduct;
  final ValueChanged<Map<String, dynamic>> onDeleteProduct;

  @override
  Widget build(BuildContext context) {
    final units = products.fold<int>(0, (sum, p) => sum + ((p['quantity'] as num?)?.toInt() ?? 0));
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(color: ShopColors.primary, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '$category ($units units)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: ShopColors.text, fontSize: 15, fontWeight: FontWeight.w800),
                ),
              ),
              TextButton.icon(
                onPressed: () {},
                style: TextButton.styleFrom(
                  foregroundColor: ShopColors.primaryContainer,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: const Text('Filter Variants',
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
          const SizedBox(height: 10),
          for (final product in products)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ProductCard(
                product: product,
                onTap: () => onTapProduct(product),
                onEdit: () => onEditProduct(product),
                onDelete: () => onDeleteProduct(product),
              ),
            ),
        ],
      ),
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });
  final Map<String, dynamic> product;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  int get _units => (product['quantity'] as num?)?.toInt() ?? 0;

  List<Map<String, dynamic>> get _variants =>
      ((product['variants'] as List?) ?? const []).cast<Map<String, dynamic>>();

  double get _price => (product['price'] as num?)?.toDouble() ?? 0;
  double get _cost => (product['cost'] as num?)?.toDouble() ?? 0;

  @override
  Widget build(BuildContext context) {
    final name = (product['name'] as String? ?? '').toString();
    final sku = (product['sku'] as String? ?? '').toString();
    final imageUrl = (product['image_url'] as String? ?? '').toString();
    final variants = _variants;
    final preview = variants.take(4).toList();
    final skuBadge = sku.isEmpty
        ? ''
        : sku.substring(0, sku.length >= 3 ? 3 : sku.length).toUpperCase();
    const placeholder = Icon(Icons.checkroom_rounded, color: ShopColors.muted, size: 30);
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: ShopColors.outline.withValues(alpha: .4)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 80,
                          height: 80,
                          color: ShopColors.pale,
                          child: imageUrl.isNotEmpty
                              ? Image.network(imageUrl,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) => placeholder)
                              : placeholder,
                        ),
                      ),
                      if (skuBadge.isNotEmpty)
                        Positioned(
                          right: 4,
                          bottom: 4,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: ShopColors.text.withValues(alpha: .8),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(skuBadge,
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    height: 1,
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
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      color: ShopColors.text,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800)),
                            ),
                            const SizedBox(width: 6),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text('K${_price.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                        color: ShopColors.primaryContainer,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800)),
                                Text('Cost: K${_cost.toStringAsFixed(2)}',
                                    style: const TextStyle(
                                        color: ShopColors.muted, fontSize: 10)),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            if (sku.isNotEmpty)
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: ShopColors.pale,
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text('SKU: $sku',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: ShopColors.muted,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700)),
                                ),
                              ),
                            const SizedBox(width: 6),
                            const Text('· Shared Barcode',
                                style: TextStyle(
                                    color: ShopColors.muted, fontSize: 10)),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 9, vertical: 4),
                              decoration: BoxDecoration(
                                color: ShopColors.greenPale,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                        color: ShopColors.green,
                                        shape: BoxShape.circle),
                                  ),
                                  const SizedBox(width: 5),
                                  Text('$_units units in stock',
                                      style: const TextStyle(
                                          color: ShopColors.green,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),
                            const Spacer(),
                            Text('${variants.length} combinations',
                                style: const TextStyle(
                                    color: ShopColors.muted, fontSize: 11)),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (preview.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: ShopColors.pale,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(_combinationSummary(variants),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    color: ShopColors.muted, fontSize: 11)),
                          ),
                          const Text('Preview Breakdown',
                              style: TextStyle(
                                  color: ShopColors.primaryContainer,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final variant in preview)
                            _variantChip(
                                '${variant['size'] ?? ''}-${variant['color'] ?? ''}',
                                (variant['stock'] as num?)?.toInt() ?? 0),
                          if (variants.length > preview.length)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: ShopColors.paleBlue,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text('+${variants.length - preview.length} more',
                                  style: const TextStyle(
                                      color: ShopColors.primary,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700)),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(
                  border: Border(
                      top: BorderSide(
                          color: ShopColors.outline.withValues(alpha: .4))),
                ),
                child: Row(
                  children: [
                    const Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text('Variant stock table',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    color: ShopColors.primaryContainer,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600)),
                          ),
                          Icon(Icons.chevron_right_rounded,
                              color: ShopColors.primaryContainer, size: 16),
                        ],
                      ),
                    ),
                    _footerButton(
                        icon: Icons.edit_rounded,
                        label: 'Edit',
                        onTap: onEdit,
                        background: ShopColors.pale,
                        foreground: ShopColors.text,
                        iconColor: ShopColors.primary),
                    const SizedBox(width: 6),
                    _footerButton(
                        icon: Icons.delete_outline_rounded,
                        label: 'Delete',
                        onTap: onDelete,
                        background: ShopColors.red.withValues(alpha: .12),
                        foreground: ShopColors.red,
                        iconColor: ShopColors.red),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _combinationSummary(List<Map<String, dynamic>> variants) {
    final sizes = <String>{};
    final colors = <String>{};
    for (final variant in variants) {
      final size = (variant['size'] as String? ?? '').toString().trim();
      final color = (variant['color'] as String? ?? '').toString().trim();
      if (size.isNotEmpty) sizes.add(size);
      if (color.isNotEmpty) colors.add(color);
    }
    final sizeText = sizes.join(', ');
    final colorText = colors.join(', ');
    if (sizeText.isEmpty && colorText.isEmpty) return '';
    if (sizeText.isEmpty) return colorText;
    if (colorText.isEmpty) return sizeText;
    return '$sizeText × $colorText';
  }

  Widget _footerButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required Color background,
    required Color foreground,
    required Color iconColor,
  }) =>
      Material(
        color: background,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: iconColor),
                const SizedBox(width: 4),
                Text(label,
                    style: TextStyle(
                        color: foreground,
                        fontSize: 11,
                        fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      );

  Widget _variantChip(String label, int stock) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: ShopColors.outline.withValues(alpha: .5)),
        ),
        child: Text('$label: $stock',
            style: const TextStyle(color: ShopColors.text, fontSize: 11)),
      );
}

class _MetricStrip extends StatelessWidget {
  const _MetricStrip({required this.products});

  final List<Map<String, dynamic>> products;

  static IconData _iconFor(String category) {
    final c = category.toLowerCase();
    if (c.contains('tshirt') || c.contains('t-shirt') || c.contains('shirt')) {
      return Icons.checkroom_rounded;
    }
    if (c.contains('hood') || c.contains('jacket')) return Icons.layers_rounded;
    if (c.contains('trouser') || c.contains('jean') || c.contains('pant')) {
      return Icons.strikethrough_s_rounded;
    }
    if (c.contains('shoe') || c.contains('foot')) return Icons.directions_walk_rounded;
    return Icons.inventory_2_outlined;
  }

  static Color _colorFor(int index) {
    const colors = [
      ShopColors.primaryContainer,
      ShopColors.orange,
      ShopColors.green,
      ShopColors.muted,
    ];
    return colors[index % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    final stats = <String, Map<String, int>>{};
    for (final product in products) {
      final raw = (product['category'] as String? ?? '').trim();
      final key = raw.isEmpty ? 'Uncategorized' : raw;
      final entry = stats.putIfAbsent(key, () => {'products': 0, 'units': 0});
      entry['products'] = entry['products']! + 1;
      entry['units'] = entry['units']! + ((product['quantity'] as num?)?.toInt() ?? 0);
    }
    if (stats.isEmpty) return const SizedBox.shrink();
    var index = 0;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      childAspectRatio: 2.35,
      children: [
        for (final entry in stats.entries)
          _MetricCard(
            label: entry.key,
            products: entry.value['products']!,
            units: entry.value['units']!,
            icon: _iconFor(entry.key),
            color: _colorFor(index++),
          ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.products,
    required this.units,
    required this.icon,
    required this.color,
  });

  final String label;
  final int products;
  final int units;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: ShopColors.outline.withValues(alpha: .4)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: ShopColors.text,
                          fontSize: 13,
                          fontWeight: FontWeight.w700)),
                ),
                Icon(icon, size: 18, color: color),
              ],
            ),
            const SizedBox(height: 4),
            Text.rich(
              TextSpan(
                text: '$products products · ',
                style: const TextStyle(color: ShopColors.muted, fontSize: 12),
                children: [
                  TextSpan(
                    text: '$units units',
                    style: TextStyle(
                        color: color, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: const [
          Icon(Icons.inventory_2_outlined, color: ShopColors.outline, size: 48),
          SizedBox(height: 10),
          Text('No products found',
              style: TextStyle(color: ShopColors.muted, fontSize: 14)),
        ],
      ),
    ),
  );
}