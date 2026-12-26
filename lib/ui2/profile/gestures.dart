// What a double-tap on the band does.
//
// The engine for this shipped a long time ago — the event decode, the recency
// and debounce guards, the persisted mapping, the native channel — and then the
// screen that sets it died with the old `lib/ui` tree. So the mapping sat on its
// `none` default with nothing able to change it: a feature that ran on every
// live event and could never do anything. This is the missing half.
//
// The list is not a fixed menu. It is whatever THIS phone said it can actually
// do — `GestureSettings.supported`, seeded from `DeviceActions.capabilities()`.
// An action drawn here and then silently doing nothing is worse than one that
// was never offered: iOS cannot touch system volume or a third-party player, and
// only Android has the Tasker broadcast, so on an iPhone those are simply not in
// the list. When native answers with nothing at all, the phone actions are
// absent AND SAY SO, rather than leaving a gap to guess at.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';

import '../../gestures/ask_ai.dart';
import '../../gestures/device_action.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';
import '../ui2.dart';
import '../guides/help_entry.dart';
import 'ask.dart';
import 'profile.dart';

class BandGestures extends StatelessWidget {
  const BandGestures({super.key});

  @override
  Widget build(BuildContext c) {
    // `gestureSettings` is a ChangeNotifier the dispatcher reads live, so the
    // screen listens to the same object rather than keeping its own copy —
    // picking an action has to move the thing the band is about to consult.
    final g = c.read<AppState>().gestureSettings;
    return ListenableBuilder(
      listenable: g,
      builder: (c, _) => BandGesturesView(
        chosen: g.doubleTap,
        supported: g.supported,
        onPick: (a) {
          g.setDoubleTap(a);
          // Ask does nothing until its shortcut exists, so go and make it.
          if (a == DeviceAction.ask && AskAi.app == null) {
            goto(c, const AskScreen());
          }
        },
        strap: const _StrapCard(),
      ),
    );
  }
}

class BandGesturesView extends StatelessWidget {
  final DeviceAction chosen;

  /// What this phone can do. Always contains [DeviceAction.none].
  final Set<DeviceAction> supported;

  final ValueChanged<DeviceAction>? onPick;

  /// The paired strap, above the choices. Null where there is no app state.
  final Widget? strap;

  const BandGesturesView({
    super.key,
    required this.chosen,
    required this.supported,
    this.onPick,
    this.strap,
  });

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    // Enum order, filtered to this phone: nothing first (it is the default and
    // the way back out), then the in-app actions, then whatever the OS offered.
    final offered = [
      DeviceAction.none,
      ...DeviceAction.values.where((a) => a.isInApp && supported.contains(a)),
      ...DeviceAction.values.where((a) => a.isNative && supported.contains(a)),
    ];
    final noPhoneActions = !offered.any((a) => a.isNative);

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: S.x4),
            child: NavBar(strap == null
                ? (l?.gesturesNavTitle ?? 'Double-tap')
                : (l?.gesturesStrapAndGlasses ?? 'Strap and glasses')),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(S.x4, 0, S.x4, S.x10),
              children: [
                ?strap,
                Section(
                  l?.gesturesSectionTitle ?? 'Double tap',
                  Surface(
                    child: Text(
                      [
                        // Those two end a running workout instead.
                        if (chosen == DeviceAction.ask ||
                            chosen == DeviceAction.workoutToggle)
                          l?.gesturesFinishesWorkout ??
                              'During workouts, finishes the workout.',
                        l?.gesturesSectionBody ??
                            'Works only while the app is connected.',
                      ].join(' '),
                      style: F.body.copyWith(color: p.ink2, height: 1.4),
                    ),
                  ),
                ),
                settingsGroup(c, l?.gesturesItDoesTitle ?? 'It does', [
                  for (final a in offered)
                    _ActionRow(
                      action: a,
                      selected: a == chosen,
                      onTap: onPick == null ? null : () => onPick!(a),
                    ),
                ]),
                if (chosen == DeviceAction.ask) ...[
                  const SizedBox(height: S.x3),
                  const _AskRow(),
                ],
                if (noPhoneActions) ...[
                  const SizedBox(height: S.x5),
                  Section(
                    l?.gesturesPhoneActionsUnavailableTitle ??
                        'Phone actions unavailable',
                    Surface(
                      child: Text(
                        l?.gesturesPhoneActionsUnavailableBody ??
                            'Close and reopen the app to try again.',
                        style: F.body.copyWith(color: p.ink2, height: 1.4),
                      ),
                    ),
                  ),
                ],
                if (strap != null) ...[
                  const SizedBox(height: S.x5),
                  Surface(
                    child: _Thing(
                        icon: LucideIcons.glasses,
                        // A product name, the same in every language.
                        title: 'HY16',
                        sub: l?.gesturesGlassesLater ??
                            'Can’t connect yet'),
                  ),
                ],
                HelpReportFooter(onHelp: () => openHelp(c)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// The way into Ask's own settings, there while Ask is the choice.
class _AskRow extends StatelessWidget {
  const _AskRow();

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    return Surface(
      pad: const EdgeInsets.symmetric(horizontal: S.x4),
      child: ValueListenableBuilder(
        valueListenable: AskAi.revision,
        builder: (c, _, _) => SetRow(LucideIcons.headphones, C.amber,
            l?.askSettingsTitle ?? 'Asking',
            sub: AskAi.app?.label ?? (l?.askNotSetUp ?? 'Not set up yet'),
            onTap: () => goto(c, const AskScreen())),
      ),
    );
  }
}

/// One choice. Label, what it does, and a tick when it is the live mapping.
class _ActionRow extends StatelessWidget {
  final DeviceAction action;
  final bool selected;
  final VoidCallback? onTap;

  const _ActionRow({required this.action, required this.selected, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final blurb = action.localizedBlurb(c);
    return Pressable(
      onTap: onTap,
      semanticLabel: '${action.localizedLabel(c)}.'
          '${blurb.isEmpty ? '' : ' $blurb'}'
          '${selected ? (l?.settingsSelectedSuffix ?? ' Selected.') : ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(children: [
          // THE ROW RULE (see SetRow): exactly one flexible child, so every
          // tick in the list lands on the same right edge. Two would split the
          // width by ratio instead.
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(action.localizedLabel(c),
                  style: F.body.copyWith(
                      color: p.ink,
                      fontWeight: selected ? FontWeight.w600 : null)),
              if (blurb.isNotEmpty)
                Text(blurb, style: F.over.copyWith(color: p.ink3)),
            ]),
          ),
          const SizedBox(width: S.x2),
          Icon(selected ? LucideIcons.circleDot : LucideIcons.circle,
              size: 22, color: selected ? p.on(C.green) : p.ink3),
        ]),
      ),
    );
  }
}

/// Whether the strap is there, and how much charge it last reported.
class _StrapCard extends StatelessWidget {
  const _StrapCard();

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final on = c.select<AppState, bool>((a) => a.isConnected);
    final pct = c.select<AppState, double?>((a) => a.device.batteryPct);
    return Surface(
      child: _Thing(
        icon: LucideIcons.watch,
        title: l?.gesturesYourStrap ?? 'Strap',
        sub: on
            ? (l?.devicesConnected ?? 'Connected')
            : (l?.devicesNotConnected ?? 'Not connected'),
        subInk: on ? p.on(C.green) : p.ink2,
        trailing: pct == null
            ? null
            : Text('${pct.round()}%', style: F.n24.copyWith(color: p.ink)),
      ),
    );
  }
}

class _Thing extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final Color? subInk;
  final Widget? trailing;
  const _Thing(
      {required this.icon,
      required this.title,
      required this.sub,
      this.subInk,
      this.trailing});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Row(children: [
      Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(color: p.card2, borderRadius: R.rMd),
        child: Icon(icon, size: 26, color: p.ink),
      ),
      const SizedBox(width: S.x3),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: F.head.copyWith(color: p.ink)),
          Text(sub, style: F.cap.copyWith(color: subInk ?? p.ink2)),
        ]),
      ),
      ?trailing,
    ]);
  }
}
