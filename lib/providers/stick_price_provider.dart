import 'package:flutter/material.dart';

import '../services/stick_price_settings_service.dart';

/// Harga tambah stik global (flat per stik, sekali tambah).
class StickPriceProvider extends ChangeNotifier {
  final StickPriceSettingsService _service = StickPriceSettingsService();

  double _price = 0;
  bool _loading = false;
  String? _error;

  double get price => _price;
  bool get isLoading => _loading;
  String? get error => _error;

  Future<void> load() async {
    if (_loading) return;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      _price = await _service.getPrice();
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<bool> update(double price) async {
    _error = null;
    try {
      _price = await _service.updatePrice(price);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }
}
