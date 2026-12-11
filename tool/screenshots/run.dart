// Takes the marketing screenshots at 3:40 in the afternoon, whatever the time
// is here.
//
//   dart run tool/screenshots/run.dart
//
// The demo household is built relative to the clock, so the time of day
// decides how full "today" looks: run at 9am and Home has a morning in it.
// Rather than fake the clock inside the app, this runs the screenshots in a
// time zone where it is mid-afternoon now. TZ is honoured by Dart's local
// time on Windows, macOS and Linux alike.
//
// Writes web/screenshots/*.png.

import 'dart:io';

const _hour = 15;
const _minute = 40;

Future<void> main(List<String> args) async {
  final utc = DateTime.now().toUtc();
  var want = DateTime.utc(utc.year, utc.month, utc.day, _hour, _minute);
  var offset = utc.difference(want);
  if (offset.inHours >= 12) {
    want = want.add(const Duration(days: 1));
  } else if (offset.inHours < -12) {
    want = want.subtract(const Duration(days: 1));
  }
  offset = utc.difference(want);

  // POSIX: "XXX5" is five hours west of UTC, local = UTC - offset.
  final minutes = offset.inMinutes;
  final sign = minutes < 0 ? '-' : '';
  final h = minutes.abs() ~/ 60;
  final m = (minutes.abs() % 60).toString().padLeft(2, '0');
  final tz = 'XXX$sign$h:$m';

  stdout.writeln('Taking screenshots at $_hour:$_minute (TZ=$tz)');
  final test = await Process.start(
    'flutter',
    ['test', 'tool/screenshots/screenshots_test.dart', ...args],
    environment: {'TZ': tz},
    runInShell: true,
    mode: ProcessStartMode.inheritStdio,
  );
  exit(await test.exitCode);
}
