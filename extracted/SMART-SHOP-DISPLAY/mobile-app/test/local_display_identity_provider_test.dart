import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../lib/core/identity/local_display_identity_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalDisplayIdentityProvider', () {
    test('generates and saves both identities on first load', () async {
      SharedPreferences.setMockInitialValues({});
      final prefixes = <String>[];
      var sequence = 0;
      final provider = LocalDisplayIdentityProvider(
        generateId: (prefix) {
          prefixes.add(prefix);
          sequence++;
          return '$prefix${sequence.toString().padLeft(32, '0')}';
        },
      );

      final identity = await provider.loadIdentity();
      final preferences = await SharedPreferences.getInstance();

      expect(prefixes, ['owner_', 'screen_']);
      expect(identity.ownerId, startsWith('owner_'));
      expect(identity.screenId, startsWith('screen_'));
      expect(preferences.getString(LocalDisplayIdentityProvider.ownerIdKey),
          identity.ownerId);
      expect(preferences.getString(LocalDisplayIdentityProvider.screenIdKey),
          identity.screenId);
    });

    test('returns the same identities on later loads without regenerating',
        () async {
      SharedPreferences.setMockInitialValues({});
      var generatedCount = 0;
      final provider = LocalDisplayIdentityProvider(
        generateId: (prefix) {
          generatedCount++;
          return '$prefix${generatedCount.toString().padLeft(32, '0')}';
        },
      );

      final first = await provider.loadIdentity();
      final second = await provider.loadIdentity();

      expect(second, first);
      expect(generatedCount, 2);
    });

    test('preserves a valid stored owner and generates only the missing screen',
        () async {
      const storedOwnerId = 'owner_already_saved';
      SharedPreferences.setMockInitialValues({
        LocalDisplayIdentityProvider.ownerIdKey: storedOwnerId,
      });
      final prefixes = <String>[];
      final provider = LocalDisplayIdentityProvider(
        generateId: (prefix) {
          prefixes.add(prefix);
          return '${prefix}1234567890abcdef1234567890abcdef';
        },
      );

      final identity = await provider.loadIdentity();
      final preferences = await SharedPreferences.getInstance();

      expect(identity.ownerId, storedOwnerId);
      expect(prefixes, ['screen_']);
      expect(preferences.getString(LocalDisplayIdentityProvider.ownerIdKey),
          storedOwnerId);
      expect(preferences.getString(LocalDisplayIdentityProvider.screenIdKey),
          identity.screenId);
    });

    test('replaces only an invalid stored identity', () async {
      const invalidOwnerId = 'invalid owner id';
      const storedScreenId = 'screen_stays_the_same';
      SharedPreferences.setMockInitialValues({
        LocalDisplayIdentityProvider.ownerIdKey: invalidOwnerId,
        LocalDisplayIdentityProvider.screenIdKey: storedScreenId,
      });
      final prefixes = <String>[];
      final provider = LocalDisplayIdentityProvider(
        generateId: (prefix) {
          prefixes.add(prefix);
          return '${prefix}abcdef0123456789abcdef0123456789';
        },
      );

      final identity = await provider.loadIdentity();
      final preferences = await SharedPreferences.getInstance();

      expect(prefixes, ['owner_']);
      expect(identity.ownerId, startsWith('owner_'));
      expect(identity.screenId, storedScreenId);
      expect(preferences.getString(LocalDisplayIdentityProvider.ownerIdKey),
          identity.ownerId);
      expect(preferences.getString(LocalDisplayIdentityProvider.screenIdKey),
          storedScreenId);
    });
  });
}
