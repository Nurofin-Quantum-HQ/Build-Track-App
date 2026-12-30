import 'package:buildtrack_mobile/common/utils/date_parse.dart';
import 'package:flutter/material.dart';
import 'package:buildtrack_mobile/services/billing_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum SubscriptionPlan { free, starter, growth, pro, business, enterprise }

extension SubscriptionPlanX on SubscriptionPlan {
  String get label {
    switch (this) {
      case SubscriptionPlan.free:
        return 'Free';
      case SubscriptionPlan.starter:
        return 'Starter';
      case SubscriptionPlan.growth:
        return 'Growth';
      case SubscriptionPlan.pro:
        return 'Pro';
      case SubscriptionPlan.business:
        return 'Business';
      case SubscriptionPlan.enterprise:
        return 'Enterprise';
    }
  }

  String get badge {
    switch (this) {
      case SubscriptionPlan.free:
        return 'FREE';
      case SubscriptionPlan.starter:
        return 'STARTER';
      case SubscriptionPlan.growth:
        return 'GROWTH';
      case SubscriptionPlan.pro:
        return 'PRO';
      case SubscriptionPlan.business:
        return 'BUSINESS';
      case SubscriptionPlan.enterprise:
        return 'ENTERPRISE';
    }
  }

  int get maxUsers {
    switch (this) {
      case SubscriptionPlan.free:
        return 2;
      case SubscriptionPlan.starter:
        return 5;
      case SubscriptionPlan.growth:
        return 8;
      case SubscriptionPlan.pro:
        return 15;
      case SubscriptionPlan.business:
        return 25;
      case SubscriptionPlan.enterprise:
        return 999999;
    }
  }

  int get maxProjects {
    switch (this) {
      case SubscriptionPlan.free:
        return 1;
      case SubscriptionPlan.starter:
        return 2;
      case SubscriptionPlan.growth:
        return 4;
      case SubscriptionPlan.pro:
        return 6;
      case SubscriptionPlan.business:
        return 12;
      case SubscriptionPlan.enterprise:
        return -1;
    }
  }

  static SubscriptionPlan fromString(String? value) {
    switch (value?.toLowerCase().trim()) {
      case 'starter':
        return SubscriptionPlan.starter;
      case 'growth':
        return SubscriptionPlan.growth;
      case 'pro':
        return SubscriptionPlan.pro;
      case 'business':
        return SubscriptionPlan.business;
      case 'enterprise':
        return SubscriptionPlan.enterprise;
      default:
        return SubscriptionPlan.free;
    }
  }
}

enum SubscriptionStatus { active, expired, unknown }

class SubscriptionProvider extends ChangeNotifier {
  SubscriptionPlan _currentPlan = SubscriptionPlan.free;
  SubscriptionStatus _status = SubscriptionStatus.unknown;
  bool _isPurchasing = false;
  bool _isLoading = false;
  String _error = '';
  DateTime? _expiryDate;
  bool _entitlementLoaded = false;
  bool _overLimit = false;
  bool _isReadOnly = false;
  String? _lockReason;
  SubscriptionPlan? _recommendedPlan;
  int? _recommendedPlanPrice;
  int _projectCount = 0;
  int _userCount = 0;
  int? _maxProjects;
  int? _maxUsers;
  DateTime? _graceEndsAt;
  int? _daysUntilLock;
  bool _expiringSoon = false;
  int? _daysUntilExpiry;
  bool _isRecurring = true;
  String? _expiredPlan;
  DateTime? _expiredAt;
  String _popupMode = 'none';
  SubscriptionPlan get currentPlan => _currentPlan;
  SubscriptionStatus get status => _status;
  bool get isPurchasing => _isPurchasing;
  bool get isLoading => _isLoading;
  String get error => _error;
  DateTime? get expiryDate => _expiryDate;
  DateTime? get renewalDate => _expiryDate;
  bool get isPaid => _currentPlan != SubscriptionPlan.free;
  bool get entitlementLoaded => _entitlementLoaded;
  bool get overLimit => _overLimit;
  bool get isReadOnly => _isReadOnly;
  String? get lockReason => _lockReason;
  SubscriptionPlan? get recommendedPlan => _recommendedPlan;
  int? get recommendedPlanPrice => _recommendedPlanPrice;
  int get projectCount => _projectCount;
  int get userCount => _userCount;
  int get effectiveMaxProjects => _maxProjects ?? _currentPlan.maxProjects;
  int get effectiveMaxUsers => _maxUsers ?? _currentPlan.maxUsers;
  DateTime? get graceEndsAt => _graceEndsAt;
  int? get daysUntilLock => _daysUntilLock;
  bool get expiringSoon => _expiringSoon;
  int? get daysUntilExpiry => _daysUntilExpiry;
  bool get isRecurring => _isRecurring;
  String? get expiredPlan => _expiredPlan;
  DateTime? get expiredAt => _expiredAt;
  String get popupMode => _popupMode;
  Map<String, dynamic>? _pendingPaymentParams;
  Map<String, dynamic>? get pendingPaymentParams => _pendingPaymentParams;
  Future<void> fetchStatus() async {
    await _loadPersistedSubscription();
    if (_currentPlan != SubscriptionPlan.free ||
        _status != SubscriptionStatus.unknown) {
      _isLoading = false;
      notifyListeners();
      _fetchStatusFromNetwork();
      return;
    }
    _isLoading = true;
    _error = '';
    notifyListeners();
    await _fetchStatusFromNetwork();
  }

  /// Ask the server now and wait for the answer (Restore, after a payment or
  /// a cancel). [fetchStatus] may answer from the cached plan instead.
  Future<void> refreshFromNetwork() async {
    _isLoading = true;
    notifyListeners();
    await _fetchStatusFromNetwork();
  }

  Future<void> _fetchStatusFromNetwork() async {
    try {
      final data = await BillingService.fetchStatus();
      if (data != null && data['hasSubscription'] == true) {
        final rawStatus = (data['status'] ?? 'active').toString().toLowerCase().trim();
        if (data['endDate'] != null) {
          _expiryDate = parseFlexibleDate(data['endDate']);
        } else {
          _expiryDate = null;
        }
        if (rawStatus == 'active' &&
            (_expiryDate == null || _expiryDate!.isAfter(DateTime.now()))) {
          _currentPlan = SubscriptionPlanX.fromString(data['plan']?.toString());
          _status = SubscriptionStatus.active;
        } else if (rawStatus == 'expired' ||
            (_expiryDate != null && !_expiryDate!.isAfter(DateTime.now()))) {
          _currentPlan = SubscriptionPlan.free;
          _status = SubscriptionStatus.expired;
        } else {
          // pending / failed / cancelled must never show as active paid access
          _currentPlan = SubscriptionPlan.free;
          _status = SubscriptionStatus.unknown;
        }
      } else {
        _currentPlan = SubscriptionPlan.free;
        _expiryDate = null;
        _status = SubscriptionStatus.unknown;
      }
      if (data != null && data['entitlement'] is Map) {
        _parseEntitlement(Map<String, dynamic>.from(data['entitlement'] as Map));
      } else {
        _resetEntitlement();
      }
      _error = '';
      await _persistSubscription();
    } catch (e) {
      // Keep the last known plan (cached or fetched) — a failed check is not
      // a downgrade to Free.
      _error = 'Could not fetch subscription status';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>?> purchase(String productId, {bool isRecurring = true}) async {
    if (_isPurchasing) return null;
    _isPurchasing = true;
    _error = '';
    notifyListeners();
    try {
      final params = await BillingService.initiatePayment(productId, isRecurring: isRecurring);
      if (params == null) {
        _error = 'Could not initiate payment. Please try again.';
        return null;
      }
      _pendingPaymentParams = params;
      _pendingOrderId = params['orderId']?.toString();
      return params;
    } catch (e) {
      _error = e.toString().replaceAll('Exception: ', '');
      return null;
    } finally {
      _isPurchasing = false;
      notifyListeners();
    }
  }

  Future<void> restore() async {
    _isLoading = true;
    _error = '';
    notifyListeners();
    try {
      // Restore must reflect the server, not the cached plan.
      await _fetchStatusFromNetwork();
    } catch (e) {
      _error = 'Restore failed. Please try again.';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<bool> cancelPlan() async {
    _isLoading = true;
    _error = '';
    notifyListeners();
    try {
      final success = await BillingService.cancelSubscription();
      await _fetchStatusFromNetwork();
      return success;
    } catch (e) {
      _error = 'Cancellation failed: ${e.toString()}';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  String? _pendingOrderId;
  String? get pendingOrderId => _pendingOrderId;
  String? _lastOrderStatus;
  String? get lastOrderStatus => _lastOrderStatus;
  bool get isAwaitingPaymentConfirmation =>
      _lastOrderStatus == 'MANDATE_AUTHORIZED' ||
      _lastOrderStatus == 'PENDING' ||
      _lastOrderStatus == 'PROCESSING';

  Future<bool> verifyPayment({
    String? orderId,
    int maxRetries = 18,
    Duration delay = const Duration(seconds: 2),
  }) async {
    _isLoading = true;
    _lastOrderStatus = null;
    notifyListeners();
    final targetOrderId = (orderId ?? _pendingOrderId)?.trim();
    if (targetOrderId != null && targetOrderId.isNotEmpty) {
      for (int attempt = 0; attempt < maxRetries; attempt++) {
        try {
          final order = await BillingService.fetchOrderStatus(targetOrderId);
          final orderStatus = (order?['status'] ?? '').toString().toUpperCase();
          if (orderStatus.isNotEmpty) {
            _lastOrderStatus = orderStatus;
          }
          if (orderStatus == 'PAID') {
            await _fetchStatusFromNetwork();
            _error = '';
            _isLoading = false;
            notifyListeners();
            return true;
          }
          if (orderStatus == 'FAILED') {
            _error = 'Payment failed. Your subscription was not activated.';
            await _fetchStatusFromNetwork();
            _isLoading = false;
            notifyListeners();
            return false;
          }
          if (orderStatus == 'CANCELLED') {
            _error = 'Payment was cancelled. Your subscription was not activated.';
            await _fetchStatusFromNetwork();
            _isLoading = false;
            notifyListeners();
            return false;
          }
          if (orderStatus == 'MANDATE_AUTHORIZED') {
            _error =
                'AutoPay mandate was authorized, but the payment has not been confirmed yet.';
          }
        } catch (_) {
          // Transient error; continue polling until retries expire
        }
        if (attempt < maxRetries - 1) {
          await Future.delayed(delay);
        }
      }
      await _fetchStatusFromNetwork();
      _isLoading = false;
      notifyListeners();
      return false;
    }

    // Fallback when no orderId was captured: refresh server status but never
    // treat a pre-existing paid plan as proof that a new attempt succeeded.
    final beforePlan = _currentPlan;
    for (int attempt = 0; attempt < maxRetries; attempt++) {
      await _fetchStatusFromNetwork();
      if (isPaid && _currentPlan != SubscriptionPlan.free && beforePlan == SubscriptionPlan.free) {
        _error = '';
        _isLoading = false;
        notifyListeners();
        return true;
      }
      if (attempt < maxRetries - 1) {
        await Future.delayed(delay);
      }
    }
    _isLoading = false;
    notifyListeners();
    return false;
  }

  Future<bool> handlePaymentResult(bool success, {String? orderId}) async {
    final targetOrderId = orderId ?? _pendingOrderId ?? _pendingPaymentParams?['orderId']?.toString();
    _pendingPaymentParams = null;
    _pendingOrderId = null;

    final verified = await verifyPayment(
      orderId: targetOrderId,
      maxRetries: success ? 18 : 6,
      delay: const Duration(seconds: 2),
    );
    if (verified) {
      _error = '';
      return true;
    }
    if (_error.isEmpty) {
      if (isAwaitingPaymentConfirmation) {
        _error =
            'AutoPay mandate was authorized, but the payment has not been confirmed yet.';
      } else if (!success) {
        _error = 'Payment was not completed. Your subscription was not activated.';
      }
    }
    notifyListeners();
    return false;
  }

  void clearError() {
    _error = '';
    notifyListeners();
  }

  void _parseEntitlement(Map<String, dynamic> ent) {
    _entitlementLoaded = true;
    _overLimit = ent['overLimit'] == true;
    _isReadOnly = ent['isReadOnly'] == true;
    _lockReason = ent['lockReason']?.toString();
    final rec = ent['recommendedPlan']?.toString();
    if (_overLimit && rec != null && rec.isNotEmpty) {
      _recommendedPlan = SubscriptionPlanX.fromString(rec);
      final recPrice = ent['recommendedPlanPrice'];
      _recommendedPlanPrice = recPrice is num ? recPrice.toInt() : int.tryParse('$recPrice');
    } else {
      _recommendedPlan = null;
      _recommendedPlanPrice = null;
    }
    _projectCount = (ent['projectCount'] as num?)?.toInt() ?? 0;
    _userCount = (ent['userCount'] as num?)?.toInt() ?? 0;
    _maxProjects = (ent['maxProjects'] as num?)?.toInt();
    _maxUsers = (ent['maxUsers'] as num?)?.toInt();
    _graceEndsAt =
        ent['graceEndsAt'] != null ? parseFlexibleDate(ent['graceEndsAt']) : null;
    _daysUntilLock = (ent['daysUntilLock'] as num?)?.toInt();
    _expiringSoon = ent['expiringSoon'] == true;
    _daysUntilExpiry = (ent['daysUntilExpiry'] as num?)?.toInt();
    _isRecurring = ent['isRecurring'] != false;
    _expiredPlan = ent['expiredPlan']?.toString();
    _expiredAt =
        ent['expiredAt'] != null ? parseFlexibleDate(ent['expiredAt']) : null;
    _popupMode = ent['popupMode']?.toString() ?? 'none';
  }

  void _resetEntitlement() {
    _entitlementLoaded = false;
    _overLimit = false;
    _isReadOnly = false;
    _lockReason = null;
    _recommendedPlan = null;
    _recommendedPlanPrice = null;
    _projectCount = 0;
    _userCount = 0;
    _maxProjects = null;
    _maxUsers = null;
    _graceEndsAt = null;
    _daysUntilLock = null;
    _expiringSoon = false;
    _daysUntilExpiry = null;
    _isRecurring = true;
    _expiredPlan = null;
    _expiredAt = null;
    _popupMode = 'none';
  }

  /// Apply an entitlement snapshot returned in a 403 SUBSCRIPTION_READ_ONLY error.
  void applyReadOnlyEntitlement(Map<String, dynamic>? ent) {
    if (ent != null) {
      _parseEntitlement(ent);
    } else {
      _entitlementLoaded = true;
      _isReadOnly = true;
      if (_popupMode == 'none') _popupMode = 'over_limit_read_only';
    }
    notifyListeners();
  }

  void clear() {
    _currentPlan = SubscriptionPlan.free;
    _status = SubscriptionStatus.unknown;
    _expiryDate = null;
    _error = '';
    _pendingPaymentParams = null;
    _pendingOrderId = null;
    _lastOrderStatus = null;
    _resetEntitlement();
    notifyListeners();
  }

  Future<void> _persistSubscription() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('buildtrack_subscription_plan', _currentPlan.name);
      await prefs.setString('buildtrack_subscription_status', _status.name);
      if (_expiryDate != null) {
        await prefs.setString(
          'buildtrack_subscription_expiry',
          _expiryDate!.toIso8601String(),
        );
      } else {
        await prefs.remove('buildtrack_subscription_expiry');
      }
    } catch (e) {
      debugPrint('Persist subscription error: $e');
    }
  }

  Future<void> _loadPersistedSubscription() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final planStr = prefs.getString('buildtrack_subscription_plan');
      final statusStr = prefs.getString('buildtrack_subscription_status');
      final expiryStr = prefs.getString('buildtrack_subscription_expiry');
      if (planStr != null) {
        _currentPlan = SubscriptionPlan.values.firstWhere(
          (e) => e.name == planStr,
          orElse: () => SubscriptionPlan.free,
        );
      }
      if (statusStr != null) {
        _status = SubscriptionStatus.values.firstWhere(
          (e) => e.name == statusStr,
          orElse: () => SubscriptionStatus.unknown,
        );
      }
      if (expiryStr != null) {
        _expiryDate = DateTime.tryParse(expiryStr)?.toLocal();
      }
    } catch (e) {
      debugPrint('Load persisted subscription error: $e');
    }
  }
}
