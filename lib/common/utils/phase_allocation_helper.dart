import 'package:buildtrack_mobile/models/project_model.dart';

double round2(double n) => (n * 100).round() / 100;

List<PhaseAllocation> distributeAllocations(
  List<PhaseAllocation> items,
  double totalAmount,
) {
  if (items.isEmpty) return const [];
  final total = totalAmount < 0 ? 0.0 : round2(totalAmount);
  final totalPct = round2(items.fold(0.0, (s, item) => s + item.percentage));
  final absorbRemainder = (totalPct - 100.0).abs() <= 0.01;
  var running = 0.0;
  final out = <PhaseAllocation>[];
  for (var i = 0; i < items.length; i++) {
    final item = items[i];
    final pct = round2(item.percentage);
    final amt = absorbRemainder && i == items.length - 1
        ? round2((total - running).clamp(0.0, total))
        : round2((total * pct) / 100);
    if (!absorbRemainder || i < items.length - 1) {
      running = round2(running + amt);
    }
    out.add(item.copyWith(percentage: pct, amount: amt));
  }
  return out;
}

PhaseAllocation? primaryAllocation(List<PhaseAllocation> items) {
  if (items.isEmpty) return null;
  var best = items.first;
  for (final a in items.skip(1)) {
    if (a.percentage > best.percentage) best = a;
  }
  return best;
}

class AllocationShare {
  const AllocationShare({
    required this.amount,
    required this.percentage,
    required this.fullAmount,
    required this.matched,
  });
  final double amount;
  final double percentage;
  final double fullAmount;
  final int matched;
}

AllocationShare? matchingAllocationShare(
  EntryModel entry, {
  String? phaseId,
  String? phaseName,
  String? activityName,
  Set<String> activityIds = const {},
}) {
  final allocs = entry.phaseAllocations;
  if (allocs.isEmpty) return null;
  final hasPhase = phaseId != null && phaseId.isNotEmpty && phaseId != 'Select Phase';
  final hasAct = activityName != null && activityName.isNotEmpty && activityName != 'Select Activity';
  if (!hasPhase && !hasAct) return null;

  final tPhaseId = (phaseId ?? '').trim().toLowerCase();
  final tPhaseName = (phaseName ?? '').trim().toLowerCase();
  final tActName = (activityName ?? '').trim().toLowerCase();

  var sumAmt = 0.0;
  var sumPct = 0.0;
  var matched = 0;
  for (final al in allocs) {
    if (hasPhase) {
      final apid = al.phaseId.trim().toLowerCase();
      final ap = al.phase.trim().toLowerCase();
      final phaseOk = apid == tPhaseId ||
          (tPhaseName.isNotEmpty && (ap == tPhaseName || apid == tPhaseName));
      if (!phaseOk) continue;
    }
    if (hasAct) {
      final aaid = al.activityId.trim().toLowerCase();
      final aa = al.activity.trim().toLowerCase();
      final actOk = aa == tActName ||
          (aaid.isNotEmpty && activityIds.contains(aaid)) ||
          (aa.isNotEmpty && activityIds.contains(aa));
      if (!actOk) continue;
    }
    matched++;
    sumAmt += al.amount;
    sumPct += al.percentage;
  }
  if (matched == 0) {
    return AllocationShare(amount: 0, percentage: 0, fullAmount: entry.amount, matched: 0);
  }
  return AllocationShare(
    amount: round2(sumAmt),
    percentage: round2(sumPct),
    fullAmount: entry.amount,
    matched: matched,
  );
}

double activitySpendShare(
  EntryModel entry, {
  required String activityId,
  required String activityName,
}) {
  final aid = activityId.trim().toLowerCase();
  final aname = activityName.trim().toLowerCase();
  if (entry.phaseAllocations.isNotEmpty) {
    var sum = 0.0;
    for (final al in entry.phaseAllocations) {
      final alId = al.activityId.trim().toLowerCase();
      final alName = al.activity.trim().toLowerCase();
      if ((aid.isNotEmpty && alId == aid) ||
          (aname.isNotEmpty && alName == aname) ||
          (aname.isNotEmpty && alId == aname)) {
        sum += al.amount;
      }
    }
    return sum;
  }
  if (aid.isNotEmpty && (entry.activityId ?? '').trim().toLowerCase() == aid) {
    return entry.amount;
  }
  if (aname.isNotEmpty && (entry.activity ?? '').trim().toLowerCase() == aname) {
    return entry.amount;
  }
  if (aname.isNotEmpty && (entry.activityId ?? '').trim().toLowerCase() == aname) {
    return entry.amount;
  }
  return 0.0;
}

List<PhaseAllocation> parsePhaseAllocations(dynamic raw) {
  if (raw is! List) return const [];
  final out = <PhaseAllocation>[];
  for (final item in raw) {
    if (item is PhaseAllocation) {
      out.add(item);
    } else if (item is Map<String, dynamic>) {
      out.add(PhaseAllocation.fromJson(item));
    } else if (item is Map) {
      out.add(PhaseAllocation.fromJson(Map<String, dynamic>.from(item)));
    }
  }
  return out;
}
