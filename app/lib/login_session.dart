import 'dart:convert';

import 'diary_api.dart';
import 'favorite_memory.dart' if (dart.library.js_interop) 'favorite_web.dart';

/// 로그인 유지에 필요한 값. 비밀번호·이메일·접근 토큰은 저장하지 않는다.
///
/// 탭(앱에서는 실행 중인 메모리)에는 항상, 기기에는 [keep]일 때만 둔다.
/// 갱신 토큰은 쓸 때마다 바뀌므로 여러 탭은 기기에 있는 최신 값을 함께 쓴다.
class LoginSession {
  const LoginSession(this.user, this.refresh, {required this.keep, this.at = 0});
  static const key = 'food-diary.session';
  final String user, refresh;
  final bool keep;
  final int at;

  static LoginSession? _read(String? Function(String) from) {
    try {
      final data = jsonDecode(from(key) ?? 'null');
      if (data is Json &&
          data['user'] is String &&
          data['refresh'] is String &&
          (data['refresh'] as String).isNotEmpty) {
        return LoginSession(
          data['user'] as String,
          data['refresh'] as String,
          keep: data['keep'] == true,
          at: data['at'] is int ? data['at'] as int : 0,
        );
      }
    } catch (_) {
      // 저장소가 막혔거나 값이 깨졌으면 로그인하지 않은 것으로 본다.
    }
    return null;
  }

  static void _write(void Function(String, String?) to, String? value) {
    try {
      to(key, value);
    } catch (_) {
      // 저장하지 못해도 지금 화면의 로그인은 이어진다.
    }
  }

  /// 새로고침하거나 다시 열었을 때 이어 갈 로그인.
  static LoginSession? saved() {
    final tab = _read(readSession);
    final device = _read(readSaved);
    if (tab == null) return device;
    if (!tab.keep) return tab;
    // 다른 탭에서 로그아웃하면 기기 값이 없어진다. 되살린 탭도 따른다.
    if (device == null) return null;
    return tab.latest();
  }

  /// 다른 탭이 먼저 갱신했으면 그 값. 다른 계정의 값은 쓰지 않는다.
  LoginSession latest() {
    if (!keep) return this;
    final device = _read(readSaved);
    return device != null && device.user == user && device.at > at
        ? device
        : this;
  }

  void save({required bool login}) {
    final value = jsonEncode({
      'user': user,
      'refresh': refresh,
      'keep': keep,
      'at': at,
    });
    _write(writeSession, value);
    // 갱신이 다른 탭의 로그아웃이나 다른 계정의 로그인을 덮어쓰면 안 된다.
    if (keep && (login || _read(readSaved)?.user == user)) {
      _write(writeSaved, value);
    } else if (login && !keep && _read(readSaved)?.user == user) {
      // 유지하지 않기로 했으면 이 계정의 이전 로그인도 기기에 남기지 않는다.
      _write(writeSaved, null);
    }
  }

  /// 로그아웃은 이 계정의 값을, 만료는 만료된 그 값만 지운다.
  void forget({bool expired = false}) {
    _write(writeSession, null);
    final device = _read(readSaved);
    if (device?.user == user && (!expired || device?.refresh == refresh)) {
      _write(writeSaved, null);
    }
  }
}
