import 'package:flutter/material.dart';

import '../services/stick_price_settings_service.dart';

/// Harga tambah stik global + saklar aktif/nonaktif.
class StickPriceProvider extends ChangeNotifier {
  final StickPriceSettingsService _service = StickPriceSettingsService();

  double _price = 0;
  bool _enabled = true;
  bool _loading = false;
  String? _error;

  double get price => _price;
  bool get enabled => _enabled;
  bool get isLoading => _loading;
  String? get error => _error;

  Future<void> load() async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final settings = await _service.getSettings();
      _price = settings.price;
      _enabled = settings.enabled;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<bool> update(double price, {required bool enabled}) async {
    _error = null;
    try {
      final settings =
          await _service.updateSettings(price: price, enabled: enabled);
      _price = settings.price;
      _enabled = settings.enabled;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }
}
