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

class SocialLogin {
  SocialLogin(this.page, this.save, this.consume, this.navigate, this.clean);
  final Uri page;
  final void Function(String) save;
  final String? Function() consume;
  final void Function(String) navigate;
  final void Function() clean;
  List<String> providers = [];
  String? withdrawalChallenge;
  static const invalid = ApiFailure(
    400,
    'INVALID_CALLBACK',
    '로그인 요청이 만료되었어요. 다시 로그인해 주세요.',
  );

  Future<bool> initialize(DiaryApi api) async {
    withdrawalChallenge = null;
    final params = page.queryParametersAll;
    final callback =
        params.containsKey('code') ||
        params.containsKey('error') ||
        page.fragment.startsWith('error=');
    String? pending;
    if (callback) {
      clean();
      pending = consume();
    }
    final config = await api.authConfig();
    providers = providerNames.keys.where(config.providers.contains).toList();
    if (!callback) return false;
    if (params.containsKey('error') || page.fragment.startsWith('error=')) {
      throw const ApiFailure(
        400,
        'CANCELLED',
        '소셜 로그인이 완료되지 않았어요. 다시 시도해 주세요.',
      );
    }
    final codes = params['code']!;
    if (pending == null ||
        codes.length != 1 ||
        codes.single.isEmpty ||
        codes.single.length > 2048)
      throw invalid;
    final state = jsonDecode(pending) as Json;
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
