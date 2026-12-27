// The strap's step counter checked against the phone, hour by hour.

import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/step_reconcile.dart';
import 'package:openstrap_edge/compute/substrate.dart';

final _t0 = DateTime(2026, 12, 27, 9).millisecondsSinceEpoch ~/ 1000;

/// 1 Hz records from 09:00 with [perMinute] chip steps in each minute.
Substrate _chip(List<int> perMinute, {bool counter = true}) {
  final n = perMinute.length * 60 + 1;
  var total = 1000.0;
  final counts = <int>[1000];
  for (final m in perMinute) {
    for (var s = 0; s < 60; s++) {
      total += m / 60;
      counts.add((total + 1e-6).floor());
    }
  }
  return Substrate(
    tsSec: [for (var i = 0; i < n; i++) _t0 + i],
    hr: List<int>.filled(n, 60),
    rrTsMs: const [],
    rrMs: const [],
    ax: List<double>.filled(n, 0),
    ay: List<double>.filled(n, 0),
    az: List<double>.filled(n, 1),
    spo2Red: List<int>.filled(n, 0),
    spo2Ir: List<int>.filled(n, 0),
    skinTemp: List<int>.filled(n, 0),
    skinContact: List<int>.filled(n, 0),
    stepCount: counter ? counts : List<int>.filled(n, -1),
  );
}

List<PhoneHour> _phone(List<int> steps) => [
      for (final (i, s) in steps.indexed)
        (startTs: _t0 + i * 3600, endTs: _t0 + (i + 1) * 3600, steps: s),
    ];

ReconciledSteps? _run(List<int> perMinute, List<int> phone, {double factor = 1}) =>
    reconcileCounterWithPhone(_chip(perMinute), _phone(phone),
        cumulativeCounterModulus: 65536, factor: factor);

List<int> _hour(int spm, [int minutes = 60]) =>
    [for (var i = 0; i < 60; i++) i < minutes ? spm : 0];

void main() {
  test('an hour of hand work beside the phone counts what the phone counted', () {
    final r = _run([..._hour(30), ..._hour(100, 10)], [40, 900])!;
    expect(r.total, closeTo(40 + 1000, 5));
    expect(r.dropped, closeTo(1760, 5));
    expect(r.spans.first.fromBand, isFalse);
    expect(r.spans.last.fromBand, isTrue);
  });

  test('a still phone nearby drops hand work, not a walk', () {
    // 45 minutes of hand work, then a 10-minute walk without the phone.
    final r = _run([
      for (var i = 0; i < 45; i++) 35,
      for (var i = 0; i < 10; i++) 105,
      for (var i = 0; i < 5; i++) 0,
      ..._hour(0),
    ], [0, 300])!;
    // The walk, and the part-minutes at its ends.
    expect(r.total, inInclusiveRange(1050 + 300, 1050 + 300 + 70));
  });

  test('a phone left at home says nothing', () {
    final r = _run([..._hour(30), ..._hour(30)], [0, 0])!;
    expect(r.total, closeTo(3600, 5));
    expect(r.dropped, 0);
  });

  test('time the phone has no hour for keeps the strap count', () {
    final r = _run([..._hour(30), ..._hour(30)], [200])!;
    expect(r.total, closeTo(200 + 1800, 40));
  });

  test('the phone wins an hour it counted more in; spans sum to the total', () {
    final r = _run(_hour(100, 10), [1500])!;
    expect(r.total, 1500);
    final m = _run([..._hour(100, 20), ..._hour(33), ..._hour(80)], [10, 20, 30],
        factor: .9)!;
    expect(m.spans.fold(0, (a, s) => a + s.steps), m.total);
    for (var i = 1; i < m.spans.length; i++) {
      expect(m.spans[i].startTs, greaterThanOrEqualTo(m.spans[i - 1].startTs));
    }
  });

  test('no counter, or no phone hours: nothing to check', () {
    expect(_run([10], const []), isNull);
    expect(
        reconcileCounterWithPhone(_chip([10], counter: false), _phone([5]),
            cumulativeCounterModulus: 65536),
        isNull);
  });
}
