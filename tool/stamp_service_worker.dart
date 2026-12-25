// Fills in web/app_sw.js's version and file list from a finished web build
// (#34). Run after `flutter build web`:
//
//     dart run tool/stamp_service_worker.dart build/web
//
// The worker caches exactly the files listed, as one version; the version is
// a hash of their contents, so a deploy that changes nothing installs
// nothing new, and one that changes anything is picked up on the next visit.
//
// It also lists the Firebase JS files the build starts with, and names the
// engine it draws with. Both come from Google's servers, and an update must
// never take over without them.
import 'dart:convert';
import 'dart:io';

/// What the worker never caches as part of the shell.
///
/// CanvasKit comes from Google's CDN, which the worker caches separately,
/// so the local copy (37 MB of variants for every browser) is not wanted.
/// The licences are a megabyte read by almost nobody. The screenshots are the
/// marketing page's (website.html), a megabyte the app never shows, and
/// re-taking them should not count as a new version of the app. The rest
/// are workers and build bookkeeping.
bool isShellFile(String path) {
  if (path.startsWith('canvaskit/')) return false;
  if (path.startsWith('screenshots/')) return false;
  if (path.endsWith('.symbols')) return false;
  const skip = {
    'app_sw.js',
    'firebase-messaging-sw.js',
    'flutter_service_worker.js',
    '.last_build_id',
    'version.json',
    'assets/NOTICES',
  };
  return !skip.contains(path);
}

/// The shell's version: [fnv1a64] over every listed file's path and
/// contents, in order.
///
/// Not cryptographic and not meant to be: it only has to change when a
/// file does, and it keeps this script free of packages.
String shellVersion(List<({String path, List<int> bytes})> files) => fnv1a64([
  for (final f in files) ...[...utf8.encode(f.path), 0, ...f.bytes],
]);

/// FNV-1a, 64 bits, as 16 hex digits.
///
/// In two 32-bit halves rather than relying on 64-bit integers wrapping,
/// which they do on the VM this runs on but not on every platform Dart
/// compiles to.
String fnv1a64(List<int> bytes) {
  var hi = 0xcbf29ce4, lo = 0x84222325;
  for (final byte in bytes) {
    lo ^= byte;
    // Times the FNV prime 0x100000001b3, kept to 64 bits: (hi:lo) times
    // (0x100:0x1b3).
    final loMul = lo * 0x1b3;
    hi = (hi * 0x1b3 + lo * 0x100 + (loMul >> 32)) & 0xffffffff;
    lo = loMul & 0xffffffff;
  }
  String hex(int v) => v.toRadixString(16).padLeft(8, '0');
  return '${hex(hi)}${hex(lo)}';
}

/// The Firebase JS files the app loads as it starts: one for each Firebase
/// package in pubspec.yaml. A test holds this to what those packages ask for.
const firebaseFiles = [
  'firebase-app.js',
  'firebase-app-check.js',
  'firebase-auth.js',
  'firebase-firestore-pipelines.js',
  'firebase-messaging.js',
];

/// Where version [version] of the [firebaseFiles] is loaded from.
List<String> firebaseUrls(String version) => [
  for (final file in firebaseFiles)
    'https://www.gstatic.com/firebasejs/$version/$file',
];

/// The folder of [package], from the last `pub get`.
Directory packageRoot(String package) {
  final config = File('.dart_tool/package_config.json');
  final packages =
      (jsonDecode(config.readAsStringSync()) as Map)['packages'] as List;
  final entry = packages.cast<Map>().firstWhere((p) => p['name'] == package);
  final root = config.absolute.uri.resolve(entry['rootUri'] as String);
  return Directory.fromUri(root);
}

/// The Firebase JS version the installed firebase_core_web loads.
String firebaseJsVersion() {
  final source = File(
    '${packageRoot('firebase_core_web').path}/lib/src/firebase_sdk_version.dart',
  ).readAsStringSync();
  final match = RegExp(
    r"supportedFirebaseJsSdkVersion = '([\d.]+)'",
  ).firstMatch(source);
  if (match == null) {
    throw StateError('firebase_core_web no longer says its JS SDK version.');
  }
  return match.group(1)!;
}

/// The engine a finished build runs on, from its flutter_bootstrap.js: the
/// name of the folder its CanvasKit is loaded from.
String engineRevision(String bootstrap) {
  final match = RegExp(
    r'"engineRevision":"([0-9a-f]{40})"',
  ).firstMatch(bootstrap);
  if (match == null) {
    throw StateError('flutter_bootstrap.js no longer names its engine.');
  }
  return match.group(1)!;
}

/// The template with [version], [paths], [firebase] and [engine] in place of
/// its placeholders.
String stamp(
  String template, {
  required String version,
  required List<String> paths,
  required List<String> firebase,
  required String engine,
}) {
  const versionMark = "'__APP_VERSION__'";
  const shellMark = '/* __APP_SHELL__ */ []';
  const firebaseMark = '/* __APP_FIREBASE__ */ []';
  const engineMark = "'__APP_ENGINE__'";
  if (![
    versionMark,
    shellMark,
    firebaseMark,
    engineMark,
  ].every(template.contains)) {
    throw StateError('app_sw.js has no placeholders to fill — stamped twice?');
  }
  const json = JsonEncoder.withIndent('  ');
  return template
      .replaceFirst(versionMark, "'$version'")
      .replaceFirst(shellMark, json.convert(paths))
      .replaceFirst(firebaseMark, json.convert(firebase))
      .replaceFirst(engineMark, "'$engine'");
}

void main(List<String> args) {
  final root = Directory(args.isEmpty ? 'build/web' : args.first);
  final worker = File('${root.path}/app_sw.js');
  if (!worker.existsSync()) {
    stderr.writeln('No ${worker.path}: build the web app first.');
    exit(1);
  }

  final files = <({String path, List<int> bytes})>[
    for (final entity in root.listSync(recursive: true))
      if (entity is File)
        if (entity.path.substring(root.path.length + 1).replaceAll(r'\', '/')
            case final path when isShellFile(path))
          (path: path, bytes: entity.readAsBytesSync()),
  ]..sort((a, b) => a.path.compareTo(b.path));

  // The build has to be the one these packages make: saving another version's
  // Firebase would leave the app without its own.
  final firebase = firebaseJsVersion();
  if (!File(
    '${root.path}/main.dart.js',
  ).readAsStringSync().contains(firebase)) {
    stderr.writeln(
      'main.dart.js does not load Firebase JS $firebase, which the installed '
      'packages do: run flutter pub get, and build again.',
    );
    exit(1);
  }

  final engine = engineRevision(
    File('${root.path}/flutter_bootstrap.js').readAsStringSync(),
  );

  final version = shellVersion(files);
  final paths = [for (final f in files) f.path];
  worker.writeAsStringSync(
    stamp(
      worker.readAsStringSync(),
      version: version,
      paths: paths,
      firebase: firebaseUrls(firebase),
      engine: engine,
    ),
  );
  final kb = files.fold<int>(0, (sum, f) => sum + f.bytes.length) ~/ 1024;
  stdout.writeln(
    'app_sw.js: version $version, ${paths.length} files, $kb KB to cache, '
    'Firebase JS $firebase, engine ${engine.substring(0, 10)}.',
  );
}
