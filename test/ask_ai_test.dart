// The strap's Ask: when it signals the shortcut, when it must not, and that its
// screens hold together in every language and at large text.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/ble/ble_engine.dart';
import 'package:openstrap_edge/gestures/ask_ai.dart';
import 'package:openstrap_edge/gestures/device_action.dart';
import 'package:openstrap_edge/gestures/gesture_settings.dart';
import 'package:openstrap_edge/integrations/strap_note.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/ui2/profile/ask.dart';
import 'package:openstrap_edge/ui2/profile/gestures.dart';
import 'package:openstrap_edge/ui2/profile/numbers.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/app_state_gesture_harness.dart';
import 'support/bundled_fonts.dart';

const _ch = MethodChannel('openstrap/device_actions');

/// Native's answers. [caps] null stands for a phone that lists nothing.
void _native({bool earphones = false, List<String> caps = const []}) =>
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            _ch,
            (call) async => switch (call.method) {
                  'earphones_connected' => earphones,
                  'capabilities' => caps,
                  'todays_numbers' => '{"has_data":true}',
                  _ => null,
                });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var posts = 0;
  var allowed = true;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Prefs.reload();
    posts = 0;
    allowed = true;
    AskAi.post = () async {
      posts++;
      return allowed;
    };
    _native();
  });

  group('the signal', () {
    test('no earphones: nothing starts, and it says why', () async {
      expect(await AskAi.fire(), AskOutcome.noEarphones);
      expect(posts, 0);
      expect(AskAi.last!.$2, AskOutcome.noEarphones);
    });

    test('earphones in: one signal', () async {
      _native(earphones: true);
      expect(await AskAi.fire(), AskOutcome.sent);
      expect(posts, 1);
    });

    test('the earphone rule can be switched off', () async {
      AskAi.earphonesOnly = false;
      expect(await AskAi.fire(), AskOutcome.sent);
      expect(posts, 1);
    });

    test('notifications off is reported, not called sent', () async {
      _native(earphones: true);
      allowed = false;
      expect(await AskAi.fire(), AskOutcome.notificationsOff);
    });
  });

  test('each AI app has its own signal, and none contains another', () {
    for (final a in AskApp.values) {
      for (final b in AskApp.values) {
        if (a != b) expect(a.signal, isNot(contains(b.signal)));
      }
    }
  });

  test('offered only where native lists it', () async {
    final s = GestureSettings();
    await s.bootstrap();
    expect(s.supported, isNot(contains(DeviceAction.ask)));
    expect(s.supported, contains(DeviceAction.markMoment));
    _native(caps: ['ask']);
    await s.bootstrap();
    expect(s.supported, contains(DeviceAction.ask));
  });

  group('from the strap', () {
    const db = 'ask_ai.db';
    setUpAll(() => gestureDbSetUp(db));
    tearDownAll(() => gestureDbTearDown(db));

    test('signals when idle; during a workout it finishes the workout',
        () async {
      BleEngine.resetBandClaimForTest();
      addTearDown(BleEngine.resetBandClaimForTest);
      _native(earphones: true);
      final rig = GestureRig();
      addTearDown(rig.dispose);
      await rig.map(DeviceAction.ask);
      rig.doubleTap();
      await until(() => posts == 1);

      rig.app.startWorkout(workoutId: 'ask-w', type: 'running');
      rig.advance(const Duration(seconds: 3));
      rig.doubleTap();
      await until(() => rig.app.activeWorkout == null);
      await settleMs();
      expect(posts, 1, reason: 'no chat starts while a workout is stopped');
    });
  });

  group('the screens', () {
    final pages = <String, Widget Function()>{
      'intro': () => AskIntro(me: 'Strap New', onSetUp: () {}),
      'steps': () => const AskSteps(app: AskApp.chatgpt, me: 'Strap New'),
      'numbers': () => const NumbersIntro(me: 'Strap New'),
      'numbers_setup': () => const NumbersSetup(),
      'numbers_shared': () => NumbersShared(
          calendar: 'you@gmail.com', share: NoteShare.values.toSet()),
      'numbers_note': () => NumbersNote(
          lines: strapNoteLines(const {
            'tst_min': 460, 'deep_min': 80, 'rem_min': 95, 'light_min': 285,
            'rmssd': 62, 'rhr': 54, 'readiness': 68, 'strain': 11.4,
            'steps': 6140, 'efficiency': 93, 'awakenings': 1, 'stress': 84,
            'resp_rate': 14.4, 'active_min': 72, 'calories': 610,
            'calories_total': 2240,
          }, share: NoteShare.values.toSet(), today: true, usual: const {
            'tst_min': UsualRange(410, 480), 'rmssd': UsualRange(54, 70),
            'rhr': UsualRange(52, 57), 'steps': UsualRange(5200, 9800),
          }, workouts: const [
            (type: 'running', startMs: null, minutes: 42, avgHr: 153, maxHr: 171, kcal: 420, strain: 9.1, zoneMin: [2, 5, 20, 12, 3]),
          ], hours: (
            hr: [for (var m = 0; m < 1200; m++) (DateTime(2026, 12, 28).millisecondsSinceEpoch ~/ 1000 + m * 60, 55 + m ~/ 30)],
            stages: [for (var i = 0; i < 20; i++) (DateTime(2026, 12, 27, 23).millisecondsSinceEpoch ~/ 1000 + i * 1400, i.isEven ? 'light' : 'rem')],
            steps: const {7: 320, 8: 1204, 12: 2210},
          ))),
      'settings': () => AskSettings(
          app: AskApp.claude,
          me: 'Strap New',
          earphones: true,
          onChange: () {}),
      'choose': () => const Scaffold(
          body: Align(
              alignment: Alignment.bottomCenter,
              child: Surface(child: AskAppSheet()))),
      'picker': () => const BandGesturesView(
            chosen: DeviceAction.ask,
            supported: {
              DeviceAction.none,
              DeviceAction.ask,
              DeviceAction.markMoment,
              DeviceAction.logWater,
              DeviceAction.ringPhone,
            },
          ),
    };

    Future<void> pump(WidgetTester t, Widget w,
        {Locale locale = const Locale('en'), double scale = 1}) async {
      t.view.physicalSize = const Size(390 * 3, 844 * 3);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!),
        home: RepaintBoundary(key: const ValueKey('shot'), child: w),
      ));
      await t.pumpAndSettle();
    }

    testWidgets('hold together in every language and at 3.1x', (t) async {
      for (final l in AppLocalizations.supportedLocales) {
        for (final e in pages.entries) {
          await pump(t, e.value(), locale: l);
          expect(t.takeException(), isNull, reason: '${e.key} $l');
        }
      }
      for (final e in pages.entries) {
        await pump(t, e.value(), scale: 3.1);
        expect(t.takeException(), isNull, reason: '${e.key} at 3.1x');
      }
    });

    testWidgets('picking an app returns it', (t) async {
      AskApp? got;
      await pump(
          t,
          Builder(
              builder: (c) => Scaffold(
                  body: TextButton(
                      onPressed: () async => got =
                          await showModalBottomSheet<AskApp>(
                              context: c,
                              isScrollControlled: true,
                              builder: (_) => const AskAppSheet()),
                      child: const Text('go')))));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.tap(find.text('ChatGPT'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use ChatGPT'));
      await t.pumpAndSettle();
      expect(got, AskApp.chatgpt);
    });

    // ASK_SHOTS=<dir> writes the pages as pictures, to look at.
    final dir = Platform.environment['ASK_SHOTS'];
    testWidgets('pictures', (t) async {
      await t.runAsync(loadFonts);
      AskAi.app = AskApp.claude;
      for (final e in pages.entries) {
        await pump(t, e.value());
        await t.runAsync(() async {
          final b = t.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('shot')));
          final png = await (await b.toImage(pixelRatio: 2))
              .toByteData(format: ui.ImageByteFormat.png);
          File('$dir/${e.key}.png')
              .writeAsBytesSync(png!.buffer.asUint8List());
        });
      }
    }, skip: dir == null);
  });
}
