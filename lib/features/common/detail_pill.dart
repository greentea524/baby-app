import 'package:material_ui/material_ui.dart';

/// The way from a Home row into its own screen: a small rounded pill at the
/// row's top-right, saying what is there, with a chevron after it.
///
/// One shape for any row that leads somewhere, so a way into another screen
/// always looks like the same kind of control. The fridge row has one.
class DetailPill extends StatelessWidget {
  const DetailPill({
    super.key,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
    this.icon,
    this.background,
    this.foreground,
  });

  /// What is behind it, in a word or two: "Open".
  final String label;

  /// What a screen reader announces: where the pill goes, not only what it
  /// says.
  final String semanticLabel;

  final VoidCallback onTap;

  final IconData? icon;

  /// A state's colours, for a pill that is also a warning. The calm tonal
  /// ones otherwise.
  final Color? background;
  final Color? foreground;

  static const _radius = 14.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = background ?? theme.colorScheme.secondaryContainer;
    final fg = foreground ?? theme.colorScheme.onSecondaryContainer;
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(_radius),
        child: InkWell(
          borderRadius: BorderRadius.circular(_radius),
          onTap: onTap,
          // Only the words are hidden, being said above. The press and the
          // keyboard focus are the InkWell's, and have to be heard.
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon case final it?) ...[
                    Icon(it, size: 16, color: fg),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: fg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: fg),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
