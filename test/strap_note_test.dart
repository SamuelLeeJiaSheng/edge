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
    expect(noteOf(yesterday), contains('Workout: running, 42m, average 153 bpm'));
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
