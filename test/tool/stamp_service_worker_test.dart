import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/stamp_service_worker.dart';

/// The build step that fills in web/app_sw.js (#34).
void main() {
  group('fnv1a64', () {
    test('matches the published test values', () {
      expect(fnv1a64([]), 'cbf29ce484222325');
      expect(fnv1a64(utf8.encode('a')), 'af63dc4c8601ec8c');
      expect(fnv1a64(utf8.encode('foobar')), '85944171f73967e8');
    });
  });

  group('the shell', () {
    test('is the app, not CanvasKit, the licences, the screenshots or the '
        'workers', () {
      for (final path in [
        'index.html',
        'main.dart.js',
        'flutter.js',
        'flutter_bootstrap.js',
        'manifest.json',
        'icons/Icon-192.png',
        'assets/FontManifest.json',
        'assets/fonts/MaterialIcons-Regular.otf',
      ]) {
        expect(isShellFile(path), isTrue, reason: path);
      }
      for (final path in [
        'canvaskit/canvaskit.wasm',
        'canvaskit/chromium/canvaskit.js',
        'main.dart.js.symbols',
        'assets/NOTICES',
        'screenshots/home.png',
        'app_sw.js',
        'firebase-messaging-sw.js',
        'flutter_service_worker.js',
        '.last_build_id',
      ]) {
        expect(isShellFile(path), isFalse, reason: path);
      }
    });

    test('changes version when any file does, and only then', () {
      final a = [
        (path: 'index.html', bytes: utf8.encode('<html>')),
        (path: 'main.dart.js', bytes: utf8.encode('main()')),
      ];
      final same = [
        (path: 'index.html', bytes: utf8.encode('<html>')),
        (path: 'main.dart.js', bytes: utf8.encode('main()')),
      ];
      final edited = [
        (path: 'index.html', bytes: utf8.encode('<html>')),
        (path: 'main.dart.js', bytes: utf8.encode('main() ')),
      ];
      // The same bytes under another name is another build.
      final renamed = [
        (path: 'index.htm', bytes: utf8.encode('l<html>')),
        (path: 'main.dart.js', bytes: utf8.encode('main()')),
      ];
      expect(shellVersion(a), shellVersion(same));
      expect(shellVersion(a), isNot(shellVersion(edited)));
      expect(shellVersion(a), isNot(shellVersion(renamed)));
    });
  });

  group('stamp', () {
    final template = File('web/app_sw.js').readAsStringSync();

    test('fills in the real worker template', () {
      final out = stamp(
        template,
        version: '0123456789abcdef',
        paths: ['index.html', 'main.dart.js'],
        firebase: firebaseUrls('1.2.3'),
        engine: 'abc123',
      );
      expect(out, contains("const VERSION = '0123456789abcdef';"));
      expect(out, contains('"index.html"'));
      expect(
        out,
        contains('"https://www.gstatic.com/firebasejs/1.2.3/firebase-auth.js"'),
      );
      expect(out, contains("const ENGINE = 'abc123';"));
      expect(out, isNot(contains('__APP_')));
    });

    test('refuses to stamp twice', () {
      String again(String t) => stamp(
        t,
        version: 'v',
        paths: const [],
        firebase: const [],
        engine: 'e',
      );
      final once = again(template);
      expect(() => again(once), throwsStateError);
    });
  });

  group('the engine', () {
    test('is read from the build, as Flutter writes it', () {
      const revision = '4d35714800b9266b6693a58e1225ecd7e9e45ed7';
      expect(
        engineRevision(
          '_flutter.buildConfig = {"engineRevision":"$revision","builds":[]};',
        ),
        revision,
      );
    });

    // Without it the next version could open offline to a blank screen, so
    // the build stops instead.
    test('has to be there', () {
      expect(() => engineRevision('{}'), throwsStateError);
    });
  });

  group('Firebase', () {
    test('has a version, read from the installed package', () {
      expect(firebaseJsVersion(), matches(RegExp(r'^\d+\.\d+\.\d+$')));
    });

    // An update is saved with these and nothing else of Firebase, so one
    // left out would not be there on a first launch with no connection.
    test('files are the ones the installed packages load', () {
      final config = File('.dart_tool/package_config.json').readAsStringSync();
      final packages = [
        for (final p in (jsonDecode(config) as Map)['packages'] as List)
          (p as Map)['name'] as String,
      ];
      final services = {
        for (final name in packages)
          if (RegExp(r'^(firebase|cloud)_.*_web$').hasMatch(name))
            for (final file in Directory(
              '${packageRoot(name).path}/lib',
            ).listSync().whereType<File>())
              for (final m in RegExp(
                r"registerService\(\s*'([a-z-]+)'",
              ).allMatches(file.readAsStringSync()))
                m.group(1)!,
      };
      expect(services, contains('firestore'));
      expect({
        'firebase-app.js',
        for (final s in services)
          s == 'firestore'
              ? 'firebase-firestore-pipelines.js'
              : 'firebase-$s.js',
      }, firebaseFiles.toSet());
    });
  });
}
