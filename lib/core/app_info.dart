/// Shared branding constants so the display name and icon path stay aligned
/// across screens and copy.
const String appName = 'Baby App';

/// App icon asset reused on the login screen.
const String appIconAsset = 'web/icons/Icon-192.png';

/// Where caregivers can report bugs or ask for help (#57).
const String supportUrl = String.fromEnvironment(
  'SUPPORT_URL',
  defaultValue: 'https://github.com/greentea524/baby-app/issues',
);
