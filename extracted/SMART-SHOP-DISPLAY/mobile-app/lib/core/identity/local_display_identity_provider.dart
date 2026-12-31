import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import '../display/legacy_display_preferences_migration.dart';
import 'display_identity.dart';

class LocalDisplayIdentityProvider implements DisplayIdentityProvider {
  LocalDisplayIdentityProvider({
    Future<SharedPreferences> Function()? loadPreferences,
    String Function(String prefix)? generateId,
  })  : _loadPreferences = loadPreferences ?? SharedPreferences.getInstance,
        _generateId = generateId ?? _generateSecureId;

  static const ownerIdKey = 'smart_shop_display.owner_id';
  static const screenIdKey = 'smart_shop_display.screen_id';

  final Future<SharedPreferences> Function() _loadPreferences;
  final String Function(String prefix) _generateId;

  static String _generateSecureId(String prefix) {
    final random = Random.secure();
    final value = List<int>.generate(
      16,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    return '$prefix$value';
  }

  @override
  Future<DisplayIdentity> loadIdentity() async {
    final preferences = await _loadPreferences();
    final storedOwnerId = LegacyDisplayPreferencesMigration.readString(preferences, ownerIdKey);
    final storedScreenId = LegacyDisplayPreferencesMigration.readString(preferences, screenIdKey);

    final ownerId = _isValidOwnerId(storedOwnerId)
        ? storedOwnerId!
        : _generateId('owner_');
    final screenId = _isValidScreenId(storedScreenId)
        ? storedScreenId!
        : _generateId('screen_');

    final identity = DisplayIdentity(
      ownerId: ownerId,
      screenId: screenId,
    );

    if (storedOwnerId != ownerId &&
        !await preferences.setString(ownerIdKey, ownerId)) {
      throw StateError('Unable to save display identity.');
    }
    if (storedScreenId != screenId &&
        !await preferences.setString(screenIdKey, screenId)) {
      throw StateError('Unable to save display identity.');
    }

    return identity;
  }

  bool _isValidOwnerId(String? value) {
    if (value == null) return false;
    try {
      DisplayIdentity(
        ownerId: value,
        screenId: 'screen_validation',
      );
      return true;
    } on ArgumentError {
      return false;
    }
  }

  bool _isValidScreenId(String? value) {
    if (value == null) return false;
    try {
      DisplayIdentity(
        ownerId: 'owner_validation',
        screenId: value,
      );
      return true;
    } on ArgumentError {
      return false;
    }
  }
}
