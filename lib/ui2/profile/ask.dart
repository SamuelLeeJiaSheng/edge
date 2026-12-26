// Asking from the strap: what it does, which AI app answers, the Shortcuts
// steps, and the few settings it has.
//
// The conversation is the AI app's, start to finish, and it stays there. This
// app only sends the signal (see AskAi), so nothing here can show a chat, and
// nothing here claims the shortcut ran: the app cannot see that.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../gestures/ask_ai.dart';
import '../../integrations/strap_note.dart';
import '../../l10n/app_localizations.dart';
import '../../notify/notification_service.dart';
import '../../platform/device_actions.dart';
import '../../state/clock_format.dart' show formatClockOf;
import '../pairing/pair_widgets.dart';
import '../ui2.dart';
import 'numbers.dart';
import 'profile.dart' show OnOffSwitch, goto;

/// The introduction until an AI app was picked, the settings after.
class AskScreen extends StatefulWidget {
  const AskScreen({super.key});

  @override
  State<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends State<AskScreen> {
  bool _earphones = false;
  String _me = 'Strap New';
  late final AppLifecycleListener _resumed;

  @override
  void initState() {
    super.initState();
    _resumed = AppLifecycleListener(onResume: _look);
    _look();
    PackageInfo.fromPlatform().then((i) {
      if (mounted && i.appName.isNotEmpty) setState(() => _me = i.appName);
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _resumed.dispose();
    super.dispose();
  }

  Future<void> _look() async {
    final on = await DeviceActions.earphonesConnected();
    if (mounted) setState(() => _earphones = on);
  }

  Future<void> _pick() async {
    final a = await showModalBottomSheet<AskApp>(
      context: context,
      backgroundColor: P.of(context).card,
      sheetAnimationStyle: sheetMotion(context),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(R.xxl))),
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const AskAppSheet(),
    );
    if (a == null || !mounted) return;
    AskAi.app = a;
    // Without this the strap has no way to signal the shortcut.
    await NotificationService.instance.ensurePermission();
    if (!mounted) return;
    if (!AskAi.isSetUp(a)) {
      AskAi.markSetUp(a);
      await goto(context, AskSteps(app: a, me: _me));
    }
  }

  @override
  Widget build(BuildContext c) => ValueListenableBuilder(
        valueListenable: AskAi.revision,
        builder: (c, _, _) => switch (AskAi.app) {
          null => AskIntro(me: _me, onSetUp: _pick),
          final a => AskSettings(
              app: a, me: _me, earphones: _earphones, onChange: _pick),
        },
      );
}

/// Four parts, one job each.
class AskIntro extends StatelessWidget {
  final String me;
  final VoidCallback onSetUp;
  const AskIntro({super.key, required this.me, required this.onSetUp});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final parts = [
      (LucideIcons.watch, C.green, l?.gesturesYourStrap ?? 'Your strap',
          l?.askStrapJob ?? 'Buzzes when ready'),
      (LucideIcons.heart, C.red, me,
          l?.askAppJob ?? 'Checks your earphones'),
      (LucideIcons.messageCircle, C.amber, l?.askYourAiApp ?? 'Your AI app',
          l?.askAiJob ?? 'Answers, keeps the chat'),
      (LucideIcons.headphones, null, l?.askEarphones ?? 'Your earphones',
          l?.askEarphonesJob ?? 'Only you hear it'),
    ];
    return SetupPage(
      title: l?.askTitle ?? 'Ask from your strap',
      accent: C.amber,
      footer: Column(mainAxisSize: MainAxisSize.min, children: [
        SetupButton(l?.askSetUp ?? 'Set it up',
            color: C.amber, onTap: onSetUp),
        const SizedBox(height: S.x3),
        Text(
          l?.askSetUpNote ?? 'A few minutes, in Shortcuts',
          textAlign: TextAlign.center,
          style: F.cap.copyWith(color: p.ink2),
        ),
      ]),
      children: [
        Text(l?.askLead ?? 'Double tap, talk, listen.',
            style: setupTitle(c, F.t1)),
        const SizedBox(height: S.x5),
        Surface(
          child: Column(children: [
            for (final (i, (icon, color, title, job)) in parts.indexed) ...[
              if (i > 0) const SizedBox(height: S.x5),
              Row(children: [
                SetupTile(icon, color: color),
                const SizedBox(width: S.x4),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: F.head.copyWith(color: p.ink)),
                        Text(job, style: F.body.copyWith(color: p.ink2)),
                      ]),
                ),
              ]),
            ],
          ]),
        ),
      ],
    );
  }
}

/// Pops with the app that was picked, or null.
class AskAppSheet extends StatefulWidget {
  const AskAppSheet({super.key});

  @override
  State<AskAppSheet> createState() => _AskAppSheetState();
}

class _AskAppSheetState extends State<AskAppSheet> {
  AskApp _on = AskAi.app ?? AskApp.values.first;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(S.x5, S.x6, S.x5, S.x4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l?.askChooseTitle ?? 'Which AI answers?',
              style: setupTitle(c, F.t1)),
          const SizedBox(height: S.x5),
          for (final a in AskApp.values)
            Padding(
              padding: const EdgeInsets.only(bottom: S.x2),
              child: Pressable(
                onTap: () => setState(() => _on = a),
                semanticLabel: '${a.label}.'
                    '${a == _on ? (l?.settingsSelectedSuffix ?? ' Selected.') : ''}',
                child: Container(
                  padding: const EdgeInsets.all(S.x3),
                  decoration: BoxDecoration(
                    color: p.card2,
                    borderRadius: R.rLg,
                    border: Border.all(
                        width: 1.5, color: a == _on ? p.on(C.amber) : p.card2),
                  ),
                  child: Row(children: [
                  AskMark(a),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.label, style: F.head.copyWith(color: p.ink)),
                          Text(l?.askWorksLocked ?? 'Real conversation',
                              style: F.cap.copyWith(color: p.on(C.green))),
                        ]),
                  ),
                  const SizedBox(width: S.x2),
                  Icon(a == _on ? LucideIcons.circleDot : LucideIcons.circle,
                      size: 22, color: a == _on ? p.on(C.amber) : p.ink3),
                  ]),
                ),
              ),
            ),
          const SizedBox(height: S.x3),
          SetupButton(l?.askUse(_on.label) ?? 'Use ${_on.label}',
              color: C.amber, onTap: () => Navigator.of(c).pop(_on)),
          const SizedBox(height: S.x3),
          Center(
            child: Text(
                l?.askNextOpens(_on.label) ??
                    'Next double tap opens ${_on.label}',
                textAlign: TextAlign.center,
                style: F.cap.copyWith(color: p.ink2)),
          ),
        ]),
      ),
    );
  }
}

/// What to do in the Shortcuts app, for [app].
class AskSteps extends StatelessWidget {
  final AskApp app;
  final String me;
  const AskSteps({super.key, required this.app, required this.me});

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    final ai = app.label;
    final steps = [
      l?.askStepMake(me, app.action, ai) ??
          'In Shortcuts, make a shortcut: Buzz Band from $me, then ${app.action} from $ai.',
      l?.askStepWhen(me) ??
          'Run it when $me sends a notification. Automation on, Notify off.',
      l?.askStepFilter(app.signal, me) ??
          'Add Filter: title contains ${app.signal}. Without it, every $me alert starts a chat.',
      l?.askStepLocked ??
          'Tap ⓘ, then Privacy. Allow Running When Locked on, Confirm Before Run off.',
      // A locked phone hides the title the filter looks at.
      l?.askStepPreviews(me) ??
          'In iPhone Settings, Notifications, $me: Show Previews, Always.',
      if (app == AskApp.chatgpt)
        l?.askStepChatgpt ??
            'In ChatGPT, Settings, Voice: Background Conversations on.',
      l?.askStepTry ?? 'Lock your phone, double tap, talk after the buzz.',
    ];
    return SetupPage(
      title: l?.askStepsTitle(ai) ?? 'Set up $ai',
      accent: C.amber,
      footer: Column(mainAxisSize: MainAxisSize.min, children: [
        SetupButton(l?.askOpenShortcuts ?? 'Open Shortcuts',
            color: C.amber, onTap: () => launchUrl(Uri.parse('shortcuts://'))),
        const SizedBox(height: S.x2),
        SetupButton(l?.askCopyFilter(app.signal) ?? 'Copy “${app.signal}”',
            icon: LucideIcons.copy,
            soft: true,
            onTap: () => askCopy(c, app.signal)),
      ]),
      children: [
        Surface(
          child: Column(children: [
            for (final (i, s) in steps.indexed)
              PairStepRow(i + 1, s, color: C.amber),
          ]),
        ),
      ],
    );
  }
}

/// Every setting asking has, in one place.
class AskSettings extends StatelessWidget {
  final AskApp app;
  final String me;
  final bool earphones;
  final VoidCallback onChange;
  const AskSettings(
      {super.key,
      required this.app,
      required this.me,
      required this.earphones,
      required this.onChange});

  String _last(BuildContext c, AppLocalizations? l) {
    final last = AskAi.last;
    if (last == null) return l?.askNeverUsed ?? 'Not used yet';
    final (at, how) = last;
    final time = DateUtils.isSameDay(at, DateTime.now())
        ? formatClockOf(at)
        : MaterialLocalizations.of(c).formatShortMonthDay(at);
    return switch (how) {
      AskOutcome.sent => l?.askLastSent(time) ?? 'Last used $time',
      AskOutcome.noEarphones => l?.askLastNoEarphones(time) ??
          '$time: no earphones, not started',
      AskOutcome.notificationsOff => l?.askLastNoNotifications(time) ??
          '$time: notifications off, not started',
    };
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final line = Divider(color: p.line, height: 1);
    const pad = EdgeInsets.symmetric(horizontal: S.x4);
    return SetupPage(
      title: l?.askSettingsTitle ?? 'Asking',
      accent: C.amber,
      children: [
        Surface(
          onTap: onChange,
          semanticLabel:
              '${l?.askYourAiApp ?? 'Your AI app'}: ${app.label}. ${l?.askChange ?? 'Change'}',
          child: Row(children: [
            AskMark(app),
            const SizedBox(width: S.x3),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l?.askYourAiApp ?? 'Your AI app',
                        style: F.cap.copyWith(color: p.ink2)),
                    Text(app.label, style: F.head.copyWith(color: p.ink)),
                  ]),
            ),
            const SizedBox(width: S.x2),
            // The word has no room beside the name at large text sizes.
            if (bigText(c))
              Icon(LucideIcons.chevronRight, size: 18, color: p.ink3)
            else
              Text(l?.askChange ?? 'Change',
                  style: F.body.copyWith(
                      color: p.on(C.amber), fontWeight: FontWeight.w600)),
          ]),
        ),
        const SizedBox(height: S.x3),
        Surface(
          pad: pad,
          child: Column(children: [
            AskRow(
              icon: LucideIcons.watch,
              title: l?.askStrapRow ?? 'Strap and earphones',
              sub: _last(c, l),
              trailing: Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
              onTap: () => goto(c, AskSteps(app: app, me: me)),
            ),
            line,
            ValueListenableBuilder(
              valueListenable: StrapNote.revision,
              builder: (c, _, _) => AskRow(
                icon: LucideIcons.heart,
                color: C.red,
                title: l?.numTitle ?? 'Your numbers',
                sub: noteStatus(c),
                trailing:
                    Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
                onTap: () => goto(c, NumbersScreen(me: me)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: S.x3),
        Surface(
          pad: pad,
          child: Column(children: [
            AskRow(
              icon: LucideIcons.headphones,
              title: l?.askOnlyEarphones ?? 'Only with earphones',
              sub: earphones
                  ? (l?.askEarphonesOn ?? 'Connected now')
                  : (l?.askEarphonesOff ?? 'Not connected now'),
              trailing: OnOffSwitch(on: AskAi.earphonesOnly),
              onTap: () => AskAi.earphonesOnly = !AskAi.earphonesOnly,
            ),
            line,
            AskRow(
              icon: LucideIcons.circleStop,
              title: l?.askFinish ?? 'To finish',
              sub: l?.askFinishSub(app.label) ?? 'In ${app.label}',
            ),
            line,
            AskRow(
              icon: LucideIcons.lock,
              color: C.green,
              title: l?.askHears ?? 'Your AI hears what you say',
            ),
          ]),
        ),
        const SizedBox(height: S.x3),
        Surface(
          pad: pad,
          child: AskRow(
            icon: LucideIcons.copy,
            title: l?.askCopyNumbers ?? 'Copy today’s numbers',
            onTap: () async {
              final n = await DeviceActions.todaysNumbers();
              if (c.mounted) await askCopy(c, n);
            },
          ),
        ),
      ],
    );
  }
}

/// Puts [text] on the clipboard and says so; null says there was nothing.
Future<void> askCopy(BuildContext c, String? text) async {
  if (text != null) await Clipboard.setData(ClipboardData(text: text));
  if (!c.mounted) return;
  final l = AppLocalizations.of(c);
  ScaffoldMessenger.of(c)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
        content: Text(text == null
            ? (l?.askNoNumbers ?? 'No numbers for today yet')
            : (l?.askCopied ?? 'Copied'))));
}

/// The short word under "Your numbers": when, off, or what went wrong.
String noteStatus(BuildContext c) {
  final l = AppLocalizations.of(c);
  if (!StrapNote.on) return l?.numOff ?? 'Off';
  final at = StrapNote.last;
  if (StrapNote.failed || at == null) {
    return l?.numFailed ?? 'Couldn’t write. Check calendar access.';
  }
  final time = DateUtils.isSameDay(at, DateTime.now())
      ? formatClockOf(at)
      : MaterialLocalizations.of(c).formatShortMonthDay(at);
  return l?.numUpdated(time) ?? 'Updated $time';
}

/// An app's initials: its real icon is not ours to draw.
class AskMark extends StatelessWidget {
  final AskApp app;
  const AskMark(this.app, {super.key});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: p.track, borderRadius: R.rMd),
      child: Text(app == AskApp.claude ? 'Cl' : 'C',
          textScaler: TextScaler.noScaling,
          style: F.head.copyWith(color: p.ink)),
    );
  }
}

class AskRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String? sub;
  final Widget? trailing;
  final VoidCallback? onTap;
  const AskRow(
      {super.key,
      required this.icon,
      required this.title,
      this.sub,
      this.color = C.amber,
      this.trailing,
      this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: S.x3),
      child: Row(children: [
        SetupTile(icon, color: color, size: 40),
        const SizedBox(width: S.x3),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: F.body
                    .copyWith(color: p.ink, fontWeight: FontWeight.w600)),
            if (sub != null)
              Text(sub!, style: F.cap.copyWith(color: p.ink2)),
          ]),
        ),
        if (trailing != null) ...[const SizedBox(width: S.x2), trailing!],
      ]),
    );
    return onTap == null
        ? row
        : Pressable(onTap: onTap, semanticLabel: [title, ?sub].join('. '), child: row);
  }
}
