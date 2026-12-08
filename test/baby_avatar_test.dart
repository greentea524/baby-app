import 'package:baby_app/data/models/baby.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Baby sample({BabyAvatar avatar = BabyAvatar.baby}) => Baby(
    id: 'b',
    name: 'Ada',
    birthDate: DateTime(2026, 1, 1),
    avatar: avatar,
    ownerUid: 'u',
    members: const {'u': CaregiverRole.owner},
  );

  group('BabyAvatar.fromName', () {
    test('resolves a stored name', () {
      expect(BabyAvatar.fromName('fox'), BabyAvatar.fox);
      expect(BabyAvatar.fromName('panda'), BabyAvatar.panda);
    });

    test('falls back for profiles saved before avatars existed', () {
      expect(BabyAvatar.fromName(null), BabyAvatar.baby);
    });

    test('falls back for a value this build does not know', () {
      // A newer client could write an avatar this build has never heard of;
      // that must not break the profile.
      expect(BabyAvatar.fromName('dinosaur'), BabyAvatar.baby);
    });
  });

  group('Baby profile serialization', () {
    test('writes the avatar by name, not by glyph', () {
      final map = sample(avatar: BabyAvatar.koala).toProfileMap();
      expect(map['avatar'], 'koala');
    });
  });
}
