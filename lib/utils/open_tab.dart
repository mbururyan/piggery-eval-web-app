import 'package:web/web.dart' as web;

/// Opens an app page (e.g. "/farmers/abc123") in a NEW browser tab, for
/// Ctrl+click / middle-click on a table row, like a normal web link.
///
/// The new tab starts the app afresh (and re-reads its data), so it's
/// only done when asked for; a plain click stays in this tab.
void openInNewTab(String path) {
  final url = Uri.base.resolve(path).toString();
  web.window.open(url, '_blank');
}