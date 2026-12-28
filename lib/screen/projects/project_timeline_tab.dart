import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:buildtrack_mobile/common/utils/currency_formatter.dart';
import 'package:buildtrack_mobile/common/utils/phase_display_helper.dart';
import 'package:buildtrack_mobile/controller/project_provider.dart';
import 'package:buildtrack_mobile/design/design.dart';
import 'package:buildtrack_mobile/models/project_model.dart';
import 'package:buildtrack_mobile/services/api_service.dart';

const int _kMaxPhotos = 10;
const List<Color> _kPhaseColours = [
  Color(0xFFEB6834),
  Color(0xFF4A3AA7),
  Color(0xFF2A78D6),
  Color(0xFF00897B),
  Color(0xFFA83279),
  Color(0xFF7A6A00),
];
const List<String> _kMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

DateTime? _parseIsoDay(String? raw) {
  if (raw == null) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw.trim());
  if (m == null) return null;
  final y = int.tryParse(m.group(1)!);
  final mo = int.tryParse(m.group(2)!);
  final d = int.tryParse(m.group(3)!);
  if (y == null || mo == null || d == null) return null;
  final dt = DateTime.utc(y, mo, d);
  if (dt.month != mo || dt.day != d) return null;
  return dt;
}

int? _dayNum(String? raw) {
  final dt = _parseIsoDay(raw);
  if (dt == null) return null;
  return dt.millisecondsSinceEpoch ~/ 86400000;
}

DateTime _fromDay(int n) => DateTime.fromMillisecondsSinceEpoch(n * 86400000, isUtc: true);

String _isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _fmtShortDay(int n, {bool withYear = false}) {
  final d = _fromDay(n);
  return '${d.day} ${_kMonths[d.month - 1]}${withYear ? ' ${d.year}' : ''}';
}

String _fmtRange(int? s, int? e) {
  if (s == null || e == null) return 'No dates';
  if (s == e) return _fmtShortDay(s);
  return '${_fmtShortDay(s)} to ${_fmtShortDay(e)}';
}

String _fmtPct(double n) => (n > 0 && n < 1) ? '${n.toStringAsFixed(1)}%' : '${n.round()}%';

double _budgetOf(ProjectActivity a) =>
    (a.budgetMaterial ?? 0.0) + (a.budgetLabour ?? 0.0) + (a.budgetEquipment ?? 0.0);

double _percentOf(ProjectActivity a) {
  if (a.completed) return 100.0;
  final p = a.percent ?? 0.0;
  return p >= 100 ? 0.0 : p.clamp(0.0, 100.0);
}

double _plannedPercent(ProjectActivity a, int day) {
  final s = _dayNum(a.plannedStart);
  final e = _dayNum(a.plannedEnd);
  if (s == null || e == null || day < s) return 0.0;
  if (day >= e) return 100.0;
  return ((day - s + 1) / (e - s + 1)) * 100.0;
}

enum _ActState { done, active, late, upcoming, undated }

_ActState _statusOf(ProjectActivity a, int day) {
  if (a.completed) return _ActState.done;
  final s = _dayNum(a.plannedStart);
  final e = _dayNum(a.plannedEnd);
  if (s == null || e == null) return _ActState.undated;
  if (day > e) return _ActState.late;
  if (day > s && _percentOf(a) == 0) return _ActState.late;
  return (_percentOf(a) > 0 || day >= s) ? _ActState.active : _ActState.upcoming;
}

List<String> _activityPhotos(ProjectActivity a) {
  final out = <String>[];
  if (a.photos != null) {
    for (final u in a.photos!) {
      final t = u.trim();
      if (t.isNotEmpty && !out.contains(t)) out.add(t);
    }
  }
  final single = (a.photo ?? '').trim();
  if (single.isNotEmpty && !out.contains(single)) out.insert(0, single);
  return out;
}

class _Summary {
  const _Summary({
    required this.count,
    required this.start,
    required this.end,
    required this.budget,
    required this.actual,
    required this.planned,
    required this.late,
    required this.done,
    required this.undated,
  });
  final int count;
  final int? start;
  final int? end;
  final double budget;
  final double actual;
  final double planned;
  final int late;
  final int done;
  final int undated;
}

_Summary _summarise(List<ProjectActivity> list, int day) {
  int? start, end;
  double budget = 0, actual = 0, planned = 0;
  int late = 0, done = 0, undated = 0;
  for (final a in list) {
    final s = _dayNum(a.plannedStart);
    final e = _dayNum(a.plannedEnd);
    if (s != null && (start == null || s < start)) start = s;
    if (e != null && (end == null || e > end)) end = e;
    final b = _budgetOf(a);
    budget += b;
    actual += (b * _percentOf(a)) / 100.0;
    planned += (b * _plannedPercent(a, day)) / 100.0;
    final st = _statusOf(a, day);
    if (st == _ActState.late) late++;
    if (st == _ActState.done) done++;
    if (st == _ActState.undated) undated++;
  }
  return _Summary(
    count: list.length,
    start: start,
    end: end,
    budget: budget,
    actual: budget > 0 ? (actual / budget) * 100.0 : 0.0,
    planned: budget > 0 ? (planned / budget) * 100.0 : 0.0,
    late: late,
    done: done,
    undated: undated,
  );
}

class _SubEntry {
  _SubEntry({required this.phase, required this.label});
  final ProjectPhase phase;
  final String label;
}

class _GroupEntry {
  _GroupEntry({required this.key, required this.name, required this.subs});
  final String key;
  final String name;
  final List<_SubEntry> subs;
}

List<_GroupEntry> _groupPhases(List<ProjectPhase> phases) {
  final groups = <_GroupEntry>[];
  for (final p in phases) {
    final cleaned = stripRomanPrefix(p.phaseName);
    final cut = cleaned.indexOf(' - ');
    final main = cut > 0 ? cleaned.substring(0, cut).trim() : cleaned;
    final sub = cut > 0 ? cleaned.substring(cut + 3).trim() : cleaned;
    final key = main.toLowerCase();
    final existing = groups.cast<_GroupEntry?>().firstWhere(
          (g) => g!.key == key,
          orElse: () => null,
        );
    if (existing != null) {
      existing.subs.add(_SubEntry(phase: p, label: sub));
    } else {
      groups.add(_GroupEntry(key: key, name: main, subs: [_SubEntry(phase: p, label: sub)]));
    }
  }
  return groups;
}

String _resolveUrl(String url) {
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  return '${ApiService.baseUrl.replaceAll('/api', '')}/${url.replaceFirst(RegExp(r'^/+'), '')}';
}

Widget _photoImage(String url, {BoxFit fit = BoxFit.cover}) {
  if (url.startsWith('data:image/') && url.contains(';base64,')) {
    try {
      return Image.memory(
        base64Decode(url.split(';base64,').last),
        fit: fit,
        errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Bt.ink3),
      );
    } catch (_) {
      return const Icon(Icons.broken_image_outlined, color: Bt.ink3);
    }
  }
  return Image.network(
    _resolveUrl(url),
    fit: fit,
    errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined, color: Bt.ink3),
  );
}

void _openLightbox(BuildContext context, String url) {
  showDialog<void>(
    context: context,
    barrierColor: Colors.black87,
    builder: (ctx) => Stack(
      children: [
        Center(
          child: InteractiveViewer(
            minScale: 0.8,
            maxScale: 4,
            child: _photoImage(url, fit: BoxFit.contain),
          ),
        ),
        Positioned(
          top: 40,
          right: 16,
          child: IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
            onPressed: () => Navigator.pop(ctx),
          ),
        ),
      ],
    ),
  );
}

class ProjectTimelineTab extends StatefulWidget {
  const ProjectTimelineTab({
    super.key,
    required this.project,
    required this.canEdit,
    required this.canUpdateProgress,
  });

  final ProjectModel project;
  final bool canEdit;
  final bool canUpdateProgress;

  @override
  State<ProjectTimelineTab> createState() => _ProjectTimelineTabState();
}

class _ProjectTimelineTabState extends State<ProjectTimelineTab> {
  String _filter = 'all'; // all | now | late | open
  late DateTime _asOf;
  final Set<String> _openSubs = {};

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _asOf = DateTime.utc(now.year, now.month, now.day);
  }

  int get _day => _asOf.millisecondsSinceEpoch ~/ 86400000;

  bool _wanted(ProjectActivity a) {
    final st = _statusOf(a, _day);
    if (_filter == 'late') return st == _ActState.late;
    if (_filter == 'open') return st != _ActState.done;
    if (_filter == 'now') {
      final s = _dayNum(a.plannedStart);
      final e = _dayNum(a.plannedEnd);
      return st != _ActState.done && s != null && e != null && s <= _day + 14 && (e >= _day || st == _ActState.late);
    }
    return true;
  }

  Future<void> _pickAsOf() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(_asOf.year, _asOf.month, _asOf.day),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null && mounted) {
      setState(() => _asOf = DateTime.utc(picked.year, picked.month, picked.day));
    }
  }

  void _openView(ProjectPhase phase, String phaseLabel, ProjectActivity act) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Bt.ground,
      barrierColor: Bt.scrim,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Bt.rSheet)),
      ),
      builder: (_) => _TimelineViewSheet(
        phaseLabel: phaseLabel,
        activity: act,
        day: _day,
        canUpdate: widget.canEdit || widget.canUpdateProgress,
        onEdit: () {
          Navigator.pop(context);
          _openEditor(phase, phaseLabel, act);
        },
      ),
    );
  }

  void _openEditor(ProjectPhase phase, String phaseLabel, ProjectActivity act) {
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Bt.ground,
      barrierColor: Bt.scrim,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Bt.rSheet)),
      ),
      builder: (_) => _TimelineEditSheet(
        projectId: widget.project.id,
        phaseId: phase.id,
        phaseLabel: phaseLabel,
        activity: act,
        canEditDates: widget.canEdit,
        canUpdateProgress: widget.canEdit || widget.canUpdateProgress,
      ),
    ).then((saved) {
      if (saved == true && mounted) {
        btToast(context, '${act.name}: saved');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final phases = widget.project.selectedPhases ?? const <ProjectPhase>[];
    final all = [for (final p in phases) ...p.activities];
    if (all.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: Text('Add phases and activities to this project first.', style: TextStyle(color: Bt.ink2)),
        ),
      );
    }

    final groups = _groupPhases(phases);
    final total = _summarise(all, _day);
    final from = (total.start ?? _day) - 3;
    final to = ((total.end ?? _day) + 4) < from + 30 ? from + 30 : (total.end ?? _day) + 4;
    final gap = total.actual - total.planned;
    final gapText = gap.abs() < 1 ? 'On plan' : '${_fmtPct(gap.abs())} ${gap < 0 ? 'behind' : 'ahead'}';
    final allOpen = phases.isNotEmpty && phases.every((p) => _openSubs.contains(p.id));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── SUMMARY CARD ──
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Bt.card,
            borderRadius: BorderRadius.circular(Bt.rCard),
            border: Border.all(color: Bt.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 4,
                children: [
                  Text(
                    _fmtPct(total.actual),
                    style: BtText.d1(context).copyWith(fontSize: 34, height: 1),
                  ),
                  Text(
                    'done · plan ${_fmtPct(total.planned)}',
                    style: BtText.caption(context, color: Bt.ink2),
                  ),
                  Text(
                    gapText,
                    style: BtText.caption(
                      context,
                      color: gap <= -1 ? Bt.red : Bt.green,
                      weight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(child: _MiniStat(label: 'Done', value: '${total.done}/${total.count}')),
                  Expanded(child: _MiniStat(label: 'Late', value: '${total.late}', valueColor: total.late > 0 ? Bt.red : null)),
                  Expanded(child: _MiniStat(label: 'Work done', value: formatCurrency((total.budget * total.actual) / 100))),
                  Expanded(
                    child: _MiniStat(
                      label: 'Finish',
                      value: total.end == null ? 'No dates' : _fmtShortDay(total.end!),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              for (var i = 0; i < groups.length; i++) ...[
                _GroupMeter(
                  name: groups[i].name,
                  summary: _summarise([for (final s in groups[i].subs) ...s.phase.activities], _day),
                  colour: _kPhaseColours[i % _kPhaseColours.length],
                ),
                if (i != groups.length - 1) const SizedBox(height: 8),
              ],
              if (total.undated > 0) ...[
                const SizedBox(height: 10),
                Text(
                  '${total.undated} activities have no dates yet, so plan figures leave them out.',
                  style: BtText.caption(context, color: Bt.amber),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // ── FILTERS & CONTROLS ──
        Wrap(
          spacing: 6,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final f in [('all', 'All'), ('now', 'Next 2w'), ('late', 'Late'), ('open', 'Open')])
              ChoiceChip(
                label: Text(f.$2),
                selected: _filter == f.$1,
                onSelected: (_) => setState(() => _filter = f.$1),
                selectedColor: Bt.ink,
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _filter == f.$1 ? Colors.white : Bt.ink,
                ),
                visualDensity: VisualDensity.compact,
              ),
            OutlinedButton.icon(
              onPressed: _pickAsOf,
              icon: const Icon(Icons.event_outlined, size: 15),
              label: Text(_fmtShortDay(_day)),
              style: OutlinedButton.styleFrom(
                foregroundColor: Bt.ink,
                side: const BorderSide(color: Bt.line),
                visualDensity: VisualDensity.compact,
              ),
            ),
            if (_filter == 'all')
              TextButton(
                onPressed: () => setState(() {
                  if (allOpen) {
                    _openSubs.clear();
                  } else {
                    _openSubs.addAll(phases.map((p) => p.id));
                  }
                }),
                child: Text(allOpen ? 'Close all' : 'Open all'),
              ),
          ],
        ),
        const SizedBox(height: 10),

        // ── TIMELINE GROUPS ──
        for (var gi = 0; gi < groups.length; gi++)
          _buildGroup(groups[gi], _kPhaseColours[gi % _kPhaseColours.length], from, to),
      ],
    );
  }

  Widget _buildGroup(_GroupEntry g, Color colour, int from, int to) {
    final visibleSubs = [
      for (final s in g.subs)
        if (s.phase.activities.any(_wanted)) s,
    ];
    if (visibleSubs.isEmpty) return const SizedBox.shrink();

    final isStandalone = g.subs.length == 1 && g.subs.first.label.trim().toLowerCase() == g.name.trim().toLowerCase();

    if (isStandalone) {
      final s = visibleSubs.first;
      final sum = _summarise(s.phase.activities, _day);
      final open = _openSubs.contains(s.phase.id) || _filter != 'all';
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: Bt.card,
          borderRadius: BorderRadius.circular(Bt.rCard),
          border: Border.all(color: Bt.line),
        ),
        child: Column(
          children: [
            _PhaseBarRow(
              colour: colour,
              title: g.name,
              meta: sum.late > 0 ? '${sum.late} late' : '${sum.done}/${sum.count}',
              metaColor: sum.late > 0 ? Bt.red : Bt.ink2,
              open: open,
              summary: sum,
              from: from,
              to: to,
              day: _day,
              bold: true,
              onToggle: _filter == 'all'
                  ? () => setState(() {
                        if (!_openSubs.add(s.phase.id)) _openSubs.remove(s.phase.id);
                      })
                  : null,
            ),
            if (open)
              for (final a in s.phase.activities.where(_wanted))
                _buildActRow(s.phase, g.name, a, colour, from, to),
          ],
        ),
      );
    }

    final gs = _summarise([for (final s in g.subs) ...s.phase.activities], _day);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Bt.card,
        borderRadius: BorderRadius.circular(Bt.rCard),
        border: Border.all(color: Bt.line),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(width: 10, height: 10, decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(3))),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(g.name, style: BtText.subhead(context, weight: FontWeight.w700, color: Bt.ink)),
                    ),
                    Text(_fmtPct(gs.actual), style: BtText.num(BtText.caption(context, color: Bt.ink2, weight: FontWeight.w600))),
                  ],
                ),
                const SizedBox(height: 6),
                _GanttBar(start: gs.start, end: gs.end, percent: gs.actual, colour: colour, from: from, to: to, day: _day, height: 5),
              ],
            ),
          ),
          const Divider(height: 1, color: Bt.line),
          for (final s in visibleSubs) ...[
            Builder(builder: (_) {
              final sum = _summarise(s.phase.activities, _day);
              final open = _openSubs.contains(s.phase.id) || _filter != 'all';
              return Column(
                children: [
                  _PhaseBarRow(
                    colour: colour,
                    title: s.label,
                    meta: sum.late > 0 ? '${sum.late} late' : '${sum.done}/${sum.count}',
                    metaColor: sum.late > 0 ? Bt.red : Bt.ink2,
                    open: open,
                    summary: sum,
                    from: from,
                    to: to,
                    day: _day,
                    bold: false,
                    onToggle: _filter == 'all'
                        ? () => setState(() {
                              if (!_openSubs.add(s.phase.id)) _openSubs.remove(s.phase.id);
                            })
                        : null,
                  ),
                  if (open)
                    for (final a in s.phase.activities.where(_wanted))
                      _buildActRow(s.phase, '${g.name} — ${s.label}', a, colour, from, to),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildActRow(ProjectPhase phase, String phaseLabel, ProjectActivity a, Color colour, int from, int to) {
    final st = _statusOf(a, _day);
    final p = _percentOf(a);
    final photos = _activityPhotos(a);
    final hasDetails = a.completed || photos.isNotEmpty || (a.notes ?? '').trim().isNotEmpty;
    final (label, stColor) = switch (st) {
      _ActState.done => ('Done', Bt.green),
      _ActState.late => ('Late', Bt.red),
      _ActState.active => ('In progress ${p > 0 && p < 100 ? '${p.round()}%' : ''}', Bt.ink),
      _ActState.upcoming => ('Upcoming', Bt.ink3),
      _ActState.undated => ('No dates', Bt.amber),
    };
    final s = _dayNum(a.plannedStart);
    final e = _dayNum(a.plannedEnd);

    return Container(
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Bt.line))),
      padding: const EdgeInsets.fromLTRB(26, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => (widget.canEdit || widget.canUpdateProgress)
                      ? _openEditor(phase, phaseLabel, a)
                      : _openView(phase, phaseLabel, a),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.name, style: BtText.body(context, weight: FontWeight.w500).copyWith(fontSize: 14)),
                      const SizedBox(height: 2),
                      Text('$label · ${_fmtRange(s, e)}', style: BtText.caption(context, color: stColor, weight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
              if (hasDetails)
                IconButton(
                  tooltip: photos.isNotEmpty ? 'View (${photos.length} photos)' : 'View details',
                  onPressed: () => _openView(phase, phaseLabel, a),
                  visualDensity: VisualDensity.compact,
                  icon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.visibility_outlined, size: 18, color: Bt.ink2),
                      if (photos.isNotEmpty) ...[
                        const SizedBox(width: 2),
                        Text('${photos.length}', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Bt.ink2)),
                      ],
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GestureDetector(
            onTap: (s != null && e != null)
                ? () => _openView(phase, phaseLabel, a)
                : () => _openEditor(phase, phaseLabel, a),
            child: _GanttBar(start: s, end: e, percent: p, colour: colour, from: from, to: to, day: _day, height: 10),
          ),
        ],
      ),
    );
  }
}

class _PhaseBarRow extends StatelessWidget {
  const _PhaseBarRow({
    required this.colour,
    required this.title,
    required this.meta,
    required this.metaColor,
    required this.open,
    required this.summary,
    required this.from,
    required this.to,
    required this.day,
    required this.bold,
    required this.onToggle,
  });

  final Color colour;
  final String title;
  final String meta;
  final Color metaColor;
  final bool open;
  final _Summary summary;
  final int from;
  final int to;
  final int day;
  final bool bold;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (bold) ...[
                  Container(width: 10, height: 10, decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(3))),
                  const SizedBox(width: 8),
                ],
                Icon(open ? Icons.remove_rounded : Icons.add_rounded, size: 18, color: Bt.ink3),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    style: BtText.subhead(context, weight: bold ? FontWeight.w700 : FontWeight.w600, color: Bt.ink),
                  ),
                ),
                Text(meta, style: BtText.caption(context, color: metaColor, weight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 6),
            _GanttBar(start: summary.start, end: summary.end, percent: summary.actual, colour: colour, from: from, to: to, day: day, height: 12),
            const SizedBox(height: 3),
            Text(_fmtRange(summary.start, summary.end), style: BtText.caption(context, color: Bt.ink3).copyWith(fontSize: 11.5)),
          ],
        ),
      ),
    );
  }
}

class _GanttBar extends StatelessWidget {
  const _GanttBar({
    required this.start,
    required this.end,
    required this.percent,
    required this.colour,
    required this.from,
    required this.to,
    required this.day,
    required this.height,
  });

  final int? start;
  final int? end;
  final double percent;
  final Color colour;
  final int from;
  final int to;
  final int day;
  final double height;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, c) {
        final w = c.maxWidth;
        final span = (to - from).clamp(1, 99999);
        final lineX = ((day - from) / span) * w;
        return SizedBox(
          height: height + 4,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.centerLeft,
            children: [
              Container(
                height: height,
                width: w,
                decoration: BoxDecoration(color: Bt.fill, borderRadius: BorderRadius.circular(4)),
              ),
              if (start != null && end != null) ...[
                Positioned(
                  left: (((start! - from) / span) * w).clamp(0.0, w - 4),
                  width: ((((end! + 1 - start!) / span) * w).clamp(4.0, w)),
                  child: Container(
                    height: height,
                    decoration: BoxDecoration(
                      color: colour.withValues(alpha: 0.28),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: (percent / 100.0).clamp(0.0, 1.0),
                      child: Container(
                        height: height,
                        decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                  ),
                ),
              ],
              if (day >= from && day <= to)
                Positioned(
                  left: lineX.clamp(0.0, w - 2),
                  top: 0,
                  bottom: 0,
                  child: Container(width: 2, color: Bt.red),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value, this.valueColor});
  final String label;
  final String value;
  final Color? valueColor;
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: BtText.caption(context, color: Bt.ink3).copyWith(fontSize: 11.5)),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: BtText.num(BtText.subhead(context, weight: FontWeight.w700, color: valueColor ?? Bt.ink).copyWith(fontSize: 13.5)),
        ),
      ],
    );
  }
}

class _GroupMeter extends StatelessWidget {
  const _GroupMeter({required this.name, required this.summary, required this.colour});
  final String name;
  final _Summary summary;
  final Color colour;
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: BtText.caption(context, color: Bt.ink, weight: FontWeight.w600))),
            Text('${_fmtPct(summary.actual)} / plan ${_fmtPct(summary.planned)}', style: BtText.caption(context, color: Bt.ink3).copyWith(fontSize: 11.5)),
          ],
        ),
        const SizedBox(height: 4),
        LayoutBuilder(builder: (_, c) {
          final w = c.maxWidth;
          final planX = ((summary.planned / 100.0).clamp(0.0, 1.0)) * w;
          return SizedBox(
            height: 12,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(height: 8, width: w, decoration: BoxDecoration(color: Bt.fill, borderRadius: BorderRadius.circular(4))),
                Container(
                  height: 8,
                  width: ((summary.actual / 100.0).clamp(0.0, 1.0)) * w,
                  decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(4)),
                ),
                Positioned(left: planX.clamp(0.0, w - 2), top: 0, bottom: 0, child: Container(width: 2, color: Bt.ink)),
              ],
            ),
          );
        }),
      ],
    );
  }
}

class _TimelineEditSheet extends StatefulWidget {
  const _TimelineEditSheet({
    required this.projectId,
    required this.phaseId,
    required this.phaseLabel,
    required this.activity,
    required this.canEditDates,
    required this.canUpdateProgress,
  });

  final String projectId;
  final String phaseId;
  final String phaseLabel;
  final ProjectActivity activity;
  final bool canEditDates;
  final bool canUpdateProgress;

  @override
  State<_TimelineEditSheet> createState() => _TimelineEditSheetState();
}

class _TimelineEditSheetState extends State<_TimelineEditSheet> {
  late String _start;
  late String _end;
  late int _percent;
  late final TextEditingController _notesCtrl;
  late List<String> _photos;
  bool _saving = false;
  bool _picking = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start = widget.activity.plannedStart ?? '';
    _end = widget.activity.plannedEnd ?? '';
    _percent = _percentOf(widget.activity).round();
    _notesCtrl = TextEditingController(text: widget.activity.notes ?? '');
    _photos = _activityPhotos(widget.activity);
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool isStart) async {
    final base = _parseIsoDay(isStart ? _start : _end) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(base.year, base.month, base.day),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _start = _isoDate(picked);
      } else {
        _end = _isoDate(picked);
      }
      _error = null;
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_photos.length >= _kMaxPhotos) {
      setState(() => _error = 'Maximum $_kMaxPhotos photos per activity.');
      return;
    }
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1200,
        imageQuality: 75,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final dataUrl = 'data:image/jpeg;base64,${base64Encode(bytes)}';
      if (mounted) {
        setState(() => _photos = [..._photos, dataUrl].take(_kMaxPhotos).toList());
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not attach photo.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    if (widget.canEditDates) {
      if (_start.isNotEmpty != _end.isNotEmpty) {
        setState(() => _error = 'Fill in both start and finish dates.');
        return;
      }
      final sd = _dayNum(_start);
      final ed = _dayNum(_end);
      if (sd != null && ed != null && ed < sd) {
        setState(() => _error = 'Finish date is before start date.');
        return;
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final provider = context.read<ProjectProvider>();
    final ok = await provider.updateTimelineActivity(
      widget.projectId,
      widget.phaseId,
      widget.activity.id,
      plannedStart: _start,
      plannedEnd: _end,
      percent: _percent,
      notes: _notesCtrl.text,
      photos: _photos,
      updateDates: widget.canEditDates,
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = provider.lastSaveError ?? 'Could not save.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = _dayNum(_start);
    final e = _dayNum(_end);
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 10,
        bottom: MediaQuery.of(context).viewInsets.bottom + MediaQuery.of(context).padding.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 5,
                decoration: BoxDecoration(color: Bt.ink.withValues(alpha: .14), borderRadius: BorderRadius.circular(3)),
              ),
            ),
            const SizedBox(height: 14),
            Text(widget.phaseLabel.toUpperCase(), style: BtText.mono(context, size: 11)),
            const SizedBox(height: 4),
            Text(widget.activity.name, style: BtText.d3(context)),
            const SizedBox(height: 14),
            if (widget.canEditDates) ...[
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickDate(true),
                      icon: const Icon(Icons.event_outlined, size: 16),
                      label: Text(s == null ? 'Start date' : _fmtShortDay(s, withYear: true)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickDate(false),
                      icon: const Icon(Icons.event_available_outlined, size: 16),
                      label: Text(e == null ? 'Finish date' : _fmtShortDay(e, withYear: true)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            Text('PROGRESS', style: BtText.mono(context, size: 11)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final n in [0, 25, 50, 75, 100])
                  ChoiceChip(
                    label: Text(n == 100 ? 'Done' : '$n%'),
                    selected: _percent == n,
                    selectedColor: Bt.ink,
                    labelStyle: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: _percent == n ? Colors.white : Bt.ink,
                    ),
                    onSelected: (_) => setState(() => _percent = n),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            BtField(
              label: 'Notes & remarks',
              optional: true,
              child: TextField(
                controller: _notesCtrl,
                maxLines: 3,
                decoration: const InputDecoration(hintText: 'Work notes or inspection remarks...'),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: (_picking || _photos.length >= _kMaxPhotos) ? null : () => _pickPhoto(ImageSource.camera),
                  icon: const Icon(Icons.camera_alt_outlined, size: 16),
                  label: const Text('Take photo'),
                ),
                OutlinedButton.icon(
                  onPressed: (_picking || _photos.length >= _kMaxPhotos) ? null : () => _pickPhoto(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined, size: 16),
                  label: const Text('Gallery'),
                ),
                Text('${_photos.length}/$_kMaxPhotos', style: BtText.caption(context)),
              ],
            ),
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < _photos.length; i++)
                    Stack(
                      children: [
                        GestureDetector(
                          onTap: () => _openLightbox(context, _photos[i]),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(width: 64, height: 64, child: _photoImage(_photos[i])),
                          ),
                        ),
                        Positioned(
                          top: 2,
                          right: 2,
                          child: GestureDetector(
                            onTap: () => setState(() => _photos.removeAt(i)),
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: const BoxDecoration(color: Colors.black87, shape: BoxShape.circle),
                              child: const Icon(Icons.close, size: 12, color: Colors.white),
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: BtText.caption(context, color: Bt.red, weight: FontWeight.w600)),
            ],
            const SizedBox(height: 18),
            BtButton(
              label: 'Save update',
              loading: _saving,
              onPressed: (_saving || _picking) ? null : _save,
            ),
          ],
        ),
      ),
    );
  }
}

class _TimelineViewSheet extends StatelessWidget {
  const _TimelineViewSheet({
    required this.phaseLabel,
    required this.activity,
    required this.day,
    required this.canUpdate,
    required this.onEdit,
  });

  final String phaseLabel;
  final ProjectActivity activity;
  final int day;
  final bool canUpdate;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final photos = _activityPhotos(activity);
    final st = _statusOf(activity, day);
    final p = _percentOf(activity).round();
    final s = _dayNum(activity.plannedStart);
    final e = _dayNum(activity.plannedEnd);
    final stText = switch (st) {
      _ActState.done => ('Done', Bt.green),
      _ActState.late => ('Late', Bt.red),
      _ActState.active => ('In progress', Bt.ink),
      _ActState.upcoming => ('Upcoming', Bt.ink3),
      _ActState.undated => ('No dates', Bt.amber),
    };
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 10,
        bottom: MediaQuery.of(context).padding.bottom + 20,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 5,
                decoration: BoxDecoration(color: Bt.ink.withValues(alpha: .14), borderRadius: BorderRadius.circular(3)),
              ),
            ),
            const SizedBox(height: 14),
            Text(phaseLabel.toUpperCase(), style: BtText.mono(context, size: 11)),
            const SizedBox(height: 4),
            Text(activity.name, style: BtText.d3(context)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Text('${stText.$1} ($p%)', style: BtText.caption(context, color: stText.$2, weight: FontWeight.w700)),
                Text('· ${_fmtRange(s, e)}', style: BtText.caption(context, color: Bt.ink2)),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Bt.fill, borderRadius: BorderRadius.circular(Bt.rTile)),
              child: Text(
                'Budget ${formatCurrency(_budgetOf(activity))} (Mat ${formatCurrency(activity.budgetMaterial ?? 0)} · Lab ${formatCurrency(activity.budgetLabour ?? 0)} · Eq ${formatCurrency(activity.budgetEquipment ?? 0)})',
                style: BtText.caption(context, color: Bt.ink2),
              ),
            ),
            const SizedBox(height: 14),
            Text('NOTES & REMARKS', style: BtText.mono(context, size: 11)),
            const SizedBox(height: 6),
            Text(
              (activity.notes ?? '').trim().isNotEmpty ? activity.notes!.trim() : 'No notes added yet.',
              style: BtText.body(context, color: (activity.notes ?? '').trim().isNotEmpty ? Bt.ink : Bt.ink3).copyWith(fontSize: 14),
            ),
            const SizedBox(height: 14),
            Text('PROGRESS PHOTOS (${photos.length})', style: BtText.mono(context, size: 11)),
            const SizedBox(height: 8),
            if (photos.isEmpty)
              Text('No photos uploaded yet.', style: BtText.caption(context, color: Bt.ink3))
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final url in photos)
                    GestureDetector(
                      onTap: () => _openLightbox(context, url),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SizedBox(width: 92, height: 92, child: _photoImage(url)),
                      ),
                    ),
                ],
              ),
            if (canUpdate) ...[
              const SizedBox(height: 18),
              BtButton(label: 'Update / Add photo', onPressed: onEdit),
            ],
          ],
        ),
      ),
    );
  }
}
