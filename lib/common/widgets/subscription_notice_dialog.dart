import 'package:buildtrack_mobile/controller/subscription_provider.dart';
import 'package:buildtrack_mobile/controller/user_session.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class SubscriptionNoticeContent {
  const SubscriptionNoticeContent({
    required this.title,
    required this.message,
    required this.bannerText,
    required this.isBlocking,
    required this.ctaLabel,
  });

  final String title;
  final String message;
  final String bannerText;
  final bool isBlocking;
  final String ctaLabel;
}

SubscriptionNoticeContent buildSubscriptionNoticeContent(
  SubscriptionProvider sub, {
  required bool isAdmin,
}) {
  final recLabel = sub.overLimit
      ? (sub.recommendedPlan?.label ?? sub.currentPlan.label)
      : sub.currentPlan.label;
  final recPrice = sub.overLimit && sub.recommendedPlanPrice != null
      ? ' (\u20B9${sub.recommendedPlanPrice}/mo)'
      : '';
  final usageLine =
      'Current usage: ${sub.projectCount} project${sub.projectCount == 1 ? '' : 's'}, '
      '${sub.userCount} user${sub.userCount == 1 ? '' : 's'}.';

  switch (sub.popupMode) {
    case 'over_limit_read_only':
      return SubscriptionNoticeContent(
        title: 'View-Only Mode Active',
        message: isAdmin
            ? 'Your workspace exceeds your ${sub.currentPlan.label} plan limits and the 30-day grace period has ended. '
                '$usageLine You can still view existing data and remove excess projects or users, but adding or editing materials, updates, tasks, workers, or projects is disabled until you subscribe to $recLabel$recPrice or higher.'
            : 'Your workspace exceeds plan limits and is currently in view-only mode. $usageLine You can browse records, while adding or updating data is paused until your company Admin upgrades to $recLabel.',
        bannerText: 'View-only mode: Subscribe to $recLabel$recPrice to add or update data.',
        isBlocking: true,
        ctaLabel: 'Upgrade to $recLabel',
      );
    case 'expired_read_only':
      final prev = sub.expiredPlan ?? sub.currentPlan.label;
      return SubscriptionNoticeContent(
        title: 'Subscription Expired \u2014 View-Only Mode',
        message: isAdmin
            ? 'Your $prev plan has expired and your workspace exceeds Free plan limits. '
                '$usageLine Viewing remains open, but adding materials, updates, or new entries is disabled until you renew or upgrade to $recLabel$recPrice.'
            : 'Your company subscription ($prev) has expired and the workspace is in view-only mode. $usageLine Ask your Admin to renew so your team can add or update records again.',
        bannerText: 'Plan expired \u2014 view-only mode active until renewed.',
        isBlocking: true,
        ctaLabel: 'Renew $recLabel',
      );
    case 'grace_warning':
      final days = sub.daysUntilLock ?? 0;
      return SubscriptionNoticeContent(
        title: 'Plan Upgrade Required',
        message: isAdmin
            ? 'Your workspace exceeds ${sub.currentPlan.label} plan limits ($usageLine). '
                'You have $days day${days == 1 ? '' : 's'} left before the workspace switches to view-only mode, which will block adding new materials or updates. Recommended plan: $recLabel$recPrice.'
            : 'This workspace exceeds current plan limits ($usageLine). Adding new records will be paused in $days day${days == 1 ? '' : 's'} unless your company Admin upgrades to $recLabel.',
        bannerText: 'Over plan limit: view-only lock in ${days}d. Recommended: $recLabel.',
        isBlocking: false,
        ctaLabel: 'Upgrade to $recLabel',
      );
    case 'expiring_soon':
      final days = sub.daysUntilExpiry ?? 0;
      final when = days <= 0 ? 'today' : 'in $days day${days == 1 ? '' : 's'}';
      return SubscriptionNoticeContent(
        title: 'Subscription Expiring Soon',
        message: isAdmin
            ? 'Your ${sub.currentPlan.label} monthly plan (non-AutoPay) expires $when. '
                '${sub.overLimit ? "Because your workspace exceeds Free limits ($usageLine), expiry will switch the account to view-only mode immediately." : "Renew in time to avoid service interruption."}'
            : 'Your company ${sub.currentPlan.label} plan expires $when. Ask your Admin to renew in time to prevent view-only restrictions.',
        bannerText: '${sub.currentPlan.label} expires $when (manual renewal required).',
        isBlocking: false,
        ctaLabel: 'Renew Plan',
      );
    case 'expired_renew_prompt':
    default:
      final prev = sub.expiredPlan ?? 'paid';
      return SubscriptionNoticeContent(
        title: 'Subscription Expired',
        message: isAdmin
            ? 'Your $prev monthly plan has expired and your workspace is now on the Free plan. Renew anytime to restore full paid features.'
            : 'Your company $prev subscription has expired and reverted to Free limits.',
        bannerText: 'Previous $prev plan expired \u2014 renew anytime.',
        isBlocking: false,
        ctaLabel: 'Renew Plan',
      );
  }
}

class SubscriptionNoticeCoordinator {
  static String? _seenSignature;
  static bool _dialogVisible = false;

  static void resetSession() {
    _seenSignature = null;
    _dialogVisible = false;
  }

  static Future<void> maybeShow(
    BuildContext context,
    SubscriptionProvider sub, {
    bool forceShow = false,
  }) async {
    if (!sub.entitlementLoaded || sub.popupMode == 'none') return;
    if (_dialogVisible) return;

    final signature = '${sub.popupMode}:${sub.isReadOnly}:${sub.daysUntilLock ?? sub.daysUntilExpiry ?? ''}';
    if (!forceShow && _seenSignature == signature) return;

    _seenSignature = signature;
    _dialogVisible = true;
    final isAdmin = UserSession.isAdmin;
    final content = buildSubscriptionNoticeContent(sub, isAdmin: isAdmin);

    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogCtx) {
          final accent = content.isBlocking
              ? const Color(0xFFDC2626)
              : const Color(0xFFD97706);
          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  content.isBlocking
                      ? Icons.lock_outline_rounded
                      : Icons.warning_amber_rounded,
                  color: accent,
                  size: 26,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    content.title,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            content: Text(
              content.message,
              style: const TextStyle(fontSize: 14, height: 1.45),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: Text(isAdmin ? 'Later' : 'Continue (View Only)'),
              ),
              if (isAdmin)
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  onPressed: () {
                    Navigator.of(dialogCtx).pop();
                    Navigator.of(context).pushNamed('/subscription');
                  },
                  child: Text(content.ctaLabel),
                ),
            ],
          );
        },
      );
    } finally {
      _dialogVisible = false;
    }
  }
}

class SubscriptionStatusBanner extends StatelessWidget {
  const SubscriptionStatusBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final sub = context.watch<SubscriptionProvider>();
    if (!sub.entitlementLoaded || sub.popupMode == 'none') {
      return const SizedBox.shrink();
    }
    final isAdmin = UserSession.isAdmin;
    final content = buildSubscriptionNoticeContent(sub, isAdmin: isAdmin);
    final bg = content.isBlocking
        ? const Color(0xFFFEF2F2)
        : const Color(0xFFFFFBEB);
    final border = content.isBlocking
        ? const Color(0xFFFECACA)
        : const Color(0xFFFDE68A);
    final fg = content.isBlocking
        ? const Color(0xFF991B1B)
        : const Color(0xFF92400E);

    return SafeArea(
      bottom: false,
      child: Material(
        color: bg,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            border: Border(bottom: BorderSide(color: border)),
          ),
          child: Row(
            children: [
              Icon(
                content.isBlocking
                    ? Icons.lock_outline_rounded
                    : Icons.notifications_active_outlined,
                size: 18,
                color: fg,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  content.bannerText,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
              if (isAdmin)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: fg,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => Navigator.of(context).pushNamed('/subscription'),
                  child: Text(
                    content.ctaLabel,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
