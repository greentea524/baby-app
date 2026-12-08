import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'action_snack_bar.dart';

/// A write started synchronously whose document id is known straight away, so
/// an Undo action can name the record without waiting on the network (#21, #55).
typedef PendingAdd = ({String id, Future<void> written});

/// Starts [write], closes the sheet straight away, and reports a failure on
/// whatever is underneath.
///
/// Deliberately does **not** await the write before closing. With offline
/// persistence on, a Firestore write future does not complete until the
/// server acknowledges it — the local cache is updated immediately, but the
/// future stays pending for as long as the device is offline. Awaiting it to
/// close the sheet means a caregiver with no signal watches a spinner
/// forever, force-quits, and logs the feed a second time (#21).
///
/// The record is in the local cache the moment [write] is called, so every
/// stream in the app already reflects it. Closing is the honest thing to do.
///
/// Two consequences worth knowing:
///
/// * The failure arrives on a screen that is no longer this one — hence the
///   messenger, captured before the pop, and hence [failure], a complete
///   sentence rather than a noun, because it may land long after the moment
///   that would have explained it.
/// * Offline, a rejected write is not rejected until it reaches the server.
///   A permission error can therefore surface minutes after the fact, on
///   reconnect. That is a property of the queue, not of this function; the
///   alternative is not reporting it at all.
void saveAndClose(
  BuildContext context,
  Future<void> Function() write, {
  required String failure,
}) {
  // Both looked up before the pop. Afterwards this context is defunct, which
  // is precisely when the error turns up.
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  unawaited(HapticFeedback.lightImpact());

  // Future.sync rather than write(): a repository that throws on the spot —
  // a bad argument, a null check — would otherwise blow past the pop and
  // leave the sheet open with no message.
  unawaited(
    Future.sync(write).catchError((Object error) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('$failure: $error')));
    }),
  );

  navigator.pop();
}

/// Starts a new record via [write], closes the sheet straight away, and shows
/// a brief confirmation [actionSnackBar] with a one-tap [undo] (#55).
///
/// If [write] throws synchronously or its future rejects later, any
/// confirmation bar is replaced with [failure] so a failed save never leaves an
/// Undo prompt behind.
void addAndClose(
  BuildContext context, {
  required PendingAdd Function() write,
  required Future<void> Function(String id) undo,
  required String saved,
  required String failure,
  required String undoFailure,
  Duration duration = const Duration(seconds: 4),
}) {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context);
  unawaited(HapticFeedback.lightImpact());

  void showFailure(String prefix, Object error) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$prefix: $error')));
  }

  final PendingAdd added;
  try {
    added = write();
  } catch (error) {
    showFailure(failure, error);
    navigator.pop();
    return;
  }

  unawaited(
    added.written.catchError((Object error) => showFailure(failure, error)),
  );

  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      actionSnackBar(
        content: Text(saved),
        actionLabel: 'Undo',
        duration: duration,
        onAction: () => unawaited(
          Future.sync(
            () => undo(added.id),
          ).catchError((Object error) => showFailure(undoFailure, error)),
        ),
      ),
    );

  navigator.pop();
}
