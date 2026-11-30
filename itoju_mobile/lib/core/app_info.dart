/// Facts about this build, shown in Settings > About so a person (and whoever
/// helps them) can say exactly which version they have.
///
/// Keep [kAppVersion] and [kAppBuild] equal to `version:` in pubspec.yaml: a test
/// fails if they drift apart, so a release can't go out showing the old number.
const String kAppVersion = '1.4.3';
const int kAppBuild = 22;

/// Where the privacy policy lives (a web page). Fill this in and the Privacy
/// policy row appears in Settings > About; while it is empty the row is hidden
/// rather than pointing nowhere.
const String kPrivacyPolicyUrl = '';

/// The address people can write to for help. Fill this in and the Contact
/// support row appears in Settings > About (tapping it copies the address).
const String kSupportEmail = '';
