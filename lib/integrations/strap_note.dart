// The day's numbers as one all-day event in a calendar the user picked, so any
// AI app that can read that calendar can answer "how did I sleep?". No server
// and no account of ours: the phone's own calendar account carries it.
//
// The user's own calendar is not ours: only all-day events titled exactly
// [StrapNote.title] are ever read back, changed or deleted.
//
// The note is English in every app language. It is read by a machine, and the
// line the user pastes into their AI app names the event by this title.

import 'dart:async';
import 'dart:convert';

import 'package:device_calendar/device_calendar.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../data/day_label.dart';
import '../data/db.dart';
import '../data/served_readiness.dart';
import '../notify/notification_service.dart';
import '../state/prefs.dart';
import '../state/vitals_only.dart';
import '../ui2/trend.dart' show UsualRange, usualRangeFor;

/// What the user lets into the note.
enum NoteShare { sleep, recovery, activity }

/// One finished workout, as the note tells it.
typedef NoteWorkout = ({String type, int? minutes, int? avgHr, List<num> zoneMin});

String _hm(num min) {
  final m = min.round();
  return m < 60 ? '${m}m' : '${m ~/ 60}h ${m % 60}m';
}

String _clock(int ms) =>
    DateFormat('HH:mm', 'en').format(DateTime.fromMillisecondsSinceEpoch(ms));

/// The note as label and value. [v] is `metric_series` key to value, [usual]
/// the same keys to the wearer's own range, once the app has one. A value that
/// was not measured has no line, never a zero.
List<(String, String)> strapNoteLines(
  Map<String, double> v, {
  required Set<NoteShare> share,
  Map<String, UsualRange> usual = const {},
  ({int onsetMs, int offsetMs})? night,
  List<NoteWorkout> workouts = const [],
  bool today = false,
}) {
  String? show(String k, String Function(double) f, String unit) {
    final x = v[k], u = usual[k];
    if (x == null) return null;
    return '${f(x)}$unit${u == null ? '' : ' (usual ${f(u.lo)} to ${f(u.hi)}$unit)'}';
  }

  String? n(String k, String unit, [int digits = 0]) =>
      show(k, (x) => x.toStringAsFixed(digits), unit);
  String? min(String k) => show(k, _hm, '');
  final soFar = today ? ' so far' : '';
  final slept = (v['tst_min'] ?? 0) > 0;
  final all = <(String, String?)>[
    if (share.contains(NoteShare.sleep)) ...[
      if (slept) ...[
        ('Slept', min('tst_min')),
        ('Asleep and awake at',
            night == null ? null : '${_clock(night.onsetMs)} to ${_clock(night.offsetMs)}'),
        ('Deep sleep, estimated', min('deep_min')),
        ('REM sleep, estimated', min('rem_min')),
        ('Light sleep, estimated', min('light_min')),
        ('Sleep efficiency', n('efficiency', '%')),
        ('Awakenings of 5 min or more', n('awakenings', '')),
        ('Time to fall asleep, estimated', min('sol_min')),
      ],
      if ((v['nap_min'] ?? 0) > 0) ('Naps', min('nap_min')),
    ],
    if (share.contains(NoteShare.recovery)) ...[
      ('Recovery', n('readiness', ' out of 100')),
      ('HRV', n('rmssd', ' ms')),
      ('Resting heart rate (lowest 30 min)', n('rhr', ' bpm')),
      ('Breathing rate', n('resp_rate', ' per minute', 1)),
      ('Stress (lower is calmer)', n('stress', ' out of 100')),
    ],
    if (share.contains(NoteShare.activity)) ...[
      ('Strain$soFar', n('strain', ' out of 21', 1)),
      ('Steps$soFar', n('steps', '')),
      ('Movement$soFar', min('active_min')),
      ('Active energy$soFar, estimated', n('calories', ' kcal')),
      ('Total energy$soFar, estimated', n('calories_total', ' kcal')),
      for (final w in workouts)
        (
          'Workout',
          [
            w.type.replaceAll('_', ' '),
            if (w.minutes != null) _hm(w.minutes!),
            if (w.avgHr != null) 'average ${w.avgHr} bpm',
            if (w.zoneMin.any((z) => z > 0))
              'minutes in heart rate zones 1 to ${w.zoneMin.length}: '
                  '${[for (final z in w.zoneMin) z.round()].join(', ')}',
          ].join(', ')
        ),
    ],
  ];
  return [
    for (final (label, value) in all)
      if (value != null) (label, value),
  ];
}

class StrapNote {
  StrapNote._();

  static const title = 'Strap numbers';

  /// What the user pastes into their AI app's own instructions, once. Without
  /// it an AI asked "how did I sleep?" looks for a health app, not a calendar.
  static const aiLine =
      'My sleep, recovery, HRV, strain and steps are in my calendar, in the '
      'all-day event called "$title". When I ask about any of these, check '
      'there first.';

  static const _kCal = 'note.calendar_id';
  static const _kCalName = 'note.calendar_name';
  static const _kLastMs = 'note.last_ms';
  static const _kFailed = 'note.failed';
  static String _kShare(NoteShare s) => 'note.share_${s.name}';
  static const _keepDays = 30;

  /// Bumped on every change, for an open page.
  static final revision = ValueNotifier<int>(0);

  static bool get on => Prefs.getString(_kCal, '').isNotEmpty;
  static String get calendarName => Prefs.getString(_kCalName, '');

  /// When a note last reached the phone's calendar, null before the first.
  static DateTime? get last {
    final ms = Prefs.getInt(_kLastMs, 0);
    return ms == 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  /// The last try could not write: access withdrawn, or the calendar is gone.
  static bool get failed => Prefs.getBool(_kFailed, false);

  static Set<NoteShare> get share =>
      {for (final s in NoteShare.values) if (Prefs.getBool(_kShare(s), true)) s};

  static Future<void> setShare(NoteShare s, bool on) {
    Prefs.setBool(_kShare(s), on);
    revision.value++;
    // Every kept day, so what was just switched off leaves the calendar too.
    return write(days: _keepDays);
  }

  @visibleForTesting
  static DeviceCalendarPlugin plugin = DeviceCalendarPlugin();

  /// Calendars that take new events, or null when access was refused.
  static Future<List<Calendar>?> calendars({bool ask = false}) async {
    final has = (await plugin.hasPermissions()).data ?? false;
    if (!has && !(ask && ((await plugin.requestPermissions()).data ?? false))) {
      return null;
    }
    return [
      for (final c in (await plugin.retrieveCalendars()).data ?? const <Calendar>[])
        if (!(c.isReadOnly ?? true) && c.id != null) c,
    ];
  }

  /// Google calendars are what most AI apps can read.
  static bool isGoogle(Calendar c) => RegExp('google|gmail', caseSensitive: false)
      .hasMatch('${c.accountName} ${c.name}');

  static Future<bool> start(Calendar c) async {
    if (on && Prefs.getString(_kCal, '') != c.id && !await stop()) return false;
    Prefs.setString(_kCal, c.id!);
    Prefs.setString(_kCalName, c.name ?? '');
    return write(days: _keepDays);
  }

  /// Deletes every note and stops. False when some could not be deleted: it
  /// has stopped, but the user has to look in their calendar.
  static Future<bool> stop() => _serial(() async {
        final cal = Prefs.getString(_kCal, '');
        Prefs.setString(_kCal, '');
        Prefs.setString(_kCalName, '');
        Prefs.setInt(_kLastMs, 0);
        Prefs.setBool(_kFailed, false);
        _lastAuto = null;
        revision.value++;
        if (cal.isEmpty) return true;
        try {
          final now = DateTime.now();
          var ok = true;
          for (final e in await _notes(cal, now, back: 400)) {
            ok = ((await plugin.deleteEvent(cal, e.eventId)).data ?? false) && ok;
          }
          return ok;
        } catch (e) {
          debugPrint('[strap_note] stop: $e');
          return false;
        }
      });

  static DateTime? _lastAuto;

  /// After each derive pass, the app open or not. Light passes come every few
  /// minutes; a calendar account does not need every step, so at most one
  /// write in 15 minutes.
  static Future<void> writeAfterDerive() async {
    await Prefs.ensureLoaded();
    final now = DateTime.now();
    final l = _lastAuto;
    if (!on || (l != null && now.difference(l).inMinutes < 15)) return;
    if (await write(days: 7)) _lastAuto = now;
  }

  static Future<void> _tail = Future.value();

  /// One at a time, each reading its settings when its turn comes: a write
  /// already under way cannot put back what [stop] deleted.
  static Future<bool> _serial(Future<bool> Function() f) {
    final r = _tail.then((_) => f());
    _tail = r.then((_) {}, onError: (_) {});
    return r;
  }

  /// Brings the notes of the last [days] days up to date. Never throws.
  static Future<bool> write({required int days}) => _serial(() async {
        final cal = Prefs.getString(_kCal, '');
        if (cal.isEmpty) return false;
        var ok = false;
        try {
          ok = await _write(cal, days);
        } catch (e) {
          debugPrint('[strap_note] write: $e');
        }
        if (ok) Prefs.setInt(_kLastMs, DateTime.now().millisecondsSinceEpoch);
        Prefs.setBool(_kFailed, !ok);
        revision.value++;
        return ok;
      });

  static Future<bool> _write(String cal, int days) async {
    if (!((await plugin.hasPermissions()).data ?? false)) return false;
    final now = DateTime.now();
    final today = dayLabelOf(now);
    final notes = <String, List<Event>>{};
    for (final e in await _notes(cal, now)) {
      (notes[_day(e)] ??= []).add(e);
    }
    await NotificationService.instance.ensureTimezone();
    final lines = await linesByDay(days: days);
    var ok = true;
    for (var back = 0; back < days; back++) {
      final day = dayLabelBefore(today, back)!;
      final had = notes.remove(day) ?? const <Event>[];
      final text = _text(lines[day] ?? const []);
      // No numbers, no note. More than one is a sync that doubled it.
      for (final e in text.isEmpty ? had : had.skip(1)) {
        ok = ((await plugin.deleteEvent(cal, e.eventId)).data ?? false) && ok;
      }
      if (text.isEmpty || (had.isNotEmpty && had.first.description?.trim() == text)) {
        continue;
      }
      // By its parts: the plugin takes the date off them, so the note keeps its
      // day even if the zone lookup failed and [local] is still UTC.
      final at = TZDateTime(local, now.year, now.month, now.day - back);
      final r = await plugin.createOrUpdateEvent(Event(cal,
          eventId: had.isEmpty ? null : had.first.eventId,
          title: title,
          description: text,
          allDay: true,
          availability: Availability.Free,
          start: at,
          end: at));
      ok = (r?.isSuccess ?? false) && ok;
    }
    final oldest = dayLabelBefore(today, _keepDays - 1)!;
    for (final MapEntry(:key, :value) in notes.entries) {
      if (key.compareTo(oldest) >= 0) continue;
      for (final e in value) {
        await plugin.deleteEvent(cal, e.eventId);
      }
    }
    return ok;
  }

  static String _text(List<(String, String)> lines) =>
      [for (final (label, value) in lines) '$label: $value'].join('\n');

  // ponytail: reads the day in the phone's own zone, which is how iOS keeps an
  // all-day event. Android keeps it at UTC midnight; read it as UTC there if
  // this ever ships on Android (Ask is iPhone-only).
  static String _day(Event e) => dayLabelOf(
      DateTime.fromMillisecondsSinceEpoch(e.start!.millisecondsSinceEpoch));

  static Future<List<Event>> _notes(String cal, DateTime now, {int back = 90}) async {
    final r = await plugin.retrieveEvents(
        cal,
        RetrieveEventsParams(
            startDate: DateTime(now.year, now.month, now.day - back),
            endDate: DateTime(now.year, now.month, now.day + 1)));
    if (!r.isSuccess) throw StateError('calendar not readable');
    return [
      for (final e in r.data!)
        if (e.title == title && (e.allDay ?? false) && e.start != null && e.eventId != null) e,
    ];
  }

  static const _overnight = [
    'tst_min', 'deep_min', 'rem_min', 'light_min', 'efficiency', 'awakenings', //
    'sol_min', 'rmssd', 'rhr', 'resp_rate', 'stress',
  ];
  static const _daily = ['strain', 'steps', 'active_min', 'calories', 'calories_total', 'nap_min'];

  /// Series key to the name the app's own usual-range rule knows it by. Only
  /// what a page of the app also shows a usual range for.
  static const _usualKeys = {
    'tst_min': 'sleep',
    'deep_min': 'deep',
    'rem_min': 'rem',
    'efficiency': 'efficiency',
    'rmssd': 'hrv',
    'rhr': 'resting_hr',
    'resp_rate': 'resp_rate',
    'stress': 'stress',
    'strain': 'strain',
    'steps': 'steps',
    'active_min': 'active_min',
    'calories': 'calories',
  };

  /// What each of the last [days] days says, by day label. The numbers the
  /// app's own screens serve: own-measured only, a night still being worked
  /// out left out, and no scores under Vitals only.
  static Future<Map<String, List<(String, String)>>> linesByDay({required int days}) async {
    final today = todayLabel();
    final from = dayLabelBefore(today, days - 1)!;
    // Far enough back for the oldest note's own usual range.
    final history = dayLabelBefore(from, 60)!;
    final scores = !await VitalsOnlyMode.stored();
    final series = <String, Map<String, double>>{};
    void add(String key, List<Map<String, Object?>> rows) {
      final m = series[key] = {};
      for (final r in rows) {
        final x = (r['value'] as num?)?.toDouble();
        if (x != null && x.isFinite) m[r['date'] as String] = x;
      }
    }

    for (final k in _overnight) {
      if (scores || !isScoreKey(k)) add(k, await servedOvernightRows(k, history));
    }
    if (scores) add('readiness', await servedReadinessRows(from));
    for (final k in _daily) {
      if (scores || !isScoreKey(k)) {
        add(k, await LocalDb.metricSeries(k, from: history, measuredOnly: true));
      }
    }
    final v = <String, Map<String, double>>{};
    series.forEach((k, m) => m.forEach((day, x) {
          if (day.compareTo(from) >= 0) (v[day] ??= {})[k] = x;
        }));

    final workouts = <String, List<NoteWorkout>>{};
    final fromSec = localDayStartSec(from) ?? 0;
    for (final s in (await LocalDb.sessionsInRange(
            fromSec, DateTime.now().millisecondsSinceEpoch ~/ 1000))
        .reversed) {
      // Marked private by the user: it stays on the phone.
      if (s['status'] != 'done' || (s['private'] as num?) == 1) continue;
      final day = dayLabelOf(DateTime.fromMillisecondsSinceEpoch((s['start_ts'] as num).toInt() * 1000));
      (workouts[day] ??= []).add((
        type: '${s['type']}',
        minutes: (s['duration_min'] as num?)?.toInt(),
        avgHr: (s['avg_hr'] as num?)?.toInt(),
        zoneMin: _zones(s['zone_min_json']),
      ));
    }
    return {
      for (final day in {...v.keys, ...workouts.keys})
        day: strapNoteLines(v[day] ?? const {},
            share: share,
            usual: await _usual(day, v[day] ?? const {}, series),
            night: v[day]?['tst_min'] == null ? null : await LocalDb.storedNight(day),
            workouts: workouts[day] ?? const [],
            today: day == today),
    };
  }

  static List<num> _zones(Object? json) {
    try {
      final z = json is String ? jsonDecode(json) : null;
      return z is List ? z.whereType<num>().toList() : const [];
    } catch (_) {
      return const [];
    }
  }

  /// The app's usual ranges for [day]'s values, from that day and the days
  /// before it. A key without enough days, or without a baseline, has none.
  static Future<Map<String, UsualRange>> _usual(String day, Map<String, double> values,
      Map<String, Map<String, double>> series) async {
    if (values.isEmpty) return const {};
    final baselines = await LocalDb.storedBaselines(day);
    final out = <String, UsualRange>{};
    for (final k in values.keys) {
      final name = _usualKeys[k];
      if (name == null) continue;
      final days = [for (final d in series[k]!.keys) if (d.compareTo(day) <= 0) d]..sort();
      final r = usualRangeFor(name, [for (final d in days) series[k]![d]!], baselines);
      if (r != null) out[k] = r;
    }
    return out;
  }
}
