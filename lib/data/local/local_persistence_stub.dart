import 'package:shared_preferences/shared_preferences.dart';

import 'local_persistence.dart';

LocalPersistence createPlatformLocalPersistence(SharedPreferences prefs) =>
    SharedPreferencesLocalPersistence(prefs);
