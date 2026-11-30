import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

/// Keeps Commsly alive while the app is backgrounded, for hosting a server
/// and/or being in a voice room.
///
/// Android: drives the native `VoiceCallService` foreground service
/// (ongoing notification + Wi-Fi, wake and multicast locks). Every change
/// sends the full state; the service picks its type and stops itself when
/// nothing needs it.
///
/// iOS: nothing to do here. The `audio` background mode keeps the app
/// alive only while a voice room's audio session is active.
class VoiceBackgroundService {
  static const _channel = MethodChannel('commsly/voice_service');

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static String? _serverName;
  static String? _room;
  static bool _micOn = false;
  static bool _audioOn = true;
  static bool _askedNotifications = false;

  // ---------------------------------------------------------------
  // HOSTING
  // ---------------------------------------------------------------

  /// Call with the server name when hosting starts, null when it stops.
  static Future<void> setHosting(String? serverName) {
    _serverName = serverName;
    return _sync();
  }

  // ---------------------------------------------------------------
  // VOICE ROOMS
  // ---------------------------------------------------------------

  static Future<void> start({
    required String room,
    required bool micOn,
    required bool audioOn,
  }) {
    _room = room;
    _micOn = micOn;
    _audioOn = audioOn;
    return _sync();
  }

  static Future<void> update({
    required String room,
    required bool micOn,
    required bool audioOn,
  }) {
    if (_room == null) return Future.value();
    return start(room: room, micOn: micOn, audioOn: audioOn);
  }

  static Future<void> stop() {
    if (_room == null) return Future.value();
    _room = null;
    _micOn = false;
    return _sync();
  }

  // ---------------------------------------------------------------

  static Future<void> _sync() async {
    if (!_supported) return;

    try {
      // Android 13+: the ongoing notification needs permission to show.
      // The service still runs if the user declines.
      if (!_askedNotifications && (_serverName != null || _room != null)) {
        _askedNotifications = true;
        await Permission.notification.request();
      }

      await _channel.invokeMethod<bool>('sync', {
        'serverName': _serverName,
        'room': _room,
        'micOn': _micOn,
        'audioOn': _audioOn,
      });
    } catch (error) {
      developer.log('Keep-alive sync failed: $error', name: 'KeepAlive');
    }
  }
}
