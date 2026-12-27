// A wrist reads rhythmic hand work (playing piano, dishes, driving) as steps,
// and the chip's cumulative counter carries nothing that tells the two apart.
// The phone does: over an hour it was with the wearer and counted little, the
// chip's extra steps are only believable where they look like a walk.
//
// Pure: no I/O, no clock, runs in the derive isolate.

import 'dart:math' as math;

import 'substrate.dart';

/// A minute of chip steps that reads as walking. Slow walking is ~60-70 spm,
/// ordinary walking ~100.
const double kGaitMinuteSpm = 70;

/// Minutes in a row, before a stretch counts as a walk the phone missed.
const int kGaitBoutMinutes = 3;

/// How far around an hour the phone must have counted something for its silence
/// to mean "not walking" and not "left at home".
const int kPhoneNearbySec = 2 * 3600;

typedef PhoneHour = ({int startTs, int endTs, int steps});
typedef StepStretch = ({int startTs, int endTs, int steps, bool fromBand});

class ReconciledSteps {
  const ReconciledSteps({
    required this.total,
    required this.dropped,
    required this.spans,
  });
  final int total;

  /// Chip steps (scaled) not counted because nothing about them says walking.
  final int dropped;

  /// Who counted which stretch, in time order, summing to [total].
  final List<StepStretch> spans;
}

/// The day's steps from the chip counter checked hour by hour against [phone].
///
/// An hour the phone covered and was nearby for is the larger of the phone's
/// count and the chip's WALKING minutes; any other time keeps every chip step,
/// as before. Null without a counter or without phone hours: nothing to check.
///
/// What it cannot do: tell a steady 70+ a minute at the keyboard from a walk,
/// or keep a short stroll taken without the phone.
ReconciledSteps? reconcileCounterWithPhone(
  Substrate sub,
  List<PhoneHour> phone, {
  required int? cumulativeCounterModulus,
  double factor = 1,
}) {
  final hours = [
    for (final h in phone)
      if (h.endTs > h.startTs && h.steps >= 0) h,
  ]..sort((a, b) => a.startTs.compareTo(b.startTs));
  if (hours.isEmpty) return null;
  final deltas = counterSteps(sub,
      cumulativeCounterModulus: cumulativeCounterModulus);
  if (deltas == null) return null;

  // Chip steps per minute, each delta spread over the time it was read across.
  final perMin = <int, double>{};
  for (final d in deltas) {
    final rate = d.steps / (d.endTs - d.startTs);
    for (var m = d.startTs ~/ 60; m * 60 < d.endTs; m++) {
      final sec = math.min(d.endTs, (m + 1) * 60) - math.max(d.startTs, m * 60);
      perMin[m] = (perMin[m] ?? 0) + rate * sec;
    }
  }
  final minutes = perMin.keys.toList()..sort();

  final walking = <int>{};
  var run = <int>[];
  void close() {
    if (run.length >= kGaitBoutMinutes) {
      // A walk starts and ends inside a minute: keep the part-minutes too.
      walking.addAll([run.first - 1, ...run, run.last + 1]);
    }
    run = [];
  }

  for (final m in minutes) {
    if (perMin[m]! < kGaitMinuteSpm) {
      close();
      continue;
    }
    if (run.isNotEmpty && m != run.last + 1) close();
    run.add(m);
  }
  close();

  bool nearby(PhoneHour h) => hours.any((o) =>
      o.steps > 0 &&
      o.startTs < h.endTs + kPhoneNearbySec &&
      o.endTs > h.startTs - kPhoneNearbySec);

  final out = <StepStretch>[];
  var total = 0, dropped = 0;
  void add(int start, int end, double steps, bool fromBand) {
    final n = steps.round();
    if (n <= 0) return;
    total += n;
    out.add((startTs: start, endTs: end, steps: n, fromBand: fromBand));
  }

  // The first chip minute not yet placed.
  var i = 0;
  // Chip minutes before [end], in stretches that never cross a local clock
  // hour (the day chart draws hours) or a gap.
  void chipUntil(int end) {
    int? from, last;
    var sum = 0.0;
    void flush() {
      if (from != null) add(from! * 60, (last! + 1) * 60, sum * factor, true);
      from = null;
      sum = 0;
    }

    int hourOf(int m) => DateTime.fromMillisecondsSinceEpoch(m * 60000).hour;
    for (; i < minutes.length && minutes[i] * 60 < end; i++) {
      final m = minutes[i];
      if (from != null && (m != last! + 1 || hourOf(m) != hourOf(last))) flush();
      from ??= m;
      last = m;
      sum += perMin[m]!;
    }
    flush();
  }

  for (final h in hours) {
    chipUntil(h.startTs);
    if (!nearby(h)) {
      chipUntil(h.endTs);
      continue;
    }
    var all = 0.0, walked = 0.0;
    int? from, last;
    for (; i < minutes.length && minutes[i] * 60 < h.endTs; i++) {
      final n = perMin[minutes[i]]!;
      all += n;
      if (!walking.contains(minutes[i])) continue;
      walked += n;
      from ??= minutes[i];
      last = minutes[i];
    }
    final chip = walked * factor;
    if (chip > h.steps) {
      add(from! * 60, (last! + 1) * 60, chip, true);
    } else {
      add(h.startTs, h.endTs, h.steps.toDouble(), false);
    }
    dropped += math.max(0, all * factor - math.max(chip, h.steps.toDouble())).round();
  }
  chipUntil(1 << 40);
  return ReconciledSteps(total: total, dropped: dropped, spans: out);
}
