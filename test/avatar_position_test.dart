// The profile avatar is one control on four tabs. It has to be on the same
// spot on each, or it jumps under the thumb when the tab changes.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openstrap_edge/data/day_label.dart';
import 'package:openstrap_edge/data/local_repository.dart';
import 'package:openstrap_edge/l10n/app_localizations.dart';
import 'package:openstrap_edge/state/app_state.dart';
import 'package:openstrap_edge/state/locale_controller.dart';
import 'package:openstrap_edge/state/prefs.dart';
import 'package:openstrap_edge/state/units_controller.dart';
import 'package:openstrap_edge/ui2/profile/profile.dart' show ProfileAvatar;
import 'package:openstrap_edge/ui2/screens/screens.dart';
import 'package:openstrap_edge/ui2/screens/sleep_tab.dart';
import 'package:openstrap_edge/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/bundled_fonts.dart';

class _Repo extends LocalRepository {
  _Repo({required this.days});
  final bool days;

  @override
  Future<Map<String, dynamic>> getProfile() async => {};
  @override
  Future<Map<String, dynamic>> getInsights() async => {};
  @override
  Future<List<String>> availableDays() async => [if (days) todayLabel()];
  @override
  Future<Map<String, dynamic>> getToday() async => !days
      ? {}
      : {
          'status': {'today_day': todayLabel(), 'activity_state': 'ready'},
          'daily': {
            'steps': {'value': 820, 'confidence': .8, 'tier': 'ESTIMATE'},
          },
        };
  @override
  Future<Map<String, dynamic>> getChart(String m,
          {int? from,
          int? to,
          Set<String> signals = const {},
          Set<String> extra = const {}}) async =>
      {'points': []};
  @override
  Future<Map<String, dynamic>> getWorkouts({String range = 'month'}) async =>
      {'workouts': []};
  @override
  Future<Map<String, dynamic>> getRecords() async => {};
  @override
  Future<Map<String, dynamic>> getDaySleepV2(String d) async => {};
  @override
  Future<Map<String, dynamic>> getDayHeart(String d) async => {};
  @override
  Future<Map<String, dynamic>> getDayTimeline(String d) async => {};
}

void main() {
  setUpAll(loadFonts);

  for (final days in [true, false]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
          'same spot on all four tabs, ${days ? 'a' : 'no'} day, ${scale}x',
          (t) async {
        SharedPreferences.setMockInitialValues({});
        await Prefs.ensureLoaded();
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

        final spots = <ShellDomain, Rect>{};
        for (final (tab, screen) in <(ShellDomain, Widget)>[
          (ShellDomain.values[0], const HomeScreen()),
          (ShellDomain.values[1], const SleepTab()),
          (ShellDomain.values[2], const WorkoutScreen()),
          (ShellDomain.values[3], const HealthScreen()),
        ]) {
          final app = AppState.forTesting()..repo = _Repo(days: days);
          app.device.batteryPct = 97;
          await t.pumpWidget(MultiProvider(
            key: ValueKey(tab),
            providers: [
              ChangeNotifierProvider<AppState>.value(value: app),
              ChangeNotifierProvider<LocaleController>.value(
                  value: LocaleController.seed(null)),
              ChangeNotifierProvider<UnitsController>.value(
                  value: UnitsController.seed(UnitSystem.metric)),
            ],
            child: MaterialApp(
              theme: buildTheme(Brightness.dark),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: AppShell(initial: tab, builder: (c, d) => screen),
            ),
          ));
          // While loading, and once loaded.
          final first = t.getRect(find.byType(ProfileAvatar));
          for (var i = 0; i < 10; i++) {
            await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 30)));
            await t.pump(const Duration(milliseconds: 300));
          }
          spots[tab] = t.getRect(find.byType(ProfileAvatar));
          expect(first, spots[tab], reason: '$tab moved while loading');
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 1));
        }
        expect(spots.values.toSet(), hasLength(1), reason: '$spots');
      });
    }
  }
}
