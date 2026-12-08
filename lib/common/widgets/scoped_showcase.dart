import 'package:flutter/widgets.dart';
import 'package:showcaseview/showcaseview.dart';

/// Per-screen showcase scope backed by `ShowcaseView.register` / `unregister`,
/// replacing the deprecated `ShowCaseWidget` wrapper while keeping each screen's
/// tour isolated from routes underneath it.
class ScopedShowcase extends StatefulWidget {
  const ScopedShowcase({
    super.key,
    required this.builder,
    this.onFinish,
    this.enableAutoScroll = false,
    this.globalTooltipActions,
  });

  final WidgetBuilder builder;
  final VoidCallback? onFinish;
  final bool enableAutoScroll;
  final List<TooltipActionButton>? globalTooltipActions;

  static ShowcaseView of(BuildContext context) {
    final view = maybeOf(context);
    if (view == null) {
      throw FlutterError('ScopedShowcase.of() called without a ScopedShowcase ancestor.');
    }
    return view;
  }

  static ShowcaseView? maybeOf(BuildContext context) {
    return context.findAncestorStateOfType<ScopedShowcaseState>()?._showcaseView;
  }

  @override
  State<ScopedShowcase> createState() => ScopedShowcaseState();
}

class ScopedShowcaseState extends State<ScopedShowcase> {
  late final ShowcaseView _showcaseView;

  @override
  void initState() {
    super.initState();
    _showcaseView = ShowcaseView.register(
      scope: identityHashCode(this).toString(),
      onFinish: widget.onFinish,
      enableAutoScroll: widget.enableAutoScroll,
      globalTooltipActions: widget.globalTooltipActions,
    );
  }

  @override
  void didUpdateWidget(covariant ScopedShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    _showcaseView
      ..enableAutoScroll = widget.enableAutoScroll
      ..globalTooltipActions = widget.globalTooltipActions;
  }

  void dismiss() => _showcaseView.dismiss();

  @override
  void dispose() {
    _showcaseView.unregister();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Builder(builder: widget.builder);
}
