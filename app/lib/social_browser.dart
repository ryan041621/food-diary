import 'package:web/web.dart' as web;

import 'social_login.dart';

SocialLogin? browserLogin() {
  const key = 'food-diary.pkce';
  final window = web.window;
  void clean() => window.history.replaceState(null, '', '/');
  return SocialLogin(
    loginPage(Uri.base, clean),
    (state) => window.sessionStorage.setItem(key, state),
    () {
      final state = window.sessionStorage.getItem(key);
      window.sessionStorage.removeItem(key);
      return state;
    },
    (url) => window.location.assign(url),
    clean,
  );
}
