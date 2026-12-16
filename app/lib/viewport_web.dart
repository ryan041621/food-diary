import 'package:web/web.dart' as web;

// Use the same standard event as Flutter, even when Chrome also exposes
// the legacy webkitHidden property.
Stream<bool> get pageHidden =>
    const web.EventStreamProvider<web.Event>('visibilitychange')
        .forTarget(web.document)
        .map((_) => web.document.hidden);

void refreshViewport() {
  if (web.document.hidden) return;
  // Only the full-page host may have shifted. Leave Flutter's scrollables,
  // text controllers and the user's zoom alone.
  final viewport = web.window.visualViewport;
  if (viewport == null || viewport.scale == 1) {
    web.document.scrollingElement?.scrollTop = 0;
    web.document.body?.scrollTop = 0;
  }
  // The Flutter web engine listens to VisualViewport when available.
  (viewport ?? web.window).dispatchEvent(web.Event('resize'));
}
