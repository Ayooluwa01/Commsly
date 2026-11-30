import 'package:commsly/core/voice/voice_room_controller.dart';
import 'package:commsly/features/providers/display_name_provider.dart';
import 'package:commsly/features/providers/theme_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Display name validation', () {
    test('rejects empty and too-short names', () {
      expect(DisplayNameNotifier.validate(null), isNotNull);
      expect(DisplayNameNotifier.validate('   '), isNotNull);
      expect(DisplayNameNotifier.validate('A'), isNotNull);
    });

    test('rejects names over the limit', () {
      final long = 'x' * (DisplayNameNotifier.maxLength + 1);
      expect(DisplayNameNotifier.validate(long), isNotNull);
    });

    test('accepts a normal name, ignoring surrounding spaces', () {
      expect(DisplayNameNotifier.validate('  Tolu  '), isNull);
    });
  });

  group('Saved theme mode', () {
    test('defaults to System when nothing is saved', () async {
      FlutterSecureStorage.setMockInitialValues({});
      expect(
        await ThemeNotifier.load(const FlutterSecureStorage()),
        ThemeMode.system,
      );
    });

    test('reads a saved Light or Dark choice', () async {
      FlutterSecureStorage.setMockInitialValues({'theme_mode': 'dark'});
      expect(
        await ThemeNotifier.load(const FlutterSecureStorage()),
        ThemeMode.dark,
      );

      FlutterSecureStorage.setMockInitialValues({'theme_mode': 'light'});
      expect(
        await ThemeNotifier.load(const FlutterSecureStorage()),
        ThemeMode.light,
      );
    });

    test('falls back to System for unknown values', () async {
      FlutterSecureStorage.setMockInitialValues({'theme_mode': 'purple'});
      expect(
        await ThemeNotifier.load(const FlutterSecureStorage()),
        ThemeMode.system,
      );
    });
  });

  group('One active room at a time', () {
    const joined = VoiceRoomSession(
      roomId: 'camera',
      status: VoiceStatus.connected,
    );
    const other = VoiceRoomSession(
      roomId: 'security',
      status: VoiceStatus.connected,
    );
    const pending = VoiceRoomSession(roomId: 'stage');

    test('only the active room is heard', () {
      const state = VoiceRoomState(
        rooms: {'camera': joined, 'security': other},
        activeRoomId: 'camera',
      );

      expect(state.isActive('camera'), isTrue);
      expect(state.isActive('security'), isFalse);
      expect(state.isInRoom('security'), isTrue);
    });

    test('the mic reaches only the active room, and only when unmuted', () {
      const muted = VoiceRoomState(
        rooms: {'camera': joined, 'security': other},
        activeRoomId: 'camera',
      );
      expect(muted.isTransmitting('camera'), isFalse);

      final unmuted = muted.copyWith(localMuted: false);
      expect(unmuted.isTransmitting('camera'), isTrue);
      expect(unmuted.isTransmitting('security'), isFalse);
    });

    test('nothing is sent without microphone access', () {
      const state = VoiceRoomState(
        rooms: {'camera': joined},
        activeRoomId: 'camera',
        localMuted: false,
        micAvailable: false,
      );
      expect(state.isTransmitting('camera'), isFalse);
    });

    test('a room still joining is not active yet', () {
      const state = VoiceRoomState(
        rooms: {'stage': pending},
        activeRoomId: 'stage',
      );
      expect(state.isJoining('stage'), isTrue);
      expect(state.isActive('stage'), isFalse);
    });

    test('turning room audio off clears the active room', () {
      const state = VoiceRoomState(
        rooms: {'camera': joined},
        activeRoomId: 'camera',
      );
      final off = state.copyWith(clearActiveRoom: true);
      expect(off.activeRoomId, isNull);
      expect(off.isActive('camera'), isFalse);
    });
  });
}
