import 'package:buildtrack_mobile/design/design.dart';
import 'package:buildtrack_mobile/common/themes/app_colors.dart';
import 'package:buildtrack_mobile/common/themes/app_theme.dart';
import 'package:buildtrack_mobile/common/widgets/app_widgets.dart';
import 'package:buildtrack_mobile/controller/project_provider.dart';
import 'package:buildtrack_mobile/models/project_model.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:buildtrack_mobile/common/utils/currency_formatter.dart';
import 'package:buildtrack_mobile/common/utils/phase_display_helper.dart';
import 'package:buildtrack_mobile/common/utils/phase_allocation_helper.dart';
import 'package:buildtrack_mobile/services/api_service.dart';
import 'package:buildtrack_mobile/screen/reports/save_helper_stub.dart'
    if (dart.library.html) 'package:buildtrack_mobile/screen/reports/save_helper_web.dart'
    if (dart.library.io) 'package:buildtrack_mobile/screen/reports/save_helper_mobile.dart';
class ProjectReportScreen extends StatelessWidget {
  const ProjectReportScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ProjectProvider>();
    final project = provider.selectedProject;
    if (provider.isLoading) {
      return const Scaffold(
        backgroundColor: Bt.ground,
        body: BtPageLoader(label: 'Loading projectâ€¦'),
      );
    }
    if (project == null) {
      return Scaffold(
        backgroundColor: Bt.ground,
        appBar: BtNavBar(title: 'Project Activity', onBack: () => Navigator.maybePop(context)),
        body: const BtEmpty(
          icon: Icons.folder_open_outlined,
          title: 'No project selected.',
          message: 'Go back and select a project.',
        ),
      );
    }
    final all = provider.entriesForProject(project.id);
    final labour = all.where((e) => e.type == EntryType.labour).toList();
    final materials = all.where((e) => e.type == EntryType.material).toList();
    final equipment = all.where((e) => e.type == EntryType.equipment).toList();
    final recent = ([
      ...all,
    ]..sort((a, b) => b.date.compareTo(a.date))).take(8).toList();
    return Scaffold(
      backgroundColor: Bt.ground,
      appBar: BtNavBar(title: 'Project Activity', subtitle: project.name, onBack: () => Navigator.maybePop(context)),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                key: const PageStorageKey('project_report_scroll_key'),
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    BtReveal(child: _SummaryCard(project: project)),
                    const SizedBox(height: 14),
                    const BtSectionHeader(title: 'Financial Snapshot'),
                    _FinancialSnapshot(project: project),
                    const SizedBox(height: 12),
                    _ExportArchiveButton(project: project),
                    if ((project.selectedPhases ?? const []).isNotEmpty) ...[
                      const SizedBox(height: 14),
                      _PhaseActivityReportSection(project: project, entries: all),
                    ],
                    const SizedBox(height: 14),
                    BtSectionHeader(
                      title: 'Labour',
                      action: labour.isEmpty ? null : 'All',
                      onAction: () => Navigator.pushNamed(context, '/logs'),
                    ),
                    _EntrySection(
                      entries: labour,
                      type: EntryType.labour,
                      emptyMsg: 'No labour entries logged yet.',
                    ),
                    const SizedBox(height: 14),
                    BtSectionHeader(
                      title: 'Materials',
                      action: materials.isEmpty ? null : 'All',
                      onAction: () => Navigator.pushNamed(context, '/logs'),
                    ),
                    _EntrySection(
                      entries: materials,
                      type: EntryType.material,
                      emptyMsg: 'No material entries logged yet.',
                    ),
                    const SizedBox(height: 14),
                    BtSectionHeader(
                      title: 'Equipment',
                      action: equipment.isEmpty ? null : 'All',
                      onAction: () => Navigator.pushNamed(context, '/logs'),
                    ),
                    _EntrySection(
                      entries: equipment,
                      type: EntryType.equipment,
                      emptyMsg: 'No equipment entries logged yet.',
                    ),
                    const SizedBox(height: 14),
                    BtSectionHeader(
                      title: 'Recent Activity',
                      action: recent.isEmpty ? null : 'View All',
                      onAction: () => Navigator.pushNamed(context, '/logs'),
                    ),
                    _ActivityTimeline(entries: recent),
                    const SizedBox(height: 20),
                    BtButton(
                      label: 'Update Progress',
                      icon: Icons.trending_up,
                      onPressed: () =>
                          Navigator.pushNamed(context, '/update-progress'),
                    ),
                    const SizedBox(height: 12),
                    BtButton(
                      label: 'View Full Logs',
                      icon: Icons.receipt_long_outlined,
                      variant: BtButtonVariant.secondary,
                      onPressed: () => Navigator.pushNamed(context, '/logs'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.project});
  final ProjectModel project;
  static const _stageMeta = <ProjectStage, (Color, Color)>{
    ProjectStage.preConstruction: (Color(0xFFEEF1F5), Color(0xFF3949AB)),
    ProjectStage.sitePreparation: (Color(0xFFFCE4EC), Color(0xFFC62828)),
    ProjectStage.foundationPlinthWork: (Color(0xFFE8F1FC), Color(0xFF4455CC)),
    ProjectStage.floorConstruction: (Color(0xFFE3F2FD), Color(0xFF1565C0)),
    ProjectStage.finishingWork: (Color(0xFFE7F6EE), Color(0xFF067647)),
    ProjectStage.externalWorks: (Color(0xFFF3E8FF), Color(0xFF9B59B6)),
    ProjectStage.materialMaster: (Color(0xFFFEF3E7), Color(0xFFB54708)),
    ProjectStage.labourMaster: (Color(0xFFE0F7FA), Color(0xFF00838F)),
    ProjectStage.equipmentMaster: (Color(0xFFF9FBE7), Color(0xFF827717)),
  };
  @override
  Widget build(BuildContext context) {
    final (stageBg, stageFg) = _stageMeta[project.stage]!;
    final pct = project.progress;
    final barColor = pct >= 0.9
        ? Bt.redBright
        : pct >= 0.6
        ? Bt.amberBright
        : context.bt.accent;
    return BtCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  project.name,
                  style: AppTheme.heading2.copyWith(
                    fontSize: 17,
                    color: Bt.ink,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: stageBg,
                  borderRadius: BorderRadius.circular(Bt.rCard),
                ),
                child: Text(
                  project.stage.label,
                  style: TextStyle(
                    color: stageFg,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: 13,
                color: Bt.ink3,
              ),
              const SizedBox(width: 4),
              Text(
                project.location,
                style: AppTheme.caption.copyWith(fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              const Icon(
                Icons.calendar_today_outlined,
                size: 13,
                color: Bt.ink3,
              ),
              const SizedBox(width: 4),
              Text(
                'Started ${_fmtDate(project.startDate)}',
                style: AppTheme.caption.copyWith(fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Overall Progress',
                style: AppTheme.label.copyWith(
                  color: Bt.ink3,
                  letterSpacing: 0.3,
                ),
              ),
              Text(
                '${(pct * 100).toStringAsFixed(1)}%',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: barColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 9,
              backgroundColor: const Color(0xFFEEF1F5),
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
        ],
      ),
    );
  }
  String _fmtDate(DateTime d) {
    const m = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }
}

class _ExportArchiveButton extends StatefulWidget {
  const _ExportArchiveButton({required this.project});
  final ProjectModel project;
  @override
  State<_ExportArchiveButton> createState() => _ExportArchiveButtonState();
}

class _ExportArchiveButtonState extends State<_ExportArchiveButton> {
  bool _busy = false;

  Future<void> _download({bool zip = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await ApiService.downloadProjectArchive(widget.project.id, zip: zip);
      final safe = widget.project.name
          .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final filename = '${safe.isEmpty ? 'Project' : safe}_${zip ? 'Full_Backup.zip' : 'Complete_Archive.xlsx'}';
      await saveAndShareBytes(
        bytes: bytes,
        filename: filename,
        mimeType: zip ? 'application/zip' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        shareText: 'Project archive for ${widget.project.name}',
      );
    } catch (e) {
      if (mounted) {
        btToast(context, e.toString().replaceFirst('Exception: ', ''), error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      BtButton(
        label: 'Download Full Excel (.xlsx)',
        icon: Icons.table_view_outlined,
        variant: BtButtonVariant.secondary,
        loading: _busy,
        onPressed: _busy ? null : _download,
      ),
      const SizedBox(height: 8),
      BtButton(
        label: 'Download Full Backup (.zip: Excel + Photos + JSON)',
        variant: BtButtonVariant.secondary,
        loading: _busy,
        onPressed: _busy ? null : () => _download(zip: true),
      ),
    ]);
  }
}

class _PhaseActivityReportSection extends StatefulWidget {
  const _PhaseActivityReportSection({required this.project, required this.entries});
  final ProjectModel project;
  final List<EntryModel> entries;
  @override
  State<_PhaseActivityReportSection> createState() => _PhaseActivityReportSectionState();
}

class _PhaseActivityReportSectionState extends State<_PhaseActivityReportSection> {
  final Set<String> _openIds = {};

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  int? _dayNum(String? raw) {
    if (raw == null) return null;
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(raw.trim());
    if (m == null) return null;
    final y = int.tryParse(m.group(1)!);
    final mo = int.tryParse(m.group(2)!);
    final d = int.tryParse(m.group(3)!);
    if (y == null || mo == null || d == null) return null;
    return DateTime.utc(y, mo, d).millisecondsSinceEpoch ~/ 86400000;
  }

  String _fmtDay(int n) {
    final dt = DateTime.fromMillisecondsSinceEpoch(n * 86400000, isUtc: true);
    return '${dt.day} ${_months[dt.month - 1]}';
  }

  String _fmtRange(int? s, int? e) {
    if (s == null || e == null) return 'No dates';
    return s == e ? _fmtDay(s) : '${_fmtDay(s)} to ${_fmtDay(e)}';
  }

  double _actBudget(ProjectActivity a) =>
      (a.budgetMaterial ?? 0.0) + (a.budgetLabour ?? 0.0) + (a.budgetEquipment ?? 0.0);

  double _actPct(ProjectActivity a) {
    if (a.completed) return 100.0;
    final p = a.percent ?? 0.0;
    return p >= 100 ? 0.0 : p.clamp(0.0, 100.0);
  }

  (String, Color) _actStatus(ProjectActivity a, int today) {
    if (a.completed) return ('Done', Bt.green);
    final s = _dayNum(a.plannedStart);
    final e = _dayNum(a.plannedEnd);
    if (s == null || e == null) return ('No dates', Bt.amber);
    if (today > e || (today > s && _actPct(a) == 0)) return ('Late', Bt.red);
    if (_actPct(a) > 0 || today >= s) return ('In progress', Bt.ink);
    return ('Upcoming', Bt.ink3);
  }

  String _qtyUnit(ProjectActivity a) {
    final q = a.qty ?? 0.0;
    final u = (a.unit ?? '').trim();
    if (q <= 0 && u.isEmpty) return '';
    if (q <= 0) return u;
    final qStr = q == q.truncateToDouble() ? q.toInt().toString() : q.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
    return u.isNotEmpty ? '$qStr $u' : qStr;
  }

  int _photoCount(ProjectActivity a) {
    final set = <String>{};
    if (a.photos != null) {
      for (final u in a.photos!) {
        if (u.trim().isNotEmpty) set.add(u.trim());
      }
    }
    if ((a.photo ?? '').trim().isNotEmpty) set.add(a.photo!.trim());
    return set.length;
  }

  @override
  Widget build(BuildContext context) {
    final phases = widget.project.selectedPhases ?? const <ProjectPhase>[];
    if (phases.isEmpty) return const SizedBox.shrink();

    final now = DateTime.now();
    final today = DateTime.utc(now.year, now.month, now.day).millisecondsSinceEpoch ~/ 86400000;
    final allOpen = phases.every((p) => _openIds.contains(p.id));

    final spentByAct = <String, double>{};
    var assignedTotal = 0.0;
    var projectTotal = 0.0;
    for (final e in widget.entries) {
      projectTotal += e.amount;
    }
    for (final ph in phases) {
      for (final a in ph.activities) {
        final s = widget.entries.fold(
          0.0,
          (sum, e) => sum + activitySpendShare(e, activityId: a.id, activityName: a.name),
        );
        spentByAct[a.id] = s;
        assignedTotal += s;
      }
    }
    final unassigned = (projectTotal - assignedTotal) > 0.5 ? (projectTotal - assignedTotal) : 0.0;

    // Group consecutive/matching Main - Sub phases (stripping Roman prefixes)
    final groups = <({String key, String name, List<({ProjectPhase phase, String sub})> subs})>[];
    for (final ph in phases) {
      final cleaned = stripRomanPrefix(ph.phaseName);
      final cut = cleaned.indexOf(' - ');
      final main = cut > 0 ? cleaned.substring(0, cut).trim() : cleaned;
      final sub = cut > 0 ? cleaned.substring(cut + 3).trim() : cleaned;
      final key = main.toLowerCase();
      final idx = groups.indexWhere((g) => g.key == key);
      if (idx >= 0) {
        groups[idx].subs.add((phase: ph, sub: sub));
      } else {
        groups.add((key: key, name: main, subs: [(phase: ph, sub: sub)]));
      }
    }

    ({int? start, int? end, double bud, double spent, int done, int count, double pct}) roll(List<ProjectActivity> acts) {
      int? s, e;
      double bud = 0, spent = 0, valDone = 0;
      int done = 0;
      for (final a in acts) {
        final asd = _dayNum(a.plannedStart);
        final aed = _dayNum(a.plannedEnd);
        if (asd != null && (s == null || asd < s)) s = asd;
        if (aed != null && (e == null || aed > e)) e = aed;
        final b = _actBudget(a);
        bud += b;
        spent += spentByAct[a.id] ?? 0.0;
        valDone += (b * _actPct(a)) / 100.0;
        if (a.completed) done++;
      }
      return (start: s, end: e, bud: bud, spent: spent, done: done, count: acts.length, pct: bud > 0 ? (valDone / bud) * 100.0 : 0.0);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BtSectionHeader(
          title: 'Phase & Activity Report',
          action: allOpen ? 'Collapse all' : 'Expand all',
          onAction: () => setState(() {
            if (allOpen) {
              _openIds.clear();
            } else {
              _openIds.addAll(phases.map((p) => p.id));
            }
          }),
        ),
        for (final g in groups) ...[
          Builder(builder: (_) {
            final gActs = [for (final s in g.subs) ...s.phase.activities];
            final gr = roll(gActs);
            final gVar = gr.bud - gr.spent;
            final isStandalone = g.subs.length == 1 && g.subs.first.sub.trim().toLowerCase() == g.name.trim().toLowerCase();
            final standalonePhase = isStandalone ? g.subs.first.phase : null;
            final standaloneOpen = standalonePhase != null && _openIds.contains(standalonePhase.id);

            Widget actTile(ProjectActivity a, double indent) {
              final bud = _actBudget(a);
              final sp = spentByAct[a.id] ?? 0.0;
              final vr = bud - sp;
              final (stLbl, stCol) = _actStatus(a, today);
              final p = _actPct(a).round();
              final qStr = _qtyUnit(a);
              final pCount = _photoCount(a);
              final notes = (a.notes ?? '').trim();
              return Container(
                padding: EdgeInsets.fromLTRB(indent, 10, 12, 10),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: Bt.line))),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(a.name, style: BtText.body(context, weight: FontWeight.w500).copyWith(fontSize: 13.5)),
                        ),
                        const SizedBox(width: 8),
                        Text('$stLbl Â· $p%', style: BtText.caption(context, color: stCol, weight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        Text('Plan: ${_fmtRange(_dayNum(a.plannedStart), _dayNum(a.plannedEnd))}', style: BtText.caption(context, color: Bt.ink3).copyWith(fontSize: 11.5)),
                        if ((a.actualStart ?? '').trim().isNotEmpty || (a.actualEnd ?? '').trim().isNotEmpty)
                          Builder(builder: (_) {
                            final asd = _dayNum(a.actualStart) ?? _dayNum(a.plannedStart) ?? _dayNum(a.actualEnd);
                            final aed = _dayNum(a.actualEnd) ?? asd;
                            final pe = _dayNum(a.plannedEnd);
                            final diff = (pe != null && _dayNum(a.actualEnd) != null) ? (_dayNum(a.actualEnd)! - pe) : null;
                            final tag = diff == null ? '' : (diff > 0 ? ' (+${diff}d late)' : (diff < 0 ? ' (${diff.abs()}d early)' : ' (On time)'));
                            return Text(
                              'Actual: ${_fmtRange(asd, aed)}$tag',
                              style: BtText.caption(
                                context,
                                color: (diff != null && diff > 0) ? const Color(0xFFBE2A30) : const Color(0xFF1E293B),
                                weight: FontWeight.w600,
                              ).copyWith(fontSize: 11.5),
                            );
                          }),
                        if (qStr.isNotEmpty) Text(qStr, style: BtText.caption(context, color: Bt.ink2, weight: FontWeight.w600).copyWith(fontSize: 11.5)),
                        if (pCount > 0) Text('$pCount photo${pCount == 1 ? '' : 's'}', style: BtText.caption(context, color: Bt.ink2).copyWith(fontSize: 11.5)),
                      ],
                    ),
                    if ((a.delayReason ?? '').trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Reason: ${a.delayReason!.trim()}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: BtText.caption(context, color: const Color(0xFFBE2A30)).copyWith(fontSize: 11.5),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(child: Text('Bud ${formatCurrency(bud)}', style: BtText.caption(context, color: Bt.ink2).copyWith(fontSize: 11.5))),
                        Expanded(child: Text('Spent ${formatCurrency(sp)}', style: BtText.caption(context, color: Bt.ink2).copyWith(fontSize: 11.5))),
                        Expanded(
                          child: Text(
                            'Var ${formatCurrency(vr)}',
                            textAlign: TextAlign.end,
                            style: BtText.caption(context, color: vr < 0 ? Bt.red : (vr > 0 ? Bt.green : Bt.ink3), weight: FontWeight.w600).copyWith(fontSize: 11.5),
                          ),
                        ),
                      ],
                    ),
                    if (notes.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(notes, maxLines: 2, overflow: TextOverflow.ellipsis, style: BtText.caption(context, color: Bt.ink3).copyWith(fontSize: 11.5)),
                    ],
                  ],
                ),
              );
            }

            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: Bt.card,
                borderRadius: BorderRadius.circular(Bt.rCard),
                border: Border.all(color: Bt.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InkWell(
                    onTap: isStandalone
                        ? () => setState(() {
                              if (!_openIds.add(standalonePhase!.id)) _openIds.remove(standalonePhase.id);
                            })
                        : null,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Bt.fill,
                        borderRadius: BorderRadius.vertical(
                          top: const Radius.circular(Bt.rCard),
                          bottom: isStandalone && !standaloneOpen ? const Radius.circular(Bt.rCard) : Radius.zero,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (isStandalone) ...[
                                Icon(standaloneOpen ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded, size: 18, color: Bt.ink),
                                const SizedBox(width: 4),
                              ],
                              Expanded(
                                child: Text(
                                  isStandalone ? g.name : '${g.name} (${g.subs.length})',
                                  style: BtText.subhead(context, weight: FontWeight.w700, color: Bt.ink),
                                ),
                              ),
                              Text('${gr.done}/${gr.count} Â· ${gr.pct.round()}%', style: BtText.caption(context, color: Bt.ink2, weight: FontWeight.w700)),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(_fmtRange(gr.start, gr.end), style: BtText.caption(context, color: Bt.ink3).copyWith(fontSize: 11.5)),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Expanded(child: Text('Bud ${formatCurrency(gr.bud)}', style: BtText.caption(context, color: Bt.ink2, weight: FontWeight.w600).copyWith(fontSize: 11.5))),
                              Expanded(child: Text('Spent ${formatCurrency(gr.spent)}', style: BtText.caption(context, color: Bt.ink2, weight: FontWeight.w600).copyWith(fontSize: 11.5))),
                              Expanded(
                                child: Text(
                                  'Var ${formatCurrency(gVar)}',
                                  textAlign: TextAlign.end,
                                  style: BtText.caption(context, color: gVar < 0 ? Bt.red : Bt.green, weight: FontWeight.w700).copyWith(fontSize: 11.5),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (isStandalone && standaloneOpen)
                    for (final a in standalonePhase.activities) actTile(a, 18)
                  else if (!isStandalone)
                    for (final s in g.subs) ...[
                      Builder(builder: (_) {
                        final sr = roll(s.phase.activities);
                        final sVar = sr.bud - sr.spent;
                        final isOpen = _openIds.contains(s.phase.id);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            InkWell(
                              onTap: () => setState(() {
                                if (!_openIds.add(s.phase.id)) _openIds.remove(s.phase.id);
                              }),
                              child: Container(
                                padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
                                decoration: const BoxDecoration(
                                  color: Bt.ground,
                                  border: Border(top: BorderSide(color: Bt.line)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(isOpen ? Icons.keyboard_arrow_down_rounded : Icons.keyboard_arrow_right_rounded, size: 17, color: Bt.ink2),
                                        const SizedBox(width: 4),
                                        Expanded(child: Text(s.sub, style: BtText.subhead(context, weight: FontWeight.w600, color: Bt.ink).copyWith(fontSize: 13.5))),
                                        Text('${sr.done}/${sr.count} Â· ${sr.pct.round()}%', style: BtText.caption(context, color: Bt.ink2, weight: FontWeight.w600)),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      children: [
                                        Expanded(child: Text('Bud ${formatCurrency(sr.bud)}', style: BtText.caption(context, color: Bt.ink3).copyWith(fontSize: 11.5))),
                                        Expanded(child: Text('Spent ${formatCurrency(sr.spent)}', style: BtText.caption(context, color: Bt.ink3).copyWith(fontSize: 11.5))),
                                        Expanded(
                                          child: Text(
                                            'Var ${formatCurrency(sVar)}',
                                            textAlign: TextAlign.end,
                                            style: BtText.caption(context, color: sVar < 0 ? Bt.red : Bt.green, weight: FontWeight.w600).copyWith(fontSize: 11.5),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (isOpen)
                              for (final a in s.phase.activities) actTile(a, 28),
                          ],
                        );
                      }),
                    ],
                ],
              ),
            );
          }),
        ],
        if (unassigned > 0)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Bt.ground,
              borderRadius: BorderRadius.circular(Bt.rTile),
              border: Border.all(color: Bt.line),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Unassigned / General entries', style: TextStyle(fontSize: 13, fontStyle: FontStyle.italic, color: Bt.ink2)),
                ),
                Text(formatCurrency(unassigned), style: BtText.caption(context, color: Bt.ink, weight: FontWeight.w700)),
              ],
            ),
          ),
      ],
    );
  }
}
class _FinancialSnapshot extends StatelessWidget {
  const _FinancialSnapshot({required this.project});
  final ProjectModel project;
  @override
  Widget build(BuildContext context) {
    final provider = context.read<ProjectProvider>();
    final paidTotal = provider.totalSpentForProject(project.id);
    final budget = project.totalBudget;
    final remaining = budget - paidTotal;
    final u = budget > 0 ? paidTotal / budget : 0.0;
    final statusColor = u >= 0.9
        ? Bt.redBright
        : u >= 0.6
        ? Bt.amberBright
        : Bt.greenBright;
    return Row(
      children: [
        _StatChip(
          label: 'Budget',
          value: project.formattedBudget,
          icon: Icons.account_balance_outlined,
          color: Bt.ink,
        ),
        const SizedBox(width: 8),
        _StatChip(
          label: 'Spent',
          value: formatCurrency(paidTotal),
          icon: Icons.payments_outlined,
          color: AppColors.primary,
        ),
        const SizedBox(width: 8),
        _StatChip(
          label: 'Remaining',
          value: formatCurrency(remaining < 0 ? 0 : remaining),
          icon: Icons.savings_outlined,
          color: statusColor,
        ),
      ],
    );
  }
}
class _StatChip extends StatelessWidget {
  const _StatChip({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
  });
  final String label, value;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(14),
          boxShadow: AppTheme.cardShadows,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: color, size: 15),
            ),
            const SizedBox(height: 12),
            Text(
              value,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: AppTheme.caption.copyWith(
                fontSize: 12,
                color: Bt.ink3,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
class _EntrySection extends StatelessWidget {
  const _EntrySection({
    required this.entries,
    required this.type,
    required this.emptyMsg,
  });
  final List<EntryModel> entries;
  final EntryType type;
  final String emptyMsg;
  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return BtCard(
        padding: const EdgeInsets.all(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(_typeIcon(type), color: Bt.ink3, size: 18),
              const SizedBox(width: 8),
              Text(
                emptyMsg,
                style: AppTheme.body.copyWith(color: Bt.ink3),
              ),
            ],
          ),
        ),
      );
    }
    final displayed = entries.take(3).toList();
    final total = entries.fold(0.0, (s, e) => s + e.amount);
    final color = _typeColor(type);
    return BtCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(_typeIcon(type), color: color, size: 18),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${entries.length} ${_typeLabel(type)} entr${entries.length == 1 ? 'y' : 'ies'}',
                  style: AppTheme.body.copyWith(color: Bt.ink2),
                ),
              ),
              Text(
                formatCurrency(total),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: color,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          if (displayed.isNotEmpty) ...[
            const Divider(color: Bt.line, height: 20),
            ...displayed.map((e) => _entryRow(e, color)),
          ],
        ],
      ),
    );
  }
  Widget _entryRow(EntryModel e, Color c) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              e.description.isEmpty ? _typeLabel(type) : e.description,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.body.copyWith(color: Bt.ink),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatCurrency(e.amount),
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: c,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
  IconData _typeIcon(EntryType t) {
    switch (t) {
      case EntryType.material:
        return Icons.category_outlined;
      case EntryType.labour:
        return Icons.people_outline;
      case EntryType.equipment:
        return Icons.construction_outlined;
    }
  }
  Color _typeColor(EntryType t) {
    switch (t) {
      case EntryType.material:
        return AppColors.primary;
      case EntryType.labour:
        return AppColors.info;
      case EntryType.equipment:
        return const Color(0xFF0B63CE);
    }
  }
  String _typeLabel(EntryType t) {
    switch (t) {
      case EntryType.material:
        return 'Material';
      case EntryType.labour:
        return 'Labour';
      case EntryType.equipment:
        return 'Equipment';
    }
  }
}
class _ActivityTimeline extends StatelessWidget {
  const _ActivityTimeline({required this.entries});
  final List<EntryModel> entries;
  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return const BtCard(
        padding: EdgeInsets.all(16),
        child: AppEmptyState(
          icon: Icons.history_outlined,
          message: 'No activity yet.',
        ),
      );
    }
    return BtCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        children: List.generate(entries.length, (idx) {
          final e = entries[idx];
          final (color, icon) = _typeStyle(e.type);
          final isLast = idx == entries.length - 1;
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 32,
                  child: Column(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon, color: color, size: 15),
                      ),
                      if (!isLast)
                        Expanded(
                          child: Container(
                            width: 1.5,
                            margin: const EdgeInsets.symmetric(vertical: 3),
                            color: Bt.line,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _entryTitle(e),
                                style: AppTheme.bodyLarge.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: Bt.ink,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                            Text(
                              formatCurrency(e.amount),
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: color,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _fmtDate(e.date),
                          style: AppTheme.caption.copyWith(
                            fontSize: 13,
                            color: Bt.ink3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }
  String _entryTitle(EntryModel e) {
    if (e.description.isNotEmpty) return e.description;
    switch (e.type) {
      case EntryType.material:
        return 'Material Added';
      case EntryType.labour:
        return 'Labour Entry';
      case EntryType.equipment:
        return 'Equipment Used';
    }
  }
  (Color, IconData) _typeStyle(EntryType t) {
    switch (t) {
      case EntryType.material:
        return (AppColors.primary, Icons.category_outlined);
      case EntryType.labour:
        return (AppColors.info, Icons.people_outline);
      case EntryType.equipment:
        return (const Color(0xFF0B63CE), Icons.construction_outlined);
    }
  }
  String _fmtDate(DateTime d) {
    const m = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }
}
