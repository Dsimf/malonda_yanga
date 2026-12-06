import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:malonda_yanga/main.dart';
import 'package:malonda_yanga/pages/login_page.dart'
    show LoginPage, loginPrefsDisabledForTests;
import 'package:malonda_yanga/pages/add_product_page.dart';
import 'package:malonda_yanga/pages/inventory_page.dart';
import 'package:malonda_yanga/pages/inventory_report_page.dart';
import 'package:malonda_yanga/pages/inventory_reports_page.dart';
import 'package:malonda_yanga/pages/layby_page.dart';
import 'package:malonda_yanga/pages/reports_page.dart';
import 'package:malonda_yanga/pages/reports_hub.dart';
import 'package:malonda_yanga/pages/sale_success_page.dart';
import 'package:malonda_yanga/pages/sales_page.dart';
import 'package:malonda_yanga/pages/shop_registration_page.dart';
import 'package:malonda_yanga/services/api_client.dart';
import 'package:malonda_yanga/widgets/shop_dialogs.dart';
import 'package:malonda_yanga/widgets/shop_ui.dart';

void main() {
  setUp(() async {
    loginPrefsDisabledForTests = true;
    _lastLoginRequest = null;
    _lastRegisterRequest = null;
    _lastProductRequest = null;
    _lastSupplierRequest = null;
    ApiClient.configureForTesting(MockClient(_mockApi));
    await ApiClient.login('owner@example.com', 'demo-password');
  });

  test('API login sends credentials and receives the shop session', () async {
    final result = await ApiClient.login('owner@example.com', 'secret123');

    expect(jsonDecode(_lastLoginRequest!.body), {
      'email': 'owner@example.com',
      'password': 'secret123',
    });
    expect(result['shop']['id'], _shop['id']);
    expect(result['access_token'], 'test-access-token');
  });

  test('registration sends shop details to the backend', () async {
    final result = await ApiClient.register({
      'shop_name': 'Test Shop',
      'owner_name': 'Test Owner',
      'email': 'owner@example.com',
      'password': 'secret123',
      'location': 'Lusaka',
      'business_type': 'Boutique',
    });

    expect(result['requires_email_confirmation'], isFalse);
    final request = jsonDecode(_lastRegisterRequest!.body) as Map;
    expect(request['shop_name'], 'Test Shop');
    expect(request['owner_name'], 'Test Owner');
  });

  test('supplier create request sends supplier details', () async {
    final result = await ApiClient.createSupplier({
      'name': 'Textile House',
      'contact_name': 'A. Supplier',
      'phone': '+260 97 000 0000',
    });

    expect(result['name'], 'Textile House');
    final request = jsonDecode(_lastSupplierRequest!.body) as Map;
    expect(request['contact_name'], 'A. Supplier');
  });

  testWidgets('login form rejects empty credentials', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: const LoginPage(),
        routes: {'/home': (_) => const Scaffold(body: Text('Signed in'))},
      ),
    );

    await tester.ensureVisible(find.text('Sign In to Shop'));
    await tester.tap(find.text('Sign In to Shop'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('loginError')), findsOneWidget);
    expect(find.text('Signed in'), findsNothing);
  });

  testWidgets('login remember-me checkbox toggles', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: const LoginPage(),
        routes: {'/home': (_) => const Scaffold(body: Text('Signed in'))},
      ),
    );

    final checkbox = tester.widget<Checkbox>(
      find.byKey(const Key('rememberMeCheckbox')),
    );
    expect(checkbox.value, isFalse);

    await tester.tap(find.byKey(const Key('rememberMeCheckbox')));
    await tester.pump();

    expect(
      tester
          .widget<Checkbox>(find.byKey(const Key('rememberMeCheckbox')))
          .value,
      isTrue,
    );
  });

  testWidgets('landing page opens login and cashier routes', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const Urban7App());

    expect(find.textContaining('Run Your Fashion Store'), findsOneWidget);
    final background = tester.widget<Image>(
      find.byKey(const Key('landingBackgroundImage')),
    );
    expect(background.fit, BoxFit.cover);
    // The hero panel no longer paints a decoration; just check the key exists.
    expect(find.byKey(const Key('landingHeroPanel')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('landingSignInButton')));
    await tester.tap(find.byKey(const Key('landingSignInButton')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Welcome back!'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('loginEmailField')),
      'owner@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('loginPasswordField')),
      'demo-password',
    );
    await tester.ensureVisible(find.text('Sign In to Shop'));
    await tester.tap(find.text('Sign In to Shop'));
    await tester.pumpAndSettle();
    expect(find.text('Start Sales / Cashier'), findsOneWidget);

    Navigator.of(tester.element(find.text('Start Sales / Cashier')))
        .pushNamed('/sales');
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    expect(
      find.text('Your cart is empty. Add a product to begin.'),
      findsOneWidget,
    );
    expect(find.text('Men’s T-Shirt (K120)'), findsOneWidget);
  });

  testWidgets('all ten page routes build', (WidgetTester tester) async {
    await tester.pumpWidget(const Urban7App());

    const routes = [
      '/welcome',
      '/register',
      '/login',
      '/home',
      '/inventory',
      '/product/new',
      '/sales',
      '/sale/success',
      '/reports',
      '/settings',
      '/suppliers',
    ];

    for (final route in routes) {
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed(route);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'Route $route failed');
      navigator.pop();
      await tester.pumpAndSettle();
    }
  });

  testWidgets('sales supports variants and percentage discounts', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: const SalesPage(),
        routes: {'/sale/success': (_) => const SaleSuccessPage()},
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Men’s T-Shirt (K120)'));
    await tester.tap(find.text('Men’s T-Shirt (K120)'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Hoodie Jacket (K350)'));
    await tester.tap(find.text('Hoodie Jacket (K350)'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('options-Men’s T-Shirt')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saleSizeDropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('32').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('saleColorDropdown')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cobalt Blue').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save options'));
    await tester.pumpAndSettle();
    expect(find.text('32 · Cobalt Blue'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('discountPercentField')));
    await tester.enterText(find.byKey(const Key('discountPercentField')), '10');
    await tester.pumpAndSettle();
    expect(find.text('-K47'), findsOneWidget);
    expect(find.text('Complete Sale (K423)'), findsOneWidget);

    await tester.ensureVisible(find.text('Complete Sale (K423)'));
    await tester.tap(find.text('Complete Sale (K423)'));
    await tester.pumpAndSettle();
    expect(find.text('K423.00'), findsWidgets);
    expect(find.text('-K47.00'), findsOneWidget);
    expect(
      find.text('Size 32 • Color: Cobalt Blue (1 × K120.00)'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('add product size and colour dropdowns add selections', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: AddProductPage()));
    await tester.pumpAndSettle();

    Future<void> selectFromDropdown(String key, String option) async {
      final dropdown = tester.widget<ShopDropdown<String>>(
        find.byKey(Key(key)),
      );
      dropdown.onChanged(option);
      await tester.pumpAndSettle();
    }

    // Nothing is pre-selected; picking L from the dropdown selects it.
    await selectFromDropdown('productSizeDropdown', 'L');
    final sizeL = find.byKey(const Key('sizePill-L'));
    expect(sizeL, findsOneWidget);
    final sizeMaterial = tester.widget<Material>(
      find.descendant(of: sizeL, matching: find.byType(Material)).first,
    );
    expect(sizeMaterial.color, ShopColors.primary);

    await selectFromDropdown('productColourDropdown', 'Orange');
    expect(find.byKey(const Key('colourPill-Orange')), findsOneWidget);

    expect(find.text('Variant Initial Stock Matrix'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'add product accepts comma decimals and submits the variant matrix',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: const AddProductPage(),
          routes: {
            '/inventory': (_) => const Scaffold(body: Text('Inventory')),
          },
        ),
      );
      await tester.pumpAndSettle();

      Future<void> enterField(String key, String value) async {
        final finder = find.byKey(Key(key));
        await tester.ensureVisible(finder);
        await tester.enterText(finder, value);
      }

      Future<void> selectFromDropdown(String key, String option) async {
        final dropdown = tester.widget<ShopDropdown<String>>(
          find.byKey(Key(key)),
        );
        dropdown.onChanged(option);
        await tester.pumpAndSettle();
      }

      await enterField('addProductCategoryField', 'T-Shirts');
      await enterField('addProductNameField', 'Test Shirt');
      // No defaults: pick two sizes and two colours from the dropdowns.
      await selectFromDropdown('productSizeDropdown', 'S');
      await selectFromDropdown('productSizeDropdown', 'M');
      await selectFromDropdown('productColourDropdown', 'Black');
      await selectFromDropdown('productColourDropdown', 'White');

      await enterField('addProductCostPriceField', '12,50');
      await enterField('addProductRetailPriceField', '19.99');
      await enterField('addProductSkuField', 'TEST-SHIRT-001');

      final saveButton = find.text('Save Product & Variants');
      await tester.tap(saveButton);
      await tester.pumpAndSettle();

      expect(find.text('Inventory'), findsOneWidget);
      final request = jsonDecode(_lastProductRequest!.body) as Map;
      expect(request['name'], 'Test Shirt');
      expect(request['sku'], 'TEST-SHIRT-001');
      expect(request['cost'], 12.5);
      expect(request['price'], 19.99);
      // 2 selected sizes × 2 selected colours = 4 variant combinations.
      expect((request['variants'] as List).length, 4);
    },
  );

  testWidgets(
    'reports supports period, date, product filter and chart selection',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(const MaterialApp(home: ReportsPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('reportPeriodWeekly')));
      await tester.pumpAndSettle();
      expect(find.text('This Week’s Summary'), findsOneWidget);
      expect(find.text('K6480'), findsOneWidget);

      await tester.tap(find.byKey(const Key('reportPeriodCustom')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('reportActiveDateRange')), findsOneWidget);
      await tester.tap(find.byKey(const Key('reportPresetLast 7 Days')));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView), const Offset(0, -700));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('reportCategoryAll Categories')),
      );
      await tester.tap(
        find.byKey(const Key('reportCategoryJackets & Hoodies')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Showing 1 items'), findsOneWidget);
      expect(find.text('Hoodie Jacket'), findsOneWidget);
      expect(find.text("Men’s T-Shirt"), findsNothing);

      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Fri'));
      await tester.tap(find.text('Fri'));
      await tester.pumpAndSettle();
      expect(find.text('Fri Revenue: K980'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('return item sheet fits narrow screens with long sale IDs', (
    WidgetTester tester,
  ) async {
    const saleId = '00000000-0000-0000-0000-000000000001';
    final sale = {
      'id': saleId,
      'sold_at': DateTime.now().toIso8601String(),
      'customer_name': 'Walk-in Customer',
      'payment_method': 'Cash',
    };
    final eligibility = {
      'items': [
        {
          'sale_item_id': 'sale-item-1',
          'product_name': 'Classic T-Shirt',
          'size': 'M',
          'color': 'Black',
          'original_quantity': 1,
          'previously_returned': 0,
          'eligible_quantity': 1,
          'unit_price': 450,
        },
      ],
    };

    for (final size in [
      const Size(320, 844),
      const Size(360, 800),
      const Size(360, 844),
      const Size(390, 844),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => ReturnWorkflowDialog(
                      sale: sale,
                      eligibility: eligibility,
                      onCompleted: () {},
                    ),
                  ),
                  child: const Text('Open return sheet'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open return sheet'));
      await tester.pumpAndSettle();

      expect(find.text('Select Items to Return'), findsOneWidget);
      final continueButton = find.text('Continue to Resolution');
      await tester.ensureVisible(continueButton);
      expect(
        tester.getRect(continueButton).bottom,
        lessThanOrEqualTo(size.height),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.close_rounded).last);
      await tester.pumpAndSettle();
    }

    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  });

  testWidgets('return action and loading state belong to the selected sale', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(580, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sales = [
      {
        'id': 'sale-return-first',
        'customer_name': 'Customer First',
        'total': 450,
        'sold_at': DateTime.now().toIso8601String(),
        'payment_method': 'Cash',
        'sale_type': 'Walk-in',
        'items': [
          {
            'category': 'Sports',
            'sub_category': 'Shorts',
            'product_name': 'Running Shorts',
            'quantity': 2,
          },
        ],
      },
      {
        'id': 'sale-return-second',
        'customer_name': 'Customer Second',
        'total': 250,
        'sold_at': DateTime.now().toIso8601String(),
        'payment_method': 'Cash',
        'sale_type': 'Walk-in',
        'items': <Map<String, dynamic>>[],
      },
      {
        'id': 'sale-return-layby',
        'customer_name': 'Layby Customer',
        'total': 100,
        'layby_balance': 50,
        'sold_at': DateTime.now().toIso8601String(),
        'payment_method': 'Layby',
        'sale_type': 'Layby',
        'items': <Map<String, dynamic>>[],
      },
    ];
    final eligibilityResponse = Completer<http.Response>();
    final eligibilityPaths = <String>[];
    ApiClient.configureForTesting(
      MockClient((request) async {
        if (request.url.path == '/reports') {
          final response = await _mockApi(request);
          final report = jsonDecode(response.body) as Map<String, dynamic>;
          report['sales'] = sales;
          report['total_sales'] = 800;
          report['total_cost'] = 0;
          report['gross_profit'] = 800;
          report['net_profit'] = 800;
          report['total_expenses'] = 0;
          report['total_discounts'] = 0;
          report['sale_count'] = 3;
          return http.Response(
            jsonEncode(report),
            response.statusCode,
            headers: response.headers,
            request: request,
          );
        }
        if (request.url.path == '/sales/sale-return-first/return-eligibility') {
          eligibilityPaths.add(request.url.path);
          return eligibilityResponse.future;
        }
        if (request.url.path ==
            '/sales/sale-return-second/return-eligibility') {
          eligibilityPaths.add(request.url.path);
          return http.Response(
            jsonEncode({
              'items': [
                {'eligible_quantity': 0},
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return _mockApi(request);
      }),
    );
    await ApiClient.login('owner@example.com', 'demo-password');

    await tester.pumpWidget(const MaterialApp(home: ReportsPage()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Sales Log'), 300);
    await tester.pumpAndSettle();

    expect(find.text('Customer First'), findsOneWidget);
    expect(find.text('Sports › Shorts • Running Shorts • x2'), findsOneWidget);

    final firstReturnKey = const Key('returnSalesale-return-first');
    final secondReturnKey = const Key('returnSalesale-return-second');
    final laybyReturnKey = const Key('returnSalesale-return-layby');
    await tester.ensureVisible(find.byKey(firstReturnKey));
    await tester.tap(find.byKey(firstReturnKey));
    await tester.pump();

    expect(eligibilityPaths, ['/sales/sale-return-first/return-eligibility']);
    expect(
      find.descendant(
        of: find.byKey(firstReturnKey),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(secondReturnKey),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byKey(secondReturnKey),
        matching: find.byIcon(Icons.assignment_return_rounded),
      ),
      findsOneWidget,
    );

    eligibilityResponse.complete(
      http.Response(
        jsonEncode({
          'items': [
            {
              'sale_item_id': 'sale-item-first',
              'product_name': 'Running Shorts',
              'size': 'M',
              'color': 'Black',
              'original_quantity': 2,
              'previously_returned': 0,
              'eligible_quantity': 2,
              'unit_price': 225,
            },
          ],
        }),
        200,
        headers: {'content-type': 'application/json'},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sale sale-return-first'), findsOneWidget);
    expect(find.text('Sale sale-return-second'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byIcon(Icons.close_rounded).last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(secondReturnKey));
    await tester.tap(find.byKey(secondReturnKey));
    await tester.pumpAndSettle();
    expect(eligibilityPaths, [
      '/sales/sale-return-first/return-eligibility',
      '/sales/sale-return-second/return-eligibility',
    ]);
    expect(
      find.text('All items from this sale have already been returned.'),
      findsOneWidget,
    );
    expect(find.text('Sale sale-return-second'), findsNothing);

    await tester.pump(const Duration(seconds: 5));
    await tester.ensureVisible(find.byKey(laybyReturnKey));
    await tester.tap(find.byKey(laybyReturnKey));
    await tester.pumpAndSettle();
    expect(
      find.text('Cannot return items from an unpaid layby.'),
      findsOneWidget,
    );
    expect(eligibilityPaths, hasLength(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('return refund completes with selected quantity and payment', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? returnRequest;
    Map<String, dynamic>? refundRequest;
    var completionRequests = 0;
    ApiClient.configureForTesting(
      MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/returns') {
          returnRequest = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'return_id': 'return-refund-1',
              'total_refund_amount': 450,
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/returns/return-refund-1/refund') {
          refundRequest = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'status': 'processed'}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/returns/return-refund-1/complete') {
          completionRequests++;
          return http.Response(
            jsonEncode({'status': 'complete'}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return _mockApi(request);
      }),
    );
    await ApiClient.login('owner@example.com', 'demo-password');

    var completed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.transparent,
                  builder: (_) => ReturnWorkflowDialog(
                    sale: {
                      'id': 'sale-refund',
                      'sold_at': DateTime.now().toIso8601String(),
                      'customer_name': 'Refund Customer',
                      'payment_method': 'Cash',
                    },
                    eligibility: {
                      'items': [
                        {
                          'sale_item_id': 'sale-item-refund',
                          'product_name': 'Original Shirt',
                          'size': 'M',
                          'color': 'Black',
                          'original_quantity': 2,
                          'previously_returned': 0,
                          'eligible_quantity': 2,
                          'unit_price': 450,
                        },
                      ],
                    },
                    onCompleted: () => completed = true,
                  ),
                ),
                child: const Text('Open return sheet'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open return sheet'));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsNWidgets(2));

    final itemDropdowns = find.byType(ShopDropdown<String>);
    tester.widget<ShopDropdown<String>>(itemDropdowns.at(0)).onChanged('other');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField).last,
      'Wrong garment ordered',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final returnDropdowns = find.byType(ShopDropdown<String>);
    tester
        .widget<ShopDropdown<String>>(returnDropdowns.at(1))
        .onChanged('damaged');
    await tester.pumpAndSettle();
    final updatedReturnDropdowns = find.byType(ShopDropdown<String>);
    expect(
      tester.widget<ShopDropdown<String>>(updatedReturnDropdowns.at(0)).value,
      'other',
    );
    expect(
      tester.widget<ShopDropdown<String>>(updatedReturnDropdowns.at(1)).value,
      'damaged',
    );
    expect(
      tester.widget<ShopDropdown<String>>(updatedReturnDropdowns.at(2)).value,
      'damaged',
    );

    await tester.ensureVisible(find.text('Continue to Resolution'));
    await tester.tap(find.text('Continue to Resolution'));
    await tester.pumpAndSettle();

    final paymentDropdown = find.byType(DropdownButtonFormField<String>);
    expect(paymentDropdown, findsOneWidget);
    await tester.tap(paymentDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bank Transfer').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'REF-2026-001');
    await tester.ensureVisible(find.text('Continue to Confirm'));
    await tester.tap(find.text('Continue to Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('Confirm Return'), findsNWidgets(2));
    expect(find.text('Refund Customer'), findsOneWidget);
    expect(find.textContaining('Original Shirt'), findsOneWidget);
    await tester.ensureVisible(find.text('Process Return'));
    await tester.tap(find.text('Process Return'));
    await tester.pumpAndSettle();

    expect(returnRequest?['original_sale_id'], 'sale-refund');
    expect(returnRequest?['return_type'], 'refund');
    expect(returnRequest?['items'], [
      {
        'original_sale_item_id': 'sale-item-refund',
        'return_quantity': 1,
        'return_type': 'refund',
        'return_reason': 'other',
        'return_reason_note': 'Wrong garment ordered',
        'item_condition': 'damaged',
        'stock_destination': 'damaged',
      },
    ]);
    expect(refundRequest?['amount'], 450);
    expect(refundRequest?['payment_method'], 'Bank Transfer');
    expect(refundRequest?['payment_reference'], 'REF-2026-001');
    expect(completionRequests, 1);
    expect(completed, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('return exchange retains the selected product size and variant', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? exchangeRequest;
    ApiClient.configureForTesting(
      MockClient((request) async {
        if (request.url.path == '/products') {
          return http.Response(
            jsonEncode([
              {
                'id': 'replacement-product',
                'name': 'Replacement Tee',
                'price': 500,
                'variants': [
                  {
                    'id': 'variant-xs-black',
                    'size': 'XS',
                    'color': 'Black',
                    'stock': 0,
                  },
                  {
                    'id': 'variant-s-black',
                    'size': 'S',
                    'color': 'Black',
                    'stock': 2,
                  },
                  {
                    'id': 'variant-m-black',
                    'size': 'M',
                    'color': 'Black',
                    'stock': 3,
                  },
                  {
                    'id': 'variant-m-white',
                    'size': 'M',
                    'color': 'White',
                    'stock': 2,
                  },
                  {
                    'id': 'variant-m-yellow',
                    'size': 'M',
                    'color': 'Yellow',
                    'stock': 1,
                  },
                ],
              },
              {
                'id': 'out-of-stock-product',
                'name': 'Out of Stock Product',
                'quantity': 0,
              },
              {
                'id': 'insufficient-stock-product',
                'name': 'Insufficient Stock Product',
                'price': 300,
                'variants': [
                  {
                    'id': 'variant-l-red',
                    'size': 'L',
                    'color': 'Red',
                    'stock': 1,
                  },
                ],
              },
              {
                'id': 'color-only-product',
                'name': 'Color Only Product',
                'price': 400,
                'variants': [
                  {
                    'id': 'variant-blue',
                    'size': '',
                    'color': 'Blue',
                    'stock': 2,
                  },
                  {
                    'id': 'variant-green',
                    'size': '',
                    'color': 'Green',
                    'stock': 2,
                  },
                ],
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.url.path == '/returns') {
          final returnData = jsonDecode(request.body) as Map<String, dynamic>;
          final returnItems = returnData['items'] as List;
          return http.Response(
            jsonEncode({
              'return_id': 'return-1',
              'items': [
                {
                  'id': 'return-item-1',
                  'original_sale_item_id':
                      (returnItems.first as Map)['original_sale_item_id'],
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.url.path == '/returns/return-1/exchange') {
          exchangeRequest = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'status': 'processed'}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.url.path == '/returns/return-1/complete') {
          return http.Response(
            jsonEncode({'status': 'complete'}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return _mockApi(request);
      }),
    );
    await ApiClient.login('owner@example.com', 'demo-password');

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => ReturnWorkflowDialog(
                    sale: {
                      'id': 'sale-1',
                      'sold_at': DateTime.now().toIso8601String(),
                      'customer_name': 'Test Customer',
                      'payment_method': 'Cash',
                    },
                    eligibility: {
                      'items': [
                        {
                          'sale_item_id': 'sale-item-1',
                          'product_name': 'Original Tee',
                          'size': 'L',
                          'color': 'Blue',
                          'original_quantity': 2,
                          'previously_returned': 0,
                          'eligible_quantity': 2,
                          'unit_price': 450,
                        },
                      ],
                    },
                    onCompleted: () {},
                  ),
                ),
                child: const Text('Open return sheet'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open return sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue to Resolution'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exchange'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Pick Product'));
    await tester.pumpAndSettle();
    expect(find.text('Out of Stock Product'), findsNothing);
    expect(find.text('Insufficient Stock Product'), findsNothing);
    await tester.tap(find.text('Replacement Tee'));
    await tester.pumpAndSettle();

    final sizeKey = const Key(
      'returnReplacementSizeDropdown-sale-item-1-replacement-product',
    );
    var colorKey = const Key(
      'returnReplacementColorDropdown-sale-item-1-replacement-product-S',
    );
    expect(find.byKey(sizeKey), findsOneWidget);
    final sizeDropdown = tester.widget<ShopDropdown<String>>(
      find.byKey(sizeKey),
    );
    expect(sizeDropdown.options, containsAll(['S', 'M']));
    expect(sizeDropdown.options, isNot(contains('XS')));
    await tester.tap(find.byKey(sizeKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('M').last);
    await tester.pumpAndSettle();
    colorKey = const Key(
      'returnReplacementColorDropdown-sale-item-1-replacement-product-M',
    );
    final colorDropdown = tester.widget<ShopDropdown<String>>(
      find.byKey(colorKey),
    );
    expect(colorDropdown.options, containsAll(['Black', 'White']));
    expect(colorDropdown.options, isNot(contains('Yellow')));
    await tester.tap(find.byKey(colorKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('White').last);
    await tester.pumpAndSettle();
    expect(tester.widget<ShopDropdown<String>>(find.byKey(sizeKey)).value, 'M');
    expect(
      tester.widget<ShopDropdown<String>>(find.byKey(colorKey)).value,
      'White',
    );
    expect(
      find.descendant(of: find.byKey(colorKey), matching: find.text('White')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(sizeKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('S').last);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: find.byKey(sizeKey), matching: find.text('S')),
      findsOneWidget,
    );
    colorKey = const Key(
      'returnReplacementColorDropdown-sale-item-1-replacement-product-S',
    );
    expect(
      tester.widget<ShopDropdown<String>>(find.byKey(colorKey)).value,
      'Black',
    );
    await tester.tap(find.byKey(sizeKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('M').last);
    await tester.pumpAndSettle();
    colorKey = const Key(
      'returnReplacementColorDropdown-sale-item-1-replacement-product-M',
    );
    await tester.tap(find.byKey(colorKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('White').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Pick Product'));
    await tester.tap(find.text('Pick Product'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Color Only Product'));
    await tester.pumpAndSettle();

    final colorOnlySizeKey = const Key(
      'returnReplacementSizeDropdown-sale-item-1-color-only-product',
    );
    final colorOnlyColorKey = const Key(
      'returnReplacementColorDropdown-sale-item-1-color-only-product-all',
    );
    expect(find.byKey(colorOnlySizeKey), findsNothing);
    expect(find.byKey(colorOnlyColorKey), findsOneWidget);
    await tester.tap(find.byKey(colorOnlyColorKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Green').last);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ShopDropdown<String>>(find.byKey(colorOnlyColorKey)).value,
      'Green',
    );

    await tester.ensureVisible(find.text('Continue to Confirm'));
    await tester.tap(find.text('Continue to Confirm'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Process Return'));
    await tester.tap(find.text('Process Return'));
    await tester.pumpAndSettle();

    expect(exchangeRequest?['replacement_variant_id'], 'variant-green');
    expect(exchangeRequest?['replacement_product_id'], 'color-only-product');
    expect(exchangeRequest?['return_item_id'], 'return-item-1');
    expect(tester.takeException(), isNull);
  });

  testWidgets('return resolution is selected independently per item', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? returnRequest;
    ApiClient.configureForTesting(
      MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/returns') {
          returnRequest = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'return_id': 'return-mixed',
              'total_refund_amount': 100,
              'items': [
                {
                  'id': 'return-item-refund',
                  'original_sale_item_id': 'sale-item-refund',
                },
                {
                  'id': 'return-item-credit',
                  'original_sale_item_id': 'sale-item-credit',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/returns/return-mixed/refund') {
          return http.Response(
            jsonEncode({'status': 'refund_processed'}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/returns/return-mixed/complete') {
          return http.Response(
            jsonEncode({'status': 'complete'}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return _mockApi(request);
      }),
    );
    await ApiClient.login('owner@example.com', 'demo-password');

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => ReturnWorkflowDialog(
                    sale: {'id': 'sale-mixed'},
                    eligibility: {
                      'items': [
                        {
                          'sale_item_id': 'sale-item-refund',
                          'product_name': 'Refund Shirt',
                          'size': 'S',
                          'color': 'Black',
                          'original_quantity': 1,
                          'eligible_quantity': 1,
                          'unit_price': 100,
                        },
                        {
                          'sale_item_id': 'sale-item-credit',
                          'product_name': 'Credit Shirt',
                          'size': 'M',
                          'color': 'White',
                          'original_quantity': 1,
                          'eligible_quantity': 1,
                          'unit_price': 200,
                        },
                      ],
                    },
                    onCompleted: () {},
                  ),
                ),
                child: const Text('Open return sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open return sheet'));
    await tester.pumpAndSettle();
    tester
        .widget<CheckboxListTile>(
          find.byKey(const Key('returnItemSelection-sale-item-refund')),
        )
        .onChanged!(true);
    await tester.pumpAndSettle();
    tester
        .widget<CheckboxListTile>(
          find.byKey(const Key('returnItemSelection-sale-item-credit')),
        )
        .onChanged!(true);
    await tester.pumpAndSettle();

    final itemDropdowns = tester
        .widgetList<ShopDropdown<String>>(find.byType(ShopDropdown<String>))
        .toList();
    itemDropdowns[0].onChanged('wrong_size');
    itemDropdowns[3].onChanged('wrong_colour');
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Continue to Resolution'));
    await tester.tap(find.text('Continue to Resolution'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Store Credit').last);
    await tester.tap(find.text('Store Credit').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue to Confirm'));
    await tester.tap(find.text('Continue to Confirm'));
    await tester.pumpAndSettle();

    expect(find.text('MIXED'), findsOneWidget);
    await tester.ensureVisible(find.text('Process Return'));
    await tester.tap(find.text('Process Return'));
    await tester.pumpAndSettle();

    expect(returnRequest?['return_type'], 'mixed');
    expect(returnRequest?['items'], [
      {
        'original_sale_item_id': 'sale-item-refund',
        'return_quantity': 1,
        'return_type': 'refund',
        'return_reason': 'wrong_size',
        'return_reason_note': '',
        'item_condition': 'good',
        'stock_destination': 'available',
      },
      {
        'original_sale_item_id': 'sale-item-credit',
        'return_quantity': 1,
        'return_type': 'store_credit',
        'return_reason': 'wrong_colour',
        'return_reason_note': '',
        'item_condition': 'good',
        'stock_destination': 'available',
      },
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('only selected sale items are included in an exchange', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Map<String, dynamic>? returnRequest;
    Map<String, dynamic>? exchangeRequest;
    ApiClient.configureForTesting(
      MockClient((request) async {
        if (request.url.path == '/products') {
          return http.Response(
            jsonEncode([
              {
                'id': 'replacement-product',
                'name': 'Replacement Product',
                'price': 250,
                'quantity': 5,
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.method == 'POST' && request.url.path == '/returns') {
          returnRequest = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({
              'return_id': 'return-one',
              'items': [
                {
                  'id': 'return-item-one',
                  'original_sale_item_id': 'sale-item-one',
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/returns/return-one/exchange') {
          exchangeRequest = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode({'status': 'processed'}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.method == 'POST' &&
            request.url.path == '/returns/return-one/complete') {
          return http.Response(
            jsonEncode({'status': 'complete'}),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return _mockApi(request);
      }),
    );
    await ApiClient.login('owner@example.com', 'demo-password');

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => ReturnWorkflowDialog(
                    sale: {'id': 'sale-two-items'},
                    eligibility: {
                      'items': [
                        {
                          'sale_item_id': 'sale-item-one',
                          'product_name': 'Item to Exchange',
                          'size': 'S',
                          'color': 'Black',
                          'original_quantity': 1,
                          'eligible_quantity': 1,
                          'unit_price': 200,
                        },
                        {
                          'sale_item_id': 'sale-item-two',
                          'product_name': 'Item to Keep',
                          'size': 'M',
                          'color': 'White',
                          'original_quantity': 1,
                          'eligible_quantity': 1,
                          'unit_price': 300,
                        },
                      ],
                    },
                    onCompleted: () {},
                  ),
                ),
                child: const Text('Open return sheet'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open return sheet'));
    await tester.pumpAndSettle();
    final selectedItemKey = const Key('returnItemSelection-sale-item-one');
    final unselectedItemKey = const Key('returnItemSelection-sale-item-two');
    await tester.tap(find.byKey(selectedItemKey));
    await tester.pumpAndSettle();
    expect(
      tester.widget<CheckboxListTile>(find.byKey(selectedItemKey)).value,
      isTrue,
    );
    expect(
      tester.widget<CheckboxListTile>(find.byKey(unselectedItemKey)).value,
      isFalse,
    );

    await tester.ensureVisible(find.text('Continue to Resolution'));
    await tester.tap(find.text('Continue to Resolution'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Item to Exchange'), findsOneWidget);
    expect(find.textContaining('Item to Keep'), findsNothing);
    await tester.tap(find.text('Exchange').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pick Product'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replacement Product'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Continue to Confirm'));
    await tester.tap(find.text('Continue to Confirm'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Process Return'));
    await tester.tap(find.text('Process Return'));
    await tester.pumpAndSettle();

    final submittedItems = returnRequest!['items'] as List;
    expect(submittedItems, hasLength(1));
    expect(
      (submittedItems.single as Map)['original_sale_item_id'],
      'sale-item-one',
    );
    expect((submittedItems.single as Map)['return_quantity'], 1);
    expect(exchangeRequest?['return_item_id'], 'return-item-one');
    expect(exchangeRequest?['replacement_product_id'], 'replacement-product');
    expect(tester.takeException(), isNull);
  });

  testWidgets('sales log shows each customer name and walk-in fallback', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sales = [
      {
        'id': 'sale-john',
        'customer_name': 'John Banda',
        'total': 450,
        'sold_at': DateTime.now().toIso8601String(),
        'payment_method': 'Cash',
        'sale_type': 'Walk-in',
        'items': <Map<String, dynamic>>[],
      },
      {
        'id': 'sale-mary',
        'customer_name': 'Mary Phiri',
        'total': 250,
        'sold_at': DateTime.now().toIso8601String(),
        'payment_method': 'Cash',
        'sale_type': 'Walk-in',
        'items': <Map<String, dynamic>>[],
      },
      {
        'id': 'sale-walk-in',
        'total': 120,
        'sold_at': DateTime.now().toIso8601String(),
        'payment_method': 'Cash',
        'sale_type': 'Walk-in',
        'items': <Map<String, dynamic>>[],
      },
    ];
    ApiClient.configureForTesting(
      MockClient((request) async {
        if (request.url.path == '/reports') {
          final response = await _mockApi(request);
          final report = jsonDecode(response.body) as Map<String, dynamic>;
          report['sales'] = sales;
          report['total_sales'] = 820;
          report['total_cost'] = 0;
          report['gross_profit'] = 820;
          report['net_profit'] = 820;
          report['total_expenses'] = 0;
          report['total_discounts'] = 0;
          report['sale_count'] = 3;
          return http.Response(
            jsonEncode(report),
            response.statusCode,
            headers: response.headers,
            request: request,
          );
        }
        return _mockApi(request);
      }),
    );
    await ApiClient.login('owner@example.com', 'demo-password');

    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: SizedBox(width: 650, child: ReportsPage())),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Sales Log'), 300);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('saleCustomersale-john')), findsOneWidget);
    expect(find.text('John Banda'), findsOneWidget);
    expect(find.text('Mary Phiri'), findsOneWidget);
    expect(find.text('Walk-in Customer'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('saleCustomersale-john'))).data,
      'John Banda',
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('saleCustomersale-mary'))).data,
      'Mary Phiri',
    );
    expect(
      tester
          .widget<Text>(find.byKey(const Key('saleCustomersale-walk-in')))
          .data,
      'Walk-in Customer',
    );
    expect(find.byKey(const Key('viewSalesale-john')), findsOneWidget);
    expect(find.text('Sale Details'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sales log deletes immediately and refreshes the report', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final sales = <Map<String, dynamic>>[
      {
        'id': 'sale-delete',
        'customer_name': 'Customer to Delete',
        'total': 450,
        'sold_at': DateTime.now().toIso8601String(),
        'payment_method': 'Cash',
        'sale_type': 'Walk-in',
        'items': <Map<String, dynamic>>[],
      },
      {
        'id': 'sale-keep',
        'customer_name': 'Customer to Keep',
        'total': 250,
        'sold_at': DateTime.now().toIso8601String(),
        'payment_method': 'Cash',
        'sale_type': 'Walk-in',
        'items': <Map<String, dynamic>>[],
      },
    ];
    final reportRefresh = Completer<http.Response>();
    var reportRequests = 0;
    var deleteAttempts = 0;
    http.Request? pendingRefreshRequest;

    Future<http.Response> reportResponse(
      http.Request request,
      List<Map<String, dynamic>> reportSales,
    ) async {
      final response = await _mockApi(request);
      final report = jsonDecode(response.body) as Map<String, dynamic>;
      final total = reportSales.fold<double>(
        0,
        (sum, sale) => sum + (sale['total'] as num).toDouble(),
      );
      report['sales'] = reportSales;
      report['total_sales'] = total;
      report['total_cost'] = 0;
      report['gross_profit'] = total;
      report['net_profit'] = total;
      report['total_expenses'] = 0;
      report['total_discounts'] = 0;
      report['sale_count'] = reportSales.length;
      return http.Response(
        jsonEncode(report),
        response.statusCode,
        headers: response.headers,
        request: request,
      );
    }

    ApiClient.configureForTesting(
      MockClient((request) async {
        if (request.url.path == '/reports') {
          reportRequests++;
          if (reportRequests == 1) return reportResponse(request, sales);
          pendingRefreshRequest = request;
          return reportRefresh.future;
        }
        if (request.method == 'DELETE' &&
            request.url.path == '/sales/sale-delete') {
          deleteAttempts++;
          if (deleteAttempts == 1) {
            return http.Response(
              jsonEncode({'detail': 'Sale cannot be deleted.'}),
              500,
              headers: {'content-type': 'application/json'},
              request: request,
            );
          }
          sales.removeWhere((sale) => sale['id'] == 'sale-delete');
          return http.Response('', 204, request: request);
        }
        return _mockApi(request);
      }),
    );
    await ApiClient.login('owner@example.com', 'demo-password');

    await tester.pumpWidget(const MaterialApp(home: ReportsPage()));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('reportValNetProfit'))).data,
      'K700',
    );
    await tester.scrollUntilVisible(find.text('Sales Log'), 300);
    final deleteKey = const Key('deleteSalesale-delete');
    await tester.ensureVisible(find.byKey(deleteKey));

    await tester.tap(find.byKey(deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(find.text('Sale cannot be deleted.'), findsOneWidget);
    expect(find.byKey(deleteKey), findsOneWidget);

    await tester.tap(find.byKey(deleteKey));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();

    expect(deleteAttempts, 2);
    expect(pendingRefreshRequest, isNotNull);
    expect(find.byKey(deleteKey), findsNothing);
    expect(find.byKey(const Key('deleteSalesale-keep')), findsOneWidget);

    reportRefresh.complete(await reportResponse(pendingRefreshRequest!, sales));
    await tester.pumpAndSettle();

    expect(
      tester.widget<Text>(find.byKey(const Key('reportValNetProfit'))).data,
      'K250',
    );
    expect(find.byKey(deleteKey), findsNothing);
    expect(find.byKey(const Key('deleteSalesale-keep')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('inventory stock history shows period and variation details', (
    WidgetTester tester,
  ) async {
    final teeId = 'product-tee';
    final beltId = 'product-belt';
    final variants = <Map<String, dynamic>>[
      {
        'id': 'variant-tee-m-black',
        'product_id': teeId,
        'size': 'M',
        'color': 'Black',
        'stock': 15,
      },
      {
        'id': 'variant-tee-l-blue',
        'product_id': teeId,
        'size': 'L',
        'color': 'Blue',
        'stock': 8,
      },
      {
        'id': 'variant-belt-s-brown',
        'product_id': beltId,
        'size': 'S',
        'color': 'Brown',
        'stock': 4,
      },
    ];
    final products = <Map<String, dynamic>>[
      {
        'id': teeId,
        'name': 'Classic Tee',
        'category': 'Clothing',
        'sub_category': 'T-Shirts',
        'quantity': 23,
        'variants': variants.take(2).toList(),
      },
      {
        'id': beltId,
        'name': 'Leather Belt',
        'category': 'Accessories',
        'sub_category': 'Belts',
        'quantity': 4,
        'variants': [variants.last],
      },
    ];
    final today = DateUtils.dateOnly(DateTime.now());
    String dateParam(DateTime date) => date.toIso8601String().substring(0, 10);
    final periodStarts = <String>[
      dateParam(today),
      dateParam(today.subtract(const Duration(days: 6))),
      dateParam(DateTime(today.year, today.month, 1)),
      dateParam(DateTime(today.year, 1, 1)),
    ];
    final requestedStarts = <String>[];
    int salesForStart(String start) {
      final parsed = DateTime.parse(start);
      final startDay = DateTime(parsed.year, parsed.month, parsed.day);
      final daysAgo = today.difference(startDay).inDays;
      if (daysAgo == 0) return 5;
      if (daysAgo <= 6) return 7;
      if (daysAgo <= 31) return 8;
      return 9;
    }

    ApiClient.configureForTesting(
      MockClient((request) async {
        if (request.url.path == '/products') {
          return http.Response(
            jsonEncode(products),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        if (request.url.path == '/reports') {
          final response = await _mockApi(request);
          final report = jsonDecode(response.body) as Map<String, dynamic>;
          final start = request.url.queryParameters['start_date']!;
          final teeSold = salesForStart(start);
          report['items'] = [
            {
              'product_id': teeId,
              'variant_id': 'variant-tee-m-black',
              'size': 'M',
              'color': 'Black',
              'quantity': teeSold,
            },
            {
              'product_id': teeId,
              'variant_id': 'variant-tee-l-blue',
              'size': 'L',
              'color': 'Blue',
              'quantity': 1,
            },
            {
              'product_id': beltId,
              'variant_id': 'variant-belt-s-brown',
              'size': 'S',
              'color': 'Brown',
              'quantity': 2,
            },
          ];
          report['top_products'] = [];
          return http.Response(
            jsonEncode(report),
            response.statusCode,
            headers: response.headers,
            request: request,
          );
        }
        if (request.url.path == '/inventory/stock-movements') {
          final start = request.url.queryParameters['start_date']!;
          requestedStarts.add(start);
          final teeSold = salesForStart(start);
          return http.Response(
            jsonEncode([
              {
                'product_id': teeId,
                'variant_id': 'variant-tee-m-black',
                'movement_type': 'sale',
                'quantity_delta': -teeSold,
                'sale_id': 'sale-tee',
              },
              {
                'product_id': teeId,
                'variant_id': 'variant-tee-l-blue',
                'movement_type': 'sale',
                'quantity_delta': -1,
                'sale_id': 'sale-tee-l',
              },
              {
                'product_id': teeId,
                'variant_id': 'variant-tee-l-blue',
                'movement_type': 'restock',
                'quantity_delta': 3,
                'sale_id': null,
              },
            ]),
            200,
            headers: {'content-type': 'application/json'},
            request: request,
          );
        }
        return _mockApi(request);
      }),
    );
    await ApiClient.login('owner@example.com', 'demo-password');

    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: InventoryReportsPage(embedded: true)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -1800));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('inventoryStockHistoryTitle')),
    );
    void expectVariationMovements(String start) {
      final teeSold = salesForStart(start);
      expect(find.text('Classic Tee – Size M, Black'), findsOneWidget);
      expect(find.text('Classic Tee – Size L, Blue'), findsOneWidget);
      expect(find.text('MAIN CATEGORY · Clothing'), findsOneWidget);
      expect(find.text('SUBCATEGORY · T-Shirts'), findsOneWidget);
      expect(find.text('Start: ${15 + teeSold}'), findsOneWidget);
      expect(find.text('Sold: $teeSold'), findsOneWidget);
      expect(find.text('Balance: 15'), findsOneWidget);
      expect(find.text('Start: 6'), findsNWidgets(2));
      expect(find.text('Sold: 2'), findsOneWidget);
      expect(find.text('Balance: 4'), findsOneWidget);
    }

    expectVariationMovements(periodStarts.first);
    expect(find.text('MAIN CATEGORY · Accessories'), findsOneWidget);
    expect(find.text('SUBCATEGORY · Belts'), findsOneWidget);
    expect(find.text('Leather Belt – Size S, Brown'), findsOneWidget);
    expect(tester.takeException(), isNull);

    for (var index = 1; index < periodStarts.length; index++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, 1800));
      await tester.pumpAndSettle();
      await tester.tap(find.text(['Week', 'Month', 'Year'][index - 1]));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -1800));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('inventoryStockHistoryTitle')),
      );
      expectVariationMovements(periodStarts[index]);
      expect(tester.takeException(), isNull);
    }

    expect(requestedStarts, periodStarts);
    tester.view.physicalSize = const Size(320, 844);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView).first, const Offset(0, 1800));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView).first, const Offset(0, -1800));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const Key('inventoryStockHistoryTitle')),
    );
    expectVariationMovements(periodStarts.last);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reports hub switches cleanly between sales and inventory', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: ReportsHub()));
    await tester.pumpAndSettle();

    // Both pages stay mounted (state preserved) but only one is active.
    expect(find.byType(ReportsPage), findsOneWidget);
    expect(
      find.byType(InventoryReportsPage, skipOffstage: false),
      findsOneWidget,
    );
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);

    await tester.tap(find.text('Inventory Reports'));
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 1);

    await tester.tap(find.text('Sales Reports'));
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 0);

    expect(tester.takeException(), isNull);
  });

  testWidgets('registration location dropdown fits a narrow screen', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: ShopRegistrationPage()));
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('shopLocationDropdown')), findsOneWidget);
    expect(find.byKey(const Key('ownerEmailField')), findsOneWidget);
    expect(find.byKey(const Key('ownerPasswordField')), findsOneWidget);
    expect(find.textContaining('Phone Number'), findsNothing);
    final exception = tester.takeException();
    expect(exception, isNull, reason: '$exception');
  });

  testWidgets('registration password visibility can be toggled', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(360, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: ShopRegistrationPage()));
    await tester.pumpAndSettle();

    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('ownerPasswordField')),
              matching: find.byType(TextField),
            ),
          )
          .obscureText,
      isTrue,
    );
    await tester.tap(find.byKey(const Key('toggleRegistrationPassword')));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const Key('ownerPasswordField')),
              matching: find.byType(TextField),
            ),
          )
          .obscureText,
      isFalse,
    );
  });

  // Regression: tapping Cancel or Confirm in the layby dialog must close the
  // dialog and resume the sale flow — never leave the app stuck on a modal.
  testWidgets('layby confirmation dialog closes on cancel and confirm', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: const SalesPage(),
        routes: {
          '/sale/success': (_) =>
              const Scaffold(body: Text('Sale success screen')),
        },
      ),
    );
    await tester.pumpAndSettle();

    Future<void> startLaybySale() async {
      await tester.ensureVisible(find.text('Men’s T-Shirt (K120)'));
      await tester.tap(find.text('Men’s T-Shirt (K120)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('Layby'));
      await tester.tap(find.textContaining('Layby').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.textContaining('Complete Sale'));
      await tester.pumpAndSettle();
      final completeButton = find.ancestor(
        of: find.textContaining('Complete Sale'),
        matching: find.byType(FilledButton),
      );
      await tester.ensureVisible(completeButton);
      await tester.pumpAndSettle();
      await tester.tap(completeButton, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    // Cancel path: dialog closes, no navigation happens, and the dialog can
    // be opened again (proof the app is not stuck).
    await startLaybySale();
    expect(find.text('Confirm layby sale'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Customer name *'),
      'Chanda Mwale',
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm layby sale'), findsNothing);
    expect(find.text('Sale success screen'), findsNothing);

    // Confirm path: dialog closes and the success screen pushes.
    final completeButton = find.ancestor(
      of: find.textContaining('Complete Sale'),
      matching: find.byType(FilledButton),
    );
    await tester.ensureVisible(completeButton);
    await tester.pumpAndSettle();
    await tester.tap(completeButton, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.text('Confirm layby sale'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Customer name *'),
      'Chanda Mwale',
    );
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm layby sale'), findsNothing);
    expect(find.text('Sale success screen'), findsOneWidget);
  });

  // Regression: the layby payment dialog on the Laybys page must close on
  // Cancel and Record without a disposed-controller crash freezing the page.
  testWidgets('layby payment dialog closes on cancel and record', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: LaybyPage()));
    await tester.pumpAndSettle();

    Future<void> openPaymentDialog() async {
      await tester.ensureVisible(find.text('Record Payment'));
      final recordButton = find.ancestor(
        of: find.text('Record Payment'),
        matching: find.byType(FilledButton),
      );
      await tester.ensureVisible(recordButton);
      await tester.pumpAndSettle();
      await tester.tap(recordButton, warnIfMissed: false);
      await tester.pumpAndSettle();
    }

    // Cancel path.
    await openPaymentDialog();
    expect(find.text('Record payment'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Record payment'), findsNothing);

    // Record path.
    await openPaymentDialog();
    expect(find.text('Record payment'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Amount paid (K)'),
      '50',
    );
    await tester.tap(find.text('Record').last);
    await tester.pumpAndSettle();
    expect(find.text('Record payment'), findsNothing);
    // A payment receipt dialog shows what was paid and what remains.
    expect(find.textContaining('Paid this time'), findsOneWidget);
    expect(find.text('K50'), findsWidgets);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paid this time'), findsNothing);

    // History tab lists the layby with its payment history.
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('OPEN · K250'), findsOneWidget);
    expect(find.text('Payment history'), findsOneWidget);
  });

  // Regression: tapping a product card on the inventory page must open the
  // per-product inventory report (not the sales page) without a RenderFlex
  // overflow or a freeze while a cold server responds.
  testWidgets('inventory product card opens the inventory report page', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: const InventoryPage(),
        routes: {
          '/inventory/report': (_) => const InventoryReportPage(),
          '/sales': (_) => const Scaffold(body: Text('SALES PAGE MARKER')),
        },
      ),
    );
    await tester.pumpAndSettle();

    // No layout exception while rendering the card grid.
    expect(tester.takeException(), isNull);

    // Only the first category (alphabetically "Accessories") is expanded
    // by default, so its card is the one visible on screen.
    await tester.ensureVisible(find.text('Leather Belt').first);
    await tester.tap(find.text('Leather Belt').first);
    await tester.pumpAndSettle();

    // The report page rendered from the passed-in product data.
    expect(find.text('RETAIL SELLING PRICE'), findsOneWidget);
    expect(find.text('Cost Price'), findsOneWidget);
    // We never landed on the sales page.
    expect(find.text('SALES PAGE MARKER'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // Error bodies of every shape the API can produce must turn into a
  // readable ApiException — never a Dart type error masking the status.
  test(
    'API errors map every response body shape to a readable message',
    () async {
      Future<void> expectMessage(
        Object? body,
        int status,
        String expected,
      ) async {
        ApiClient.configureForTesting(
          MockClient(
            (request) async => http.Response(
              body == null ? '' : jsonEncode(body),
              status,
              headers: {'content-type': 'application/json'},
            ),
          ),
        );
        try {
          await ApiClient.products();
          fail('Expected an ApiException');
        } on ApiException catch (error) {
          expect(error.statusCode, status);
          expect(error.message, expected);
        }
      }

      await expectMessage(
        {'detail': 'Sale not found.'},
        404,
        'Sale not found.',
      );
      await expectMessage(
        {
          'detail': [
            {
              'loc': ['body', 'amount'],
              'msg': 'Input should be a valid number',
            },
          ],
        },
        422,
        'Input should be a valid number',
      );
      await expectMessage({'message': 'Something else'}, 400, 'Something else');
      await expectMessage('plain text error', 400, 'plain text error');
      await expectMessage(['unexpected', 'array'], 500, 'unexpected');
      await expectMessage({'unrelated': true}, 400, 'Request failed.');
      await expectMessage(null, 502, 'Request failed.');
    },
  );
}

http.Request? _lastLoginRequest;
http.Request? _lastRegisterRequest;
http.Request? _lastProductRequest;
http.Request? _lastSupplierRequest;

Future<http.Response> _mockApi(http.Request request) async {
  final path = request.url.path;
  final dynamic body;
  if (path == '/auth/login') {
    _lastLoginRequest = request;
    body = _authResponse;
  } else if (path == '/auth/register') {
    _lastRegisterRequest = request;
    body = _authResponse;
  } else if (path == '/auth/me' || path == '/settings') {
    body = _shop;
  } else if (path == '/dashboard') {
    body = {
      'product_count': _products.length,
      'stock_count': 125,
      'low_stock_count': 0,
      'today_sales': 0,
    };
  } else if (path == '/products') {
    if (request.method == 'POST') {
      _lastProductRequest = request;
      body = {
        ...jsonDecode(request.body) as Map<String, dynamic>,
        'id': '00000000-0000-0000-0000-000000000003',
        'shop_id': _shop['id'],
        'created_at': DateTime.now().toIso8601String(),
      };
    } else {
      final search = request.url.queryParameters['search']?.toLowerCase();
      body = search == null
          ? _products
          : _products
                .where(
                  (product) => (product['name'] as String)
                      .toLowerCase()
                      .contains(search),
                )
                .toList();
    }
  } else if (path == '/categories') {
    body = <Map<String, dynamic>>[];
  } else if (path == '/suppliers') {
    if (request.method == 'POST') {
      _lastSupplierRequest = request;
      body = {
        ...jsonDecode(request.body) as Map<String, dynamic>,
        'id': 'supplier-id',
        'shop_id': _shop['id'],
      };
    } else {
      body = <Map<String, dynamic>>[];
    }
  } else if (path == '/sales' && request.method == 'POST') {
    final saleRequest = jsonDecode(request.body) as Map<String, dynamic>;
    final cartItems = saleRequest['items'] as List;
    final subtotal = cartItems.fold<double>(0, (total, rawItem) {
      final item = rawItem as Map<String, dynamic>;
      final product = _products.firstWhere(
        (candidate) => candidate['id'] == item['product_id'],
      );
      return total +
          (product['price'] as num).toDouble() *
              (item['quantity'] as num).toInt();
    });
    final discount =
        subtotal * (saleRequest['discount_percent'] as num).toDouble() / 100;
    body = {
      'id': 'sale-new',
      'subtotal': subtotal,
      'discount': discount,
      'total': subtotal - discount,
      'payment_method': saleRequest['payment_method'],
    };
  } else if (path == '/laybys' && request.method == 'GET') {
    body = [
      {
        'id': 'sale-layby-1',
        'total': 350,
        'layby_deposit': 100,
        'layby_balance': 250,
        'layby_settled': false,
        'payment_method': 'Layby',
        'customer_name': 'Chanda Mwale',
        'customer_phone': '+260970000001',
      },
    ];
  } else if (path == '/laybys/history') {
    body = [
      {
        ..._laybySale,
        'layby_settled': false,
        'payments': [
          {
            'id': 'pay-1',
            'sale_id': 'sale-layby-1',
            'amount': 100,
            'paid_at': '2026-11-10T09:00:00+00:00',
          },
          {
            'id': 'pay-2',
            'sale_id': 'sale-layby-1',
            'amount': 50,
            'paid_at': '2026-11-12T14:30:00+00:00',
          },
        ],
      },
    ];
  } else if (path.startsWith('/laybys/') && path.endsWith('/payments')) {
    body = {..._laybySale, 'layby_deposit': 150, 'layby_balance': 200};
  } else if (path == '/reports') {
    body = _mockReport(
      request.url.queryParameters['start_date']!,
      request.url.queryParameters['end_date']!,
    );
  } else if (path == '/settings' && request.method == 'PATCH') {
    body = {..._shop, ...jsonDecode(request.body) as Map<String, dynamic>};
  } else {
    return http.Response(
      jsonEncode({'detail': 'Not found'}),
      404,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }
  return http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json'},
    request: request,
  );
}

Map<String, dynamic> _mockReport(String startText, String endText) {
  final start = DateTime.parse(startText);
  final end = DateTime.parse(endText);
  final selectedSales = _sales.where((sale) {
    final day = DateTime.parse(sale['sold_at'] as String);
    return !day.isBefore(start) && !day.isAfter(end);
  }).toList();
  final selectedIds = selectedSales.map((sale) => sale['id']).toSet();
  final items = _saleItems
      .where((item) => selectedIds.contains(item['sale_id']))
      .toList();
  final totalSales = selectedSales.fold<double>(
    0,
    (total, sale) => total + (sale['total'] as num).toDouble(),
  );
  final paymentTotals = <String, double>{};
  final dailyTotals = <String, double>{};
  for (final sale in selectedSales) {
    final total = (sale['total'] as num).toDouble();
    final method = sale['payment_method'] as String;
    final day = (sale['sold_at'] as String).substring(0, 10);
    paymentTotals[method] = (paymentTotals[method] ?? 0) + total;
    dailyTotals[day] = (dailyTotals[day] ?? 0) + total;
  }
  final productTotals = <String, Map<String, dynamic>>{};
  var totalCost = 0.0;
  for (final item in items) {
    final productId = item['product_id'] as String;
    final product = _products.firstWhere(
      (candidate) => candidate['id'] == productId,
    );
    final quantity = item['quantity'] as int;
    final total = productTotals.putIfAbsent(
      productId,
      () => ({
        'product_id': productId,
        'name': product['name'],
        'category': product['category'],
        'sub_category': product['sub_category'] ?? '',
        'stock': product['quantity'],
        'quantity': 0,
        'revenue': 0.0,
      }),
    );
    total['quantity'] = (total['quantity'] as int) + quantity;
    total['revenue'] =
        (total['revenue'] as double) +
        (item['unit_price'] as num).toDouble() * quantity;
    totalCost += (item['unit_cost'] as num).toDouble() * quantity;
  }
  return {
    'sales': [
      for (final sale in selectedSales)
        {
          ...sale,
          'items': [
            for (final item in items)
              if (item['sale_id'] == sale['id'])
                {
                  'product_id': item['product_id'],
                  'product_name': item['product_name'],
                  'quantity': item['quantity'],
                  'category': _products.firstWhere(
                    (product) => product['id'] == item['product_id'],
                  )['category'],
                  'sub_category': '',
                },
          ],
        },
    ],
    'items': items,
    'total_sales': totalSales,
    'total_cost': totalCost,
    'net_profit': totalSales - totalCost,
    'sale_count': selectedSales.length,
    'payment_totals': paymentTotals,
    'daily_totals':
        (dailyTotals.entries.toList()
              ..sort((left, right) => left.key.compareTo(right.key)))
            .map((entry) => {'date': entry.key, 'total': entry.value})
            .toList(),
    'top_products': productTotals.values.toList()
      ..sort(
        (left, right) =>
            (right['revenue'] as double).compareTo(left['revenue'] as double),
      ),
  };
}

const _shop = {
  'id': '00000000-0000-0000-0000-000000000010',
  'owner_id': '00000000-0000-0000-0000-000000000099',
  'name': 'Lusaka Fashion Hub',
  'owner_name': 'Test Owner',
  'phone': '',
  'location': 'Lusaka',
  'business_type': 'Boutique',
};

const _laybySale = {
  'id': 'sale-layby-1',
  'total': 350,
  'layby_deposit': 100,
  'layby_balance': 250,
  'layby_settled': false,
  'payment_method': 'Layby',
  'customer_name': 'Chanda Mwale',
  'customer_phone': '+260970000001',
};

const _products = [
  {
    'id': '00000000-0000-0000-0000-000000000001',
    'name': 'Men’s T-Shirt',
    'category': 'T-Shirts & Polos',
    'sku': 'TEE-001',
    'size': 'M',
    'color': 'Black',
    'cost': 80,
    'price': 120,
    'quantity': 50,
  },
  {
    'id': '00000000-0000-0000-0000-000000000002',
    'name': 'Hoodie Jacket',
    'category': 'Jackets & Hoodies',
    'sku': 'HOODIE-001',
    'size': 'L',
    'color': 'Crimson Red',
    'cost': 220,
    'price': 350,
    'quantity': 30,
  },
  {
    'id': '00000000-0000-0000-0000-000000000003',
    'name': 'Classic Jeans',
    'category': 'Jeans',
    'sku': 'JEANS-001',
    'size': '32',
    'color': 'Blue',
    'cost': 280,
    'price': 500,
    'quantity': 20,
  },
  {
    'id': '00000000-0000-0000-0000-000000000004',
    'name': 'Leather Belt',
    'category': 'Accessories',
    'sku': 'BELT-001',
    'size': 'M',
    'color': 'Black',
    'cost': 15,
    'price': 40,
    'quantity': 25,
  },
];

List<Map<String, dynamic>> get _sales {
  final today = DateUtils.dateOnly(DateTime.now());
  final weekDays = List.generate(
    7,
    (index) => today.subtract(Duration(days: 6 - index)),
  );
  final friday = weekDays.firstWhere((day) => day.weekday == DateTime.friday);
  final otherDays = weekDays.where((day) => day != friday).toList();
  final saleDays = <DateTime>[
    otherDays[0],
    otherDays[1],
    otherDays[2],
    friday,
    otherDays[3],
    otherDays[4],
  ];
  const entries = [
    (1100, 'Cash'),
    (1100, 'Cash'),
    (1200, 'Cash'),
    (980, 'Airtel / MTN'),
    (1100, 'Card POS'),
    (1000, 'Cash'),
  ];
  return [
    for (var index = 0; index < entries.length; index++)
      {
        'id': 'sale-$index',
        'shop_id': _shop['id'],
        'subtotal': entries[index].$1,
        'discount': 0,
        'total': entries[index].$1,
        'payment_method': entries[index].$2,
        'sold_at': saleDays[index]
            .add(const Duration(hours: 10))
            .toIso8601String(),
      },
  ];
}

List<Map<String, dynamic>> get _saleItems {
  const entries = [
    [('jeans', 1), ('tee', 5)],
    [('jeans', 1), ('tee', 5)],
    [('tee', 10)],
    [('hoodie', 2), ('tee', 2), ('belt', 1)],
    [('jeans', 1), ('tee', 5)],
    [('jeans', 2)],
  ];
  const ids = {
    'tee': '00000000-0000-0000-0000-000000000001',
    'hoodie': '00000000-0000-0000-0000-000000000002',
    'jeans': '00000000-0000-0000-0000-000000000003',
    'belt': '00000000-0000-0000-0000-000000000004',
  };
  final productsById = {
    for (final product in _products) product['id']: product,
  };
  return [
    for (var index = 0; index < entries.length; index++)
      for (final (key, quantity) in entries[index])
        {
          'sale_id': 'sale-$index',
          'product_id': ids[key],
          'product_name': productsById[ids[key]]!['name'],
          'quantity': quantity,
          'unit_price': productsById[ids[key]]!['price'],
          'unit_cost': productsById[ids[key]]!['cost'],
        },
  ];
}

const _authResponse = {
  'user': {
    'id': '00000000-0000-0000-0000-000000000099',
    'email': 'owner@example.com',
  },
  'access_token': 'test-access-token',
  'refresh_token': 'test-refresh-token',
  'shop': _shop,
  'requires_email_confirmation': false,
};
