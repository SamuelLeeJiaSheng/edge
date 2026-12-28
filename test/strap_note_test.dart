// The daily calendar note: only what was measured and shared, only our own
// events touched, updated in place, and gone when the user stops.

import 'dart:collection';
import 'dart:convert';

import 'package:device_calendar/device_calendar.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/compute/derivation_engine.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/db.dart';
import 'package:openstrap_edge/integrations/strap_note.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/trend.dart' show UsualRange;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Cal implements DeviceCalendarPlugin {
  final events = <String, Event>{};
  var allowed = true, writes = 0, _n = 0;

  Result<T> _r<T>(T v) => Result<T>()..data = v;
  @override
  Future<Result<bool>> hasPermissions() async => _r(allowed);
  @override
  Future<Result<UnmodifiableListView<Event>>> retrieveEvents(
          String? id, RetrieveEventsParams? q) async =>
      _r(UnmodifiableListView([
        for (final e in events.values)
          if (!e.start!.isBefore(q!.startDate!) && e.start!.isBefore(q.endDate!)) e
      ]));
  @override
  Future<Result<String>?> createOrUpdateEvent(Event? e) async {
    writes++;
    final id = e!.eventId ??= 'e${_n++}';
    events[id] = e;
    return _r(id);
  }

  @override
  Future<Result<bool>> deleteEvent(String? cal, String? id) async =>
      _r(events.remove(id) != null);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const db = 'strap_note_test.db';
  final today = todayLabel();
  final yesterday = dayLabelBefore(today, 1)!;
  final all = NoteShare.values.toSet();
  final google = Calendar(id: 'g', name: 'you@gmail.com', isReadOnly: false);
  late _Cal cal;

  Future<void> wipeFile() async => databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), db));

  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('flutter_timezone'),
            (_) async => 'Asia/Kuching');
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = db;
    await wipeFile();
  });
  tearDownAll(() async {
    await LocalDb.close();
    await wipeFile();
  });

  Future<void> day(String id, Map<String, double> series) => LocalDb.putDayResult(
      dayId: id,
      algoVersion: kAlgoVersion,
      payloadJson: jsonEncode({'date': id}),
      windowJson: '{}',
      series: series);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
    StrapNote.plugin = cal = _Cal();
    final d = await LocalDb.instance;
    await d.delete('day_result');
    await d.delete('metric_series');
    await d.delete('sessions');
    await day(yesterday, {'tst_min': 460, 'deep_min': 80, 'rmssd': 62, 'rhr': 54, 'strain': 11.4});
  });

  String? noteOf(String id) => cal.events.values
      .where((e) => e.title == StrapNote.title && dayLabelOf(e.start!.toLocal()) == id)
      .singleOrNull
      ?.description;

  group('the words', () {
    test('what was not measured has no line', () {
      expect(strapNoteLines(const {'rmssd': 62}, share: all), [('HRV', '62 ms')]);
      expect(strapNoteLines(const {}, share: all), isEmpty);
      expect(strapNoteLines(const {'tst_min': 0, 'deep_min': 0}, share: all), isEmpty);
    });

    test('a part that is off is not there', () {
      final v = {'tst_min': 460.0, 'rmssd': 62.0, 'strain': 11.4};
      expect(strapNoteLines(v, share: {NoteShare.sleep}), [('Slept', '7h 40m')]);
      expect(strapNoteLines(v, share: {NoteShare.activity}, today: true),
          [('Strain so far', '11.4 out of 21')]);
    });

    test('the usual range stands beside the number, in its own unit', () {
      final lines = strapNoteLines(
        const {'tst_min': 460, 'efficiency': 91.4, 'rmssd': 62, 'nap_min': 0},
        share: all,
        usual: const {'tst_min': UsualRange(400, 480), 'rmssd': UsualRange(50, 70)},
      );
      expect(lines, [
        ('Slept', '7h 40m (usual 6h 40m to 8h 0m)'),
        ('Sleep efficiency', '91%'),
        ('HRV', '62 ms (usual 50 to 70 ms)'),
      ]);
    });

    test('a workout says its heart rate zones only when it has them', () {
      String line(List<num> z) => strapNoteLines(const {}, share: all, workouts: [
            (type: 'running', startMs: null, minutes: 42, avgHr: 153, maxHr: null, kcal: null, strain: null, zoneMin: z)
          ]).single.$2;
      expect(line(const []), 'running, 42m, average 153 bpm');
      expect(line(const [2, 5.4, 20, 10, 0]),
          'running, 42m, average 153 bpm, minutes in heart rate zones 1 to 5: 2, 5, 20, 10, 0');
    });
  });

  test('a full day carries its hours, and still fits in a Google event', () async {
    final start = localDayStartSec(yesterday)!;
    int at(int h, [int m = 0]) => start + h * 3600 + m * 60;
    await LocalDb.putDayResult(
        dayId: yesterday,
        algoVersion: kAlgoVersion,
        payloadJson: jsonEncode({
          'date': yesterday,
          'scalars': {'waking_hr': 71.4, 'sleeping_hr_nadir': 41, 'stress_si': 80},
          'steps': {
            'source': 'strap_counter',
            'spans': [
              {'start_ts': at(8), 'end_ts': at(9), 'steps': 300, 'from_band': true},
              {'start_ts': at(8, 30), 'end_ts': at(9), 'steps': 20, 'from_band': false},
            ],
          },
          'series': {
            'hr_curve': [
              for (var m = 0; m < 1440; m++)
                if (m < 600 || m >= 660) {'t': at(0, m), 'v': 60 + m ~/ 60}
            ],
            'hypnogram': [
              {'start': at(-1), 'end': at(1), 'stage': 'light'},
              {'start': at(1), 'end': at(2), 'stage': 'deep'},
              {'start': at(2), 'end': at(3), 'stage': 'wake'},
            ],
          },
        }),
        windowJson: '{}',
        series: {'tst_min': 460, 'worn_min': 1300, 'steps': 320, 'brv_cv': .12, 'midsleep_sec': -3600});
    await (await LocalDb.instance).insert('sessions', {
      'id': 'p', 'start_ts': at(12), 'end_ts': at(13), 'type': 'running', //
      'status': 'done', 'private': 1, 'created_at': 0,
    });
    final m = Map.fromEntries([
      for (final (a, b) in (await StrapNote.linesByDay(days: 7))[yesterday]!) MapEntry(a, b)
    ]);
    expect(m['Steps by hour'], '08h 320');
    expect(m['Sleep stages, each from its start time, estimated'],
        '23:00 light, 01:00 deep, 02:00 awake');
    expect(m['Middle of sleep at'], '03:00');
    expect(m['Average heart rate awake'], '71 bpm');
    expect(m['Lowest heart rate asleep'], '41 bpm');
    expect(m['Breathing rate variation'], '12%');
    final grid = m.entries.singleWhere((e) => e.key.startsWith('Heart rate in bpm')).value.split('\n');
    expect(grid[1], '00h ${List.filled(12, 60).join(' ')}');
    expect(grid.any((l) => l.startsWith('10h')), isFalse, reason: 'not worn');
    expect(grid.any((l) => l.startsWith('12h')), isFalse, reason: 'a private workout');
    expect(m.values.any((x) => x.contains('running')), isFalse);

    await StrapNote.start(google);
    expect(noteOf(yesterday)!.length, lessThanOrEqualTo(StrapNote.maxChars));
  });

  test('a day too long for the event says its heart rate more coarsely', () async {
    final start = localDayStartSec(yesterday)!;
    await LocalDb.putDayResult(
        dayId: yesterday,
        algoVersion: kAlgoVersion,
        payloadJson: jsonEncode({
          'date': yesterday,
          'series': {
            'hr_curve': [for (var m = 0; m < 1440; m++) {'t': start + m * 60, 'v': 120}],
            'hypnogram': [
              for (var i = 0; i < 480; i++)
                {'start': start + i * 60, 'end': start + i * 60 + 60, 'stage': i.isEven ? 'light' : 'deep'}
            ],
          },
        }),
        windowJson: '{}',
        series: {'tst_min': 460, 'worn_min': 1440});
    final lines = (await StrapNote.linesByDay(days: 7))[yesterday]!;
    expect([for (final (a, b) in lines) '$a: $b'].join('\n').length,
        lessThanOrEqualTo(StrapNote.maxChars));
    expect(lines.last.$1, contains('each number 10 minutes'));
  });

  test('a usual range needs two weeks of days before it is written', () async {
    Future<void> fill(int n) async {
      for (var i = 1; i <= n; i++) {
        await day(dayLabelBefore(today, i)!, {'steps': 8000.0 + 100 * i, 'rmssd': 60.0 + i});
      }
    }

    String stepsLine(Map<String, List<(String, String)>> m) =>
        m[yesterday]!.firstWhere((l) => l.$1 == 'Steps').$2;
    await fill(10);
    expect(stepsLine(await StrapNote.linesByDay(days: 7)), '8100');
    await fill(20);
    final m = await StrapNote.linesByDay(days: 7);
    expect(stepsLine(m), matches(RegExp(r'^8100 \(usual \d+ to \d+\)$')));
    expect(m[yesterday]!.firstWhere((l) => l.$1 == 'HRV').$2, '61 ms',
        reason: 'HRV has a baseline of its own; without it there is no range');
  });

  test('HRV takes the range of the baseline stored with its day', () async {
    await LocalDb.putDayResult(
        dayId: yesterday,
        algoVersion: kAlgoVersion,
        payloadJson: jsonEncode({
          'date': yesterday,
          'baselines': {
            'hrv': {'baseline': 60, 'spread': 8, 'n_valid': 20}
          },
        }),
        windowJson: '{}',
        series: {'rmssd': 62});
    final m = await StrapNote.linesByDay(days: 7);
    expect(m[yesterday]!.firstWhere((l) => l.$1 == 'HRV').$2,
        matches(RegExp(r'^62 ms \(usual \d+ to \d+ ms\)$')));
  });

  test('writes one note a day, in place, and only when it changed', () async {
    expect(await StrapNote.start(google), isTrue);
    expect(StrapNote.on, isTrue);
    expect(noteOf(yesterday), contains('Slept: 7h 40m'));
    expect(noteOf(today), isNull, reason: 'no numbers, no note');
    final e = cal.events.values.single;
    expect((e.allDay, e.availability), (true, Availability.Free));

    final w = cal.writes;
    await StrapNote.write(days: 7);
    expect(cal.writes, w);

    await day(yesterday, {'tst_min': 460, 'rmssd': 70});
    await StrapNote.write(days: 7);
    expect(cal.events, hasLength(1));
    expect(noteOf(yesterday), contains('HRV: 70 ms'));
  });

  test('switching a part off takes it out of the days already written', () async {
    await StrapNote.start(google);
    await StrapNote.setShare(NoteShare.sleep, false);
    expect(noteOf(yesterday), isNot(contains('Slept')));
    expect(noteOf(yesterday), contains('HRV'));
  });

  test('a private workout stays on the phone', () async {
    final at = localDayStartSec(yesterday)! + 8 * 3600;
    final d = await LocalDb.instance;
    for (final (id, type, private) in [('a', 'running', 0), ('b', 'yoga', 1)]) {
      await d.insert('sessions', {
        'id': id, 'start_ts': at, 'end_ts': at + 2520, 'type': type,
        'status': 'done', 'duration_min': 42, 'avg_hr': 153,
        'private': private, 'created_at': at,
      });
    }
    await StrapNote.start(google);
    expect(noteOf(yesterday), contains('Workout: running, started 08:00, 42m, average 153 bpm'));
    expect(noteOf(yesterday), isNot(contains('yoga')));
  });

  test("the user's own events are never touched; old notes go; stop removes all",
      () async {
    await StrapNote.start(google);
    final at = cal.events.values.single.start!;
    cal.events['mine'] = Event('g', eventId: 'mine', title: 'Dentist', allDay: true, start: at, end: at);
    cal.events['timed'] = Event('g', eventId: 'timed', title: StrapNote.title, allDay: false, start: at, end: at);
    final old = at.subtract(const Duration(days: 40));
    cal.events['old'] = Event('g', eventId: 'old', title: StrapNote.title, allDay: true, start: old, end: old);
    await StrapNote.write(days: 7);
    expect(cal.events.keys, isNot(contains('old')));

    expect(await StrapNote.stop(), isTrue);
    expect(cal.events.keys, unorderedEquals(['mine', 'timed']));
    expect(StrapNote.on, isFalse);
    expect(await StrapNote.write(days: 7), isFalse);
    expect(cal.events, hasLength(2), reason: 'nothing comes back after stop');
  });

  test('access withdrawn is said, not hidden', () async {
    await StrapNote.start(google);
    cal.allowed = false;
    expect(await StrapNote.write(days: 7), isFalse);
    expect(StrapNote.failed, isTrue);
  });
}
