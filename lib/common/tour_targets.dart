import 'package:buildtrack_mobile/common/widgets/scoped_showcase.dart';
import 'package:flutter/widgets.dart';
import 'package:showcaseview/showcaseview.dart';

/// Keeps only the tour keys whose [Showcase] widgets are built right now.
///
/// showcaseview 5 never attaches the key to a widget (`key.currentContext` is
/// always null), so ask the showcase registry instead: first the scope of the
/// nearest ScopedShowcase, then the current scope.
List<GlobalKey> renderedTourKeys(BuildContext context, List<GlobalKey> keys) {
  final own = ScopedShowcase.maybeOf(context);
  ShowcaseView? current;
  try {
    current = ShowcaseView.get();
  } catch (_) {}
  return keys
      .where((k) =>
          (own?.isTargetRendered(k) ?? false) ||
          (current?.isTargetRendered(k) ?? false))
      .toList();
}
