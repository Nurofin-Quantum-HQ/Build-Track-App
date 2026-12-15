import 'dart:convert';
import 'package:buildtrack_mobile/services/api_service.dart';

class BillingService {
  /// Throws on a network error or non-200, so a failed check never looks
  /// like "no subscription" (that showed paid users as Free).
  static Future<Map<String, dynamic>?> fetchStatus() async {
    final response = await ApiService.get('/subscriptions/status', timeout: const Duration(seconds: 20));
    if (response.statusCode == 200) {
      return json.decode(response.body) as Map<String, dynamic>;
    }
    throw Exception('Subscription status failed (HTTP ${response.statusCode})');
  }

  static Future<bool> cancelSubscription() async {
    try {
      final response = await ApiService.post('/subscriptions/cancel', {});
      if (response.statusCode == 200) {
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }
}
