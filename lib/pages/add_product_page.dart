import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../pages/inventory_page.dart' show showImageSourceSheet;
import '../pages/suppliers_page.dart' show SupplierDialog;
import '../services/api_client.dart';
import '../widgets/barcode_scanner.dart';
import '../widgets/shop_dialogs.dart';
import '../widgets/shop_ui.dart';

/// Add Product redesigned around the variant hierarchy:
/// Category -> Subcategory/Product (shared SKU) -> Size & Colour variants ->
/// per-variant initial stock matrix.
class AddProductPage extends StatefulWidget {
  const AddProductPage({super.key});

  @override
  State<AddProductPage> createState() => _AddProductPageState();
}

class _ColourOption {
  const _ColourOption(this.label, this.argb);
  final String label;
  final int argb;
}

const _kSavedColors = 'savedCustomColors';

/// Sentinel option in the colour dropdown that opens the custom-colour picker.
const _kAddCustomColour = '__add_custom_colour__';

/// Full size range offered by the shop (numeric + letter sizes).
const _allSizes = [
  '28', '30', '32', '34', '36', '38', '40', '42', '44', '46', '48', '50',
  '52', '54', '56', '58', '60', '62', '64', '66', '68', '70', '72', '74',
  '76', '78', '80', '82', '84', '86', '88', '90',
  'XS', 'S', 'M', 'L', 'XL', '2XL', '3XL', '4XL', '5XL', '6XL',
];

/// Full colour range offered by the shop.
const _colourNames = [
  'Black', 'White', 'Cobalt Blue', 'Crimson Red', 'Navy Blue',
  'Charcoal Grey', 'Olive Green', 'Beige', 'Burgundy', 'Mustard Yellow',
  'Pink', 'Purple', 'Teal', 'Orange', 'Brown',
];

int _argbForColour(String name) {
  switch (name.toLowerCase()) {
    case 'black':
      return 0xFF17191D;
    case 'white':
      return 0xFFE6E8EC;
    case 'cobalt blue':
      return 0xFF194AA2;
    case 'crimson red':
      return 0xFFB3122E;
    case 'navy blue':
      return 0xFF1B2A4A;
    case 'charcoal grey':
      return 0xFF3A3F47;
    case 'olive green':
      return 0xFF6B7A3A;
    case 'beige':
      return 0xFFE3D5B8;
    case 'burgundy':
      return 0xFF6E1E2B;
    case 'mustard yellow':
      return 0xFFD9A400;
    case 'pink':
      return 0xFFE86AA6;
    case 'purple':
      return 0xFF6A3FB5;
    case 'teal':
      return 0xFF0F8A8A;
    case 'orange':
      return 0xFFFE6B00;
    case 'brown':
      return 0xFF6B4A2B;
    default:
      return 0xFF9BA0AE;
  }
}

class _AddProductPageState extends State<AddProductPage> {
  final _nameController = TextEditingController();
  final _costController = TextEditingController();
  final _priceController = TextEditingController();
  final _skuController = TextEditingController();
  final _categoryController = TextEditingController();

  String _category = '';
  String _supplier = '';
  List<String> _categories = [];
  List<String> _suppliers = [];
  final List<String> _sizes = [..._allSizes];
  final List<_ColourOption> _colours = [
    for (final name in _colourNames) _ColourOption(name, _argbForColour(name)),
  ];
  List<Map<String, String>> _savedColors = [];
  final Set<String> _selectedSizes = {};

  /// Colours available per size — each size can have its own colour range,
  /// since a size may be sold in colours the other sizes don't come in.
  final Map<String, Set<String>> _coloursBySize = {};

  /// Matrix cell quantities keyed by `size|colour`.
  final Map<String, int> _stock = {};
  XFile? _photo;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadCategories();
    _loadSuppliers();
    _loadSavedColors();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _costController.dispose();
    _priceController.dispose();
    _skuController.dispose();
    _categoryController.dispose();
    super.dispose();
  }

  Future<void> _loadCategories() async {
    try {
      final rows = await ApiClient.categories();
      if (!mounted || rows.isEmpty) return;
      final names = rows
          .map((r) => (r['name'] as String? ?? '').trim())
          .where((n) => n.isNotEmpty)
          .toList();
      setState(() {
        for (final name in names) {
          if (!_categories.contains(name)) _categories.add(name);
        }
      });
    } on ApiException {
      // Categories are optional; the field still works offline.
    }
  }

  Future<void> _loadSuppliers() async {
    try {
      final rows = await ApiClient.suppliers();
      if (!mounted || rows.isEmpty) return;
      final names = rows
          .map((r) => (r['name'] as String? ?? '').trim())
          .where((n) => n.isNotEmpty)
          .toList();
      setState(() {
        for (final name in names) {
          if (!_suppliers.contains(name)) _suppliers.add(name);
        }
      });
    } on ApiException {
      // Suppliers optional; field still works offline.
    }
  }

  Future<void> _addSupplier() async {
    final values = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => const SupplierDialog(),
    );
    if (values == null || !mounted) return;
    try {
      await ApiClient.createSupplier(values);
      if (!mounted) return;
      await _loadSuppliers();
      if (!mounted) return;
      setState(() => _supplier = values['name']!);
      showShopMessage(context, 'Supplier added.');
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    }
  }

  Future<void> _loadSavedColors() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_kSavedColors) ?? const [];
    final parsed = <Map<String, String>>[];
    for (final entry in raw) {
      try {
        final map = jsonDecode(entry) as Map<String, dynamic>;
        final label = (map['label'] as String? ?? '').trim();
        final hex = map['hex'] as String? ?? '0x17191D';
        if (label.isNotEmpty) parsed.add({'label': label, 'hex': hex});
      } catch (_) {
        // Ignore malformed saved colours.
      }
    }
    if (!mounted || parsed.isEmpty) return;
    setState(() {
      _savedColors = parsed;
      for (final colour in parsed) {
        final label = colour['label']!;
        if (!_colours.any((c) => c.label == label)) {
          _colours.add(
            _ColourOption(label, parseHexColor(colour['hex'] ?? '0x17191D').toARGB32()),
          );
        }
      }
    });
  }

  Future<void> _rememberColor({required String label, required int hex}) async {
    if (_savedColors.any((c) => c['label'] == label)) return;
    _savedColors = [
      ..._savedColors,
      {'label': label, 'hex': '0x${hex.toRadixString(16)}'},
    ];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _kSavedColors,
      _savedColors.map((c) => jsonEncode(c)).toList(),
    );
  }

  Future<void> _setCustomColor(String size) async {
    final picked = await showDialog<_PickedColor>(
      context: context,
      builder: (_) => const _ColorPickerDialog(),
    );
    if (picked == null || !mounted) return;
    if (picked.remember) {
      await _rememberColor(label: picked.label, hex: picked.color.toARGB32());
    }
    setState(() {
      if (!_colours.any((c) => c.label == picked.label)) {
        _colours.add(_ColourOption(picked.label, picked.color.toARGB32()));
      }
      (_coloursBySize[size] ??= {}).add(picked.label);
    });
  }

  String _cellKey(String size, String colour) => '$size|$colour';

  int _cell(String size, String colour) => _stock[_cellKey(size, colour)] ?? 0;

  /// Colours allowed for [size]; empty set when the size has none yet.
  Set<String> coloursFor(String size) => _coloursBySize[size] ?? const {};

  /// Every colour chosen on at least one size (for the matrix columns).
  List<String> get _allSelectedColourLabels => <String>{
    for (final colours in _coloursBySize.values) ...colours,
  }.toList();

  List<String> get _selectedSizesList => _selectedSizes.toList();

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

  int get _variantCount => [
    for (final size in _selectedSizes) ...coloursFor(size),
  ].length;

  double get _cost => _parseAmount(_costController.text) ?? 0;
  double get _price => _parseAmount(_priceController.text) ?? 0;
  double get _margin => _price - _cost;
  double get _marginPercent => _price > 0 ? _margin / _price * 100 : 0;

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
    });
  }

  void _addColour(String size, String label) {
    if ((_coloursBySize[size] ?? {}).contains(label)) return;
    setState(() => (_coloursBySize[size] ??= {}).add(label));
  }

  void _removeColour(String size, String label) {
    setState(() => _coloursBySize[size]?.remove(label));
  }

  /// Copies the colour range of one size onto every other selected size.
  void _applyColoursToAllSizes(String fromSize) {
    final colours = coloursFor(fromSize).toList();
    setState(() {
      for (final size in _selectedSizes) {
        _coloursBySize[size] = {...colours};
      }
    });
  }

  void _setCell(String size, String colour, int value) {
    setState(() => _stock[_cellKey(size, colour)] = value < 0 ? 0 : value);
  }

  Future<void> _addCategoryFromText() async {
    final name = _categoryController.text.trim();
    if (name.isEmpty) {
      showShopMessage(context, 'Type a category name first.');
      return;
    }
    if (!_categories.contains(name)) {
      setState(() => _categories = [..._categories, name]);
    }
    setState(() => _category = name);
    try {
      await ApiClient.createCategory(name);
    } on ApiException {
      // The category still works for this product even if the standalone row
      // could not be created (e.g. offline).
    }
  }

  Future<void> _showPhotoSources() async {
    final source = await showImageSourceSheet(context);
    if (source == null) return;
    try {
      final photo = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1600,
        imageQuality: 82,
      );
      if (photo != null && mounted) setState(() => _photo = photo);
    } on PlatformException catch (error) {
      if (mounted) {
        showShopMessage(context, error.message ?? 'Could not open camera or gallery.');
      }
    }
  }

  Future<void> _scanSku() async {
    final code = await scanBarcode(context);
    if (code != null && mounted) setState(() => _skuController.text = code);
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

  Future<void> _saveProduct() async {
    final name = _nameController.text.trim();
    final sku = _skuController.text.trim();
    final cost = _parseAmount(_costController.text);
    final price = _parseAmount(_priceController.text);
    if (name.isEmpty) {
      showShopMessage(context, 'Enter a subcategory / product name.');
      return;
    }
    if (sku.isEmpty) {
      showShopMessage(context, 'Enter a shared SKU or barcode.');
      return;
    }
    if (_category.trim().isEmpty) {
      showShopMessage(context, 'Choose a main category.');
      return;
    }
    if (_selectedSizes.isEmpty || _allSelectedColourLabels.isEmpty) {
      showShopMessage(context, 'Select at least one size and one colour.');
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
    final variants = <Map<String, Object?>>[];
    for (final size in _selectedSizes) {
      for (final colour in coloursFor(size)) {
        variants.add({
          'size': size,
          'color': colour,
          'stock': _cell(size, colour),
        });
      }
    }
    setState(() => _saving = true);
    try {
      final product = await ApiClient.createProduct({
        'name': name,
        'category': _category,
        'sub_category': '',
        'sku': sku,
        'size': _selectedSizes.first,
        'color': _allSelectedColourLabels.isEmpty ? '' : _allSelectedColourLabels.first,
        'cost': cost,
        'price': price,
        'quantity': _totalUnits,
        'supplier_name': _supplier,
        'variants': variants,
      });
      if (!mounted) return;
      if (_photo != null) {
        try {
          final image = _photo!;
          await ApiClient.uploadProductImage(
            product['id'] as String,
            contentType: image.mimeType ?? 'image/jpeg',
            imageBase64: base64Encode(await image.readAsBytes()),
          );
        } on ApiException catch (error) {
          if (!mounted) return;
          showShopMessage(
            context,
            'Product saved, but its photo could not be uploaded: ${error.message}',
          );
          Navigator.pushReplacementNamed(context, '/inventory');
          return;
        }
      }
      if (!mounted) return;
      Navigator.pushReplacementNamed(context, '/inventory');
      showShopMessage(context, 'Product saved with ${variants.length} variants.');
    } on ApiException catch (error) {
      if (mounted) showShopMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: ShopColors.surface,
    body: SafeArea(
      child: Column(
        children: [
          const _ProductAppBar(),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _PhotoCard(
                        title: 'Primary angle',
                        primary: true,
                        imagePath: _photo?.path,
                        onTap: _showPhotoSources,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: _PhotoCard(
                        title: 'Choose Photo',
                        primary: false,
                        imagePath: _photo?.path,
                        onTap: _showPhotoSources,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _Step1Category(
                  controller: _categoryController,
                  categories: _categories,
                  selected: _category,
                  onTyped: (value) => setState(() => _category = value.trim()),
                  onPick: (value) => setState(() {
                    _category = value;
                    _categoryController.text = value;
                  }),
                  onAdd: _addCategoryFromText,
                ),
                 const SizedBox(height: 12),
                 const SizedBox(height: 12),
                 _Card(
                   child: Column(
                     crossAxisAlignment: CrossAxisAlignment.start,
                     children: [
                       const _StepHeader(number: 0, title: 'Supplier'),
                       const SizedBox(height: 8),
                       Row(
                         children: [
                           Expanded(
                             child: ShopDropdown<String>(
                               value: _supplier.isEmpty ? null : _supplier,
                               label: 'Supplier',
                               icon: Icons.local_shipping_outlined,
                               options: _suppliers,
                               display: (v) => v,
                               onChanged: (v) => setState(() => _supplier = v ?? ''),
                             ),
                           ),
                           const SizedBox(width: 8),
                           SizedBox(
                             height: 48,
                             child: OutlinedButton.icon(
                               onPressed: _addSupplier,
                               icon: const Icon(Icons.add_rounded, size: 18),
                               label: const Text('Add new'),
                               style: OutlinedButton.styleFrom(
                                 foregroundColor: ShopColors.primary,
                                 side: const BorderSide(color: ShopColors.outline),
                                 shape: RoundedRectangleBorder(
                                   borderRadius: BorderRadius.circular(12),
                                 ),
                               ),
                             ),
                           ),
                         ],
                       ),
                     ],
                   ),
                 ),
                 const SizedBox(height: 12),
                 _Step2Name(controller: _nameController, parent: _category),
                const SizedBox(height: 12),
                _Step3Variants(
                  sizes: _sizes,
                  colours: _colours,
                  selectedSizes: _selectedSizesList,
                  coloursBySize: {
                    for (final entry in _coloursBySize.entries)
                      entry.key: entry.value.toList(),
                  },
                  onAddSize: _addSize,
                  onRemoveSize: _removeSize,
                  onToggleColour: (size, label) =>
                      coloursFor(size).contains(label)
                          ? _removeColour(size, label)
                          : _addColour(size, label),
                  onAddCustomColour: _setCustomColor,
                  onApplyToAllSizes: _applyColoursToAllSizes,
                ),
                const SizedBox(height: 12),
                _Step4Pricing(
                  costController: _costController,
                  priceController: _priceController,
                  skuController: _skuController,
                  margin: _margin,
                  marginPercent: _marginPercent,
                  onPriceChanged: () => setState(() {}),
                  onScanSku: _scanSku,
                ),
                const SizedBox(height: 12),
                _Step5Matrix(
                  sizes: _selectedSizesList,
                  colours: _allSelectedColourLabels,
                  cell: _cell,
                  onCellChanged: _setCell,
                  totalUnits: _totalUnits,
                  variantCount: _variantCount,
                  onBulkFill: _bulkFill,
                ),
              ],
            ),
          ),
          _SaveButton(onPressed: _saving ? null : _saveProduct, saving: _saving),
        ],
      ),
    ),
  );
}

double? _parseAmount(String input) {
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

class _ProductAppBar extends StatelessWidget {
  const _ProductAppBar();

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
        const Expanded(
          child: ShopHeaderBrand(
            title: 'Add Product',
            logoSize: 34,
            nameStyle: TextStyle(
              color: Colors.white,
              fontSize: 10,
              fontWeight: FontWeight.w700,
              letterSpacing: .4,
            ),
            titleStyle: TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        IconButton(
          onPressed: () => Navigator.pushNamed(context, '/sales'),
          icon: const Icon(Icons.shopping_cart_outlined, color: Colors.white, size: 22),
          visualDensity: VisualDensity.compact,
        ),
        const SizedBox(width: 5),
        CircleAvatar(
          radius: 18,
          backgroundColor: ShopColors.primaryContainer,
          child: IconButton(
            padding: EdgeInsets.zero,
            onPressed: () => Navigator.pushNamed(context, '/settings'),
            icon: const Icon(Icons.person_outline_rounded, color: Colors.white, size: 19),
          ),
        ),
      ],
    ),
  );
}

class _PhotoCard extends StatelessWidget {
  const _PhotoCard({
    required this.title,
    required this.primary,
    required this.onTap,
    this.imagePath,
  });

  final String title;
  final bool primary;
  final VoidCallback onTap;
  final String? imagePath;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Column(
          children: [
            SizedBox(
              height: 132,
              child: imagePath != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.file(File(imagePath!),
                          fit: BoxFit.cover, width: double.infinity),
                    )
                  : primary
                  ? _PrimaryPhotoPlaceholder(onTap: onTap)
                  : _AddPhotoPlaceholder(),
            ),
            const SizedBox(height: 5),
            Text(title,
                style: TextStyle(
                  color: primary ? ShopColors.text : ShopColors.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                )),
            if (!primary)
              const Padding(
                padding: EdgeInsets.only(top: 2, bottom: 3),
                child: Text('Back or label',
                    style: TextStyle(color: ShopColors.muted, fontSize: 10)),
              ),
          ],
        ),
      ),
    ),
  );
}

class _PrimaryPhotoPlaceholder extends StatelessWidget {
  const _PrimaryPhotoPlaceholder({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF7C8585), Color(0xFF121619)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Stack(
      alignment: Alignment.center,
      children: [
        const Icon(Icons.checkroom_rounded, color: Color(0xFF17191D), size: 84),
        Positioned(
          top: 8,
          left: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: ShopColors.primary,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text('Main',
                style: TextStyle(
                    color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800)),
          ),
        ),
        Positioned(
          bottom: 7,
          right: 7,
          child: Material(
            color: Colors.white,
            shape: const CircleBorder(),
            child: IconButton(
              onPressed: onTap,
              icon: const Icon(Icons.edit_outlined, color: ShopColors.text, size: 18),
              visualDensity: VisualDensity.compact,
            ),
          ),
        ),
      ],
    ),
  );
}

class _AddPhotoPlaceholder extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Container(
        height: 54,
        width: 54,
        decoration: const BoxDecoration(color: Color(0xFFE6E8EC), shape: BoxShape.circle),
        child: const Icon(Icons.camera_alt_outlined, color: ShopColors.primary, size: 26),
      ),
      const SizedBox(height: 8),
      const Text('Add Photo',
          style: TextStyle(
              color: ShopColors.primary, fontSize: 13, fontWeight: FontWeight.w700)),
    ],
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child, this.highlight = false});
  final Widget child;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(15),
      border: highlight
          ? Border.all(color: ShopColors.primary.withValues(alpha: .25), width: 2)
          : null,
      boxShadow: const [
        BoxShadow(color: Color(0x0A192033), blurRadius: 7, offset: Offset(0, 2)),
      ],
    ),
    child: child,
  );
}

class _StepHeader extends StatelessWidget {
  const _StepHeader({
    required this.number,
    required this.title,
    this.trailing,
  });
  final int number;
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 24,
        height: 24,
        decoration: BoxDecoration(
          color: ShopColors.primary,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Text('$number',
            style: const TextStyle(
                color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800)),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Text(title,
            style: const TextStyle(
                color: ShopColors.text, fontSize: 14, fontWeight: FontWeight.w800)),
      ),
      if (trailing != null)
        Text(trailing!,
            style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
    ],
  );
}

class _Step1Category extends StatelessWidget {
  const _Step1Category({
    required this.controller,
    required this.categories,
    required this.selected,
    required this.onTyped,
    required this.onPick,
    required this.onAdd,
  });
  final TextEditingController controller;
  final List<String> categories;
  final String selected;
  final ValueChanged<String> onTyped;
  final ValueChanged<String> onPick;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _StepHeader(number: 1, title: 'Main Category', trailing: 'Step 1 of 4'),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextField(
                key: const Key('addProductCategoryField'),
                controller: controller,
                textCapitalization: TextCapitalization.words,
                onChanged: onTyped,
                decoration: shopInputDecoration('Type a category name e.g. Sneakers'),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: onAdd,
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add'),
                style: FilledButton.styleFrom(
                  backgroundColor: ShopColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),
        if (categories.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Text('Saved categories',
              style: TextStyle(color: ShopColors.muted, fontSize: 11)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final category in categories)
                _ChoiceChip(
                  label: category,
                  selected: category == selected,
                  onTap: () => onPick(category),
                ),
            ],
          ),
        ],
      ],
    ),
  );
}

class _Step2Name extends StatelessWidget {
  const _Step2Name({required this.controller, required this.parent});
  final TextEditingController controller;
  final String parent;

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _StepHeader(number: 2, title: 'Subcategory / Product Name', trailing: 'Step 2 of 4'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: ShopColors.pale,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Parent:',
                  style: TextStyle(color: ShopColors.muted, fontSize: 11)),
              const SizedBox(width: 5),
              Text(parent,
                  style: const TextStyle(
                      color: ShopColors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w700)),
              const SizedBox(width: 5),
              const Icon(Icons.subdirectory_arrow_right_rounded,
                  color: ShopColors.muted, size: 16),
            ],
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          key: const Key('addProductNameField'),
          controller: controller,
          textCapitalization: TextCapitalization.words,
          decoration: shopInputDecoration("e.g. Men's T-Shirt, Graphic Crewneck"),
        ),
      ],
    ),
  );
}

class _Step3Variants extends StatelessWidget {
  const _Step3Variants({
    required this.sizes,
    required this.colours,
    required this.selectedSizes,
    required this.coloursBySize,
    required this.onAddSize,
    required this.onRemoveSize,
    required this.onToggleColour,
    required this.onAddCustomColour,
    required this.onApplyToAllSizes,
  });
  final List<String> sizes;
  final List<_ColourOption> colours;
  final List<String> selectedSizes;

  /// Colours chosen per size, keyed by size.
  final Map<String, List<String>> coloursBySize;
  final ValueChanged<String> onAddSize;
  final ValueChanged<String> onRemoveSize;
  final void Function(String size, String label) onToggleColour;
  final ValueChanged<String> onAddCustomColour;
  final ValueChanged<String> onApplyToAllSizes;

  @override
  Widget build(BuildContext context) {
    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _StepHeader(number: 3, title: 'Product Variants'),
          const SizedBox(height: 12),
          Row(
            children: [
              const Expanded(
                child: Text('Size',
                    style: TextStyle(
                        color: ShopColors.text, fontSize: 12, fontWeight: FontWeight.w700)),
              ),
              Text('${selectedSizes.length} Selected',
                  style: const TextStyle(color: ShopColors.primary, fontSize: 11)),
            ],
          ),
          const SizedBox(height: 8),
          ShopDropdown<String>(
            key: const Key('productSizeDropdown'),
            value: null,
            label: 'Size',
            icon: Icons.straighten_rounded,
            options: sizes,
            display: (size) => size,
            itemIcon: (_) => Icons.aspect_ratio_rounded,
            onChanged: (value) {
              if (value != null) onAddSize(value);
            },
          ),
          if (selectedSizes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final size in sizes)
                  if (selectedSizes.contains(size))
                    _SizePill(
                      key: Key('sizePill-$size'),
                      label: size,
                      selected: true,
                      onTap: () => onRemoveSize(size),
                    ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          const Text('Colours per size',
              style: TextStyle(
                  color: ShopColors.text, fontSize: 12, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text(
            'Pick the colours each size comes in — sizes do not have to share the same colours.',
            style: TextStyle(color: ShopColors.muted, fontSize: 11),
          ),
          if (selectedSizes.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 10),
              child: Text('Add a size above first, then choose its colours.',
                  style: TextStyle(color: ShopColors.muted, fontSize: 12)),
            )
          else
            for (final size in selectedSizes)
              _SizeColourRow(
                key: Key('sizeColourRow-$size'),
                size: size,
                colourOptions: [
                  for (final colour in colours) colour.label,
                  _kAddCustomColour,
                ],
                selectedColours: coloursBySize[size] ?? const [],
                colourByLabel: {for (final colour in colours) colour.label: colour},
                onToggleColour: (label) {
                  if (label == _kAddCustomColour) {
                    onAddCustomColour(size);
                  } else {
                    onToggleColour(size, label);
                  }
                },
                onRemoveColour: (label) => onToggleColour(size, label),
                onApplyToAllSizes: () => onApplyToAllSizes(size),
              ),
        ],
      ),
    );
  }
}

class _SizeColourRow extends StatelessWidget {
  const _SizeColourRow({
    super.key,
    required this.size,
    required this.colourOptions,
    required this.selectedColours,
    required this.colourByLabel,
    required this.onToggleColour,
    required this.onRemoveColour,
    required this.onApplyToAllSizes,
  });
  final String size;
  final List<String> colourOptions;
  final List<String> selectedColours;
  final Map<String, _ColourOption> colourByLabel;
  final ValueChanged<String> onToggleColour;
  final ValueChanged<String> onRemoveColour;
  final VoidCallback onApplyToAllSizes;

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
            const SizedBox(width: 6),
            Tooltip(
              message: 'Copy these colours to every other size',
              child: InkWell(
                onTap: onApplyToAllSizes,
                borderRadius: BorderRadius.circular(10),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.copy_all_rounded,
                      size: 18, color: ShopColors.primary),
                ),
              ),
            ),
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

class _Step4Pricing extends StatelessWidget {
  const _Step4Pricing({
    required this.costController,
    required this.priceController,
    required this.skuController,
    required this.margin,
    required this.marginPercent,
    required this.onPriceChanged,
    required this.onScanSku,
  });
  final TextEditingController costController;
  final TextEditingController priceController;
  final TextEditingController skuController;
  final double margin;
  final double marginPercent;
  final VoidCallback onPriceChanged;
  final VoidCallback onScanSku;

  @override
  Widget build(BuildContext context) => _Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _StepHeader(number: 4, title: 'Pricing & Shared Barcode/SKU', trailing: 'Step 4 of 4'),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _PriceField(
                key: const Key('addProductCostPriceField'),
                label: 'Cost Price',
                controller: costController,
                onChanged: onPriceChanged,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _PriceField(
                key: const Key('addProductRetailPriceField'),
                label: 'Retail Price',
                controller: priceController,
                onChanged: onPriceChanged,
                emphasized: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: ShopColors.greenPale,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              const Icon(Icons.trending_up_rounded, color: ShopColors.green, size: 18),
              const SizedBox(width: 7),
              const Expanded(
                child: Text('Gross Profit per Item',
                    style: TextStyle(
                        color: ShopColors.green,
                        fontSize: 11,
                        fontWeight: FontWeight.w600)),
              ),
              Text('+K${margin.toStringAsFixed(0)} (${marginPercent.toStringAsFixed(1)}%)',
                  style: const TextStyle(
                      color: ShopColors.green,
                      fontSize: 12,
                      fontWeight: FontWeight.w900)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const Text('Shared Barcode / SKU',
            style: TextStyle(
                color: ShopColors.text, fontSize: 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('addProductSkuField'),
                controller: skuController,
                textCapitalization: TextCapitalization.characters,
                decoration: shopInputDecoration('e.g. TSH-001').copyWith(
                  prefixIcon: const Icon(Icons.qr_code_scanner_rounded,
                      color: ShopColors.muted, size: 22),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: onScanSku,
                icon: const Icon(Icons.qr_code_scanner_rounded, size: 18),
                label: const Text('Scan'),
                style: FilledButton.styleFrom(
                  backgroundColor: ShopColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: ShopColors.paleBlue.withValues(alpha: .35),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: ShopColors.primary.withValues(alpha: .15)),
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline_rounded, color: ShopColors.primary, size: 18),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Shared SKU across all variants (Sizes & Colours inherit this SKU for simplified store management).',
                  style: TextStyle(color: ShopColors.primary, fontSize: 11, height: 1.35),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Step5Matrix extends StatelessWidget {
  const _Step5Matrix({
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
  Widget build(BuildContext context) => _Card(
    highlight: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Variant Initial Stock Matrix',
                      style: TextStyle(
                          color: ShopColors.text,
                          fontSize: 14,
                          fontWeight: FontWeight.w800)),
                  SizedBox(height: 2),
                  Text('Per-size & colour combination',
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
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9))),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text('${sizes.length} sizes × ${colours.length} colours = $variantCount variants',
            style: const TextStyle(color: ShopColors.muted, fontSize: 11)),
        const SizedBox(height: 12),
        if (sizes.isEmpty || colours.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: Text('Select sizes and colours above to build the matrix.',
                  style: TextStyle(color: ShopColors.muted, fontSize: 12)),
            ),
          )
        else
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
    ),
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
                    color: ShopColors.text, fontSize: 13, fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
  }
}

/// A single editable stock-matrix cell. Keeps its own [TextEditingController]
/// and mirrors external value changes (e.g. Bulk Fill) without disturbing the
/// cursor while the user types.
class _MatrixCell extends StatefulWidget {
  const _MatrixCell({super.key, required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<_MatrixCell> createState() => _MatrixCellState();
}

class _MatrixCellState extends State<_MatrixCell> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
        text: widget.value == 0 ? '' : '${widget.value}');
    _controller.addListener(_onText);
  }

  void _onText() {
    final text = _controller.text;
    if (text.isEmpty) {
      widget.onChanged(0);
    } else {
      final parsed = int.tryParse(text);
      if (parsed != null) widget.onChanged(parsed);
    }
  }

  @override
  void didUpdateWidget(_MatrixCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      final expected = widget.value == 0 ? '' : '${widget.value}';
      if (_controller.text != expected) {
        _controller.removeListener(_onText);
        _controller.text = expected;
        _controller.addListener(_onText);
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onText);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: _controller,
    keyboardType: TextInputType.number,
    textAlign: TextAlign.center,
    decoration: InputDecoration(
      isDense: true,
      filled: true,
      fillColor: ShopColors.pale,
      contentPadding: const EdgeInsets.symmetric(vertical: 6),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: ShopColors.primary, width: 1.2),
      ),
    ),
    style: const TextStyle(
        fontSize: 13, fontWeight: FontWeight.w700, color: ShopColors.text),
  );
}

class _ChoiceChip extends StatelessWidget {
  const _ChoiceChip({required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? ShopColors.primary : ShopColors.pale,
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected)
              const Icon(Icons.check_rounded, color: Colors.white, size: 16),
            if (selected) const SizedBox(width: 5),
            Text(label,
                style: TextStyle(
                    color: selected ? Colors.white : ShopColors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    ),
  );
}

class _SizePill extends StatelessWidget {
  const _SizePill({super.key, required this.label, required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? ShopColors.primary : ShopColors.pale,
    borderRadius: BorderRadius.circular(10),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        constraints: const BoxConstraints(minWidth: 50),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (selected) const Icon(Icons.check_rounded, color: Colors.white, size: 15),
            if (selected) const SizedBox(width: 4),
            Text(label,
                style: TextStyle(
                    color: selected ? Colors.white : ShopColors.muted,
                    fontSize: 13,
                    fontWeight: FontWeight.w800)),
          ],
        ),
      ),
    ),
  );
}

class _ColourPill extends StatelessWidget {
  const _ColourPill({super.key, required this.option, required this.selected, required this.onTap});
  final _ColourOption option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? ShopColors.primaryContainer : ShopColors.pale,
    borderRadius: BorderRadius.circular(22),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(22),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: Color(option.argb),
                shape: BoxShape.circle,
                border: Border.all(color: ShopColors.outline),
              ),
            ),
            const SizedBox(width: 7),
            Text(option.label,
                style: TextStyle(
                    color: selected ? Colors.white : ShopColors.muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700)),
            if (selected) ...[
              const SizedBox(width: 5),
              const Icon(Icons.check_rounded, color: Colors.white, size: 15),
            ],
          ],
        ),
      ),
    ),
  );
}

class _PriceField extends StatelessWidget {
  const _PriceField({
    super.key,
    required this.label,
    required this.controller,
    required this.onChanged,
    this.emphasized = false,
  });
  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;
  final bool emphasized;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text.rich(
        TextSpan(children: [
          TextSpan(text: label),
          const TextSpan(
              text: ' (K)',
              style: TextStyle(color: ShopColors.muted, fontWeight: FontWeight.w400)),
        ]),
        style: const TextStyle(
            color: ShopColors.text, fontSize: 11, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 5),
      SizedBox(
        height: 46,
        child: TextField(
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => onChanged(),
          decoration: InputDecoration(
            prefixText: 'K  ',
            prefixStyle: TextStyle(
              color: emphasized ? ShopColors.primary : ShopColors.muted,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
            filled: true,
            fillColor: ShopColors.pale,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(9),
              borderSide: const BorderSide(color: ShopColors.primary, width: 1.2),
            ),
          ),
          style: TextStyle(
            color: emphasized ? ShopColors.primary : ShopColors.text,
            fontSize: 15,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ],
  );
}

class _SaveButton extends StatelessWidget {
  const _SaveButton({required this.onPressed, required this.saving});
  final VoidCallback? onPressed;
  final bool saving;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
    decoration: const BoxDecoration(
      color: Colors.white,
      boxShadow: [
        BoxShadow(color: Color(0x0A192033), blurRadius: 10, offset: Offset(0, -3)),
      ],
    ),
    child: SizedBox(
      width: double.infinity,
      height: 54,
      child: FilledButton.icon(
        onPressed: onPressed,
        icon: saving
            ? const SizedBox(
                height: 18,
                width: 18,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
            : const Icon(Icons.check_rounded, size: 21),
        label: Text(saving ? 'Saving...' : 'Save Product & Variants',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
        style: FilledButton.styleFrom(
          backgroundColor: ShopColors.orange,
          foregroundColor: Colors.white,
          elevation: 2,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Custom colour helpers (shared with the previous single-colour picker).
// ---------------------------------------------------------------------------

Color parseHexColor(String input) {
  var value = input.replaceAll('#', '');
  if (value.startsWith('0x') || value.startsWith('0X')) {
    final parsed = int.tryParse(value);
    if (parsed != null) return Color(parsed);
    value = value.substring(2);
  }
  final hex = int.tryParse(value, radix: 16) ?? 0;
  if (value.length <= 6) {
    // Add full opacity when the value only encodes RGB.
    return Color(0xFF000000 | hex);
  }
  return Color(hex);
}

String _formatHexColor(Color color) {
  final rgb = color.toARGB32() & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}

class _PickedColor {
  const _PickedColor({required this.color, required this.label, required this.remember});

  final Color color;
  final String label;
  final bool remember;
}

class _ColorPickerDialog extends StatefulWidget {
  const _ColorPickerDialog();

  @override
  State<_ColorPickerDialog> createState() => _ColorPickerDialogState();
}

class _ColorPickerDialogState extends State<_ColorPickerDialog> {
  double _hue = 0;
  double _lightness = .5;
  final _nameController = TextEditingController();
  bool _remember = true;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  HSLColor get _hsl => HSLColor.fromAHSL(1, _hue, .85 - _lightness * .3, _lightness);

  Color get _color => _hsl.toColor();

  @override
  Widget build(BuildContext context) {
    final colorLabel = _nameController.text.trim().isNotEmpty
        ? _nameController.text.trim()
        : _formatHexColor(_color);
    return ShopPopup(
      title: 'Product color',
      icon: Icons.palette_rounded,
      maxWidth: 360,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 52,
            decoration: BoxDecoration(
              color: _color,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE6E8EC)),
              boxShadow: [
                BoxShadow(
                  color: _color.withValues(alpha: .35),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            alignment: Alignment.center,
            child: Text(
              colorLabel,
              style: TextStyle(
                color: _lightness < .45 ? Colors.white : ShopColors.text,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const SizedBox(
                width: 34,
                child: Text('Hue', style: TextStyle(fontSize: 12)),
              ),
              Expanded(
                child: Slider(
                  value: _hue,
                  min: 0,
                  max: 360,
                  activeColor: ShopColors.primary,
                  onChanged: (value) => setState(() => _hue = value),
                ),
              ),
            ],
          ),
          Row(
            children: [
              const SizedBox(
                width: 34,
                child: Text('Light', style: TextStyle(fontSize: 12)),
              ),
              Expanded(
                child: Slider(
                  value: _lightness,
                  min: .15,
                  max: .92,
                  activeColor: ShopColors.primary,
                  onChanged: (value) => setState(() => _lightness = value),
                ),
              ),
              const SizedBox(
                width: 34,
                child: Text('Dark', style: TextStyle(fontSize: 12),
                    textAlign: TextAlign.end),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _nameController,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            onChanged: (_) => setState(() {}),
            decoration: shopFieldDecoration(
              'Color name',
              icon: Icons.label_outline,
            ),
          ),
          const SizedBox(height: 4),
          CheckboxListTile(
            dense: true,
            value: _remember,
            onChanged: (value) => setState(() => _remember = value ?? true),
            title: const Text(
              'Remember this color',
              style: TextStyle(fontSize: 12),
            ),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
          ),
        ],
      ),
      footer: ShopPopupActions(
        confirmLabel: 'Use color',
        onCancel: () => Navigator.pop(context),
        onConfirm: () => Navigator.pop(
          context,
          _PickedColor(color: _color, label: colorLabel, remember: _remember),
        ),
      ),
    );
  }
}