import 'dart:convert';

import 'package:buildtrack_mobile/config/api_config.dart';
import 'package:buildtrack_mobile/controller/user_session.dart';
import 'package:buildtrack_mobile/design/design.dart';
import 'package:buildtrack_mobile/services/auth_service.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

/// Account › Change Password: current + new + confirm →
/// `PUT /auth/change-password {currentPassword, newPassword}` (authRoutes.js).
/// Saves the fresh token returned by the server so this device stays signed in
/// while older/other sessions are invalidated.
Future<bool> showChangePasswordSheet(BuildContext context, {bool required = false}) async {
  bool? changed;
  if (required) {
    changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Bt.ground,
      barrierColor: Bt.scrim,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Bt.rSheet)),
      ),
      builder: (ctx) => PopScope(
        canPop: false,
        child: Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).padding.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Update your password to continue', style: BtText.d3(ctx)),
                const SizedBox(height: 4),
                Text(
                  "It's been over 6 months. You'll stay signed in on this phone.",
                  style: BtText.caption(ctx, color: Bt.ink2),
                ),
                const SizedBox(height: 16),
                const _ChangePasswordForm(),
              ],
            ),
          ),
        ),
      ),
    );
  } else {
    changed = await showBtSheet<bool>(
      context,
      title: 'Change password',
      subtitle: 'You stay signed in on this phone.',
      builder: (ctx) => const _ChangePasswordForm(),
    );
  }
  if (changed == true && context.mounted) btToast(context, 'Password changed');
  return changed == true;
}

/// Same minimum as the server's reset-password rule (8+).
const int _minLength = 8;

class _ChangePasswordForm extends StatefulWidget {
  const _ChangePasswordForm();
  @override
  State<_ChangePasswordForm> createState() => _ChangePasswordFormState();
}

class _ChangePasswordFormState extends State<_ChangePasswordForm> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;
  bool _saving = false;
  String? _currentError;
  String? _nextError;
  String? _confirmError;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  bool _validate() {
    String? c, n, f;
    if (_current.text.isEmpty) c = 'Enter your current password';
    if (_next.text.length < _minLength) {
      n = 'At least $_minLength characters';
    } else if (_next.text == _current.text) {
      n = 'Choose a password different from the current one';
    }
    if (_confirm.text != _next.text) f = "Passwords don't match";
    setState(() {
      _currentError = c;
      _nextError = n;
      _confirmError = f;
    });
    return c == null && n == null && f == null;
  }

  Future<void> _submit() async {
    if (_saving || !_validate()) return;
    setState(() => _saving = true);
    http.Response? res;
    try {
      // Direct call (not ApiService.put): the server answers a WRONG CURRENT
      // PASSWORD with 401, and ApiService treats every 401 as an expired
      // session and signs the user out.
      final token = await AuthService.getToken();
      res = await http
          .put(
            Uri.parse('${ApiConfig.baseUrl}/auth/change-password'),
            headers: {
              'Content-Type': 'application/json',
              if (token != null) 'Authorization': 'Bearer $token',
            },
            body: jsonEncode({'currentPassword': _current.text, 'newPassword': _next.text}),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      res = null;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (res == null) {
      btToast(context, "Couldn't reach the server — check your connection.", error: true);
      return;
    }
    String message = '';
    Map<String, dynamic>? parsed;
    try {
      final body = jsonDecode(res.body);
      if (body is Map) {
        parsed = Map<String, dynamic>.from(body);
        if (body['message'] != null) message = body['message'].toString();
      }
    } catch (_) {}
    if (res.statusCode == 200) {
      final freshToken = parsed?['token']?.toString() ?? '';
      if (freshToken.isNotEmpty) {
        await AuthService.updateStoredToken(freshToken);
      }
      final updatedUser = parsed?['user'];
      if (updatedUser is Map && updatedUser['passwordExpiry'] is Map) {
        UserSession.setPasswordExpiry(Map<String, dynamic>.from(updatedUser['passwordExpiry'] as Map));
      } else {
        UserSession.setPasswordExpiry({'status': 'ok', 'mustChange': false, 'exempt': false});
      }
      if (mounted) Navigator.of(context).pop(true);
      return;
    }
    if (message.toLowerCase().contains('current password')) {
      setState(() => _currentError = 'Current password is incorrect');
      return;
    }
    if (res.statusCode == 401) {
      // A real expired / revoked session.
      Navigator.of(context).pop();
      AuthService.handleUnauthorized();
      return;
    }
    btToast(context, message.isNotEmpty ? message : "Couldn't change password — try again.", error: true);
  }

  Widget _field(
    String label,
    TextEditingController c,
    String? error, {
    TextInputAction action = TextInputAction.next,
    String? hint,
    Iterable<String>? autofillHints,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: BtField(
        label: label,
        error: error,
        child: TextField(
          controller: c,
          obscureText: _obscure,
          enableSuggestions: false,
          autocorrect: false,
          autofillHints: autofillHints,
          textInputAction: action,
          onSubmitted: action == TextInputAction.done ? (_) => _submit() : null,
          style: BtText.body(context),
          decoration: btInput(
            context,
            hint: hint,
            suffix: IconButton(
              tooltip: _obscure ? 'Show passwords' : 'Hide passwords',
              icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined, color: Bt.ink2),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AutofillGroup(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _field('Current password', _current, _currentError, autofillHints: const [AutofillHints.password]),
        _field('New password', _next, _nextError, hint: 'At least $_minLength characters', autofillHints: const [AutofillHints.newPassword]),
        _field('Confirm new password', _confirm, _confirmError, action: TextInputAction.done, autofillHints: const [AutofillHints.newPassword]),
        const SizedBox(height: 4),
        BtButton(label: 'Change password', loading: _saving, onPressed: _saving ? null : _submit),
      ]),
    );
  }
}
