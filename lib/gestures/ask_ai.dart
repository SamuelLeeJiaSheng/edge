// ask_ai.dart — the strap's "Ask": one notification that an iPhone Shortcut is
// waiting for. The shortcut buzzes the strap and starts the AI app's own voice
// chat, which works while the phone is locked. This app never hears, sends or
// stores any of the conversation.
//
// Why a notification: iOS lets no app open another app, or start a microphone,
// from the background. Shortcuts may, and "when I receive a notification from"
// is the one trigger an app can pull by itself.

import 'package:flutter/foundation.dart';

import '../data/day_label.dart';
import '../notify/notification_event.dart';
import '../notify/notification_service.dart';
import '../platform/device_actions.dart';
import '../state/prefs.dart';

/// AI apps whose voice chat was seen starting on a locked iPhone, and the
/// Shortcuts action that starts it (its name in the English app). Add one here
/// only after testing it on a locked phone.
enum AskApp {
  claude('Claude', 'Start Voice Conversation'),
  chatgpt('ChatGPT', 'Speak to ChatGPT Voice');

  const AskApp(this.label, this.action);
  final String label, action;
}

enum AskOutcome { sent, noEarphones, notificationsOff }

class AskAi {
  AskAi._();

  /// The notification's title, and what the shortcut's filter matches. Fixed in
  /// every language, so changing the app's language can't break the shortcut.
  static const title = 'Strap Ask';

  static const _kApp = 'ask.app';
  static const _kEarphonesOnly = 'ask.earphones_only';
  static const _kLastMs = 'ask.last_ms';
  static const _kLastOutcome = 'ask.last_outcome';

  /// Bumped on every change, so an open settings screen follows the strap.
  static final revision = ValueNotifier<int>(0);

  /// The app the setup steps are written for; null until one was picked.
  static AskApp? get app => AskApp.values.asNameMap()[Prefs.getString(_kApp, '')];
  static set app(AskApp? a) {
    Prefs.setString(_kApp, a?.name ?? '');
    revision.value++;
  }

  static bool get earphonesOnly => Prefs.getBool(_kEarphonesOnly, true);
  static set earphonesOnly(bool on) {
    Prefs.setBool(_kEarphonesOnly, on);
    revision.value++;
  }

  /// What the last double tap did, or null before the first.
  static (DateTime, AskOutcome)? get last {
    final ms = Prefs.getInt(_kLastMs, 0);
    final o = AskOutcome.values.asNameMap()[Prefs.getString(_kLastOutcome, '')];
    return ms == 0 || o == null
        ? null
        : (DateTime.fromMillisecondsSinceEpoch(ms), o);
  }

  @visibleForTesting
  static Future<bool> Function() post = _post;

  static Future<AskOutcome> fire() async {
    await Prefs.ensureLoaded();
    final AskOutcome o;
    if (earphonesOnly && !await DeviceActions.earphonesConnected()) {
      o = AskOutcome.noEarphones;
    } else {
      o = await post() ? AskOutcome.sent : AskOutcome.notificationsOff;
    }
    Prefs.setInt(_kLastMs, DateTime.now().millisecondsSinceEpoch);
    Prefs.setString(_kLastOutcome, o.name);
    revision.value++;
    return o;
  }

  /// Straight to the service, not through NotificationCenter.emit: the user
  /// asked for this one with their wrist, so quiet hours, category switches and
  /// the once-per-key rule must not swallow it.
  static Future<bool> _post() async {
    final n = NotificationService.instance;
    // Gone first, so each tap is a new notification and not an update.
    await n.cancel(NotificationService.idAsk);
    return n.presentEvent(
      NotificationEvent(
        dedupeKey: 'ask',
        osId: NotificationService.idAsk,
        category: NotifCategory.device,
        title: title,
        body: '',
        date: todayLabel(),
      ),
      allowPermissionPrompt: false,
    );
  }
}
