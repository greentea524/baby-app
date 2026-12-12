import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/web/browser_env.dart';

/// The privacy policy, a static page beside the app: `web/privacy.html`.
///
/// Static rather than a screen in the app, because it has to be readable by
/// people who have not signed in — and by Google, whose sign-in consent
/// screen links to it — without loading the app at all.
const privacyPolicyPath = '/privacy.html';

/// The terms of use, a static page beside the app: `web/terms.html` (#77).
const termsOfUsePath = '/terms.html';

/// Concise non-medical disclaimer surfaced in onboarding and Settings (#77).
const medicalDisclaimerText =
    'For personal tracking only — not medical advice.';

void openPrivacyPolicy() => openInNewTab(privacyPolicyPath);

void openTermsOfUse() => openInNewTab(termsOfUsePath);

/// Only on the web for now: that is where the pages are served, and the app
/// has no way to open a link off the web until it carries url_launcher (#51).
bool get privacyPolicyAvailable => kIsWeb;

class _LegalLinkButton extends StatelessWidget {
  const _LegalLinkButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (!privacyPolicyAvailable) return const SizedBox.shrink();
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        textStyle: Theme.of(context).textTheme.bodySmall,
      ),
      child: Text(label),
    );
  }
}

/// A small "Privacy policy" link, for under the sign-in buttons.
class PrivacyPolicyLink extends StatelessWidget {
  const PrivacyPolicyLink({super.key});

  @override
  Widget build(BuildContext context) => const _LegalLinkButton(
    label: 'Privacy policy',
    onPressed: openPrivacyPolicy,
  );
}

/// A small "Terms of use" link, matching [PrivacyPolicyLink] (#77).
class TermsOfUseLink extends StatelessWidget {
  const TermsOfUseLink({super.key});

  @override
  Widget build(BuildContext context) =>
      const _LegalLinkButton(label: 'Terms of use', onPressed: openTermsOfUse);
}

/// Privacy policy and Terms of use links together under sign-in (#77).
class LegalLinks extends StatelessWidget {
  const LegalLinks({super.key});

  @override
  Widget build(BuildContext context) {
    if (!privacyPolicyAvailable) return const SizedBox.shrink();
    return const Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [PrivacyPolicyLink(), TermsOfUseLink()],
    );
  }
}

/// Brief non-medical reminder shown during onboarding and in Settings (#77).
class MedicalNotice extends StatelessWidget {
  const MedicalNotice({super.key, this.textAlign = TextAlign.center});

  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      medicalDisclaimerText,
      textAlign: textAlign,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}
