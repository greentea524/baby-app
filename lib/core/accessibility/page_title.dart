import 'package:material_ui/material_ui.dart';

import '../app_info.dart';

/// Names the browser tab, and the installed app's window, after the screen
/// that is open: "Timeline · Baby App".
///
/// A screen reader says it on arrival, and it is what tells two open tabs
/// apart. Goes above the app; [PageTitle] fills it in from each screen.
class PageTitles extends StatefulWidget {
  const PageTitles({super.key, required this.child});

  final Widget child;

  /// The title now, for `MaterialApp.onGenerateTitle`.
  static String of(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_PageTitlesScope>()
          ?.notifier
          ?.value ??
      appName;

  @override
  State<PageTitles> createState() => _PageTitlesState();
}

class _PageTitlesState extends State<PageTitles> {
  final _title = ValueNotifier<String>(appName);

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _PageTitlesScope(notifier: _title, child: widget.child);
}

class _PageTitlesScope extends InheritedNotifier<ValueNotifier<String>> {
  const _PageTitlesScope({required super.notifier, required super.child});
}

/// Whether the tabs are the page on top, for the [PageTitle]s inside them.
///
/// Each tab has a navigator of its own, so a tab cannot see for itself that
/// Settings has been opened over it.
class PageTitleGate extends InheritedWidget {
  const PageTitleGate({super.key, required this.open, required super.child});

  final bool open;

  @override
  bool updateShouldNotify(PageTitleGate old) => old.open != open;
}

/// A screen's title in its top bar, which also names the browser tab while
/// that screen is the one showing.
///
/// Never put a child's name in [title]: it ends up in the browser's history.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.child, this.button})
    : assert(child == null || button == null);

  final String title;

  /// Shown instead of [title], where the top bar holds something else.
  final Widget? child;

  /// The same, where that is something to press.
  ///
  /// The bar marks what it holds as the page's heading, which would make a
  /// button read out as a heading and nothing more. So [title] becomes the
  /// heading, unseen, with the button a button inside it.
  final Widget? button;

  @override
  Widget build(BuildContext context) {
    // Asked for one at a time, so that a change in any of them builds this
    // again: another page opened over this one or closed, or the tab changed.
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    final tabsOnTop =
        context.dependOnInheritedWidgetOfExactType<PageTitleGate>()?.open ??
        true;
    final tabShowing = TickerMode.valuesOf(context).enabled;
    if (onTop && tabsOnTop && tabShowing) {
      final titles = context
          .getInheritedWidgetOfExactType<_PageTitlesScope>()
          ?.notifier;
      // Not while building: this is under what it changes.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) titles?.value = '$title · $appName';
      });
    }
    if (button != null) {
      return Semantics(
        label: title,
        // With something inside it, only a level makes it one in a browser.
        // The second, as the browser gives every other page's title.
        headingLevel: 2,
        explicitChildNodes: true,
        child: button,
      );
    }
    return child ?? Text(title);
  }
}
