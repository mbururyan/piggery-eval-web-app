/// Strings that show on more than one screen.
///
/// web/index.html repeats [tagline] and the app name by hand: the boot
/// loader shows before Flutter (and so before this file) has loaded.
/// Change them there too.
class AppInfo {
  AppInfo._();

  static const name = 'Piggery Evaluator';

  /// Under the name in the sidebar (mono, spaced out).
  static const unit = 'Pig Procurement';

  /// The mono line above the big title on the boot loader and login page.
  static const tagline = "Farmer's Choice · Pig Procurement";

  static const loginBlurb = 'Farm visit data and analytics dashboard.';

  // Keep in step with `version:` in pubspec.yaml.
  static const version = '0.1.0';
}