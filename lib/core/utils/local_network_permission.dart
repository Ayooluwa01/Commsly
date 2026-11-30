import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

const _platform = MethodChannel('commsly/platform');

/// Android 17 (API 37) added a runtime local network permission. It only
/// exists, and is only enforced, when the phone runs API 37+ AND the app
/// targets API 37+. On anything older, local network access is implicit.
const _localNetworkPermissionSdk = 37;

Future<bool> requestCommslyLocalNetworkPermission() async {
  if (defaultTargetPlatform == TargetPlatform.android) {
    if (!await _androidNeedsLocalNetworkPermission()) {
      return true;
    }

    final status = await Permission.accessLocalNetwork.status;

    if (status.isGranted) return true;

    final result = await Permission.accessLocalNetwork.request();

    if (result.isPermanentlyDenied) {
      await openAppSettings();
    }

    return result.isGranted;
  }

  // iOS manages Bonjour local network permission itself.
  return true;
}

Future<bool> _androidNeedsLocalNetworkPermission() async {
  try {
    final info = await _platform.invokeMapMethod<String, int>('sdkInfo');
    final deviceSdk = info?['deviceSdk'] ?? 0;
    final targetSdk = info?['targetSdk'] ?? 0;

    developer.log(
      'Android SDK: device $deviceSdk, target $targetSdk',
      name: 'LocalNetwork',
    );

    return deviceSdk >= _localNetworkPermissionSdk &&
        targetSdk >= _localNetworkPermissionSdk;
  } catch (error) {
    // If the check fails, don't block discovery behind a permission
    // the phone may not even have.
    developer.log('SDK check failed: $error', name: 'LocalNetwork');
    return false;
  }
}
