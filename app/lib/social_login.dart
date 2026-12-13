import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

import 'diary_api.dart';

const providerNames = {
  'kakao': '카카오',
  'google': '구글',
  'custom:naver': '네이버',
  'apple': 'Apple',
};

// Email confirmations may arrive with an implicit session. This app
// requires a separate login and must not keep that fragment in history.
Uri loginPage(Uri page, void Function() clean) {
  if (RegExp(r'(^|&)(access_token|refresh_token)=').hasMatch(page.fragment)) {
    clean();
    return page.resolve('/');
  }
  return page;
}

class SocialLogin {
  SocialLogin(this.page, this.save, this.consume, this.navigate, this.clean);
  final Uri page;
  final void Function(String) save;
  final String? Function() consume;
  final void Function(String) navigate;
  final void Function() clean;
  List<String> providers = [];
  String? withdrawalChallenge;
  bool _readCallback = false;
  bool retryConfig = false;
  String? _pending;
  bool _cancelled = false;

  void discardCallback() {
    _pending = null;
    _cancelled = false;
    retryConfig = false;
    withdrawalChallenge = null;
  }

  static const invalid = ApiFailure(
    400,
    'INVALID_CALLBACK',
    '로그인 요청이 만료되었어요. 다시 로그인해 주세요.',
  );

  Future<bool> initialize(DiaryApi api) async {
    withdrawalChallenge = null;
    final params = page.queryParametersAll;
    if (!_readCallback) {
      _readCallback = true;
      _cancelled =
          params.containsKey('error') || page.fragment.startsWith('error=');
      if (_cancelled || params.containsKey('code')) {
        clean();
        _pending = consume() ?? '';
      }
    }
    // Keep the verifier only in memory while the configuration is unavailable.
    retryConfig = true;
    final config = await api.authConfig();
    retryConfig = false;
    providers = providerNames.keys.where(config.providers.contains).toList();
    final pending = _pending;
    final cancelled = _cancelled;
    discardCallback();
    if (pending == null) return false;
    if (cancelled) {
      throw const ApiFailure(
        400,
        'CANCELLED',
        '소셜 로그인이 완료되지 않았어요. 다시 시도해 주세요.',
      );
    }
    final codes = params['code']!;
    if (pending.isEmpty ||
        codes.length != 1 ||
        codes.single.isEmpty ||
        codes.single.length > 2048)
      throw invalid;
    final Object? state;
    try {
      state = jsonDecode(pending);
    } on FormatException {
      throw invalid;
    }
    if (state is! Json ||
        state['time'] is! int ||
        state['verifier'] is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(state['verifier'] as String) ||
        (state['withdrawal'] != null && state['withdrawal'] is! String)) {
      throw invalid;
    }
    final age = DateTime.now().millisecondsSinceEpoch - (state['time'] as int);
    if (state['project'] != config.project.origin ||
        !providers.contains(state['provider']) ||
        age < 0 ||
        age > 600000 ||
        page.origin != api.origin.origin)
      throw invalid;
    await api.exchangeCode(config, codes.single, state['verifier'] as String);
    withdrawalChallenge = state['withdrawal'] as String?;
    return true;
  }

  Future<void> start(
    DiaryApi api,
    String provider, {
    String? withdrawal,
  }) async {
    discardCallback();
    final config = await api.authConfig();
    if (page.scheme != 'https' ||
        page.origin != api.origin.origin ||
        !providerNames.containsKey(provider) ||
        !config.providers.contains(provider))
      throw invalid;
    final random = Random.secure();
    String encode(List<int> bytes) =>
        base64Url.encode(bytes).replaceAll('=', '');
    final verifier = encode(List.generate(32, (_) => random.nextInt(256)));
    final challenge = encode(sha256.convert(ascii.encode(verifier)).bytes);
    save(
      jsonEncode({
        'provider': provider,
        'project': config.project.origin,
        'time': DateTime.now().millisecondsSinceEpoch,
        'verifier': verifier,
        if (withdrawal != null) 'withdrawal': withdrawal,
      }),
    );
    navigate(
      config.project
          .resolve('/auth/v1/authorize')
          .replace(
            queryParameters: {
              'provider': provider,
              'redirect_to': page.resolve('/').toString(),
              'code_challenge': challenge,
              'code_challenge_method': 's256',
            },
          )
          .toString(),
    );
  }
}
