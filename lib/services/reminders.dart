import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class ReminderStatus {
  final bool enabled, allowed, exact, speak, upcoming, dismissed;
  final DateTime? next;
  final String speechBlock, lastSpeech;

  ReminderStatus(Map<String, dynamic> data)
    : enabled = data['enabled'] == true,
      allowed = data['allowed'] == true,
      upcoming = data['upcoming'] == true,
      dismissed = data['dismissed'] == true,
      exact = data['exact'] == true,
      speak = data['speak'] == true,
      speechBlock = data['speechBlock'] as String? ?? '',
      lastSpeech = data['lastSpeech'] as String? ?? '',
      next = data['next'] == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(data['next'] as int);

  String? get missingPermission {
    if (!enabled || !upcoming || dismissed) return null;
    if (!allowed) return 'notifications';
    if (!exact) return 'exact';
    if (speak && speechBlock == 'channel') return 'channel';
    return null;
  }

  String? get warning {
    if (!enabled) return 'Scheduled reminders are off.';
    if (!allowed) return 'Android notifications are blocked.';
    if (!exact) return 'Reminders may be late. Allow Alarms & reminders.';
    return null;
  }
}

class Reminders {
  static const channel = MethodChannel('crows_nest/reminders');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static final status = ValueNotifier<ReminderStatus?>(null);

  // Only call after a successful transaction. Alarm failure must never turn
  // a committed calendar entry into an apparent failed save or duplicate.
  static Future<ReminderStatus?> refresh({
    bool ask = false,
    bool dismiss = false,
    bool? enabled,
    bool? speak,
  }) async {
    if (!supported) return null;
    try {
      final data = await channel.invokeMapMethod<String, dynamic>(
        dismiss
            ? 'dismiss'
            : enabled == null && speak == null
            ? 'refresh'
            : 'configure',
        {'ask': ask, 'enabled': ?enabled, 'speak': ?speak},
      );
      return status.value = data == null ? null : ReminderStatus(data);
    } on PlatformException {
      return status.value = null;
    } on MissingPluginException {
      return status.value = null;
    }
  }
}
