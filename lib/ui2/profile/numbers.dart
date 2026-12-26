// Your numbers, for any AI: what it is, setting it up, what is shared, and
// today's note as it is written. The note itself is StrapNote's.

import 'package:device_calendar/device_calendar.dart' show Calendar;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/day_label.dart';
import '../../gestures/ask_ai.dart';
import '../../integrations/strap_note.dart';
import '../../l10n/app_localizations.dart';
import '../pairing/pair_widgets.dart';
import '../ui2.dart';
import 'ask.dart';
import 'profile.dart' show OnOffSwitch, goto;

const _card = EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x2);

/// The introduction until a calendar was picked, what is shared after.
class NumbersScreen extends StatelessWidget {
  final String me;
  const NumbersScreen({super.key, required this.me});

  @override
  Widget build(BuildContext c) => ValueListenableBuilder(
        valueListenable: StrapNote.revision,
        builder: (c, _, _) => StrapNote.on
            ? NumbersShared(
                calendar: StrapNote.calendarName, share: StrapNote.share)
            : NumbersIntro(me: me),
      );
}

class NumbersIntro extends StatelessWidget {
  final String me;
  const NumbersIntro({super.key, required this.me});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return SetupPage(
      title: l?.numTitle ?? 'Your numbers',
      accent: C.amber,
      footer: SetupButton(l?.askSetUp ?? 'Set it up',
          color: C.amber, onTap: () => goto(c, const NumbersSetup())),
      children: [
        Text(l?.numLead ?? 'Ask any AI how you slept.',
            style: setupTitle(c, F.t1)),
        const SizedBox(height: S.x5),
        Surface(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (i, q) in [
              l?.numAsk1 ?? 'How did I sleep?',
              l?.numAsk2 ?? 'Should I train hard today?',
            ].indexed) ...[
              if (i > 0) const SizedBox(height: S.x3),
              Text('“$q”', style: F.head.copyWith(color: p.ink)),
            ],
          ]),
        ),
        const SizedBox(height: S.x3),
        Surface(
          pad: _card,
          child: Column(children: [
            AskRow(
                icon: LucideIcons.heart,
                color: C.red,
                title: me,
                sub: l?.numAppJob ?? 'Writes one daily note'),
            AskRow(
                icon: LucideIcons.calendar,
                title: l?.numCalendar ?? 'Your calendar',
                sub: l?.numCalendarJob ?? 'One line a day'),
            AskRow(
                icon: LucideIcons.messageCircle,
                title: l?.numBoth ?? 'Claude or ChatGPT',
                sub: l?.numAiJob ?? 'Reads it when asked'),
          ]),
        ),
      ],
    );
  }
}

/// Pick a calendar, connect the AI app, give it one line. Nothing is written
/// before "Done".
class NumbersSetup extends StatefulWidget {
  const NumbersSetup({super.key});

  @override
  State<NumbersSetup> createState() => _NumbersSetupState();
}

class _NumbersSetupState extends State<NumbersSetup> {
  List<Calendar> _cals = const [];
  String? _picked;
  bool _asked = false, _allowed = false, _busy = false;
  late final AppLifecycleListener _resumed;

  @override
  void initState() {
    super.initState();
    // Back from Settings with access, or with a new account.
    _resumed = AppLifecycleListener(onResume: _look);
    _look();
  }

  @override
  void dispose() {
    _resumed.dispose();
    super.dispose();
  }

  Future<void> _look({bool ask = false}) async {
    List<Calendar>? cals;
    try {
      cals = await StrapNote.calendars(ask: ask);
    } catch (e) {
      debugPrint('[numbers] calendars: $e');
    }
    if (!mounted) return;
    setState(() {
      _asked = _asked || ask;
      _allowed = cals != null;
      _cals = [
        ...?cals?.where(StrapNote.isGoogle),
        ...?cals?.where((c) => !StrapNote.isGoogle(c)),
      ];
      if (!_cals.any((c) => c.id == _picked)) {
        // Only a Google one is picked for the user: it is what both apps read.
        _picked = _cals.where(StrapNote.isGoogle).firstOrNull?.id;
      }
    });
  }

  Future<void> _done() async {
    final cal = _cals.where((c) => c.id == _picked).firstOrNull;
    if (cal == null || _busy) return;
    setState(() => _busy = true);
    final ok = await StrapNote.start(cal);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      final l = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(l?.numFailed ??
              'Couldn’t write. Check calendar access.')));
    }
    // Back to NumbersScreen, which now shows what is shared.
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final line = Divider(color: p.line, height: 1);
    return SetupPage(
      title: l?.askSetUp ?? 'Set it up',
      accent: C.amber,
      footer: SetupButton(l?.numDone ?? 'Done',
          color: C.amber, onTap: _picked == null || _busy ? null : _done),
      children: [
        Text(l?.numSteps ?? 'Three steps, just once.',
            style: setupTitle(c, F.t1)),
        const SizedBox(height: S.x5),
        _Step(l?.numStep1 ?? '1. Pick a calendar', children: [
          if (!_allowed) ...[
            if (_asked) ...[
              Text(l?.numDenied ?? 'Calendar access is off.',
                  style: F.body.copyWith(color: p.ink2)),
              const SizedBox(height: S.x3),
            ],
            SetupButton(
                _asked
                    ? (l?.numOpenSettings ?? 'Open Settings')
                    : (l?.numAllow ?? 'Allow calendars'),
                soft: true,
                onTap: _asked
                    ? () => launchUrl(Uri.parse('app-settings:'))
                    : () => _look(ask: true)),
          ] else ...[
            for (final (i, cal) in _cals.indexed) ...[
              if (i > 0) line,
              _Pick(
                  name: cal.name ?? '',
                  account: cal.accountName ?? '',
                  on: cal.id == _picked,
                  onTap: () => setState(() => _picked = cal.id)),
            ],
            if (!_cals.any(StrapNote.isGoogle)) ...[
              if (_cals.isNotEmpty) line,
              const SizedBox(height: S.x3),
              Text(
                  l?.numNoGoogle ??
                      'Google missing? iPhone Settings, Apps, Calendar, Calendar Accounts, Add Account.',
                  style: F.cap.copyWith(color: p.ink2)),
            ],
          ],
        ]),
        const SizedBox(height: S.x3),
        _Step(l?.numStep2 ?? '2. Connect your AI',
            sub: l?.numSeesAll ?? 'It can see all your calendars.',
            children: [
              for (final (i, (app, url)) in const [
                (AskApp.claude, 'https://claude.ai/customize/connectors'),
                (AskApp.chatgpt, 'https://chatgpt.com/plugins'),
              ].indexed) ...[
                if (i > 0) line,
                Pressable(
                  onTap: () => launchUrl(Uri.parse(url),
                      mode: LaunchMode.externalApplication),
                  semanticLabel: '${l?.numOpen ?? 'Open'} ${app.label}',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: S.x3),
                    child: Row(children: [
                      AskMark(app),
                      const SizedBox(width: S.x3),
                      Expanded(
                          child: Text(app.label,
                              style: F.head.copyWith(color: p.ink))),
                      Text(l?.numOpen ?? 'Open',
                          style: F.body.copyWith(
                              color: p.on(C.amber),
                              fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ),
              ],
            ]),
        const SizedBox(height: S.x3),
        _Step(l?.numStep3 ?? '3. Tell your AI',
            sub: l?.numPaste ?? 'Paste this in its saved instructions.',
            children: [
              Text(StrapNote.aiLine, style: F.cap.copyWith(color: p.ink)),
              const SizedBox(height: S.x3),
              SetupButton(l?.numCopy ?? 'Copy',
                  icon: LucideIcons.copy,
                  soft: true,
                  onTap: () => askCopy(c, StrapNote.aiLine)),
            ]),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  final String title;
  final String? sub;
  final List<Widget> children;
  const _Step(this.title, {this.sub, required this.children});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Surface(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, style: F.head.copyWith(color: p.ink)),
        if (sub != null) Text(sub!, style: F.cap.copyWith(color: p.ink2)),
        const SizedBox(height: S.x3),
        ...children,
      ]),
    );
  }
}

class _Pick extends StatelessWidget {
  final String name, account;
  final bool on;
  final VoidCallback onTap;
  const _Pick(
      {required this.name,
      required this.account,
      required this.on,
      required this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return Pressable(
      onTap: onTap,
      semanticLabel:
          '$name, $account.${on ? (l?.settingsSelectedSuffix ?? ' Selected.') : ''}',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: S.x3),
        child: Row(children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name,
                  style: F.body
                      .copyWith(color: p.ink, fontWeight: FontWeight.w600)),
              if (account.isNotEmpty)
                Text(account, style: F.cap.copyWith(color: p.ink2)),
            ]),
          ),
          const SizedBox(width: S.x2),
          Icon(on ? LucideIcons.circleDot : LucideIcons.circle,
              size: 22, color: on ? p.on(C.amber) : p.ink3),
        ]),
      ),
    );
  }
}

class NumbersShared extends StatelessWidget {
  final String calendar;
  final Set<NoteShare> share;
  const NumbersShared({super.key, required this.calendar, required this.share});

  Future<void> _stop(BuildContext c) async {
    final messenger = ScaffoldMessenger.of(c);
    final left = AppLocalizations.of(c)?.numStopLeft ??
        'Some notes are left. Delete them in your calendar.';
    if (!await StrapNote.stop()) {
      messenger.showSnackBar(SnackBar(content: Text(left)));
    }
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final line = Divider(color: p.line, height: 1);
    final head = F.head.copyWith(color: p.ink);
    return SetupPage(
      title: l?.numSharedTitle ?? 'What is shared',
      accent: C.amber,
      children: [
        Surface(
          pad: _card,
          child: AskRow(
            icon: LucideIcons.calendar,
            title: calendar,
            sub: noteStatus(c),
            trailing: Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
            onTap: () => goto(c, const NumbersNote()),
          ),
        ),
        const SizedBox(height: S.x3),
        Surface(
          pad: _card,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: S.x2),
            Text(l?.numYouShare ?? 'You share', style: head),
            for (final (i, (s, icon, title, sub)) in [
              (NoteShare.sleep, LucideIcons.moon, l?.numSleep ?? 'Sleep',
                  l?.numSleepSub ?? 'Length, stages, bed and wake'),
              (NoteShare.recovery, LucideIcons.heart,
                  l?.numRecovery ?? 'Recovery',
                  l?.numRecoverySub ?? 'Score, HRV, resting heart rate'),
              (NoteShare.activity, LucideIcons.activity,
                  l?.numActivity ?? 'Activity',
                  l?.numActivitySub ?? 'Strain, steps, workouts with heart rate'),
            ].indexed) ...[
              if (i > 0) line,
              AskRow(
                icon: icon,
                title: title,
                sub: sub,
                trailing: OnOffSwitch(on: share.contains(s)),
                onTap: () => StrapNote.setShare(s, !share.contains(s)),
              ),
            ],
          ]),
        ),
        const SizedBox(height: S.x3),
        Surface(
          pad: _card,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: S.x2),
            Text(l?.numNever ?? 'Never written', style: head),
            for (final (icon, what) in [
              (LucideIcons.mapPin, l?.numNoPlace ?? 'Location and routes'),
              (LucideIcons.activity,
                  l?.numNoStream ?? 'Second-by-second heart rate'),
              (LucideIcons.notebook, l?.numNoJournal ?? 'Journal, notes, photos'),
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: S.x3),
                child: Row(children: [
                  Icon(icon, size: 20, color: p.ink2),
                  const SizedBox(width: S.x3),
                  Expanded(
                      child: Text(what, style: F.body.copyWith(color: p.ink))),
                ]),
              ),
          ]),
        ),
        const SizedBox(height: S.x3),
        Text(
            l?.numStored ??
                'Your calendar account stores this. A connected AI can read all your calendars, not just this note. Deleted after 30 days.',
            style: F.cap.copyWith(color: p.ink2)),
        const SizedBox(height: S.x4),
        SetupButton(l?.numStop ?? 'Stop and delete notes',
            soft: true, onTap: () => _stop(c)),
        const SizedBox(height: S.x3),
        Text(l?.numPastChats ?? 'Past chats stay in your AI app.',
            textAlign: TextAlign.center,
            style: F.cap.copyWith(color: p.ink2)),
      ],
    );
  }
}

/// Today's note, word for word, so its lines stay in the English they are
/// written in.
class NumbersNote extends StatefulWidget {
  /// Read from the store when null.
  final List<(String, String)>? lines;
  const NumbersNote({super.key, this.lines});

  @override
  State<NumbersNote> createState() => _NumbersNoteState();
}

class _NumbersNoteState extends State<NumbersNote> {
  late final Future<List<(String, String)>> _lines = widget.lines != null
      ? Future.value(widget.lines!)
      : StrapNote.linesByDay(days: 1)
          .then((d) => d[todayLabel()] ?? const <(String, String)>[]);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    return SetupPage(
      title: l?.numNoteTitle ?? 'Today’s note',
      accent: C.amber,
      children: [
        Text(l?.numNoteLead ?? 'One note a day.', style: setupTitle(c, F.t1)),
        const SizedBox(height: S.x5),
        FutureBuilder(
          future: _lines,
          builder: (c, s) => Surface(
            child: !s.hasData && !s.hasError
                ? const SizedBox(height: S.x6)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                        Text(StrapNote.title,
                            style: F.head.copyWith(color: p.ink)),
                        const SizedBox(height: S.x2),
                        if (s.data?.isEmpty ?? true)
                          Text(l?.askNoNumbers ?? 'No numbers for today yet',
                              style: F.body.copyWith(color: p.ink2)),
                        for (final (label, value)
                            in s.data ?? const <(String, String)>[])
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: S.x2),
                            child: SizedBox(
                              width: double.infinity,
                              child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: S.x3,
                              children: [
                                Text(label,
                                    style: F.body.copyWith(color: p.ink2)),
                                Text(value,
                                    style: F.body.copyWith(
                                        color: p.ink,
                                        fontWeight: FontWeight.w600)),
                              ],
                            )),
                          ),
                      ]),
          ),
        ),
        const SizedBox(height: S.x3),
        Text(l?.numLeftOut ?? 'Anything not measured is left out.',
            style: F.cap.copyWith(color: p.ink2)),
      ],
    );
  }
}
