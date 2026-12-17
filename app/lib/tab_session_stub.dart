// Non-web builds have no sibling browser tabs.
class TabSession {
  TabSession(void Function(String) receive);
  void notify(String account) {}
  void closeCapture() {}
  void dispose() {}
}
