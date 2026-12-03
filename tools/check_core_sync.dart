// Checks that the web's copies of the phone's rule files are still
// IDENTICAL to the phone's own files.
//
// Run from piggery_web\ :
//
//   dart tool/check_core_sync.dart
//
// Why this exists: lib/core/ holds copies of the phone app's scoring,
// projections, models and helpers. If one copy is changed and the other
// isn't, the phone and the web show different numbers for the same visit.
// This turns that silent drift into a one-line warning. Run it before
// every deploy, and after any change to the phone's rules.
//
// Line endings are ignored (Windows CRLF vs LF), nothing else is.
// Uses only dart:io: no packages, no `pub get`.

import 'dart:io';

/// Each file's path under lib/, the same in both apps on purpose, so the
/// copies' own imports (../constants/...) work unchanged.
const files = [
  'constants/visit_template.dart',
  'constants/kenya_locations.dart',
  'models/visit.dart',
  'models/farmer.dart',
  'utils/formatters.dart',
  'utils/search_tokens.dart',
  'utils/validators.dart',
  'services/projections.dart',
  'services/analytics.dart',
  'services/pdf_report.dart',
];

/// The phone app, beside piggery_web in the same outer folder.
const phoneLib = '../piggery_evaluator/lib';

void main() {
  if (!Directory(phoneLib).existsSync()) {
    stderr.writeln('Can\'t find the phone app at $phoneLib. Run this from piggery_web\\.');
    exit(2);
  }

  var problems = 0;
  for (final rel in files) {
    final phone = File('$phoneLib/$rel');
    final web = File('lib/core/$rel');

    if (!phone.existsSync() || !web.existsSync()) {
      stdout.writeln('MISSING    $rel  (phone: ${phone.existsSync()}, web: ${web.existsSync()})');
      problems++;
      continue;
    }

    String norm(File f) => f.readAsStringSync().replaceAll('\r\n', '\n');
    if (norm(phone) == norm(web)) {
      stdout.writeln('match      $rel');
    } else {
      stdout.writeln('DIFFERENT  $rel');
      problems++;
    }
  }

  stdout.writeln('');
  if (problems == 0) {
    stdout.writeln('All ${files.length} files match the phone app.');
  } else {
    stdout.writeln('$problems file(s) out of step. Copy the phone\'s version over the '
        'web\'s (lib/core/...), then run the web tests: flutter test');
    exit(1);
  }
}