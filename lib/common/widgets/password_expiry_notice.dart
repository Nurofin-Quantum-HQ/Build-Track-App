import 'package:buildtrack_mobile/controller/user_session.dart';
import 'package:buildtrack_mobile/design/design.dart';
import 'package:buildtrack_mobile/screen/profile/change_password_sheet.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Phased 180-day password rotation banner & prompt for Mobile.
/// Mirrors web `PasswordExpiryNotice.jsx`:
/// - `ok` / exempt (Google sign-in): hidden
/// - `remind` (14 days before expiry): dismissible banner, snoozes 3 days
/// - `grace` (14 days after expiry): once-a-day modal + banner
/// - `expired` (past grace): non-dismissible sheet, keeps user signed in
class PasswordExpiryCoordinator {
  static String _snoozeKey(String uid) => 'pw_snooze_$uid';
  static String _graceSeenKey(String uid) => 'pw_grace_seen_$uid';

  static String _todayKey() => DateTime.now().toIso8601String().substring(0, 10);

  static Future<void> maybeShow(BuildContext context) async {
    final expiry = UserSession.passwordExpiry;
    if (expiry == null || expiry['exempt'] == true) return;
    final status = expiry['status']?.toString() ?? 'ok';
    if (status == 'ok') return;

    final uid = UserSession.userId;
    if (uid.isEmpty) return;

    if (status == 'expired') {
      if (!context.mounted) return;
      await showChangePasswordSheet(context, required: true);
      return;
    }

    if (status == 'grace') {
      final prefs = await SharedPreferences.getInstance();
      final today = _todayKey();
      if (prefs.getString(_graceSeenKey(uid)) == today) return;
      await prefs.setString(_graceSeenKey(uid), today);
      if (!context.mounted) return;
      final graceDays = expiry['graceDaysLeft'] ?? 0;
      final changeNow = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('6-month password refresh'),
          content: Text(
            'Your password is due for a quick refresh ($graceDays grace day${graceDays == 1 ? '' : 's'} left). You will stay signed in on this phone.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Later')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Change now')),
          ],
        ),
      );
      if (changeNow == true && context.mounted) {
        await showChangePasswordSheet(context);
      }
    }
  }
}

class PasswordExpiryBanner extends StatefulWidget {
  const PasswordExpiryBanner({super.key});

  @override
  State<PasswordExpiryBanner> createState() => _PasswordExpiryBannerState();
}

class _PasswordExpiryBannerState extends State<PasswordExpiryBanner> {
  bool _snoozed = false;
  bool _checked = false;

  @override
  void initState() {
    super.initState();
    _loadSnooze();
  }

  Future<void> _loadSnooze() async {
    final uid = UserSession.userId;
    if (uid.isEmpty) {
      if (mounted) setState(() => _checked = true);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final until = prefs.getInt(PasswordExpiryCoordinator._snoozeKey(uid)) ?? 0;
    if (mounted) {
      setState(() {
        _snoozed = until > DateTime.now().millisecondsSinceEpoch;
        _checked = true;
      });
    }
  }

  Future<void> _snooze() async {
    final uid = UserSession.userId;
    if (uid.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      final until = DateTime.now().add(const Duration(days: 3)).millisecondsSinceEpoch;
      await prefs.setInt(PasswordExpiryCoordinator._snoozeKey(uid), until);
    }
    if (mounted) setState(() => _snoozed = true);
  }

  @override
  Widget build(BuildContext context) {
    final expiry = UserSession.passwordExpiry;
    if (!_checked || expiry == null || expiry['exempt'] == true) {
      return const SizedBox.shrink();
    }
    final status = expiry['status']?.toString() ?? 'ok';
    if (status == 'ok' || status == 'expired') return const SizedBox.shrink();
    if (status == 'remind' && _snoozed) return const SizedBox.shrink();

    final isGrace = status == 'grace';
    final bg = isGrace ? const Color(0xFFFEF2F2) : const Color(0xFFFFFBEB);
    final fg = isGrace ? const Color(0xFF991B1B) : const Color(0xFF92400E);
    final text = isGrace
        ? 'Password refresh due (${expiry['graceDaysLeft'] ?? 0} grace days left)'
        : 'Refresh password in ${expiry['daysLeft'] ?? 0} days (15 sec)';

    return Material(
      color: bg,
      child: SafeArea(
        bottom: false,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: isGrace ? const Color(0xFFFECACA) : const Color(0xFFFDE68A)),
            ),
          ),
          child: Row(
            children: [
              Icon(Icons.key_rounded, size: 16, color: fg),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: BtText.caption(context, color: fg, weight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final ok = await showChangePasswordSheet(context);
                  if (ok && mounted) setState(() {});
                },
                style: TextButton.styleFrom(
                  foregroundColor: fg,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Update'),
              ),
              if (!isGrace)
                IconButton(
                  tooltip: 'Remind me later',
                  icon: Icon(Icons.close_rounded, size: 16, color: fg),
                  visualDensity: VisualDensity.compact,
                  onPressed: _snooze,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
