/// Shared branding constants so the display name and icon path stay aligned
/// across screens and copy.
const String appName = 'Baby App';

/// App icon asset reused on the login screen.
const String appIconAsset = 'web/icons/Icon-192.png';

/// Dedicated app support email address.
const String supportEmail = 'mybabyapp.support@gmail.com';

/// Where caregivers can report bugs or ask for help (#57).
/// Defaults to email so families don't need a GitHub account.
const String supportUrl = String.fromEnvironment(
  'SUPPORT_URL',
  defaultValue: 'mailto:$supportEmail?subject=Baby%20App%20Support',
);

/// Plain contact string copied to the clipboard when the user taps copy.
String get supportContactCopyText =>
    supportUrl.startsWith('mailto:') ? supportEmail : supportUrl;

/// Hosting origin for static legal pages (`privacy.html`, `terms.html`) opened
/// from native Android/iOS builds (#51, #77). Web builds always open relative
/// paths on the current origin so they work offline from the app shell.
const String legalBaseUrl = String.fromEnvironment(
  'LEGAL_BASE_URL',
  defaultValue: 'https://baby-6f5b0.web.app',
);
