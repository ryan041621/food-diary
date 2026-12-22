import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

typedef Json = Map<String, dynamic>;
List<Json> objects(Object? value) => (value as List<dynamic>).cast<Json>();
String koreanDate(DateTime now) => now
    .toUtc()
    .add(const Duration(hours: 9))
    .toIso8601String()
    .substring(0, 10);

class ApiFailure implements Exception {
  const ApiFailure(this.status, this.code, this.message);
  final int status;
  final String code;
  final String message;

  bool get accessDenied => status == 401 || status == 403;
}

typedef AuthConfig = ({Uri project, String key, List<String> providers});

class DiaryApi {
  DiaryApi(this.origin, this.client);
  final Uri origin;
  final http.Client client;
  String? _token;
  bool reviewsEnabled = false;
  bool photoPilot = false;
  bool naverEnabled = false;
  bool publicRestaurantsEnabled = false;

  Future<AuthConfig> authConfig() async {
    final response = await _request('GET', origin.resolve('/visit-check/config'));
    final config = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
    reviewsEnabled = config['reviewsEnabled'] == true;
    photoPilot = reviewsEnabled && config['photoPilot'] == true;
    naverEnabled = config['naverEnabled'] == true;
    publicRestaurantsEnabled = config['publicRestaurantsEnabled'] == true;
    final project = Uri.parse(config['project'] as String);
    final key = config['key'] as String;
    if (project.scheme != 'https' || !project.host.endsWith('.supabase.co') ||
        project.userInfo.isNotEmpty || !key.startsWith('sb_publishable_')) {
      throw const ApiFailure(503, 'INVALID_CONFIG', '로그인 설정을 확인해 주세요.');
    }
    return (project:project,key:key,providers:(config['providers'] as List?)?.whereType<String>().toList() ?? <String>[]);
  }

  Future<void> exchangeCode(AuthConfig config, String code, String verifier) async {
    final request = http.Request('POST',config.project.resolve('/auth/v1/token?grant_type=pkce'))
      ..followRedirects=false
      ..headers.addAll({'apikey':config.key,'Content-Type':'application/json'})
      ..body=jsonEncode({'auth_code':code,'code_verifier':verifier});
    final response=await client.send(request).then(http.Response.fromStream).timeout(const Duration(seconds:30));
    if(response.statusCode!=200) {
      throw const ApiFailure(400,'LOGIN_FAILED','소셜 로그인에 실패했어요. 다시 로그인해 주세요.');
    }
    final token=(jsonDecode(utf8.decode(response.bodyBytes)) as Json)['access_token'];
    if(token is! String || token.isEmpty) throw const FormatException();
    _token=token;
  }

  // Signup never replaces a session. Return to the login screen even when
  // the project is configured for automatic email confirmation.
  // The member's consent is stored with the auth account (user metadata); its
  // creation time is the time of consent.
  Future<void> requestSignup(String email, String password, {required String legalVersion}) async {
    final config = await authConfig();
    final signup = config.project.resolve('/auth/v1/signup');
    final target = origin.scheme == 'https'
        ? signup.replace(queryParameters: {'redirect_to': origin.resolve('/').toString()})
        : signup;
    final request = http.Request('POST', target)
      ..followRedirects = false
      ..headers.addAll({'apikey': config.key, 'Content-Type':'application/json'})
      ..body = jsonEncode({'email':email.trim(), 'password':password, 'data':{
        'ageOver14':true, 'termsVersion':legalVersion, 'privacyVersion':legalVersion,
      }});
    final response = await client.send(request).then(http.Response.fromStream)
        .timeout(const Duration(seconds:30));
    if (response.statusCode == 200 || response.statusCode == 201) return;
    final message = switch (response.statusCode) {
      429 => '요청이 많아요. 잠시 후 다시 시도해 주세요.',
      403 => '현재 이메일 가입을 사용할 수 없어요.',
      400 || 422 => '이메일과 비밀번호를 확인해 주세요. 이미 가입했다면 로그인해 주세요.',
      _ => '가입 요청을 처리하지 못했어요. 잠시 후 다시 시도해 주세요.',
    };
    throw ApiFailure(response.statusCode, 'SIGNUP_FAILED', message);
  }

  Future<void> loginWithPassword(String email, String password) async {
    final config=await authConfig();
    final project=config.project;
    final key=config.key;
    final request = http.Request('POST', project.resolve('/auth/v1/token?grant_type=password'))
      ..followRedirects = false
      ..headers.addAll({'apikey': key, 'Content-Type': 'application/json'})
      ..body = jsonEncode({'email': email.trim(), 'password': password});
    final auth = await client.send(request).then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
    if (auth.statusCode != 200) {
      String? code;
      try {
        final body = jsonDecode(auth.body);
        if (body is Map && body['error_code'] is String) {
          code = body['error_code'] as String;
        }
      } on FormatException {
        // A gateway may return plain text.
      }
      final message = switch (code) {
        'invalid_credentials' => '푸드다이어리 계정의 이메일과 비밀번호를 다시 확인해 주세요.',
        'email_not_confirmed' => '가입 이메일로 받은 인증 링크를 누른 뒤 로그인해 주세요.',
        'user_banned' => '이 계정의 로그인이 제한되어 있어요. 관리자에게 문의해 주세요.',
        _ when auth.statusCode == 429 => '로그인 시도가 많아요. 잠시 후 다시 시도해 주세요.',
        _ => '로그인 요청을 처리하지 못했어요. 오류 코드 ${code ?? auth.statusCode}',
      };
      throw ApiFailure(auth.statusCode, code ?? 'LOGIN_FAILED', message);
    }
    _token = (jsonDecode(utf8.decode(auth.bodyBytes)) as Json)['access_token'] as String;
  }

  void signOut() => _token = null;

  Future<Json> _account(String method, [Json? data]) async {
    final config = await authConfig();
    final request = http.Request(method, config.project.resolve('/auth/v1/user'))
      ..followRedirects = false
      ..headers.addAll({'apikey':config.key, 'Authorization':'Bearer $_token'});
    if (data != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode({'data':data});
    }
    final response = await client.send(request).then(http.Response.fromStream)
        .timeout(const Duration(seconds:30));
    if (response.statusCode != 200) {
      throw ApiFailure(response.statusCode, 'ACCOUNT_FAILED', '계정 정보를 확인하지 못했어요. 잠시 후 다시 시도해 주세요.');
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Json;
  }

  // Email sign-up records consent before the account exists. Social accounts
  // have none until the member agrees on the first profile screen.
  Future<bool> hasConsent() async {
    final metadata = (await _account('GET'))['user_metadata'];
    return metadata is Map && metadata['ageOver14'] == true &&
        metadata['termsVersion'] is String && metadata['privacyVersion'] is String;
  }

  Future<void> recordConsent(String legalVersion) => _account('PUT', {
    'ageOver14':true, 'termsVersion':legalVersion, 'privacyVersion':legalVersion,
    'consentedAt':DateTime.now().toUtc().toIso8601String(),
  });

  Future<Json> signIn(String token) {
    _token = token;
    return get('/me');
  }

  Future<void> react(String path, bool enabled) async {
    await _request(enabled ? 'PUT' : 'DELETE', origin.resolve('/v1$path'));
  }

  Future<void> blockMember(String id, bool enabled) async {
    await _request(enabled ? 'PUT' : 'DELETE', origin.resolve('/v1/members/$id/block'));
  }

  Future<Json> put(String path, Json data) => _json('PUT', path, data: data);

  Future<Json> deleteVisit(String id,int version) =>
      _json('DELETE','/visits/$id',data:{'version':version});

  Future<Json> putProfile(Json data) => _json('PUT', '/me', data: data);

  Future<Json> get(String path) => _json('GET', path);

  Future<Json> post(String path, Json data, String key) =>
      _json('POST', path, data: data, key: key);

  Future<Json> verifyVisit(String visit, Json evidence, String key) =>
      _json('PUT', '/visits/$visit/verification', data: evidence, key: key);

  Future<void> putReceipt(String id, MealPhoto photo) async {
    await _request('PUT', origin.resolve('/v1/receipts/$id'),
        bytes: photo.bytes, headers: {'Content-Type': photo.contentType});
  }

  Future<void> editExpense(String id, int version, Json patch) async {
    await _request('PATCH', origin.resolve('/v1/visits/$id'), bytes: utf8.encode(jsonEncode(patch)),
        headers: {'Content-Type': 'application/json', 'If-Match': '"$version"'});
  }

  Future<void> putStoreEvidence(String id, MealPhoto photo) async {
    await _request('PUT',origin.resolve('/v1/store-evidence/$id'),
        bytes:photo.bytes,headers:{'Content-Type':photo.contentType});
  }

  Future<void> putBoard(String id, MealPhoto photo) async {
    await _request('PUT',origin.resolve('/v1/menu-boards/$id'),
        bytes:photo.bytes,headers:{'Content-Type':photo.contentType});
  }

  Future<void> putFoodPhoto(String id, MealPhoto photo) async {
    await _request('PUT', origin.resolve('/v1/food-photos/$id'),
        bytes: photo.bytes, headers: {'Content-Type': photo.contentType});
  }

  Future<Json> editReview(Json review, int stars, String body, {List<String>? tags}) =>
      _json('PATCH',"/reviews/${review['id']}",data:{
        'oldStars':review['stars'],'oldBody':review['body'],'stars':stars,'body':body,
        if (tags != null) ...{'tags': tags, 'oldTags': review['tags'] ?? []},
      });

  Future<Json> changeReview(String id, String? visibility) => visibility == null
      ? _json('DELETE', '/reviews/$id')
      : _json('PATCH', '/reviews/$id', data: {'visibility': visibility});

  Future<Json> complete(String id) => _json('PUT', '/uploads/$id/completion');

  Future<Json> _json(
    String method,
    String path, {
    Json? data,
    String? key,
  }) async {
    final response = await _request(
      method,
      origin.resolve('/v1$path'),
      bytes: data == null ? null : utf8.encode(jsonEncode(data)),
      headers: {
        if (data != null) 'Content-Type': 'application/json',
        if (key != null) 'Idempotency-Key': key,
      },
    );
    return jsonDecode(utf8.decode(response.bodyBytes)) as Json;
  }

  Future<void> upload(Json slot, Uint8List bytes) async {
    await _request(
      'PUT',
      Uri.parse(slot['url'] as String),
      bytes: bytes,
      headers: (slot['headers'] as Json).cast<String, String>(),
    );
  }

  Future<Uint8List> photo(String url) async =>
      (await _request('GET', Uri.parse(url))).bodyBytes;

  Future<http.Response> _request(
    String method,
    Uri url, {
    List<int>? bytes,
    Map<String, String> headers = const {},
  }) async {
    if (url.origin != origin.origin) {
      throw const ApiFailure(400, 'INVALID_ORIGIN', '요청 주소를 확인해 주세요.');
    }
    final request = http.Request(method, url)..followRedirects = false;
    request.headers.addAll(headers);
    final token = _token;
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (bytes != null) request.bodyBytes = bytes;
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    Json error = {};
    try {
      error = jsonDecode(utf8.decode(response.bodyBytes)) as Json;
    } catch (_) {
      // A local network or gateway error may return a non-JSON response.
    }
    throw ApiFailure(
      response.statusCode,
      error['code'] as String? ?? 'REQUEST_FAILED',
      error['message'] as String? ?? '다시 시도해 주세요.',
    );
  }
}

class MealPhoto {
  const MealPhoto(this.name, this.contentType, this.bytes);
  final String name;
  final String contentType;
  final Uint8List bytes;
}

String photoIdKey() {
  final value = requestKey();
  return '${value.substring(0, 8)}-${value.substring(8, 12)}-4${value.substring(13, 16)}-8${value.substring(17, 20)}-${value.substring(20, 32)}';
}

String requestKey() {
  final random = Random.secure();
  return List.generate(
    24,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class SaveMeal {
  SaveMeal({
    required this.storeId,
    required this.menuId,
    required this.recordedDate,
    required this.paidKrw,
    required this.stars,
    required MealPhoto photo,
    String? visitId,
  }) : _photo = photo,
       _visitId = visitId;

  final String storeId;
  final String menuId;
  final String recordedDate;
  final int? paidKrw;
  final int stars;
  final String _visitKey = requestKey();
  final String _reviewKey = requestKey();
  String _uploadKey = requestKey();
  MealPhoto _photo;
  String? _visitId;
  Json? _slot;
  bool _staged = false;
  bool _ready = false;

  void replaceUnsubmittedPhoto(MealPhoto photo) {
    _photo = photo;
    _uploadKey = requestKey();
    _slot = null;
    _staged = false;
    _ready = false;
  }

  Future<Json> submit(DiaryApi api) async {
    _visitId ??=
        (await api.post('/visits', {
              'storeId': storeId,
              'recordedDate': recordedDate,
              'paidKrw': paidKrw,
            }, _visitKey))['id']
            as String;
    if (!_ready) {
      _slot ??= await api.post('/uploads', {
        'kind': 'food',
        'contentType': _photo.contentType,
        'byteLength': _photo.bytes.length,
      }, _uploadKey);
      final slot = _slot!;
      if (!_staged) {
        await api.upload(slot, _photo.bytes);
        _staged = true;
      }
      final status = await api.complete(slot['id'] as String);
      if (status['status'] != 'ready') {
        throw const ApiFailure(
          409,
          'UPLOAD_PROCESSING',
          '사진 확인 중입니다. 다시 시도해 주세요.',
        );
      }
      _ready = true;
    }
    return api.post('/reviews', {
      'visitId': _visitId,
      'menuId': menuId,
      'foodUploadId': _slot!['id'],
      'stars': stars,
      'visibility': 'private',
    }, _reviewKey);
  }
}
