import 'package:buildtrack_mobile/common/utils/currency_formatter.dart';
import 'package:buildtrack_mobile/common/utils/phase_allocation_helper.dart';
import 'package:buildtrack_mobile/design/design.dart';
import 'package:buildtrack_mobile/models/project_model.dart';
import 'package:flutter/material.dart';

const _kPctPresets = [10, 20, 30, 40, 50, 60, 70, 80, 90, 100];

Future<List<PhaseAllocation>?> showPhaseSplitSheet(
  BuildContext context, {
  required List<ProjectPhase> phases,
  required List<PhaseAllocation> initialAllocations,
  double totalAmount = 0,
}) {
  return showModalBottomSheet<List<PhaseAllocation>>(
    context: context,
    sheetAnimationStyle: btSheetStyleDefault(context),
    isScrollControlled: true,
    backgroundColor: Bt.ground,
    barrierColor: Bt.scrim,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(Bt.rSheet)),
    ),
    builder: (_) => _PhaseSplitSheet(
      phases: phases,
      initialAllocations: initialAllocations,
      totalAmount: totalAmount,
    ),
  );
}

class _PhaseSplitSheet extends StatefulWidget {
  const _PhaseSplitSheet({
    required this.phases,
    required this.initialAllocations,
    required this.totalAmount,
  });
  final List<ProjectPhase> phases;
  final List<PhaseAllocation> initialAllocations;
  final double totalAmount;

  @override
  State<_PhaseSplitSheet> createState() => _PhaseSplitSheetState();
}

class _PhaseSplitSheetState extends State<_PhaseSplitSheet> {
  late List<PhaseAllocation> _rows;
  final _searchCtrl = TextEditingController();
  final Set<String> _expanded = {};
  int _tab = 0; // 0 = Pick, 1 = Split
  bool _byActivity = false; // strictly separate: false = By Phase, true = By Activity

  String _phaseKey(PhaseAllocation a) =>
      (a.phaseId.isNotEmpty ? a.phaseId : a.phase).trim().toLowerCase();

  String _key(PhaseAllocation a) =>
      '${_phaseKey(a)}::'
      '${(a.activityId.isNotEmpty ? a.activityId : a.activity).trim().toLowerCase()}';

  double get _totalPct => round2(_rows.fold(0.0, (s, r) => s + r.percentage));
  double get _remainingPct => round2(100.0 - _totalPct);
  bool get _isValid =>
      _rows.isNotEmpty &&
      (_totalPct - 100.0).abs() <= 0.01 &&
      _rows.every((r) => r.percentage > 0);

  @override
  void initState() {
    super.initState();
    _rows = List<PhaseAllocation>.from(widget.initialAllocations);
    _byActivity = _rows.any((r) => r.activityId.isNotEmpty || r.activity.isNotEmpty);
    final firstNonEmpty = widget.phases.where((p) => p.activities.isNotEmpty).firstOrNull;
    if (firstNonEmpty != null) _expanded.add(firstNonEmpty.id);
    if (_rows.isNotEmpty) _tab = 1;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _add(PhaseAllocation item) {
    final used = _rows.map(_key).toSet();
    if (used.contains(_key(item))) return;
    // Start at 0% so users can pick multiple items first, then tap 30/30/40 or Equal split.
    setState(() {
      _rows.add(item.copyWith(percentage: 0.0));
    });
  }

  void _addAllForPhase(ProjectPhase ph, List<ProjectActivity> acts) {
    if (acts.isEmpty) return;
    final used = _rows.map(_key).toSet();
    final additions = <PhaseAllocation>[];
    for (final act in acts) {
      final item = PhaseAllocation(
        phaseId: ph.id,
        phase: ph.phaseName,
        activityId: act.id,
        activity: act.name,
        percentage: 0.0,
      );
      if (used.add(_key(item))) additions.add(item);
    }
    if (additions.isEmpty) return;
    setState(() {
      _rows.addAll(additions);
    });
  }

  void _removePhase(String phaseKey) {
    setState(() {
      _rows.removeWhere((r) => _phaseKey(r) == phaseKey);
    });
  }

  void _equalSplit() {
    if (_rows.isEmpty) return;
    final base = ((100.0 / _rows.length) * 100).floor() / 100;
    var running = 0.0;
    setState(() {
      _rows = [
        for (var i = 0; i < _rows.length; i++)
          if (i == _rows.length - 1)
            _rows[i].copyWith(percentage: round2((100.0 - running).clamp(0.0, 100.0)))
          else
            () {
              running = round2(running + base);
              return _rows[i].copyWith(percentage: base);
            }(),
      ];
    });
  }

  void _fillRemaining() {
    if (_rows.isEmpty || _remainingPct <= 0) return;
    setState(() {
      final last = _rows.last;
      _rows[_rows.length - 1] =
          last.copyWith(percentage: round2(last.percentage + _remainingPct));
    });
  }

  @override
  Widget build(BuildContext context) {
    final bt = context.bt;
    final used = _rows.map(_key).toSet();
    final preview = distributeAllocations(_rows, widget.totalAmount);
    final q = _searchCtrl.text.trim().toLowerCase();
    final filteredPhases = q.isEmpty
        ? widget.phases
        : widget.phases.where((ph) {
            if (ph.phaseName.toLowerCase().contains(q)) return true;
            return _byActivity &&
                ph.activities.any((a) => a.name.toLowerCase().contains(q));
          }).toList();

    final pctColor = _isValid
        ? Bt.green
        : _totalPct > 100
            ? Bt.red
            : bt.accentInk;

    return FractionallySizedBox(
      heightFactor: 0.9,
      child: Padding(
        padding: EdgeInsets.only(
          left: 16,
          right: 16,
          top: 10,
          bottom: MediaQuery.of(context).viewInsets.bottom +
              MediaQuery.of(context).padding.bottom +
              12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 5,
                decoration: BoxDecoration(
                  color: Bt.ink.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(_byActivity ? 'SPLIT BY ACTIVITY' : 'SPLIT BY PHASE', style: BtText.mono(context)),
            const SizedBox(height: 4),
            Text(
              'Pick phases or activities, then tap 10%–100% until total reaches 100%.',
              style: BtText.caption(context),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: BtButton(
                    label: '1. Pick (${_rows.length})',
                    small: true,
                    variant: _tab == 0 ? BtButtonVariant.primary : BtButtonVariant.secondary,
                    onPressed: () => setState(() => _tab = 0),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: BtButton(
                    label: '2. Split (${_totalPct.toStringAsFixed(_totalPct == _totalPct.roundToDouble() ? 0 : 1)}%)',
                    small: true,
                    variant: _tab == 1 ? BtButtonVariant.primary : BtButtonVariant.secondary,
                    onPressed: () => setState(() => _tab = 1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Bt.fill,
                borderRadius: BorderRadius.circular(Bt.rTile),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Allocated: ${_totalPct.toStringAsFixed(_totalPct == _totalPct.roundToDouble() ? 0 : 1)}%',
                          style: BtText.subhead(context, weight: FontWeight.w700, color: pctColor),
                        ),
                      ),
                      Text(
                        _remainingPct == 0
                            ? 'Ready'
                            : _remainingPct > 0
                                ? '${_remainingPct.toStringAsFixed(_remainingPct == _remainingPct.roundToDouble() ? 0 : 1)}% left'
                                : '${(-_remainingPct).toStringAsFixed(_remainingPct == _remainingPct.roundToDouble() ? 0 : 1)}% over',
                        style: BtText.caption(context, color: _remainingPct < 0 ? Bt.red : Bt.ink2, weight: FontWeight.w600),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  BtProgress(
                    value: (_totalPct / 100.0).clamp(0.0, 1.0),
                    thin: true,
                    color: _isValid ? Bt.greenBright : (_totalPct > 100 ? Bt.red : bt.accent),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _tab == 0
                  ? Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: ChoiceChip(
                                label: const Text('By Phase'),
                                selected: !_byActivity,
                                onSelected: (_) => setState(() {
                                  if (_byActivity) {
                                    _byActivity = false;
                                    _rows.clear();
                                  }
                                }),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: ChoiceChip(
                                label: const Text('By Activity'),
                                selected: _byActivity,
                                onSelected: (_) => setState(() {
                                  if (!_byActivity) {
                                    _byActivity = true;
                                    _rows.clear();
                                  }
                                }),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _searchCtrl,
                          onChanged: (_) => setState(() {}),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search_rounded, size: 18),
                            hintText: _byActivity
                                ? 'Search activities…'
                                : 'Search phases…',
                          ),
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: ListView.builder(
                            itemCount: filteredPhases.length,
                            itemBuilder: (_, idx) {
                              final ph = filteredPhases[idx];
                              final phaseItem = PhaseAllocation(
                                phaseId: ph.id,
                                phase: ph.phaseName,
                                percentage: 0,
                              );
                              final phaseUsed = used.contains(_key(phaseItem));
                              final hasActs = _byActivity && ph.activities.isNotEmpty;
                              final isOpen = hasActs && (q.isNotEmpty || _expanded.contains(ph.id));
                              final acts = q.isEmpty
                                  ? ph.activities
                                  : ph.activities
                                      .where((a) =>
                                          ph.phaseName.toLowerCase().contains(q) ||
                                          a.name.toLowerCase().contains(q))
                                      .toList();
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                decoration: BoxDecoration(
                                  color: Bt.card,
                                  borderRadius: BorderRadius.circular(Bt.rTile),
                                  border: Border.all(color: Bt.line),
                                ),
                                child: Column(
                                  children: [
                                    ListTile(
                                      dense: true,
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                                      onTap: hasActs
                                          ? () => setState(() {
                                                if (isOpen) {
                                                  _expanded.remove(ph.id);
                                                } else {
                                                  _expanded.add(ph.id);
                                                }
                                              })
                                          : null,
                                      leading: _byActivity
                                          ? Icon(
                                              hasActs
                                                  ? (isOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded)
                                                  : Icons.layers_outlined,
                                              size: 20,
                                              color: hasActs ? Bt.ink2 : Bt.ink3,
                                            )
                                          : null,
                                      title: Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              ph.phaseName,
                                              style: BtText.subhead(context, weight: FontWeight.w600, color: Bt.ink),
                                            ),
                                          ),
                                          if (_byActivity) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Bt.fill,
                                                borderRadius: BorderRadius.circular(999),
                                              ),
                                              child: Text('${ph.activities.length}', style: BtText.caption(context)),
                                            ),
                                          ],
                                        ],
                                      ),
                                      trailing: _byActivity
                                          ? (acts.isEmpty
                                              ? null
                                              : acts.every((a) => used.contains(_key(PhaseAllocation(
                                                    phaseId: ph.id,
                                                    phase: ph.phaseName,
                                                    activityId: a.id,
                                                    activity: a.name,
                                                    percentage: 0,
                                                  ))))
                                                  ? const BtBadge(label: 'Added', tone: BtTone.green, dot: false)
                                                  : TextButton.icon(
                                                      onPressed: () => _addAllForPhase(ph, acts),
                                                      icon: const Icon(Icons.add_rounded, size: 16),
                                                      label: const Text('All'),
                                                      style: TextButton.styleFrom(
                                                        foregroundColor: Bt.ink,
                                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                        minimumSize: Size.zero,
                                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                      ),
                                                    ))
                                          : (phaseUsed
                                              ? const BtBadge(label: 'Added', tone: BtTone.green, dot: false)
                                              : IconButton(
                                                  icon: const Icon(Icons.add_circle_outline_rounded),
                                                  color: bt.accentInk,
                                                  onPressed: () => _add(phaseItem),
                                                )),
                                    ),
                                    if (isOpen)
                                      for (var ai = 0; ai < acts.length; ai++) ...[
                                        const Divider(height: 1, color: Bt.line),
                                        Builder(builder: (_) {
                                          final act = acts[ai];
                                          final actItem = PhaseAllocation(
                                            phaseId: ph.id,
                                            phase: ph.phaseName,
                                            activityId: act.id,
                                            activity: act.name,
                                            percentage: 0,
                                          );
                                          final actUsed = used.contains(_key(actItem));
                                          return ListTile(
                                            dense: true,
                                            contentPadding: const EdgeInsets.fromLTRB(34, 0, 10, 0),
                                            title: Text('${ai + 1}. ${act.name}', style: BtText.body(context).copyWith(fontSize: 13.5)),
                                            trailing: actUsed
                                                ? const BtBadge(label: 'Added', tone: BtTone.green, dot: false)
                                                : IconButton(
                                                    icon: const Icon(Icons.add_rounded),
                                                    color: Bt.ink,
                                                    onPressed: () => _add(actItem),
                                                  ),
                                          );
                                        }),
                                      ],
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    )
                  : Column(
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            BtButton(
                              label: 'Equal split',
                              small: true,
                              expand: false,
                              variant: BtButtonVariant.secondary,
                              onPressed: _rows.isEmpty ? null : _equalSplit,
                            ),
                            BtButton(
                              label: 'Fill remaining',
                              small: true,
                              expand: false,
                              variant: BtButtonVariant.secondary,
                              onPressed: _rows.isEmpty || _remainingPct <= 0 ? null : _fillRemaining,
                            ),
                            BtButton(
                              label: 'Clear all',
                              small: true,
                              expand: false,
                              variant: BtButtonVariant.quiet,
                              onPressed: _rows.isEmpty ? null : () => setState(() => _rows.clear()),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Expanded(
                          child: _rows.isEmpty
                              ? const Center(
                                  child: BtEmpty(
                                    icon: Icons.pie_chart_outline_rounded,
                                    title: 'No phases selected yet',
                                    message: 'Switch to Pick to add phases or activities.',
                                  ),
                                )
                              : _byActivity
                                  ? Builder(builder: (_) {
                                      final groups = <({String key, String phase, List<int> indices, double pct, double amt})>[];
                                      final idxByKey = <String, int>{};
                                      for (var i = 0; i < preview.length; i++) {
                                        final row = preview[i];
                                        final pk = _phaseKey(row);
                                        final existingG = idxByKey[pk];
                                        if (existingG == null) {
                                          idxByKey[pk] = groups.length;
                                          groups.add((
                                            key: pk,
                                            phase: row.phase,
                                            indices: [i],
                                            pct: round2(row.percentage),
                                            amt: round2(row.amount),
                                          ));
                                        } else {
                                          final cur = groups[existingG];
                                          groups[existingG] = (
                                            key: cur.key,
                                            phase: cur.phase,
                                            indices: [...cur.indices, i],
                                            pct: round2(cur.pct + row.percentage),
                                            amt: round2(cur.amt + row.amount),
                                          );
                                        }
                                      }
                                      return ListView.builder(
                                        itemCount: groups.length,
                                        itemBuilder: (_, gIdx) {
                                          final g = groups[gIdx];
                                          return Container(
                                            margin: const EdgeInsets.only(bottom: 12),
                                            decoration: BoxDecoration(
                                              color: Bt.card,
                                              borderRadius: BorderRadius.circular(Bt.rTile),
                                              border: Border.all(color: Bt.line),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.stretch,
                                              children: [
                                                Container(
                                                  padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                                                  decoration: const BoxDecoration(
                                                    color: Bt.fill,
                                                    borderRadius: BorderRadius.vertical(top: Radius.circular(Bt.rTile)),
                                                  ),
                                                  child: Row(
                                                    children: [
                                                      Expanded(
                                                        child: Column(
                                                          crossAxisAlignment: CrossAxisAlignment.start,
                                                          children: [
                                                            Text(
                                                              g.phase,
                                                              style: BtText.subhead(context, weight: FontWeight.w700, color: Bt.ink),
                                                            ),
                                                            Text(
                                                              '${g.indices.length} ${g.indices.length == 1 ? 'activity' : 'activities'} · ${g.pct.toStringAsFixed(g.pct == g.pct.roundToDouble() ? 0 : 1)}%'
                                                              '${widget.totalAmount > 0 ? ' · ${formatCurrency(g.amt)}' : ''}',
                                                              style: BtText.caption(context),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                      TextButton(
                                                        onPressed: () => _removePhase(g.key),
                                                        style: TextButton.styleFrom(
                                                          foregroundColor: Bt.red,
                                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                                          minimumSize: Size.zero,
                                                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                                        ),
                                                        child: const Text('Remove'),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                for (var k = 0; k < g.indices.length; k++) ...[
                                                  const Divider(height: 1, color: Bt.line),
                                                  Builder(builder: (_) {
                                                    final idx = g.indices[k];
                                                    final row = preview[idx];
                                                    return Padding(
                                                      padding: const EdgeInsets.all(10),
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Row(
                                                            children: [
                                                              Expanded(
                                                                child: Column(
                                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                                  children: [
                                                                    Text(
                                                                      row.activity,
                                                                      style: BtText.subhead(context, weight: FontWeight.w600, color: Bt.ink),
                                                                    ),
                                                                    if (widget.totalAmount > 0)
                                                                      Text(
                                                                        'Share · ${formatCurrency(row.amount)}',
                                                                        style: BtText.caption(context),
                                                                      ),
                                                                  ],
                                                                ),
                                                              ),
                                                              SizedBox(
                                                                width: 70,
                                                                child: _PctField(
                                                                  value: row.percentage,
                                                                  onChanged: (val) => setState(() {
                                                                    _rows[idx] = _rows[idx].copyWith(percentage: val);
                                                                  }),
                                                                ),
                                                              ),
                                                              IconButton(
                                                                icon: const Icon(Icons.delete_outline_rounded, color: Bt.red, size: 20),
                                                                onPressed: () => setState(() => _rows.removeAt(idx)),
                                                              ),
                                                            ],
                                                          ),
                                                          const SizedBox(height: 6),
                                                          Wrap(
                                                            spacing: 6,
                                                            runSpacing: 6,
                                                            children: [
                                                              for (final pct in _kPctPresets)
                                                                ChoiceChip(
                                                                  label: Text('$pct%'),
                                                                  selected: (row.percentage - pct).abs() < 0.01,
                                                                  onSelected: (_) => setState(() {
                                                                    _rows[idx] = _rows[idx].copyWith(percentage: pct.toDouble());
                                                                  }),
                                                                ),
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    );
                                                  }),
                                                ],
                                              ],
                                            ),
                                          );
                                        },
                                      );
                                    })
                                  : ListView.builder(
                                      itemCount: preview.length,
                                      itemBuilder: (_, idx) {
                                        final row = preview[idx];
                                        return Container(
                                          margin: const EdgeInsets.only(bottom: 10),
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            color: Bt.card,
                                            borderRadius: BorderRadius.circular(Bt.rTile),
                                            border: Border.all(color: Bt.line),
                                          ),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.start,
                                                      children: [
                                                        Text(
                                                          row.phase,
                                                          style: BtText.subhead(context, weight: FontWeight.w600, color: Bt.ink),
                                                        ),
                                                        Text(
                                                          'Whole phase'
                                                          '${widget.totalAmount > 0 ? ' · ${formatCurrency(row.amount)}' : ''}',
                                                          style: BtText.caption(context),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  SizedBox(
                                                    width: 70,
                                                    child: _PctField(
                                                      value: row.percentage,
                                                      onChanged: (val) => setState(() {
                                                        _rows[idx] = _rows[idx].copyWith(percentage: val);
                                                      }),
                                                    ),
                                                  ),
                                                  IconButton(
                                                    icon: const Icon(Icons.delete_outline_rounded, color: Bt.red, size: 20),
                                                    onPressed: () => setState(() => _rows.removeAt(idx)),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 8),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 6,
                                                children: [
                                                  for (final pct in _kPctPresets)
                                                    ChoiceChip(
                                                      label: Text('$pct%'),
                                                      selected: (row.percentage - pct).abs() < 0.01,
                                                      onSelected: (_) => setState(() {
                                                        _rows[idx] = _rows[idx].copyWith(percentage: pct.toDouble());
                                                      }),
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        );
                                      },
                                    ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                BtButton(
                  label: 'Clear split',
                  small: true,
                  expand: false,
                  variant: BtButtonVariant.quiet,
                  onPressed: () => Navigator.pop(context, const <PhaseAllocation>[]),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: BtButton(
                    label: 'Apply split (${_totalPct.toStringAsFixed(_totalPct == _totalPct.roundToDouble() ? 0 : 1)}%)',
                    onPressed: _isValid
                        ? () => Navigator.pop(context, distributeAllocations(_rows, widget.totalAmount))
                        : null,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}


class _PctField extends StatefulWidget {
  const _PctField({required this.value, required this.onChanged});
  final double value;
  final ValueChanged<double> onChanged;
  @override
  State<_PctField> createState() => _PctFieldState();
}

class _PctFieldState extends State<_PctField> {
  late final TextEditingController _ctrl;
  final FocusNode _focus = FocusNode();

  String _fmt(double v) => v == 0
      ? ''
      : v.toStringAsFixed(v == v.roundToDouble() ? 0 : 1);

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: _fmt(widget.value));
  }

  @override
  void didUpdateWidget(covariant _PctField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus) {
      final cur = double.tryParse(_ctrl.text) ?? 0.0;
      if ((cur - widget.value).abs() > 0.001) {
        _ctrl.text = _fmt(widget.value);
      }
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _ctrl,
      focusNode: _focus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textAlign: TextAlign.right,
      decoration: const InputDecoration(
        isDense: true,
        hintText: '0',
        suffixText: '%',
        contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      ),
      onChanged: (v) {
        if (v.trim().isEmpty) {
          widget.onChanged(0.0);
          return;
        }
        final parsed = double.tryParse(v);
        if (parsed != null) {
          widget.onChanged(parsed.clamp(0.0, 100.0));
        }
      },
    );
  }
}
