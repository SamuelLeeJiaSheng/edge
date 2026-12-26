// Today's recovery dial, the readings under it, and the day's heart rate card.
// What matters is what they do when something is MISSING: no reading is ever
// drawn as a zero or a dash, and no other day's curve stands in for this one's.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/models/metric.dart';
import 'package:openstrap_edge/ui2/screens/home_screen.dart';
import 'package:openstrap_edge/ui2/ui2.dart';

Metric _m(num v) => Metric(value: v, confidence: .9, tier: MetricTier.high);

Future<void> _pump(WidgetTester t, Widget w, {double scale = 1}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(390, 3000);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.dark),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: w)),
  ));
  await t.pumpAndSettle();
}

T _painter<T>(WidgetTester t) => t
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((w) => w.painter)
    .whereType<T>()
    .single;

class _Repo extends LocalRepository {
  _Repo(this.date);

  /// The day the stored curve is really about.
  final String date;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);

  @override
  Future<T> sharingDayReads<T>(Future<T> Function() body) => body();
  @override
  Future<Map<String, dynamic>> getProfile() async => {};
  @override
  Future<Map<String, dynamic>> getDayOverview(String d) async =>
      {'readiness': {'value': 68}};
  @override
  Future<Map<String, dynamic>> getDayStrain(String d) async => {};
  @override
  Future<Map<String, dynamic>> getDaySleepV2(String d) async => {};
  @override
  Future<Map<String, dynamic>> getDayHeart(String d) async => {};
  @override
  Future<Map<String, dynamic>> getDayLungs(String d) async => {};
  @override
  Future<List<double>> sleepNightsBefore(String day, int n) async => const [];
  @override
  Future<Map<String, dynamic>> getDayTimeline(String d) async {
    final start = DateTime(2026, 12, 20).millisecondsSinceEpoch ~/ 1000;
    return {
      'date': date,
      'day_start': start,
      'hr': [
        for (var i = 0; i < 60; i++) {'t': start + i * 60, 'v': 50 + i},
      ],
    };
  }
}

void main() {
  testWidgets('a scored day: the dial holds the score, the readings follow',
      (t) async {
    await _pump(
        t,
        RingTrio(
            d: HomeData(
                readiness: _m(68), hrv: _m(78), rhr: _m(54), resp: _m(14.4))));
    expect(_painter<TickGauge>(t).v, closeTo(.68, 1e-9));
    expect(find.text('68'), findsOneWidget);
    for (final label in ['HRV', 'Resting HR', 'Respiratory rate']) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('a reading the night did not give is left out', (t) async {
    await _pump(t, RingTrio(d: HomeData(readiness: _m(68), hrv: _m(78))));
    expect(find.text('HRV'), findsOneWidget);
    expect(find.text('Resting HR'), findsNothing);
    expect(find.text('Respiratory rate'), findsNothing);
  });

  testWidgets('before the baseline: one dash per night needed, no score',
      (t) async {
    await _pump(
        t,
        const RingTrio(
            d: HomeData(
                readiness: Metric(note: 'need_baseline:have=3,need=14'))));
    final dial = _painter<DashGauge>(t);
    expect((dial.segments, (dial.segments * dial.v).round()), (14, 3));
    expect(find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is TickGauge), findsNothing);
  });

  testWidgets('the readings are doors', (t) async {
    final opened = <String>[];
    await _pump(
        t,
        RingTrio(
            d: HomeData(readiness: _m(68), hrv: _m(78), resp: _m(14.4)),
            onMetric: opened.add));
    await t.tap(find.text('HRV'));
    await t.tap(find.text('Respiratory rate'));
    expect(opened, ['hrv', 'resp_rate']);
  });

  testWidgets('nothing overflows at the largest size the dial is drawn at',
      (t) async {
    await _pump(
        t,
        const RingTrio(
            d: HomeData(
                readiness: Metric(note: 'need_baseline:have=3,need=14'))),
        scale: 1.3);
    expect(t.takeException(), isNull);
  });

  test("the day card draws this day's curve and refuses another day's",
      () async {
    final own = await HomeData.loadForDay(_Repo('2026-12-20'), '2026-12-20');
    expect(own.graph.hasCurve, isTrue);
    final other = await HomeData.loadForDay(_Repo('2026-12-19'), '2026-12-20');
    expect(other.graph.hasCurve, isFalse);
  });

  group('the first nights', () {
    testWidgets('an unconfirmed night is finishing up, not refused', (t) async {
      await _pump(
          t,
          RingTrio(
              d: HomeData(
                  sleepMin: _m(449),
                  sleepProvisional: true,
                  recoveryState: 'provisional')));
      expect(find.text('Not scored'), findsNothing);
      expect(find.text('Finishing up'), findsWidgets);
      expect(find.textContaining('about an hour after you wake up'),
          findsOneWidget);
    });

    testWidgets('a confirmed first night counts as one of fourteen',
        (t) async {
      await _pump(
          t,
          RingTrio(
              d: HomeData(sleepMin: _m(449), recoveryState: 'final', absentDiag: const {
            'note': 'need_inputs:have=0,need=2,weight=0,need_weight=0.5',
            'hrv': {'value': true, 'baseline_n': 0},
            'rhr': {'value': true, 'baseline_n': 0},
            'resp': {'value': true, 'baseline_n': 0},
          })));
      expect(find.text('Not scored'), findsNothing);
      expect(find.text('1 of 14 nights'), findsOneWidget);
    });

    testWidgets('a refusal that is not about nights is not counted as one',
        (t) async {
      await _pump(
          t,
          RingTrio(
              d: HomeData(sleepMin: _m(449), recoveryState: 'final', absentDiag: const {
            'note': 'need_inputs:have=1,need=2,weight=0.2,need_weight=0.5',
            'hrv': {'value': false, 'baseline_n': 20},
            'rhr': {'value': true, 'baseline_n': 20},
          })));
      expect(find.text('Not scored'), findsOneWidget);
      expect(find.textContaining('of 14 nights'), findsNothing);
    });
  });
}
