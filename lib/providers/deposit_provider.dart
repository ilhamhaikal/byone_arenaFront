import 'package:flutter/foundation.dart';

import '../models/cash_deposit_model.dart';
import '../services/api_service.dart';
import '../services/deposit_service.dart';

class DepositProvider extends ChangeNotifier {
  final DepositService _service = DepositService();

  final Map<String, DepositSummaryModel> _summaries = {};
  final Map<String, List<CashDepositModel>> _history = {};
  bool _loading = false;
  String? _error;
  bool get loading => _loading;
  String? get error => _error;

  DepositSummaryModel? summary(String type) => _summaries[type];
  List<CashDepositModel> history(String type) => _history[type] ?? const [];

  Future<void> load({
    required bool isAdmin,
    required bool isCashier,
    required DateTime start,
    required DateTime end,
  }) async {
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      for (final type in const ['rental', 'food']) {
        _summaries[type] = await _service.summary(
          type: type,
          start: isCashier ? end : start,
          end: end,
        );
        _history[type] = await _service.list(type: type);
      }
    } on ApiException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<bool> create({
    required String type,
    required DateTime date,
    required DateTime start,
    required DateTime end,
    String notes = '',
    bool all = false,
  }) async {
    try {
      await _service.create(
          type: type,
          date: date,
          start: start,
          end: end,
          notes: notes,
          all: all);
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    } catch (e) {
      _error = e.toString().replaceFirst('Exception: ', '');
      notifyListeners();
      return false;
    }
  }

  Future<bool> confirm(String id) async {
    try {
      await _service.confirm(id);
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }

  Future<bool> reject(String id, String reason) async {
    try {
      await _service.reject(id, reason);
      return true;
    } on ApiException catch (e) {
      _error = e.message;
      notifyListeners();
      return false;
    }
  }
}
