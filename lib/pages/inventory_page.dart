import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/api_client.dart';
import '../widgets/shop_dialogs.dart';
import '../widgets/shop_ui.dart';

final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();

const _kAddCustomColour = '__add_custom_colour__';
const _allSizes = [
  '28', '30', '32', '34', '36', '38', '40', '42', '44', '46', '48', '50',
  '52', '54', '56', '58', '60', '62', '64', '66', '68', '70', '72', '74',
  '76', '78', '80', '82', '84', '86', '88', '90',
  'XS', 'S', 'M', 'L', 'XL', '2XL', '3XL', '4XL', '5XL', '6XL',
];
const _colourNames = [
  'Black', 'White', 'Cobalt Blue', 'Crimson Red', 'Navy Blue',
  'Charcoal Grey', 'Olive Green', 'Beige', 'Burgundy', 'Mustard Yellow',
  'Pink', 'Purple', 'Teal', 'Orange', 'Brown',
];
int _argbForColour(String name) {
  switch (name.toLowerCase()) {
    case 'black': return 0xFF17191D;
    case 'white': return 0xFFE6E8EC;
    case 'cobalt blue': return 0xFF194AA2;
    case 'crimson red': return 0xFFB3122E;
    case 'navy blue': return 0xFF1B2A4A;
    case 'charcoal grey': return 0xFF3A3F47;
    case 'olive green': return 0xFF6B7A3A;
    case 'beige': return 0xFFE3D5B8;
    case 'burgundy': return 0xFF6E1E2B;
    case 'mustard yellow': return 0xFFD9A400;
    case 'pink': return 0xFFE86AA6;
    case 'purple': return 0xFF6A3FB5;
    case 'teal': return 0xFF0F8A8A;
    case 'orange': return 0xFFFE6B00;
    case 'brown': return 0xFF7A4F2F;
    default: return 0xFF17191D;
  }
}

class _ColourOption {
  const _ColourOption(this.label, this.argb);
  final String label;
  final int argb;
}

class InventoryPage extends StatefulWidget {
  const InventoryPage({super.key});

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

class _InventoryPageState extends State<InventoryPage> with RouteAware {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  String _category = 'All Items';
  String _subCategory = 'All';
  String _query = '';
  List<_Product> _products = [];
  bool _loading = true;
  String? _errorMessage;

  /// Guards against overlapping reloads (main + RouteAware refresh).
  bool _reloadInFlight = false;

  /// Main categories currently expanded in the grouped (All Items) view.
  final Set<String> _expanded = {};

  String _mainCategoryOf(_Product product) => product.category.trim().isEmpty
      ? 'Uncategorized'
      : product.category.trim();

  List<String> get _mainCategories {
    final categories = _products.map(_mainCategoryOf).toSet().toList();
    categories.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return categories;
  }

  List<String> _subCategoriesFor(String mainCategory) {
    final subCategories = _products
        .where(
          (product) =>
              _mainCategoryOf(product) == mainCategory &&
              product.subCategory.trim().isNotEmpty,
        )
        .map((product) => product.subCategory.trim())
        .toSet()
        .toList();
    subCategories.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return subCategories;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ApiClient.isEmployee) {
        Navigator.pushNamedAndRemoveUntil(context, '/sales', (route) => false);
      }
    });
    _loadProducts();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void didPopNext() {
    // Page became visible again (e.g. after completing a sale), so refresh
    // stock counts to reflect the latest quantities. Debounced: rapid
    // push/pop cycles must not stack several concurrent fetches.
    if (_reloadInFlight) return;
    _reloadInFlight = true;
    _loadProducts().whenComplete(() => _reloadInFlight = false);
  }

  Future<void> _loadProducts() async {
    // Keeping the previous product list on screen while refreshing means the
    // page never blanks out to a spinner when returning here (e.g. after a
    // sale), and keeps the frame cheap so tapping around stays smooth.
    setState(() {
      _loading = _products.isEmpty;
      _errorMessage = null;
    });
    try {
      final products = await ApiClient.products();
      if (!mounted) return;
      setState(() {
        _products = products.map(_Product.fromJson).toList();
        _loading = false;
        if (_expanded.isEmpty) {
          final categories = _mainCategories;
          if (categories.isNotEmpty) _expanded.add(categories.first);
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

  Future<void> _editProduct(_Product product) async {
    final result = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (_) => EditProductDialog(product: product.reportArguments),
    );
    if (result == null || !mounted) return;
    final photo = result.remove('_photo') as XFile?;
    try {
      await ApiClient.updateProduct(product.id, result);
      if (photo != null) {
        await ApiClient.uploadProductImage(
          product.id,
          contentType: photo.mimeType ?? 'image/jpeg',
          imageBase64: base64Encode(await photo.readAsBytes()),
        );
      }
      if (mounted) await _loadProducts();
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    }
  }

  Future<void> _deleteProduct(_Product product) async {
    final confirmed = await showShopConfirm(
      context: context,
      title: 'Delete product',
      message:
          'Are you sure you want to delete "${product.name}"? This cannot be undone.',
    );
    if (confirmed != true || !mounted) return;
    try {
      await ApiClient.deleteProduct(product.id);
      if (mounted) {
        showShopMessage(context, '"${product.name}" deleted.');
        await _loadProducts();
      }
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    }
  }

  Future<void> _showLowStockProducts() async {
    try {
      final products = await ApiClient.products();
      if (!mounted) return;
      final lowStock = products
          .where((product) => (product['quantity'] as num) <= 5)
          .toList();
      await showShopListPopup(
        context: context,
        title: 'Low stock (${lowStock.length})',
        icon: Icons.warning_amber_rounded,
        accent: ShopColors.orange,
        children: lowStock.isEmpty
            ? const [
                Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'All products have more than 5 items in stock.',
                    style: TextStyle(color: ShopColors.muted, fontSize: 14),
                  ),
                ),
              ]
            : lowStock
                  .map(
                    (product) => Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: ShopColors.pale,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.inventory_2_rounded,
                            color: ShopColors.orange,
                            size: 18,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  product['name'] as String,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: ShopColors.text,
                                  ),
                                ),
                                Text(
                                  'SKU: ${product['sku']} · Stock: ${product['quantity']}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: ShopColors.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
      );
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    final filteredProducts = _products.where((product) {
      final matchesText = product.name.toLowerCase().contains(query);
      final matchesCategory =
          _category == 'All Items' || _mainCategoryOf(product) == _category;
      final matchesSubCategory =
          _subCategory == 'All' || product.subCategory.trim() == _subCategory;
      return matchesText && matchesCategory && matchesSubCategory;
    }).toList();

    final mainCategories = _mainCategories;
    final subCategories = _category == 'All Items'
        ? <String>[]
        : _subCategoriesFor(_category);
    final groupedView = _category == 'All Items' && query.isEmpty;
    final addProductButton = SizedBox(
      height: 55,
      child: FilledButton.icon(
        onPressed: () => Navigator.pushNamed(context, '/product/new'),
        icon: const Icon(Icons.add_rounded, size: 25),
        label: const Text(
          'Add Product',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF194AA2),
          foregroundColor: Colors.white,
          elevation: 3,
          shadowColor: ShopColors.primary.withValues(alpha: .25),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );

    return Scaffold(
      backgroundColor: ShopColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            _InventoryAppBar(
              onSearch: () =>
                  FocusScope.of(context).requestFocus(_searchFocusNode),
              onLowStock: _showLowStockProducts,
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
                children: [
                  SizedBox(
                    height: 45,
                    child: TextField(
                      controller: _searchController,
                      focusNode: _searchFocusNode,
                      onChanged: (value) => setState(() => _query = value),
                      style: const TextStyle(
                        color: ShopColors.text,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Search products...',
                        hintStyle: const TextStyle(
                          color: Color(0xFF777A89),
                          fontSize: 14,
                        ),
                        prefixIcon: const Icon(
                          Icons.search_rounded,
                          color: Color(0xFF777A89),
                          size: 22,
                        ),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _query = '');
                                },
                                icon: const Icon(Icons.close_rounded),
                              ),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                        ),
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
                          borderSide: const BorderSide(
                            color: ShopColors.primary,
                            width: 1.3,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 13),
                  SizedBox(
                    height: 39,
                    child: ListView.separated(
                      padding: EdgeInsets.zero,
                      scrollDirection: Axis.horizontal,
                      itemCount: mainCategories.length + 1,
                      separatorBuilder: (context, index) =>
                          const SizedBox(width: 6),
                      itemBuilder: (context, index) {
                        final category = index == 0
                            ? 'All Items'
                            : mainCategories[index - 1];
                        final selected = category == _category;
                        final label = category == 'All Items'
                            ? 'All Items (${_products.length})'
                            : category;
                        return ChoiceChip(
                          label: Text(label),
                          selected: selected,
                          onSelected: (_) => setState(() {
                            _category = category;
                            _subCategory = 'All';
                          }),
                          selectedColor: const Color(0xFF194AA2),
                          backgroundColor: Colors.white,
                          side: BorderSide.none,
                          elevation: selected ? 1 : 0,
                          labelStyle: TextStyle(
                            color: selected ? Colors.white : ShopColors.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(25),
                          ),
                        );
                      },
                    ),
                  ),
                  if (subCategories.isNotEmpty) ...[
                    const SizedBox(height: 9),
                    SizedBox(
                      height: 34,
                      child: ListView.separated(
                        padding: EdgeInsets.zero,
                        scrollDirection: Axis.horizontal,
                        itemCount: subCategories.length + 1,
                        separatorBuilder: (context, index) =>
                            const SizedBox(width: 6),
                        itemBuilder: (context, index) {
                          final sub = index == 0
                              ? 'All'
                              : subCategories[index - 1];
                          final selected = sub == _subCategory;
                          return ChoiceChip(
                            label: Text(sub),
                            selected: selected,
                            onSelected: (_) =>
                                setState(() => _subCategory = sub),
                            selectedColor: const Color(0xFF45D9A2),
                            backgroundColor: Colors.white,
                            side: BorderSide.none,
                            elevation: selected ? 1 : 0,
                            labelStyle: TextStyle(
                              color: selected
                                  ? const Color(0xFF005539)
                                  : ShopColors.text,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(25),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                  const SizedBox(height: 15),
                  Row(
                    children: [
                      Expanded(
                        child: _InventoryMetric(
                          label: 'TOTAL ITEMS',
                          value:
                              '${_products.fold<int>(0, (sum, p) => sum + p.stock)}',
                          color: Color(0xFF777A89),
                        ),
                      ),
                      SizedBox(width: 9),
                      Expanded(
                        child: _InventoryMetric(
                          label: 'IN STOCK',
                          value:
                              '${_products.where((p) => p.stock > 0).fold<int>(0, (sum, p) => sum + p.stock)}',
                          color: ShopColors.green,
                        ),
                      ),
                      SizedBox(width: 9),
                      Expanded(
                        child: _InventoryMetric(
                          label: 'LOW STOCK',
                          value:
                              '${_products.where((p) => p.stock <= 5).fold<int>(0, (sum, p) => sum + p.stock)}',
                          color: Color(0xFFB63F00),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 17),
                  if (_loading)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_errorMessage != null)
                    _LoadInventoryError(
                      message: _errorMessage!,
                      onRetry: _loadProducts,
                    )
                  else if (groupedView && mainCategories.isEmpty)
                    _EmptyInventory(
                      onReset: () {
                        _searchController.clear();
                        setState(() {
                          _query = '';
                          _category = 'All Items';
                          _subCategory = 'All';
                        });
                      },
                    )
                  else if (groupedView) ...[
                    for (final main in mainCategories)
                      _CategorySection(
                        title: main,
                        products: _products
                            .where((p) => _mainCategoryOf(p) == main)
                            .toList(),
                        expanded: _expanded.contains(main),
                        onToggle: () => setState(() {
                          if (_expanded.contains(main)) {
                            _expanded.remove(main);
                          } else {
                            _expanded.add(main);
                          }
                        }),
                        onSellProduct: (product) => Navigator.pushNamed(
                          context,
                          '/sales',
                          arguments: product.id,
                        ),
                        onOpenProduct: (product) => Navigator.pushNamed(
                          context,
                          '/inventory/report',
                          // Full product map: the report page renders
                          // instantly from it instead of waiting on the
                          // server (which can take a minute to wake up).
                          arguments: {
                            'id': product.id,
                            'name': product.name,
                            'category': product.category,
                            'sub_category': product.subCategory,
                            'sku': product.sku,
                            'size': product.size,
                            'color': product.color,
                            'cost': product.cost,
                            'price': product.price,
                            'quantity': product.stock,
                            'image_url': product.imageUrl,
                            'supplier_name': product.supplierName,
                          },
                        ),
                        onEditProduct: _editProduct,
                        onDeleteProduct: _deleteProduct,
                      ),
                    const SizedBox(height: 20),
                    addProductButton,
                  ] else if (filteredProducts.isEmpty)
                    _EmptyInventory(
                      onReset: () {
                        _searchController.clear();
                        setState(() {
                          _query = '';
                          _category = 'All Items';
                          _subCategory = 'All';
                        });
                      },
                    )
                  else ...[
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: filteredProducts.length,
                      // mainAxisExtent instead of childAspectRatio: a fixed
                      // tile height can never overflow, whereas an aspect
                      // ratio makes the tile height depend on the window
                      // width. 310 comfortably fits the tallest card variant
                      // (name + sub category + supplier rows) — the previous
                      // 256 threw a 54px RenderFlex overflow on the bottom.
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            mainAxisExtent: 310,
                          ),
                      itemBuilder: (context, index) => _ProductCard(
                        product: filteredProducts[index],
                        onSell: () => Navigator.pushNamed(
                          context,
                          '/sales',
                          arguments: filteredProducts[index].id,
                        ),
                        onOpen: () => Navigator.pushNamed(
                          context,
                          '/inventory/report',
                          arguments: filteredProducts[index].reportArguments,
                        ),
                        onEdit: () => _editProduct(filteredProducts[index]),
                        onDelete: () => _deleteProduct(filteredProducts[index]),
                      ),
                    ),
                    const SizedBox(height: 20),
                    addProductButton,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: const _InventoryBottomNavigation(),
    );
  }
}

class _CategorySection extends StatelessWidget {
  const _CategorySection({
    required this.title,
    required this.products,
    required this.expanded,
    required this.onToggle,
    required this.onSellProduct,
    required this.onOpenProduct,
    required this.onEditProduct,
    required this.onDeleteProduct,
  });

  final String title;
  final List<_Product> products;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<_Product> onSellProduct;
  final ValueChanged<_Product> onOpenProduct;
  final ValueChanged<_Product> onEditProduct;
  final ValueChanged<_Product> onDeleteProduct;

  @override
  Widget build(BuildContext context) {
    final totalStock = products.fold<int>(0, (sum, p) => sum + p.stock);

    // Group this main category's products by sub category (empty -> "No sub category").
    final grouped = <String, List<_Product>>{};
    for (final product in products) {
      final sub = product.subCategory.trim().isEmpty
          ? 'No sub category'
          : product.subCategory.trim();
      grouped.putIfAbsent(sub, () => []).add(product);
    }
    final subNames = grouped.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(15),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A192033),
            blurRadius: 5,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(15),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
              child: Row(
                children: [
                  Container(
                    height: 38,
                    width: 38,
                    decoration: BoxDecoration(
                      color: ShopColors.primary.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.category_outlined,
                      color: ShopColors.primary,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: ShopColors.text,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${products.length} product${products.length == 1 ? '' : 's'} · ${subNames.length} sub categor${subNames.length == 1 ? 'y' : 'ies'} · $totalStock in stock',
                          style: const TextStyle(
                            color: ShopColors.muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0,
                    duration: const Duration(milliseconds: 180),
                    child: const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: ShopColors.muted,
                      size: 26,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final sub in subNames) ...[
                    _SubCategoryHeader(
                      title: sub,
                      count: grouped[sub]!.length,
                      stock: grouped[sub]!.fold<int>(
                        0,
                        (sum, p) => sum + p.stock,
                      ),
                    ),
                    GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: grouped[sub]!.length,
                      // Same fixed tile height as the filtered grid above —
                      // must stay in sync or one of the two overflows.
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            mainAxisExtent: 310,
                          ),
                      itemBuilder: (context, index) {
                        final product = grouped[sub]![index];
                        return _ProductCard(
                          product: product,
                          onSell: () => onSellProduct(product),
                          onOpen: () => onOpenProduct(product),
                          onEdit: () => onEditProduct(product),
                          onDelete: () => onDeleteProduct(product),
                        );
                      },
                    ),
                    const SizedBox(height: 6),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SubCategoryHeader extends StatelessWidget {
  const _SubCategoryHeader({
    required this.title,
    required this.count,
    required this.stock,
  });

  final String title;
  final int count;
  final int stock;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 6, 2, 8),
    child: Row(
      children: [
        const Icon(
          Icons.subdirectory_arrow_right_rounded,
          color: ShopColors.primary,
          size: 16,
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: ShopColors.text,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: ShopColors.pale,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            '$count · $stock in stock',
            style: const TextStyle(
              color: ShopColors.muted,
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ],
    ),
  );
}

class _InventoryAppBar extends StatelessWidget {
  const _InventoryAppBar({required this.onSearch, required this.onLowStock});

  final VoidCallback onSearch;
  final VoidCallback onLowStock;

  static const _blue = Color(0xFF194AA2);

  @override
  Widget build(BuildContext context) => Container(
    height: 56,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    color: _blue,
    child: Row(
      children: [
        const Expanded(
          child: ShopHeaderBrand(
            title: 'Inventory',
            logoSize: 34,
            nameStyle: TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: .5,
            ),
            titleStyle: TextStyle(
              color: Colors.white,
              fontSize: 16,
              height: 1.1,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        _InventoryAppBarAction(icon: Icons.search_rounded, onPressed: onSearch),
        _InventoryAppBarAction(
          icon: Icons.notifications_none_rounded,
          onPressed: onLowStock,
        ),
        _InventoryAppBarAction(
          icon: Icons.shopping_cart_outlined,
          onPressed: () => Navigator.pushNamed(context, '/sales'),
        ),
        const SizedBox(width: 2),
        CircleAvatar(
          radius: 18,
          backgroundColor: const Color(0xFF083982),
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

class _InventoryAppBarAction extends StatelessWidget {
  const _InventoryAppBarAction({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    onPressed: onPressed,
    visualDensity: VisualDensity.compact,
    icon: Icon(icon, color: Colors.white, size: 22),
  );
}

class _InventoryMetric extends StatelessWidget {
  const _InventoryMetric({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    height: 58,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(13),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0A192033),
          blurRadius: 5,
          offset: Offset(0, 2),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: .5,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: color == const Color(0xFF777A89) ? ShopColors.text : color,
            fontSize: 17,
            height: 1,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    ),
  );
}

class _LoadInventoryError extends StatelessWidget {
  const _LoadInventoryError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Column(
      children: [
        Text(message, textAlign: TextAlign.center),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}

class _Product {
  const _Product({
    required this.name,
    required this.category,
    required this.subCategory,
    required this.price,
    required this.stock,
    required this.icon,
    required this.tint,
    required this.productColor,
    required this.id,
    required this.sku,
    required this.size,
    required this.color,
    required this.cost,
    required this.imageUrl,
    this.supplierName = '',
  });

  factory _Product.fromJson(Map<String, dynamic> json) {
    final category = json['category'] as String? ?? '';
    final lowerCategory = category.toLowerCase();
    final isFootwear = lowerCategory.contains('footwear');
    final isTrouser = lowerCategory.contains('trouser');
    final isOuterwear =
        lowerCategory.contains('hoodie') || lowerCategory.contains('jacket');
    return _Product(
      id: json['id'] as String,
      name: json['name'] as String,
      category: category,
      subCategory: json['sub_category'] as String? ?? '',
      sku: json['sku'] as String? ?? '',
      size: json['size'] as String? ?? '',
      color: json['color'] as String? ?? '',
      cost: (json['cost'] as num?)?.toDouble() ?? 0,
      price: (json['price'] as num).toDouble(),
      stock: (json['quantity'] as num).toInt(),
      imageUrl: json['image_url'] as String? ?? '',
      supplierName: json['supplier_name'] as String? ?? '',
      icon: isFootwear
          ? Icons.directions_run_rounded
          : isTrouser
          ? Icons.straighten_rounded
          : isOuterwear
          ? Icons.hiking_rounded
          : Icons.checkroom_rounded,
      tint: isFootwear ? const Color(0xFFE6EFF3) : const Color(0xFFECEBE7),
      productColor: const Color(0xFF263B59),
    );
  }

  final String id;
  final String name;

  /// Everything the inventory report page needs to render instantly from
  /// route arguments, without a network round-trip.
  Map<String, dynamic> get reportArguments => {
    'id': id,
    'name': name,
    'category': category,
    'sub_category': subCategory,
    'sku': sku,
    'size': size,
    'color': color,
    'cost': cost,
    'price': price,
    'quantity': stock,
    'image_url': imageUrl,
    'supplier_name': supplierName,
  };
  final String category;
  final String subCategory;
  final String sku;
  final String size;
  final String color;
  final double cost;
  final double price;
  final int stock;
  final String imageUrl;
  final String supplierName;
  final IconData icon;
  final Color tint;
  final Color productColor;
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.onSell,
    required this.onOpen,
    required this.onEdit,
    required this.onDelete,
  });

  final _Product product;
  final VoidCallback onSell;
  final VoidCallback onOpen;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(15),
    child: InkWell(
      borderRadius: BorderRadius.circular(15),
      // Tapping the card body opens the per-product inventory report
      // directly. Previously it pushed the sales page, which triggered a
      // burst of network work on the (often cold) server and froze the UI.
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.all(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Fixed-height image area. The previous `Expanded` here sat
            // inside a Stack whose children were Positioned — meaning this
            // Column received an unbounded height and Expanded grew to the
            // photo's intrinsic height (often thousands of px), which
            // stalled layout every time the card was built (tap = freeze).
            // A fixed height keeps layout O(1) regardless of photo size.
            Container(
              height: 118,
              width: double.infinity,
              decoration: BoxDecoration(
                color: product.tint,
                borderRadius: BorderRadius.circular(9),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(9),
                child: Stack(
                  children: [
                    product.imageUrl.isNotEmpty
                        ? _ProductImage(
                            imageUrl: product.imageUrl,
                            icon: product.icon,
                            iconColor: product.productColor,
                          )
                        : Icon(
                            product.icon,
                            size: 76,
                            color: product.productColor,
                          ),
                    Positioned(
                      top: 7,
                      right: 7,
                      child: Container(
                        padding: const EdgeInsets.all(5),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.sell_outlined,
                          size: 14,
                          color: Color(0xFF777A89),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              product.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: ShopColors.text,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 2),
            if (product.subCategory.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  product.subCategory.trim(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: ShopColors.muted,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Text(
              'K${product.price.toStringAsFixed(0)}',
              style: const TextStyle(
                color: ShopColors.primary,
                fontWeight: FontWeight.w900,
                fontSize: 23,
              ),
            ),
            if (product.supplierName.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Supplier: ${product.supplierName}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: ShopColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const SizedBox(height: 5),
            Row(
              children: [
                Flexible(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF6FFBBE),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      'Stock: ${product.stock}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: ShopColors.green,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                _ProductCardAction(
                  icon: Icons.edit_outlined,
                  color: ShopColors.primary,
                  tooltip: 'Edit product',
                  onPressed: onEdit,
                ),
                const SizedBox(width: 2),
                _ProductCardAction(
                  icon: Icons.delete_outline_rounded,
                  color: ShopColors.red,
                  tooltip: 'Delete product',
                  onPressed: onDelete,
                ),
                _ProductCardAction(
                  icon: Icons.sell_outlined,
                  color: ShopColors.orange,
                  tooltip: 'Sell product',
                  onPressed: onSell,
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _ProductCardAction extends StatelessWidget {
  const _ProductCardAction({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(9),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Icon(icon, color: color, size: 18),
      ),
    ),
  );
}

class _EmptyInventory extends StatelessWidget {
  const _EmptyInventory({required this.onReset});

  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
    ),
    child: Column(
      children: [
        const Icon(
          Icons.inventory_2_outlined,
          size: 42,
          color: ShopColors.outline,
        ),
        const SizedBox(height: 10),
        const Text(
          'No Products Found',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 5),
        const Text(
          'Try refining your search keyword or selecting a different category.',
          textAlign: TextAlign.center,
          style: TextStyle(color: ShopColors.muted, fontSize: 12),
        ),
        TextButton(onPressed: onReset, child: const Text('Reset Filters')),
      ],
    ),
  );
}

class _InventoryBottomNavigation extends StatelessWidget {
  const _InventoryBottomNavigation();

  @override
  Widget build(BuildContext context) => Container(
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
        height: 62,
        child: Row(
          children: [
            _InventoryNavItem(
              icon: Icons.home_outlined,
              label: 'Home',
              route: '/home',
            ),
            _InventoryNavItem(
              icon: Icons.inventory_2_outlined,
              label: 'Inventory',
              selected: true,
            ),
            _InventoryNavItem(
              icon: Icons.point_of_sale_outlined,
              label: 'Sales',
              route: '/sales',
            ),
            _InventoryNavItem(
              icon: Icons.bar_chart_rounded,
              label: 'Reports',
              route: '/reports',
            ),
            _InventoryNavItem(
              icon: Icons.settings_outlined,
              label: 'Settings',
              route: '/settings',
            ),
          ],
        ),
      ),
    ),
  );
}

class _InventoryNavItem extends StatelessWidget {
  const _InventoryNavItem({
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
    final color = selected ? const Color(0xFF194AA2) : const Color(0xFF777A89);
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
            Icon(icon, color: color, size: 23),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Modern edit-product dialog. Mirrors the add-product flow: product-level
// fields plus a size × colour variant stock matrix. Owns all of its text
// controllers and disposes them in its own State.dispose() — i.e. AFTER the
// widget tree is fully torn down.
// ---------------------------------------------------------------------------

class EditProductDialog extends StatefulWidget {
  const EditProductDialog({super.key, required this.product});

  final Map<String, dynamic> product;

  @override
  State<EditProductDialog> createState() => EditProductDialogState();
}

class EditProductDialogState extends State<EditProductDialog> {
  String _str(String key) => (widget.product[key] as String? ?? '').toString();

  String _num(String key) {
    final value = widget.product[key];
    if (value is num) return value.toString();
    return (value as String? ?? '').toString();
  }

  late final _name = TextEditingController(text: _str('name'));
  late final _category = TextEditingController(text: _str('category'));
  late final _sku = TextEditingController(text: _str('sku'));
  late final _cost = TextEditingController(text: _num('cost'));
  late final _price = TextEditingController(text: _num('price'));
  late final _supplier = TextEditingController(text: _str('supplier_name'));
  final _formKey = GlobalKey<FormState>();
  XFile? _newPhoto;
  bool _saving = false;
  bool _popped = false;

  /// Selected sizes (from existing variants + user additions).
  final Set<String> _selectedSizes = {};

  /// Colours available per size.
  final Map<String, Set<String>> _coloursBySize = {};

  /// Matrix cell quantities keyed by `size|colour`.
  final Map<String, int> _stock = {};

  /// Original variants keyed by `size|colour` for save diffing.
  final Map<String, Map<String, dynamic>> _originalVariants = {};

  String _cellKey(String size, String colour) => '$size|$colour';

  int _cell(String size, String colour) => _stock[_cellKey(size, colour)] ?? 0;

  Set<String> coloursFor(String size) => _coloursBySize[size] ?? const {};

  List<String> get _selectedSizesList => _selectedSizes.toList();

  List<String> get _allSelectedColourLabels => <String>{
        for (final colours in _coloursBySize.values) ...colours,
      }.toList();

  int get _totalUnits {
    var sum = 0;
    for (final size in _selectedSizes) {
      for (final colour in coloursFor(size)) {
        final value = _stock[_cellKey(size, colour)] ?? 0;
        if (value > 0) sum += value;
      }
    }
    return sum;
  }

  int get _variantCount {
    var count = 0;
    for (final size in _selectedSizes) {
      count += coloursFor(size).length;
    }
    return count;
  }

  @override
  void initState() {
    super.initState();
    _initializeFromProduct();
  }

  void _initializeFromProduct() {
    final variants = (widget.product['variants'] as List?) ?? const [];
    for (final variant in variants) {
      final size = (variant['size'] as String? ?? '').trim();
      final colour = (variant['color'] as String? ?? '').trim();
      final stock = (variant['stock'] as num?)?.toInt() ?? 0;
      final key = _cellKey(size, colour);
      _selectedSizes.add(size);
      _coloursBySize.putIfAbsent(size, () => {}).add(colour);
      _stock[key] = stock;
      _originalVariants[key] = Map<String, dynamic>.from(variant);
    }
    // Ensure every size has at least the default colour set if empty.
    for (final size in _selectedSizes) {
      if (_coloursBySize[size]!.isEmpty) {
        _coloursBySize[size]!.add('');
      }
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _category,
      _sku,
      _cost,
      _price,
      _supplier,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  static double? _parseAmount(String input) {
    var value = input.trim().replaceAll(RegExp(r'[\sKk]'), '');
    if (value.isEmpty) return null;
    final commaIndex = value.lastIndexOf(',');
    final periodIndex = value.lastIndexOf('.');
    if (commaIndex >= 0 && periodIndex >= 0) {
      value = commaIndex > periodIndex
          ? value.replaceAll('.', '').replaceAll(',', '.')
          : value.replaceAll(',', '');
    } else if (commaIndex >= 0) {
      final commaCount = ','.allMatches(value).length;
      final decimalComma = commaCount == 1 && value.length - commaIndex - 1 <= 2;
      value = decimalComma ? value.replaceAll(',', '.') : value.replaceAll(',', '');
    }
    return double.tryParse(value);
  }

  static Color _parseHexColor(String input) {
    var hex = input.trim().replaceAll('#', '');
    if (hex.length == 3) {
      hex = hex.split('').map((c) => c + c).join();
    }
    if (hex.length == 6) {
      hex = 'FF$hex';
    }
    return Color(int.parse(hex, radix: 16));
  }

  void _pop(Map<String, Object?>? result) {
    if (_popped) return;
    _popped = true;
    Navigator.pop(context, result);
  }

  Future<void> _pickPhoto() async {
    final source = await showImageSourceSheet(context);
    if (source == null || !mounted) return;
    try {
      final photo = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 82,
      );
      if (photo != null && mounted) setState(() => _newPhoto = photo);
    } on Exception {
      if (mounted) {
        showShopMessage(context, 'Could not open camera or gallery.');
      }
    }
  }

  Widget _previewImage(String imageUrl) {
    var url = imageUrl;
    if (!url.startsWith('http')) {
      url = 'https://malonda-yanga.onrender.com/$url';
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      cacheWidth: 420,
      cacheHeight: 300,
      filterQuality: FilterQuality.low,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) => const Icon(
        Icons.add_a_photo_outlined,
        size: 36,
        color: Color(0xFF777A89),
      ),
    );
  }

  InputDecoration _fieldDecoration(String label) => InputDecoration(
        labelText: label,
        filled: true,
        fillColor: ShopColors.pale,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(13),
          borderSide: const BorderSide(color: ShopColors.primary, width: 1.3),
        ),
      );

  Widget _field(
    TextEditingController controller,
    String label, {
    bool number = false,
    IconData? icon,
  }) => Padding(
        padding: const EdgeInsets.only(bottom: 9),
        child: TextFormField(
          controller: controller,
          keyboardType: number
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: _fieldDecoration(label).copyWith(
            prefixIcon: icon == null
                ? null
                : Icon(icon, size: 19, color: ShopColors.primary),
          ),
          validator: (value) {
            if (value == null || value.trim().isEmpty) return 'Required';
            if (number) {
              final parsed = num.tryParse(value.trim());
              if (parsed == null) return 'Enter a valid number';
              if (label == 'Cost' && parsed < 0) return 'Must be 0 or more';
              if (label == 'Retail price' && parsed <= 0) {
                return 'Must be greater than 0';
              }
            }
            return null;
          },
        ),
      );

  void _addSize(String size) {
    if (_selectedSizes.contains(size)) return;
    setState(() {
      _selectedSizes.add(size);
      _coloursBySize[size] = {};
    });
  }

  void _removeSize(String size) {
    setState(() {
      _selectedSizes.remove(size);
      _coloursBySize.remove(size);
      _stock.removeWhere((key, _) => key.startsWith('$size|'));
      _originalVariants.removeWhere((key, _) => key.startsWith('$size|'));
    });
  }

  void _addColour(String size, String label) {
    if ((_coloursBySize[size] ?? {}).contains(label)) return;
    setState(() => (_coloursBySize[size] ??= {}).add(label));
  }

  void _removeColour(String size, String label) {
    setState(() {
      _coloursBySize[size]?.remove(label);
      _stock.remove(_cellKey(size, label));
    });
  }

  void _setCell(String size, String colour, int value) {
    setState(() => _stock[_cellKey(size, colour)] = value < 0 ? 0 : value);
  }

  Future<void> _bulkFill() async {
    final controller = TextEditingController();
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Bulk fill stock',
            style: TextStyle(fontWeight: FontWeight.w800, color: ShopColors.text)),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: shopInputDecoration('Units per variant'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, int.tryParse(controller.text) ?? 0),
            style: FilledButton.styleFrom(backgroundColor: ShopColors.primary),
            child: const Text('Fill all'),
          ),
        ],
      ),
    );
    if (value == null || !mounted) return;
    setState(() {
      for (final size in _selectedSizes) {
        for (final colour in coloursFor(size)) {
          _stock[_cellKey(size, colour)] = value;
        }
      }
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final name = _name.text.trim();
    final sku = _sku.text.trim();
    final category = _category.text.trim();
    final cost = _parseAmount(_cost.text);
    final price = _parseAmount(_price.text);
    if (name.isEmpty) {
      showShopMessage(context, 'Enter a product name.');
      return;
    }
    if (sku.isEmpty) {
      showShopMessage(context, 'Enter a SKU or barcode.');
      return;
    }
    if (category.isEmpty) {
      showShopMessage(context, 'Enter a main category.');
      return;
    }
    if (cost == null || !cost.isFinite || cost < 0) {
      showShopMessage(context, 'Enter a valid cost price of 0 or more.');
      return;
    }
    if (price == null || !price.isFinite || price <= 0) {
      showShopMessage(context, 'Enter a valid retail price greater than 0.');
      return;
    }

    final productId = (widget.product['id'] as String? ?? '').toString();
    if (productId.isEmpty) {
      showShopMessage(context, 'Cannot save: missing product id.');
      return;
    }

    setState(() => _saving = true);
    try {
      // 1. Update product-level fields.
      await ApiClient.updateProduct(
        productId,
        {
          'name': name,
          'category': category,
          'sub_category': '',
          'sku': sku,
          'cost': cost,
          'price': price,
          'supplier_name': _supplier.text.trim(),
          'quantity': _totalUnits,
        },
      );

      // 2. Sync variants: add new, update stock on existing, remove deleted.
      final existingKeys = _originalVariants.keys.toSet();
      final currentKeys = <String>{};
      for (final size in _selectedSizes) {
        for (final colour in coloursFor(size)) {
          final key = _cellKey(size, colour);
          currentKeys.add(key);
          final variant = _originalVariants[key];
          final newStock = _stock[key] ?? 0;
          if (variant == null) {
            // New variant.
            await ApiClient.addProductVariant(
              productId,
              {'size': size, 'color': colour, 'stock': newStock},
            );
          } else {
            final oldStock = (variant['stock'] as num?)?.toInt() ?? 0;
            final variantId = (variant['id'] as String? ?? '').toString();
            if (newStock != oldStock && variantId.isNotEmpty) {
              await ApiClient.adjustVariantStock(
                productId,
                variantId,
                {'stock': newStock, 'reason': 'Variant stock updated', 'actor': 'Owner'},
              );
            }
          }
        }
      }

      // Remove variants that are no longer in the matrix.
      for (final key in existingKeys.difference(currentKeys)) {
        final variant = _originalVariants[key];
        final variantId = (variant?['id'] as String? ?? '').toString();
        if (variantId.isNotEmpty) {
          await ApiClient.deleteProductVariant(productId, variantId);
        }
      }

      // 3. Upload photo if changed.
      if (_newPhoto != null) {
        try {
          final image = _newPhoto!;
          await ApiClient.uploadProductImage(
            productId,
            contentType: image.mimeType ?? 'image/jpeg',
            imageBase64: base64Encode(await image.readAsBytes()),
          );
        } on ApiException catch (error) {
          if (!mounted) return;
          showShopMessage(
            context,
            'Product saved, but its photo could not be uploaded: ${error.message}',
          );
        }
      }

      if (!mounted) return;
      _pop({
        'name': name,
        'category': category,
        'sub_category': '',
        'sku': sku,
        'cost': cost,
        'price': price,
        'quantity': _totalUnits,
        'supplier_name': _supplier.text.trim(),
        '_photo': _newPhoto,
      });
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // Controllers accessed via helper for pricing parse.
  String get _costControllerText => _cost.text;
  String get _priceControllerText => _price.text;

  @override
  Widget build(BuildContext context) {
    final imageUrl = (widget.product['image_url'] as String? ?? '').toString();
    return Dialog(
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 14),
              decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: Color(0xFFEEF0F4))),
              ),
              child: Row(
                children: [
                  Container(
                    height: 38,
                    width: 38,
                    decoration: BoxDecoration(
                      color: ShopColors.primary.withValues(alpha: .1),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.edit_outlined,
                      color: ShopColors.primary,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Text(
                      'Edit product',
                      style: TextStyle(
                        color: ShopColors.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => _pop(null),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
            ),
            Flexible(
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Photo preview
                      GestureDetector(
                        onTap: _pickPhoto,
                        child: Stack(
                          children: [
                            Container(
                              height: 150,
                              width: double.infinity,
                              decoration: BoxDecoration(
                                color: ShopColors.pale,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(16),
                                child: _newPhoto != null
                                    ? Image.file(
                                        File(_newPhoto!.path),
                                        fit: BoxFit.cover,
                                        cacheWidth: 420,
                                        cacheHeight: 300,
                                        filterQuality: FilterQuality.low,
                                      )
                                    : imageUrl.isNotEmpty
                                    ? _previewImage(imageUrl)
                                    : const Icon(
                                        Icons.add_a_photo_outlined,
                                        size: 36,
                                        color: Color(0xFF777A89),
                                      ),
                              ),
                            ),
                            Positioned(
                              right: 8,
                              bottom: 8,
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: ShopColors.primary,
                                  borderRadius: BorderRadius.circular(10),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Color(0x33002E7B),
                                      blurRadius: 6,
                                    ),
                                  ],
                                ),
                                child: const Icon(
                                  Icons.camera_alt_rounded,
                                  color: Colors.white,
                                  size: 17,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 6, bottom: 10),
                        child: Text(
                          _newPhoto != null
                              ? 'New photo selected — tap to change'
                              : 'Tap photo to change product image',
                          style: const TextStyle(
                            color: ShopColors.muted,
                            fontSize: 11,
                          ),
                        ),
                      ),
                      _field(_name, 'Product name', icon: Icons.label_outline),
                      _field(
                        _category,
                        'Main Category',
                        icon: Icons.category_outlined,
                      ),
                      _field(_sku, 'SKU', icon: Icons.qr_code_rounded),
                      const SizedBox(height: 10),
                      // Variant selector header
                      Row(
                        children: [
                          const Expanded(
                            child: Text('Variants',
                                style: TextStyle(
                                    color: ShopColors.text,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700)),
                          ),
                          Text('${_variantCount} combinations',
                              style: const TextStyle(
                                  color: ShopColors.primary, fontSize: 11)),
                        ],
                      ),
                      const SizedBox(height: 8),
                      // Size selector
                      ShopDropdown<String>(
                        value: null,
                        label: 'Add size',
                        icon: Icons.straighten_rounded,
                        options: _allSizes
                            .where((s) => !_selectedSizes.contains(s))
                            .toList(),
                        display: (size) => size,
                        itemIcon: (_) => Icons.aspect_ratio_rounded,
                        onChanged: (value) {
                          if (value != null) _addSize(value);
                        },
                      ),
                      if (_selectedSizes.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final size in _selectedSizesList)
                              _SizePill(
                                label: size,
                                onTap: () => _removeSize(size),
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 14),
                      // Colours per size
                      if (_selectedSizes.isNotEmpty)
                        const Text('Colours per size',
                            style: TextStyle(
                                color: ShopColors.text,
                                fontSize: 12,
                                fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      const Text(
                        'Pick the colours each size comes in.',
                        style: TextStyle(color: ShopColors.muted, fontSize: 11),
                      ),
                      if (_selectedSizes.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 10),
                          child: Text('Add a size above first, then choose its colours.',
                              style: TextStyle(color: ShopColors.muted, fontSize: 12)),
                        )
                      else
                        for (final size in _selectedSizesList)
                          _SizeColourRow(
                            key: Key('sizeColourRow-$size'),
                            size: size,
                            colourOptions: [
                              for (final name in _colourNames) name,
                              _kAddCustomColour,
                            ],
                            selectedColours: coloursBySizeList(size),
                            colourByLabel: {
                              for (final name in _colourNames)
                                name: _ColourOption(name, _argbForColour(name)),
                            },
                            onToggleColour: (label) {
                              if (label == _kAddCustomColour) {
                                _setCustomColor(size);
                              } else {
                                _addColour(size, label);
                              }
                            },
                            onRemoveColour: (label) => _removeColour(size, label),
                          ),
                      const SizedBox(height: 14),
                      // Variant stock matrix
                      if (_selectedSizes.isNotEmpty && _allSelectedColourLabels.isNotEmpty)
                        _VariantMatrixEditor(
                          sizes: _selectedSizesList,
                          colours: _allSelectedColourLabels,
                          cell: _cell,
                          onCellChanged: _setCell,
                          totalUnits: _totalUnits,
                          variantCount: _variantCount,
                          onBulkFill: _bulkFill,
                        ),
                      const SizedBox(height: 10),
                      // Pricing
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: _field(_cost, 'Cost Price', number: true)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _field(_price, 'Retail Price', number: true),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      _field(
                        _supplier,
                        'Supplier name',
                        icon: Icons.local_shipping_outlined,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // Footer actions
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => _pop(null),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ShopColors.muted,
                        side: const BorderSide(color: Color(0xFFDDE0E8)),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: ShopColors.primary,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text('Save changes'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<String> coloursBySizeList(String size) =>
      coloursFor(size).toList();

  void _setCustomColor(String size) {
    // Reuse the colour picker from add_product via a simple inline dialog.
    showDialog<Color?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Custom colour',
            style: TextStyle(fontWeight: FontWeight.w800, color: ShopColors.text)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Enter hex colour (e.g. #FF5733):',
                style: TextStyle(color: ShopColors.muted, fontSize: 12)),
            const SizedBox(height: 10),
            TextField(
              autofocus: true,
              decoration: shopInputDecoration('#FF5733'),
              onSubmitted: (value) {
                try {
                  final color = _parseHexColor(value);
                  Navigator.pop(dialogContext, color);
                } catch (_) {
                  showShopMessage(context, 'Invalid hex colour.');
                }
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
        ],
      ),
    ).then((color) {
      if (color == null || !mounted) return;
      final label = 'Custom ${color.toARGB32().toRadixString(16).padLeft(6, '0')}';
      setState(() {
        if (!_colourNames.contains(label)) {
          // Add to available colours for this session.
        }
        (_coloursBySize[size] ??= {}).add(label);
      });
    });
  }

  Widget _buildSizeColourRow(String size) {
    // Inline handler kept for layout simplicity.
    return const SizedBox.shrink();
  }
}

/// Colour pill used inside the edit dialog.
class _SizePill extends StatelessWidget {
  const _SizePill({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: ShopColors.primary.withValues(alpha: .12),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: ShopColors.primary.withValues(alpha: .4)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label,
                style: const TextStyle(
                    color: ShopColors.primary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700)),
            const SizedBox(width: 6),
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(20),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.close, size: 14, color: ShopColors.primary),
              ),
            ),
          ],
        ),
      );
}

/// Size × colour row inside the edit dialog.
class _SizeColourRow extends StatelessWidget {
  const _SizeColourRow({
    super.key,
    required this.size,
    required this.colourOptions,
    required this.selectedColours,
    required this.colourByLabel,
    required this.onToggleColour,
    required this.onRemoveColour,
  });
  final String size;
  final List<String> colourOptions;
  final List<String> selectedColours;
  final Map<String, _ColourOption> colourByLabel;
  final ValueChanged<String> onToggleColour;
  final ValueChanged<String> onRemoveColour;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: ShopColors.pale.withValues(alpha: .6),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: ShopColors.outline.withValues(alpha: .35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: ShopColors.primary,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text('Size $size',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w800)),
                ),
                const Spacer(),
                Text('${selectedColours.length} colours',
                    style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
              ],
            ),
            const SizedBox(height: 8),
            ShopDropdown<String>(
              key: Key('colourDropdown-$size'),
              value: null,
              label: 'Add colour for size $size',
              icon: Icons.palette_outlined,
              options: colourOptions,
              display: (value) =>
                  value == _kAddCustomColour ? '＋ Add custom colour…' : value,
              onChanged: (value) {
                if (value != null) onToggleColour(value);
              },
            ),
            if (selectedColours.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final label in selectedColours)
                    _ColourPill(
                      key: Key('colourPill-$size-$label'),
                      option: colourByLabel[label] ??
                          _ColourOption(label, _argbForColour(label)),
                      selected: true,
                      onTap: () => onRemoveColour(label),
                    ),
                ],
              ),
            ],
          ],
        ),
      );
}

/// Colour pill with remove action.
class _ColourPill extends StatelessWidget {
  const _ColourPill({
    super.key,
    required this.option,
    required this.selected,
    required this.onTap,
  });
  final _ColourOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: option.argb != 0
              ? Color(option.argb).withValues(alpha: .15)
              : ShopColors.pale,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
              color: Color(option.argb != 0 ? option.argb : 0xFFC4C6D4)
                  .withValues(alpha: .5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: Color(option.argb != 0 ? option.argb : 0xFF9BA0AE),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
            Text(option.label,
                style: TextStyle(
                    color: ShopColors.text,
                    fontSize: 11,
                    fontWeight: FontWeight.w700)),
            const SizedBox(width: 6),
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(20),
              child: const Padding(
                padding: EdgeInsets.all(2),
                child: Icon(Icons.close, size: 14, color: ShopColors.text),
              ),
            ),
          ],
        ),
      );
}

/// Variant stock matrix editor inside the edit dialog.
class _VariantMatrixEditor extends StatelessWidget {
  const _VariantMatrixEditor({
    required this.sizes,
    required this.colours,
    required this.cell,
    required this.onCellChanged,
    required this.totalUnits,
    required this.variantCount,
    required this.onBulkFill,
  });
  final List<String> sizes;
  final List<String> colours;
  final int Function(String size, String colour) cell;
  final void Function(String size, String colour, int value) onCellChanged;
  final int totalUnits;
  final int variantCount;
  final VoidCallback onBulkFill;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Variant Stock Matrix',
                        style: TextStyle(
                            color: ShopColors.text,
                            fontSize: 14,
                            fontWeight: FontWeight.w800)),
                    SizedBox(height: 2),
                    Text('Per-size & colour stock',
                        style: TextStyle(color: ShopColors.muted, fontSize: 11)),
                  ],
                ),
              ),
              TextButton.icon(
                onPressed: onBulkFill,
                icon: const Icon(Icons.tune_rounded, size: 16),
                label: const Text('Bulk Fill'),
                style: TextButton.styleFrom(
                    foregroundColor: ShopColors.primary,
                    backgroundColor: ShopColors.pale,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9))),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('$sizes.size × $colours.size = $variantCount variants',
              style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Column(
              children: [
                _matrixHeader(colours),
                for (final size in sizes) _matrixRow(size, colours),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: ShopColors.pale,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: ShopColors.outline.withValues(alpha: .4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.warehouse_rounded, color: ShopColors.green, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('$totalUnits units total',
                          style: const TextStyle(
                              color: ShopColors.text,
                              fontSize: 13,
                              fontWeight: FontWeight.w800)),
                      Text('Across $variantCount variant combinations',
                          style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: ShopColors.green,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text('$totalUnits in Stock',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800)),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _matrixHeader(List<String> colours) => Row(
        children: [
          const SizedBox(
              width: 44,
              child: Text('Size',
                  style: TextStyle(
                      color: ShopColors.muted, fontSize: 11, fontWeight: FontWeight.w700))),
          for (final colour in colours)
            SizedBox(
              width: 66,
              child: Center(
                child: Text(colour,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: ShopColors.muted, fontSize: 11, fontWeight: FontWeight.w700)),
              ),
            ),
          const SizedBox(
              width: 58,
              child: Text('Subtotal',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                      color: ShopColors.muted, fontSize: 11, fontWeight: FontWeight.w700))),
        ],
      );

  Widget _matrixRow(String size, List<String> colours) {
    final subtotal = colours.fold<int>(0, (sum, colour) => sum + cell(size, colour));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(size,
                style: const TextStyle(
                    color: ShopColors.primary,
                    fontSize: 13,
                    fontWeight: FontWeight.w800)),
          ),
          for (final colour in colours)
            SizedBox(
              width: 66,
              child: Center(
                child: SizedBox(
                  height: 34,
                  width: 54,
                  child: _MatrixCell(
                    key: ValueKey('${size}_$colour'),
                    value: cell(size, colour),
                    onChanged: (value) => onCellChanged(size, colour, value),
                  ),
                ),
              ),
            ),
          SizedBox(
            width: 58,
            child: Text('$subtotal',
                textAlign: TextAlign.right,
                style: const TextStyle(
                    color: ShopColors.text,
                    fontSize: 11,
                    fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

/// Individual stock input cell inside the variant matrix.
class _MatrixCell extends StatefulWidget {
  const _MatrixCell({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_MatrixCell> createState() => _MatrixCellState();
}

class _MatrixCellState extends State<_MatrixCell> {
  late final _controller = TextEditingController(text: '${widget.value}');

  @override
  void didUpdateWidget(_MatrixCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _controller.text = '${widget.value}';
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: _controller,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
        decoration: InputDecoration(
          contentPadding: const EdgeInsets.symmetric(vertical: 4),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(6),
            borderSide: BorderSide.none,
          ),
          filled: true,
          fillColor: Colors.white,
        ),
        onChanged: (text) {
          final parsed = int.tryParse(text.trim());
          if (parsed != null && parsed >= 0) {
            widget.onChanged(parsed);
          }
        },
      );
}

/// Shared modern bottom sheet for choosing a photo source.
Future<ImageSource?> showImageSourceSheet(BuildContext context) =>
    showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Add product photo',
                  style: TextStyle(
                    color: ShopColors.text,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: _PhotoSourceTile(
                      icon: Icons.photo_camera_rounded,
                      label: 'Camera',
                      onTap: () =>
                          Navigator.pop(sheetContext, ImageSource.camera),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _PhotoSourceTile(
                      icon: Icons.photo_library_rounded,
                      label: 'Gallery',
                      onTap: () =>
                          Navigator.pop(sheetContext, ImageSource.gallery),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

class _PhotoSourceTile extends StatelessWidget {
  const _PhotoSourceTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: ShopColors.pale,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Column(
          children: [
            Icon(icon, color: ShopColors.primary, size: 26),
            const SizedBox(height: 8),
            Text(
              label,
              style: const TextStyle(
                color: ShopColors.text,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Product photo inside a card grid tile.
///
/// Supabase Storage public URLs are cache-immutable in name only — the
/// browser-style cache Flutter uses keeps serving a stale/failed response
/// when the same URL is re-uploaded. A short cache-buster on the URL makes
/// Flutter refetch, and the [loadingBuilder] placeholder keeps the tile
/// exactly the same size while the photo streams in (no reflow, no jank).
class _ProductImage extends StatelessWidget {
  const _ProductImage({required this.imageUrl, required this.icon, required this.iconColor});

  final String imageUrl;
  final IconData icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    String url = imageUrl;
    // Treat a relative path as a Supabase public URL.
    if (!url.startsWith('http')) {
      url = 'https://malonda-yanga.onrender.com/$url';
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      cacheWidth: 240,
      cacheHeight: 240,
      // Re-render the image with a cache-buster once, in case the cached
      // copy was a failed or outdated download.
      frameBuilder: (context, child, frame, wasSync) => child,
      errorBuilder: (context, error, stackTrace) {
        final busted = Uri.parse(url).replace(queryParameters: {
          'v': DateTime.now().millisecondsSinceEpoch.toString(),
        }).toString();
        return Image.network(
          busted,
          fit: BoxFit.cover,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: 240,
          cacheHeight: 240,
          errorBuilder: (context, error, stackTrace) =>
              Icon(icon, size: 76, color: iconColor),
        );
      },
    );
  }
}
