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
import '../../l10n/app_localizations.dart';
import '../../notify/notification_service.dart';
import '../../platform/device_actions.dart';
import '../../state/clock_format.dart' show formatClockOf;
import '../pairing/pair_widgets.dart';
import '../ui2.dart';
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
    if (mounted) await goto(context, AskSteps(app: a, me: _me));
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
          l?.askStrapJob ?? 'Starts it, then buzzes to say go'),
      (LucideIcons.heart, C.red, me,
          l?.askAppJob ?? 'Checks your earphones are in'),
      (LucideIcons.messageCircle, C.amber, l?.askYourAiApp ?? 'Your AI app',
          l?.askAiJob ?? 'Talks with you, and keeps the chat'),
      (LucideIcons.headphones, null, l?.askEarphones ?? 'Your earphones',
          l?.askEarphonesJob ?? 'Play it, only to you'),
    ];
    return SetupPage(
      title: l?.askTitle ?? 'Ask from your strap',
      accent: C.amber,
      footer: Column(mainAxisSize: MainAxisSize.min, children: [
        SetupButton(l?.askSetUp ?? 'Set it up',
            color: C.amber, onTap: onSetUp),
        const SizedBox(height: S.x3),
        Text(
          l?.askSetUpNote ??
              'Once only, a few minutes, in Apple’s Shortcuts app',
          textAlign: TextAlign.center,
          style: F.cap.copyWith(color: p.ink2),
        ),
      ]),
      children: [
        Text(
            l?.askLead ??
                'Double tap, talk, listen. Your phone stays in your pocket.',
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
          Text(l?.askChooseTitle ?? 'Which AI do you use?',
              style: setupTitle(c, F.t1)),
          const SizedBox(height: S.x1),
          Text(l?.askChooseBody ?? 'Double tap your strap to talk to it.',
              style: F.body.copyWith(color: p.ink2)),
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
                  _Mark(a),
                  const SizedBox(width: S.x3),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(a.label, style: F.head.copyWith(color: p.ink)),
                          Text(
                              l?.askWorksLocked ??
                                  'Starts while your phone is locked',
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
          const SizedBox(height: S.x2),
          Text(
            l?.askNotListed ??
                'Gemini, DeepSeek and Qwen aren’t listed because they can’t start while your phone is locked.',
            style: F.cap.copyWith(color: p.ink2),
          ),
          const SizedBox(height: S.x5),
          SetupButton(l?.askUse(_on.label) ?? 'Use ${_on.label}',
              color: C.amber, onTap: () => Navigator.of(c).pop(_on)),
          const SizedBox(height: S.x3),
          Center(
            child: Text(l?.askChangeLater ?? 'You can change this any time',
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
          'In Shortcuts, make a new shortcut. Add Buzz Band from $me, then ${app.action} from $ai.',
      l?.askStepWhen(me) ??
          'Set it to run when you receive a notification from $me. Turn Automation on and Notify off.',
      l?.askStepFilter(AskAi.title, me) ??
          'Tap Add Filter and match the title ${AskAi.title}. Without it, every alert from $me starts a chat.',
      l?.askStepLocked ??
          'Tap ⓘ, then Privacy, and turn on Allow Running When Locked.',
      if (app == AskApp.chatgpt)
        l?.askStepChatgpt ??
            'In ChatGPT, open Settings, then Voice, and turn on Background Conversations.',
      l?.askStepTry ??
          'Put your earphones in, lock your phone and double tap your strap. When it buzzes, talk.',
    ];
    return SetupPage(
      title: l?.askStepsTitle(ai) ?? 'Set up $ai',
      accent: C.amber,
      footer: Column(mainAxisSize: MainAxisSize.min, children: [
        SetupButton(l?.askOpenShortcuts ?? 'Open Shortcuts',
            color: C.amber, onTap: () => launchUrl(Uri.parse('shortcuts://'))),
        const SizedBox(height: S.x2),
        SetupButton(l?.askCopyFilter(AskAi.title) ?? 'Copy “${AskAi.title}”',
            icon: LucideIcons.copy,
            soft: true,
            onTap: () => _copy(c, AskAi.title)),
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
      AskOutcome.sent => l?.askLastSent(time) ?? 'Last signal sent $time',
      AskOutcome.noEarphones => l?.askLastNoEarphones(time) ??
          '$time: no earphones found, so nothing started',
      AskOutcome.notificationsOff => l?.askLastNoNotifications(time) ??
          '$time: notifications are off, so nothing started',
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
            _Mark(app),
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
            _Row(
              icon: LucideIcons.watch,
              title: l?.gesturesNavTitle ?? 'Double-tap',
              sub: _last(c, l),
            ),
            line,
            _Row(
              icon: LucideIcons.listChecks,
              title: l?.askStepsAgain ?? 'Setup steps',
              sub: l?.askStepsAgainSub ?? 'In Apple’s Shortcuts app',
              trailing: Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
              onTap: () => goto(c, AskSteps(app: app, me: me)),
            ),
          ]),
        ),
        const SizedBox(height: S.x3),
        Surface(
          pad: pad,
          child: Column(children: [
            _Row(
              icon: LucideIcons.headphones,
              title: l?.askOnlyEarphones ?? 'Only with earphones',
              sub: earphones
                  ? (l?.askEarphonesOn ?? 'Connected now')
                  : (l?.askEarphonesOff ?? 'Not connected now'),
              trailing: OnOffSwitch(on: AskAi.earphonesOnly),
              onTap: () => AskAi.earphonesOnly = !AskAi.earphonesOnly,
            ),
            line,
            _Row(
              icon: LucideIcons.circleStop,
              title: l?.askFinish ?? 'To finish',
              sub: l?.askFinishSub(app.label) ?? 'End it in ${app.label}',
            ),
            line,
            _Row(
              icon: LucideIcons.lock,
              color: C.green,
              title: l?.askPrivacyTitle(me) ?? '$me sends nothing',
              sub: l?.askPrivacy(app.label) ??
                  '${app.label} hears only what you say.',
            ),
          ]),
        ),
        const SizedBox(height: S.x3),
        Surface(
          pad: pad,
          child: _Row(
            icon: LucideIcons.copy,
            title: l?.askCopyNumbers ?? 'Copy today’s numbers',
            sub: l?.askCopyNumbersSub ?? 'A voice chat doesn’t include them',
            onTap: () async {
              final n = await DeviceActions.todaysNumbers();
              if (c.mounted) await _copy(c, n);
            },
          ),
        ),
      ],
    );
  }
}

/// Puts [text] on the clipboard and says so; null says there was nothing.
Future<void> _copy(BuildContext c, String? text) async {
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

/// An app's initials: its real icon is not ours to draw.
class _Mark extends StatelessWidget {
  final AskApp app;
  const _Mark(this.app);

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

class _Row extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title, sub;
  final Widget? trailing;
  final VoidCallback? onTap;
  const _Row(
      {required this.icon,
      required this.title,
      required this.sub,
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
            Text(sub, style: F.cap.copyWith(color: p.ink2)),
          ]),
        ),
        if (trailing != null) ...[const SizedBox(width: S.x2), trailing!],
      ]),
    );
    return onTap == null
        ? row
        : Pressable(onTap: onTap, semanticLabel: '$title. $sub', child: row);
  }
}
