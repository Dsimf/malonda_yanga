import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Persisted stock alert configuration shared across the app.
///
/// Values are stored locally (SharedPreferences) so the shop owner can
/// customise the low-stock threshold and out-of-stock alert without a
/// backend schema change. The backend dashboard endpoint mirrors the
/// same threshold when the `low_stock_threshold` column exists in shops.
class StockAlertSettings extends ChangeNotifier {
  StockAlertSettings._();

  static StockAlertSettings? _instance;
  static StockAlertSettings get instance => _instance ??= StockAlertSettings._();

  static const _kThresholdKey = 'stock_alert_low_threshold';
  static const _kOutOfStockKey = 'stock_alert_out_of_stock_enabled';

  int _lowStockThreshold = 5;
  bool _outOfStockAlertEnabled = true;

  int get lowStockThreshold => _lowStockThreshold;
  bool get outOfStockAlertEnabled => _outOfStockAlertEnabled;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _lowStockThreshold = prefs.getInt(_kThresholdKey) ?? 5;
    _outOfStockAlertEnabled = prefs.getBool(_kOutOfStockKey) ?? true;
    notifyListeners();
  }

  Future<void> setLowStockThreshold(int value) async {
    _lowStockThreshold = value.clamp(0, 1000);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kThresholdKey, _lowStockThreshold);
    notifyListeners();
  }

  Future<void> setOutOfStockAlertEnabled(bool value) async {
    _outOfStockAlertEnabled = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kOutOfStockKey, value);
    notifyListeners();
  }
}

final stockAlertSettings = StockAlertSettings.instance;
