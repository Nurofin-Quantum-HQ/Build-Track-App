import 'package:buildtrack_mobile/design/design.dart';
import 'package:buildtrack_mobile/common/themes/app_colors.dart';
import 'package:buildtrack_mobile/controller/subscription_provider.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:buildtrack_mobile/common/widgets/scoped_showcase.dart';
import 'package:showcaseview/showcaseview.dart';
import 'package:buildtrack_mobile/controller/user_session.dart';

class _PlanInfo {
  const _PlanInfo({
    required this.plan,
    required this.title,
    required this.price,
    required this.period,
    required this.tagline,
    required this.features,
    required this.maxUsers,
    required this.maxProjectsLabel,
    this.isHighlighted = false,
  });
  final SubscriptionPlan plan;
  final String title;
  final String price;
  final String period;
  final String tagline;
  final List<String> features;
  final int maxUsers;
  final String maxProjectsLabel;
  final bool isHighlighted;
}

const _plans = [
  _PlanInfo(
    plan: SubscriptionPlan.free,
    title: 'Free',
    price: '₹0',
    period: 'forever',
    tagline: 'Try out BuildTrack with no commitment.',
    features: [
      '1 project / 30 days',
      'Up to 2 users',
      'Basic project tracking',
      'Labour & material entries',
      'Community support',
    ],
    maxUsers: 2,
    maxProjectsLabel: '1 project / 30 days',
  ),
  _PlanInfo(
    plan: SubscriptionPlan.starter,
    title: 'Starter',
    price: '₹499',
    period: '/month',
    tagline: 'For small teams just getting started.',
    features: [
      '2 active projects',
      'Up to 5 users',
      'Labour & material tracking',
      'Basic reports',
      'Email support',
    ],
    maxUsers: 5,
    maxProjectsLabel: '2 projects',
  ),
  _PlanInfo(
    plan: SubscriptionPlan.growth,
    title: 'Growth',
    price: '₹999',
    period: '/month',
    tagline: 'Scale your operations with more capacity.',
    features: [
      '4 active projects',
      'Up to 8 users',
      'Advanced reports & analytics',
      'Inventory tracking',
      'Priority support',
    ],
    maxUsers: 8,
    maxProjectsLabel: '4 projects',
  ),
  _PlanInfo(
    plan: SubscriptionPlan.pro,
    title: 'Pro',
    price: '₹1,499',
    period: '/month',
    tagline: 'Everything you need for growing teams.',
    features: [
      '6 active projects',
      'Up to 15 users',
      'Full inventory & receipt storage',
      'Advanced cost analytics',
      '24/7 priority support',
    ],
    maxUsers: 15,
    maxProjectsLabel: '6 projects',
    isHighlighted: true,
  ),
  _PlanInfo(
    plan: SubscriptionPlan.business,
    title: 'Business',
    price: '₹2,499',
    period: '/month',
    tagline: 'For agencies managing multiple sites.',
    features: [
      '12 active projects',
      'Up to 25 users',
      'Role management',
      'API access',
      'Dedicated support',
    ],
    maxUsers: 25,
    maxProjectsLabel: '12 projects',
  ),
  _PlanInfo(
    plan: SubscriptionPlan.enterprise,
    title: 'Enterprise',
    price: '₹4,999',
    period: '/month',
    tagline: 'Advanced tools for large, multi-team operations.',
    features: [
      'Unlimited projects',
      'Unlimited users',
      'Multi-user role management',
      'Custom integrations & API',
      'Dedicated account manager',
    ],
    maxUsers: 999999,
    maxProjectsLabel: 'Unlimited',
  ),
];

class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return ScopedShowcase(
      globalTooltipActions: [
        TooltipActionButton(
          type: TooltipDefaultActionType.skip,
          backgroundColor: Colors.transparent,
          textStyle: TextStyle(
            color: Colors.white70,
            fontWeight: FontWeight.bold,
          ),
        ),
        TooltipActionButton(
          type: TooltipDefaultActionType.next,
          backgroundColor: AppColors.primary,
          textStyle: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
      enableAutoScroll: true,
      onFinish: () => UserSession.markModuleVisited('subscription'),
      builder: (context) => const _SubscriptionScreenContent(),
    );
  }
}

class _SubscriptionScreenContent extends StatefulWidget {
  const _SubscriptionScreenContent();
  @override
  State<_SubscriptionScreenContent> createState() =>
      _SubscriptionScreenContentState();
}

class _SubscriptionScreenContentState
    extends State<_SubscriptionScreenContent> {
  final GlobalKey _plansKey = GlobalKey();
  final GlobalKey _ctaKey = GlobalKey();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<SubscriptionProvider>().refreshFromNetwork();
      if (!UserSession.hasSkippedTour &&
          !UserSession.visitedModules.contains('subscription')) {
        ScopedShowcase.of(context).startShowCase([_plansKey, _ctaKey]);
      }
    });
  }

  SubscriptionPlan? _expandedPlan;

  @override
  Widget build(BuildContext context) {
    final sub = context.watch<SubscriptionProvider>();
    final bt = context.bt;
    final current = _plans.firstWhere((p) => p.plan == sub.currentPlan, orElse: () => _plans.first);
    final activeExpanded = _expandedPlan ?? current.plan;
    final glass = Colors.white.withValues(alpha: .09);
    return Scaffold(
      backgroundColor: Bt.ground,
      body: BtHeroScroll(
        hero: BtHero(
          padding: EdgeInsets.fromLTRB(Bt.gutter, MediaQuery.paddingOf(context).top + 4, Bt.gutter, 24 + 26),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Transform.translate(
                offset: const Offset(-6, 0),
                child: BtIconButton(icon: Icons.arrow_back_ios_new_rounded, size: 18, color: Bt.bone, background: glass, semantic: 'Back', onTap: () => Navigator.of(context).maybePop()),
              ),
              Expanded(child: Text('Plans & limits', textAlign: TextAlign.center, style: BtText.navTitle(context).copyWith(color: Bt.bone))),
              Transform.translate(
                offset: const Offset(6, 0),
                child: Showcase(
                  key: _ctaKey,
                  description: 'View your active plan limits and refresh after updating on the web portal.',
                  child: BtIconButton(
                    icon: Icons.help_outline_rounded,
                    semantic: 'Help',
                    size: 20,
                    color: Bt.bone,
                    background: glass,
                    onTap: () => ScopedShowcase.of(context).startShowCase([_plansKey, _ctaKey]),
                  ),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            BtReveal(
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('CURRENT PLAN', style: BtText.mono(context, color: bt.accent)),
                    const SizedBox(height: 4),
                    Text(current.title, style: BtText.d1(context, color: Bt.bone)),
                  ]),
                ),
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: current.price, style: BtText.num(BtText.headline(context).copyWith(color: Bt.bone))),
                    TextSpan(text: current.period.startsWith('/') ? current.period : ' ${current.period}', style: BtText.caption(context, color: Bt.onNoir2)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 18),
            BtReveal(
              index: 1,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .07),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white.withValues(alpha: .09)),
                ),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  _heroFact(context, 'Includes', current.maxProjectsLabel),
                  const SizedBox(width: 14),
                  _heroFact(context, 'Team', current.maxUsers >= 9999 ? 'Unlimited users' : 'Up to ${current.maxUsers} users'),
                ]),
              ),
            ),
            const SizedBox(height: 8),
            BtReveal(index: 2, child: Text(current.tagline, style: BtText.caption(context, color: Bt.onNoir2))),
          ]),
        ),
        children: [
          if (sub.error.isNotEmpty) ...[
            _ErrorBanner(message: sub.error),
            const SizedBox(height: 16),
          ],
          BtCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BtTile(icon: Icons.language_rounded, size: 36, bg: bt.accentSoft, fg: bt.accentInk),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Manage plan on the Web Portal', style: BtText.subhead(context, weight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(
                        'In-app purchases are not available here. Organization admins can manage or change plans on the BuildTrack web portal at buildtrack.nurofin.com. Any active plan on the portal unlocks automatically in this app.',
                        style: BtText.caption(context, color: Bt.ink2),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
            child: Text('AVAILABLE PLANS · MONTHLY', style: BtText.mono(context)),
          ),
          Showcase(
            key: _plansKey,
            description: 'Tap any plan to view its project and team limits.',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var i = 0; i < _plans.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                BtReveal(
                  index: 3 + i,
                  child: _PlanCard(
                    info: _plans[i],
                    expanded: _plans[i].plan == activeExpanded,
                    isCurrent: _plans[i].plan == sub.currentPlan,
                    onTap: () => setState(() {
                      _expandedPlan = _plans[i].plan == activeExpanded ? null : _plans[i].plan;
                    }),
                  ),
                ),
              ],
            ]),
          ),
          if (sub.isPaid && UserSession.isAdmin) ...[
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                onPressed: () => _showCancelDialog(context, sub),
                style: TextButton.styleFrom(foregroundColor: Bt.red, minimumSize: const Size(44, 44)),
                child: Text('Cancel Plan…', style: BtText.subhead(context, weight: FontWeight.w500, color: Bt.red)),
              ),
            ),
          ] else
            const SizedBox(height: 16),
          Text(
            'Already updated your plan on the web portal?\nTap Refresh Plan Status below to sync.',
            textAlign: TextAlign.center,
            style: BtText.caption(context),
          ),
          const SizedBox(height: 40),
        ],
      ),
      bottomNavigationBar: BtCtaBar(children: [
        Expanded(
          child: BtButton(
            variant: BtButtonVariant.primary,
            icon: Icons.sync_rounded,
            label: 'Refresh Plan Status',
            loading: sub.isLoading,
            onPressed: sub.isLoading ? null : () => _onRefreshStatus(context, sub),
          ),
        ),
      ]),
    );
  }

  Widget _heroFact(BuildContext context, String label, String value) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: BtText.caption(context, color: Bt.onNoir2).copyWith(fontSize: 12)),
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: BtText.subhead(context, weight: FontWeight.w600, color: Bt.bone)),
        ]),
      );

  Future<void> _onRefreshStatus(
    BuildContext context,
    SubscriptionProvider sub,
  ) async {
    await sub.restore();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          sub.error.isEmpty
              ? 'Active plan synced: ${sub.currentPlan.label}'
              : sub.error,
        ),
        backgroundColor: sub.error.isEmpty ? AppColors.success : AppColors.error,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  void _showCancelDialog(BuildContext context, SubscriptionProvider sub) {
    showDialog(
      context: context,
      builder: (ctx) {
        bool isCancelling = false;
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: Bt.card,
            surfaceTintColor: Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(26),
            ),
            title: Row(
              children: [
                const Icon(Icons.info_outline_rounded, color: Bt.amber),
                const SizedBox(width: 8),
                Text('Cancel Plan', style: BtText.d3(ctx)),
              ],
            ),
            content: Text(
              sub.isPaid
                  ? 'Your ${sub.currentPlan.label} subscription will remain active until the end of the current billing cycle${sub.renewalDate != null ? ' (${sub.renewalDate!.day}/${sub.renewalDate!.month}/${sub.renewalDate!.year})' : ''}.\n\nAfter that, your account will revert to the Free plan with 1 project limit.'
                  : 'You are currently on the Free Plan.\n\nYour account has no active recurring charges.',
              style: BtText.body(ctx, color: Bt.ink2),
            ),
            actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            actions: [
              Row(children: [
                Expanded(
                  child: BtButton(
                    label: 'Keep My Plan',
                    small: true,
                    variant: BtButtonVariant.secondary,
                    onPressed: isCancelling ? null : () => Navigator.pop(ctx),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _DangerButton(
                    label: 'Confirm Cancel',
                    loading: isCancelling,
                    onTap: isCancelling
                        ? null
                        : () async {
                            setDialogState(() => isCancelling = true);
                            final success = await sub.cancelPlan();
                            if (ctx.mounted) {
                              Navigator.pop(ctx);
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    success
                                        ? 'Subscription has been cancelled successfully.'
                                        : sub.error.isNotEmpty
                                        ? sub.error
                                        : 'Cancellation request submitted.',
                                  ),
                                  backgroundColor: Bt.noir,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                          },
                  ),
                ),
              ]),
            ],
          ),
        );
      },
    );
  }
}

/// One read-only plan tier: title, Current / Most popular badge, price, tagline,
/// and the plan's features (expanded on tap).
class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.info, required this.expanded, required this.isCurrent, required this.onTap});
  final _PlanInfo info;
  final bool expanded;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bt = context.bt;
    final people = info.maxUsers >= 9999 ? 'unlimited' : '${info.maxUsers}';
    return Semantics(
      expanded: expanded,
      child: BtPressable(
        onTap: onTap,
        scale: .99,
        child: AnimatedContainer(
          duration: Bt.fast,
          curve: Bt.ease,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Bt.card,
            borderRadius: BorderRadius.circular(Bt.rCard),
            border: Border.all(
              color: isCurrent ? bt.accent : Bt.line,
              width: isCurrent ? 2 : 1,
            ),
            boxShadow: expanded ? Bt.shadow : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Flexible(child: Text(info.title, style: BtText.headline(context))),
              if (isCurrent) ...[
                const SizedBox(width: 8),
                const BtBadge(label: 'Current', tone: BtTone.green),
              ] else if (info.isHighlighted) ...[
                const SizedBox(width: 8),
                const BtBadge(label: 'Most popular', tone: BtTone.brand, dot: false),
              ],
              const Spacer(),
              Text.rich(TextSpan(children: [
                TextSpan(text: info.price, style: BtText.num(BtText.headline(context).copyWith(fontWeight: FontWeight.w700))),
                TextSpan(text: info.period.startsWith('/') ? '/mo' : ' ${info.period}', style: BtText.caption(context, color: Bt.ink2).copyWith(fontSize: 12)),
              ])),
              const SizedBox(width: 6),
              Icon(
                expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                size: 20,
                color: Bt.ink3,
              ),
            ]),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text('${info.maxProjectsLabel} · $people people', style: BtText.caption(context, color: Bt.ink2)),
            ),
            AnimatedSize(
              duration: Bt.medium,
              curve: Bt.ease,
              alignment: Alignment.topCenter,
              child: !expanded
                  ? const SizedBox(width: double.infinity)
                  : Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(info.tagline, style: BtText.subhead(context)),
                        const SizedBox(height: 8),
                        Wrap(spacing: 14, runSpacing: 6, children: [
                          for (final f in info.features)
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              Container(width: 5, height: 5, decoration: BoxDecoration(color: bt.accent, shape: BoxShape.circle)),
                              const SizedBox(width: 6),
                              Text(f, style: BtText.caption(context, color: Bt.ink2)),
                            ]),
                        ]),
                      ]),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Red filled confirm button for dialogs (with inline spinner).
class _DangerButton extends StatelessWidget {
  const _DangerButton({required this.label, required this.onTap, this.loading = false});
  final String label;
  final VoidCallback? onTap;
  final bool loading;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      child: BtPressable(
        onTap: onTap,
        child: Container(
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: Bt.redBright, borderRadius: BorderRadius.circular(14)),
          child: loading
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: BtText.button(context, size: 15, color: Colors.white)),
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) {
    return BtCard(
      variant: BtCardVariant.danger,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Bt.red, size: 20),
          const SizedBox(width: 12),
          Expanded(child: Text(message, style: BtText.subhead(context, weight: FontWeight.w500, color: Bt.red))),
        ],
      ),
    );
  }
}
