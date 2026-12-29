import 'package:flutter/material.dart';
import '../models/membership_settings_model.dart';
import '../services/membership_settings_service.dart';

class MembershipSettingsProvider extends ChangeNotifier {
  final MembershipSettingsService _service = MembershipSettingsService();

  MembershipSettingsModel? _settings;
  bool _isLoading = false;
  String? _error;

  MembershipSettingsModel? get settings => _settings;
  bool get isLoading => _isLoading;
  String? get error => _error;
  double get price => _settings?.membershipPrice ?? 0;
  int get pointsPer10k => _settings?.pointsPer10k ?? 30;
  int get minimumShortfall => _settings?.minimumShortfall ?? 3000;

  Future<void> loadPrice() async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      _settings = await _service.getPrice();
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> updatePrice(double price) async {
    try {
      _settings = await _service.updatePrice(price);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> updatePointRules({
    required int pointsPer10k,
    required int minimumShortfall,
  }) async {
    try {
      _settings = await _service.updatePointRules(
        pointsPer10k: pointsPer10k,
        minimumShortfall: minimumShortfall,
      );
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }
}
