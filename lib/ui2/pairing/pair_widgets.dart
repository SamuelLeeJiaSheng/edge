// The pieces the setup and pairing screens share: the page frame, the dial, the
// pill button, the icon tile, the notice card, a numbered step, a text link
// and a tappable icon row. Kept in one file so the screens read alike; none of
// them knows anything about pairing itself.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../l10n/app_localizations.dart';
import '../../l10n/display_text.dart' show uiText;
import '../../l10n/presentation_text.dart' show presentationText;
import '../ui2.dart';

/// The frame every setup page sits in: the accent washing down from the top,
/// an optional nav bar and step count, the scrolling content, and an optional
/// [footer] that stays in reach under it.
class SetupPage extends StatelessWidget {
  final List<Widget> children;

  /// The nav bar's title; null draws no bar.
  final String? title;
  final VoidCallback? onBack;

  /// Which of the three first-run steps (welcome, band, profile) this is.
  /// Null outside the first run.
  final int? step;

  /// The page's main action, pinned under the content.
  final Widget? footer;
  final Color accent;

  const SetupPage({
    super.key,
    required this.children,
    this.title,
    this.onBack,
    this.step,
    this.footer,
    this.accent = C.domHealth,
  });

  static const _steps = 3;

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Scaffold(
      backgroundColor: p.bg,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.wash(accent), p.wash(accent, strength: 0)],
            stops: const [0, .36],
          ),
        ),
        child: SafeArea(
          // Without a button under it the list runs on behind the home bar.
          bottom: footer != null,
          child: Column(children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: S.x4),
                child: NavBar(title!, onBack: onBack),
              ),
            Expanded(
              child: Stack(children: [
                ListView(
                  padding: EdgeInsets.fromLTRB(
                      S.x4,
                      S.x4,
                      S.x4,
                      S.x6 +
                          (footer == null
                              ? MediaQuery.paddingOf(c).bottom
                              : 0)),
                  children: [
                    if (step case final n?) ...[
                      _StepCount(n, _steps),
                      const SizedBox(height: S.x6),
                    ],
                    ...children,
                  ],
                ),
                // Content fades out under the button instead of being cut.
                if (footer != null)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: S.x6,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [p.bg, p.bg.withValues(alpha: 0)],
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
            if (footer != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(S.x4, S.x2, S.x4, S.x4),
                child: footer,
              ),
          ]),
        ),
      ),
    );
  }
}

/// A page title in [size], a step down at large text sizes, where a long word
/// would otherwise be cut in two.
TextStyle setupTitle(BuildContext c, TextStyle size) =>
    (bigText(c) ? F.t2 : size).copyWith(color: P.of(c).ink);

/// "STEP 2 OF 3" over one bar per step, lit up to this one.
class _StepCount extends StatelessWidget {
  final int at, of;
  const _StepCount(this.at, this.of);

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          (AppLocalizations.of(c)?.guideStepOf('$at', '$of') ??
                  'Step $at of $of')
              .toUpperCase(),
          style: F.over.copyWith(color: p.ink2)),
      const SizedBox(height: S.x2),
      Row(children: [
        for (var i = 1; i <= of; i++) ...[
          if (i > 1) const SizedBox(width: S.x2),
          Expanded(
            child: Container(
              height: S.x1,
              decoration: BoxDecoration(
                  color: i <= at ? p.on(C.green) : p.track,
                  borderRadius: R.rPill),
            ),
          ),
        ],
      ]),
    ]);
  }
}

/// What a [SetupDial] is allowed to say. There is no percentage: nothing in
/// setup knows how far along a search or a pairing is.
enum DialState {
  /// Every tick dark.
  idle,

  /// A run of lit ticks sweeping the arc for as long as the work goes on.
  searching,

  /// Every tick lit: it is finished.
  done,
}

/// The app's tick gauge around one icon.
class SetupDial extends StatefulWidget {
  final DialState state;
  final IconData icon;
  final Color color;

  /// Read out while [state] is searching.
  final String? semanticLabel;

  const SetupDial(this.icon,
      {super.key,
      this.state = DialState.idle,
      this.color = C.green,
      this.semanticLabel});

  @override
  State<SetupDial> createState() => _SetupDialState();
}

class _SetupDialState extends State<SetupDial>
    with SingleTickerProviderStateMixin {
  final _phase = ValueNotifier<double>(0);
  late final Ticker _clock = createTicker((e) {
    final lap = Motion.ecgPulse.inMilliseconds;
    _phase.value = (e.inMilliseconds % lap) / lap;
  });

  void _sync() {
    // Reduced motion leaves the dial dark: the title still says "looking".
    final run =
        widget.state == DialState.searching && Motion.enabled(context);
    if (run == _clock.isActive) return;
    run ? _clock.start() : _clock.stop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SetupDial old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _clock.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = p.on(widget.color);
    final searching = widget.state == DialState.searching;
    return Semantics(
      label: searching ? widget.semanticLabel : null,
      child: Center(
        child: SizedBox(
          width: 208,
          // The arc's lowest tick sits at three quarters of the circle.
          height: 208 * .77,
          child: Stack(children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: searching
                      ? _Sweep(_phase, ink, p.track)
                      : TickGauge(widget.state == DialState.done ? 1 : 0, ink,
                          p.track,
                          solid: true),
                ),
              ),
            ),
            // Centred on the circle, not on the box the open arc leaves.
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 208,
              child: Center(
                child: Container(
                  width: 88,
                  height: 88,
                  decoration: BoxDecoration(
                      color: p.wash(widget.color), shape: BoxShape.circle),
                  child: Icon(widget.icon, size: 36, color: ink),
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// A run of lit ticks crossing the [TickGauge] arc and leaving it. It never
/// rests anywhere, so it cannot be read as an amount.
class _Sweep extends TickGauge {
  final ValueNotifier<double> phase;
  _Sweep(this.phase, Color color, Color track) : super(0, color, track);

  static const _tail = 20;

  @override
  void addListener(VoidCallback listener) => phase.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => phase.removeListener(listener);

  @override
  void paint(Canvas cv, Size s) {
    final c = Offset(s.width / 2, s.width / 2);
    final r = s.width / 2 - 2;
    final head = phase.value * (TickGauge.ticks + _tail);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.6;
    for (var i = 0; i < TickGauge.ticks; i++) {
      final a =
          TickGauge.from + TickGauge.sweep * i / (TickGauge.ticks - 1);
      final d = Offset(math.cos(a), math.sin(a));
      final behind = head - i;
      cv.drawLine(
        c + d * (r - 18),
        c + d * r,
        paint
          ..color = behind < 0 || behind > _tail
              ? track
              : Color.lerp(color, track, behind / _tail)!,
      );
    }
  }
}

/// The page's button: a full-width pill. [soft] is the second choice.
class SetupButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final bool soft;

  /// A light fill of its own, under dark ink. Null is the green one.
  final Color? color;
  final VoidCallback? onTap;
  const SetupButton(this.label,
      {super.key, this.icon, this.soft = false, this.color, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final off = onTap == null;
    final ink = off
        ? p.ink3
        : (soft ? p.ink : (color == null ? p.inkOnFill : C.n900));
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: S.x6, vertical: S.x4),
        alignment: Alignment.center,
        decoration: BoxDecoration(
            color: soft || off ? p.card2 : (color ?? p.fill(C.green)),
            border: soft || off ? Border.all(color: p.line) : null,
            borderRadius: R.rPill),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[
            Icon(icon, size: 18, color: ink),
            const SizedBox(width: S.x2),
          ],
          Flexible(
            child: Text(label,
                textAlign: TextAlign.center,
                style: F.head.copyWith(color: ink)),
          ),
        ]),
      ),
    );
  }
}

/// The way past pairing, and what it costs.
class SetupSkip extends StatelessWidget {
  final VoidCallback onSkip;
  const SetupSkip(this.onSkip, {super.key});

  @override
  Widget build(BuildContext c) {
    final l = AppLocalizations.of(c);
    return Column(children: [
      SetupButton(l?.pairingSkipForNow ?? 'Skip for now',
          soft: true, onTap: onSkip),
      const SizedBox(height: S.x3),
      Text(
        l?.pairingSkipNote ??
            'The app opens without a band. Nothing is measured until one is '
                'paired.',
        textAlign: TextAlign.center,
        style: F.cap.copyWith(color: P.of(c).ink2),
      ),
    ]);
  }
}

/// The rounded square an icon sits in at the head of a row. Plain by default,
/// tinted when [color] says what kind of row it is.
class SetupTile extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final double size;
  const SetupTile(this.icon, {super.key, this.color, this.size = 52});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
          color: color == null ? p.card2 : p.wash(color!),
          borderRadius: R.rMd),
      child: Icon(icon,
          size: size / 2, color: color == null ? p.ink : p.on(color!)),
    );
  }
}

/// A filled, rounded text field; [unit] stays in view while typing.
InputDecoration setupField(P p, {String? label, Widget? unit}) =>
    InputDecoration(
      labelText: label,
      labelStyle: F.body.copyWith(color: p.ink2),
      floatingLabelStyle: F.cap.copyWith(color: p.ink2),
      filled: true,
      fillColor: p.card2,
      suffixIcon: unit,
      suffixIconConstraints: const BoxConstraints(),
      contentPadding:
          const EdgeInsets.symmetric(horizontal: S.x4, vertical: S.x4),
      enabledBorder:
          OutlineInputBorder(borderRadius: R.rMd, borderSide: BorderSide(color: p.line)),
      focusedBorder: OutlineInputBorder(
          borderRadius: R.rMd,
          borderSide: BorderSide(color: p.on(C.green), width: 2)),
    );

/// Something the user should know: what happened, why, and what to do about
/// it. [fix] is a link when [onFix] is set and plain advice when it is not.
class SetupNotice extends StatelessWidget {
  final String what, why, fix;
  final IconData icon;
  final Color color;
  final VoidCallback? onFix;
  const SetupNotice(this.what, this.why,
      {super.key,
      required this.icon,
      this.fix = '',
      this.color = C.red,
      this.onFix});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final l = AppLocalizations.of(c);
    final reason = presentationText(l, why);
    final advice = presentationText(l, fix);
    final head = Text(uiText(c, what), style: F.head.copyWith(color: p.ink));
    return Surface(
      onTap: onFix,
      semanticLabel: [uiText(c, what), reason, advice]
          .where((t) => t.isNotEmpty)
          .join('. '),
      child: Row(
        crossAxisAlignment: why.isEmpty && fix.isEmpty
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          SetupTile(icon, color: color, size: 40),
          const SizedBox(width: S.x3),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              head,
              if (why.isNotEmpty) ...[
                const SizedBox(height: S.x1),
                Text(reason, style: F.cap.copyWith(color: p.ink2)),
              ],
              if (fix.isNotEmpty) ...[
                const SizedBox(height: S.x2),
                Text(advice,
                    style: F.cap.copyWith(
                        color: onFix == null ? p.ink : p.on(C.green),
                        fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
          if (onFix != null) ...[
            const SizedBox(width: S.x2),
            Icon(LucideIcons.chevronRight, size: 18, color: p.ink3),
          ],
        ],
      ),
    );
  }
}

/// A numbered step: a round badge and the instruction beside it.
class PairStepRow extends StatelessWidget {
  final int number;
  final String text;

  /// The small one for sheets and cards: a smaller badge, caption text.
  final bool compact;
  final Color color;
  const PairStepRow(this.number, this.text,
      {super.key, this.compact = false, this.color = C.green});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    // The badge grows with its digit, up to twice its size.
    final badge = MediaQuery.textScalerOf(c)
        .clamp(maxScaleFactor: 2)
        .scale(compact ? 22 : 28);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: compact ? S.x1 : S.x2),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: badge,
          height: badge,
          alignment: Alignment.center,
          decoration:
              BoxDecoration(color: p.wash(color), shape: BoxShape.circle),
          child: Text('$number',
              textScaler:
                  MediaQuery.textScalerOf(c).clamp(maxScaleFactor: 2),
              style: F.cap
                  .copyWith(color: p.on(color), fontWeight: FontWeight.w700)),
        ),
        SizedBox(width: compact ? S.x2 : S.x3),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: compact ? 2 : 3),
            child: Text(text,
                style: (compact ? F.cap.copyWith(color: p.ink2) : F.body)
                    .copyWith(color: compact ? p.ink2 : p.ink)),
          ),
        ),
      ]),
    );
  }
}

/// Centred accent text that acts as a link.
class TextLinkButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  const TextLinkButton(this.text, {super.key, this.onTap});

  @override
  Widget build(BuildContext c) => Pressable(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: S.x3),
          child: Center(
            child: Text(text,
                textAlign: TextAlign.center,
                style: F.body.copyWith(
                    color: P.of(c).on(C.green), fontWeight: FontWeight.w600)),
          ),
        ),
      );
}

/// A card row: an icon tile, a title with one line beneath, a trailing icon.
class ChoiceRow extends StatelessWidget {
  final IconData icon, trailing;
  final String title, sub;
  final VoidCallback? onTap;
  const ChoiceRow(this.icon, this.title, this.sub,
      {super.key, this.trailing = LucideIcons.externalLink, this.onTap});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    return Pressable(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(S.x4),
        decoration: BoxDecoration(color: p.card, borderRadius: R.rLg),
        child: Row(children: [
          SetupTile(icon),
          const SizedBox(width: S.x3),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: F.head.copyWith(color: p.ink)),
                  const SizedBox(height: 2),
                  Text(sub, style: F.cap.copyWith(color: p.ink2)),
                ]),
          ),
          const SizedBox(width: S.x2),
          Icon(trailing, size: 18, color: p.ink3),
        ]),
      ),
    );
  }
}

/// A caption with its icon, under pairing content: grey by default, or in [color]'s
/// ink (the orange "Experimental" note).
class PairNote extends StatelessWidget {
  final IconData icon;
  final String text;
  final Color? color;
  const PairNote(this.icon, this.text, {super.key, this.color});

  @override
  Widget build(BuildContext c) {
    final p = P.of(c);
    final ink = color == null ? p.ink2 : p.on(color!);
    return Padding(
      padding: const EdgeInsets.only(top: S.x3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(icon, size: 15, color: ink)),
        const SizedBox(width: S.x2),
        Expanded(child: Text(text, style: F.cap.copyWith(color: ink))),
      ]),
    );
  }
}
