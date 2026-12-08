import 'package:flutter_test/flutter_test.dart';

import 'package:baby_app/data/models/baby.dart';
import 'package:baby_app/data/repositories/account_data.dart';

/// What deleting an account is allowed to reach (#28, scope B).
void main() {
  Baby baby(String id, String owner, {List<String> others = const []}) => Baby(
    id: id,
    name: id,
    birthDate: DateTime(2026, 2, 1),
    ownerUid: owner,
    members: {
      owner: CaregiverRole.owner,
      for (final uid in others) uid: CaregiverRole.editor,
    },
  );

  test('sorts a household that has both', () {
    final split = AccountData.split([
      baby('mine', 'me', others: ['partner']),
      baby('theirs', 'partner', others: ['me']),
      baby('also-mine', 'me'),
    ], 'me');

    expect(split.owned.map((b) => b.id), ['mine', 'also-mine']);
    expect(split.shared.map((b) => b.id), ['theirs']);
  });
}
