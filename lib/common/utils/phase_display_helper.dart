import 'package:buildtrack_mobile/models/project_model.dart';

String stripRomanPrefix(String name) {
  final re = RegExp(
    r'^(?:(?:VIII|VII|III|XII|XI|VI|IV|IX|II|V|X)|I)(?:[.)]\s*|\s*-\s+|\s+)(?=[A-Za-z])',
  );
  final cleaned = name.replaceFirst(re, '').trim();
  return cleaned.isEmpty ? name : cleaned;
}

class PhaseDisplayMeta {
  const PhaseDisplayMeta({
    required this.number,
    required this.label,
    required this.isSubPhase,
    required this.parentLabel,
    required this.showGroupHeader,
    required this.groupHeaderNum,
    required this.groupHeaderLabel,
    required this.runCount,
  });

  final String number;
  final String label;
  final bool isSubPhase;
  final String parentLabel;
  final bool showGroupHeader;
  final String groupHeaderNum;
  final String groupHeaderLabel;
  final int runCount;

  String get dropdownLabel =>
      isSubPhase ? '$number · $parentLabel — $label' : '$number · $label';
}

List<PhaseDisplayMeta> computePhaseDisplayMeta(List<ProjectPhase> phases) {
  final splitRe = RegExp(r'\s+-\s+');
  final parsed = [
    for (final ph in phases)
      () {
        final cleaned = stripRomanPrefix(ph.phaseName);
        final m = splitRe.firstMatch(cleaned);
        if (m != null && m.start > 0 && m.end < cleaned.length) {
          final left = cleaned.substring(0, m.start).trim();
          final right = cleaned.substring(m.end).trim();
          if (left.isNotEmpty && right.isNotEmpty) {
            return (
              cleaned: cleaned,
              groupKey: left.toLowerCase(),
              groupLabel: left,
              subLabel: right,
            );
          }
        }
        return (
          cleaned: cleaned,
          groupKey: null as String?,
          groupLabel: cleaned,
          subLabel: cleaned,
        );
      }(),
  ];

  final out = <PhaseDisplayMeta>[];
  var mainNum = 0;
  var i = 0;
  while (i < parsed.length) {
    final cur = parsed[i];
    mainNum++;
    if (cur.groupKey != null) {
      var j = i + 1;
      while (j < parsed.length && parsed[j].groupKey == cur.groupKey) {
        j++;
      }
      final runLen = j - i;
      if (runLen >= 2) {
        for (var k = 0; k < runLen; k++) {
          final item = parsed[i + k];
          out.add(PhaseDisplayMeta(
            number: '$mainNum.${k + 1}',
            label: item.subLabel,
            isSubPhase: true,
            parentLabel: item.groupLabel,
            showGroupHeader: k == 0,
            groupHeaderNum: '$mainNum',
            groupHeaderLabel: item.groupLabel,
            runCount: runLen,
          ));
        }
        i = j;
        continue;
      }
    }
    out.add(PhaseDisplayMeta(
      number: '$mainNum',
      label: cur.cleaned,
      isSubPhase: false,
      parentLabel: '',
      showGroupHeader: false,
      groupHeaderNum: '',
      groupHeaderLabel: '',
      runCount: 1,
    ));
    i++;
  }
  return out;
}

class PhaseDisplayMap {
  const PhaseDisplayMap({required this.byId, required this.byName});
  final Map<String, String> byId;
  final Map<String, String> byName;

  factory PhaseDisplayMap.fromPhases(List<ProjectPhase> phases) {
    final meta = computePhaseDisplayMeta(phases);
    final byId = <String, String>{};
    final byName = <String, String>{};
    for (var i = 0; i < phases.length; i++) {
      final ph = phases[i];
      final display = meta[i].dropdownLabel;
      if (ph.id.isNotEmpty) byId[ph.id.trim().toLowerCase()] = display;
      final raw = ph.phaseName.trim().toLowerCase();
      if (raw.isNotEmpty) byName[raw] = display;
      final stripped = stripRomanPrefix(raw).toLowerCase();
      if (stripped.isNotEmpty) byName[stripped] = display;
    }
    return PhaseDisplayMap(byId: byId, byName: byName);
  }

  String resolve({String? phaseId, String? phase}) {
    final pid = (phaseId ?? '').trim().toLowerCase();
    if (pid.isNotEmpty && byId.containsKey(pid)) return byId[pid]!;
    final pname = (phase ?? '').trim().toLowerCase();
    if (pname.isNotEmpty && byName.containsKey(pname)) return byName[pname]!;
    final stripped = stripRomanPrefix(pname).toLowerCase();
    if (stripped.isNotEmpty && byName.containsKey(stripped)) return byName[stripped]!;
    return stripRomanPrefix(phase ?? '');
  }
}
