import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../constants/api.dart';

class AuthService {
  static const _storage = FlutterSecureStorage();
  static const _accessKey = 'accessToken';
  static const _refreshKey = 'refreshToken';

  // ── Token storage ──────────────────────────────────────────────

  static Future<void> saveTokens({
    required String accessToken,
    required String refreshToken,
  }) async {
    await _storage.write(key: _accessKey, value: accessToken);
    await _storage.write(key: _refreshKey, value: refreshToken);
  }

  static Future<String?> getAccessToken() => _storage.read(key: _accessKey);

  static Future<String?> getRefreshToken() => _storage.read(key: _refreshKey);

  static Future<void> clearTokens() async {
    _cachedMe = null;
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }

  // ── Token refresh ──────────────────────────────────────────────

  /// 진행 중인 갱신 요청. 화면 하나가 API 를 여러 개 동시에 부르므로
  /// 만료된 토큰으로 들어가면 401 이 한꺼번에 터진다. 그때 각자 갱신을
  /// 시도하면 서버가 매번 refresh 토큰을 회전시켜서, 먼저 도착한 하나만
  /// 성공하고 나머지는 무효가 된 토큰을 보내 로그아웃된다.
  /// 그래서 갱신은 항상 한 번만 돌고 결과를 모두가 나눠 쓴다.
  static Future<bool>? _refreshInFlight;

  static Future<bool> _tryRefresh() {
    final inFlight = _refreshInFlight;
    if (inFlight != null) return inFlight;

    final future = _refreshOnce();
    _refreshInFlight = future;
    return future.whenComplete(() => _refreshInFlight = null);
  }

  static Future<bool> _refreshOnce() async {
    try {
      final refreshToken = await getRefreshToken();
      if (refreshToken == null) return false;

      final res = await http.post(
        Uri.parse('$kBaseUrl/auth/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refreshToken': refreshToken}),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) return false;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      await _storage.write(
        key: _accessKey,
        value: body['accessToken'] as String,
      );

      // 서버가 refresh 토큰도 새로 발급하고(rotation) 예전 것은 바로 지운다.
      // 이걸 저장하지 않으면 다음 갱신 때 무효한 토큰을 보내 로그아웃된다.
      final newRefreshToken = body['refreshToken'] as String?;
      if (newRefreshToken != null && newRefreshToken.isNotEmpty) {
        await _storage.write(key: _refreshKey, value: newRefreshToken);
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  // 401 시 자동 refresh 후 재시도하는 공통 헬퍼
  static Future<http.Response> _send(
    Future<http.Response> Function(String token) request,
  ) async {
    var token = await getAccessToken() ?? '';
    var res = await request(token);

    if (res.statusCode == 401) {
      // 내가 보내는 사이에 다른 요청이 이미 갱신을 끝냈을 수 있다.
      // 그러면 갱신을 또 돌리지 말고 새 토큰으로 다시 보내기만 하면 된다.
      final current = await getAccessToken() ?? '';
      if (current != token && current.isNotEmpty) {
        return request(current);
      }

      final ok = await _tryRefresh();
      if (!ok) {
        await clearTokens();
        throw const SessionExpiredException();
      }
      token = await getAccessToken() ?? '';
      res = await request(token);
    }

    return res;
  }

  /// 토큰을 붙여 보내고 401이면 자동 갱신 후 재시도한다.
  /// 다른 서비스 파일에서도 같은 인증 흐름을 쓰도록 열어둔다.
  static Future<http.Response> authorized(
    Future<http.Response> Function(String token) request,
  ) => _send(request);

  // ── Public API calls ───────────────────────────────────────────

  static Future<void> sendVerificationCode(String email) async {
    final res = await http.post(
      Uri.parse('$kBaseUrl/auth/email/send'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email}),
    );
    _checkStatus(res);
  }

  static Future<void> verifyCode(String email, String code) async {
    final res = await http.post(
      Uri.parse('$kBaseUrl/auth/email/verify'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'code': code}),
    );
    _checkStatus(res);
  }

  static Future<void> register({
    required String email,
    required String password,
    required String username,
    required int grade,
    required int classNo,
    required int roomNumber,
    required bool canStaying,
    required String gender,
  }) async {
    final res = await http.post(
      Uri.parse('$kBaseUrl/auth/signup'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email,
        'password': password,
        'username': username,
        'grade': grade,
        'class_no': classNo,
        'room_number': roomNumber,
        'can_staying': canStaying,
        'gender': gender == '남자' ? 'MALE' : 'FEMALE',
      }),
    );
    _checkStatus(res);
  }

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    final res = await http.post(
      Uri.parse('$kBaseUrl/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'password': password}),
    );
    _checkStatus(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    _cachedMe = null; // 다른 계정으로 로그인했을 수 있다
    await saveTokens(
      accessToken: body['accessToken'] as String,
      refreshToken: body['refreshToken'] as String,
    );
    return body;
  }

  /// 마지막으로 받아온 내 정보. 이름·방 번호·can_staying 처럼 거의 바뀌지 않는
  /// 값이라 화면마다 다시 부르지 않고 재사용한다.
  /// 로그인한 사용자가 들어갈 화면. 사감은 학생 화면을 보지 않는다.
  ///
  /// [throwOnError] 를 주면 내 정보를 못 읽었을 때 예외를 그대로 던진다.
  /// (스플래시는 그걸로 로그인 여부를 판단한다)
  static Future<String> homeRouteForCurrentUser({
    bool throwOnError = false,
  }) async {
    try {
      final me = await getMe(refresh: true);
      return me['role'] == 'ADMIN' ? '/admin' : '/home';
    } catch (_) {
      if (throwOnError) rethrow;
      // 역할을 못 읽으면 학생 화면으로. (권한이 필요한 API 는 서버가 막는다)
      return '/home';
    }
  }

  static Map<String, dynamic>? _cachedMe;

  /// 진행 중인 요청. 앱 시작 시 여러 화면이 동시에 부르므로 하나로 합친다.
  static Future<Map<String, dynamic>>? _meInFlight;

  /// 내 정보 조회.
  ///
  /// 기본은 캐시를 쓴다. 서버에서 다시 받아야 할 때만 [refresh] 를 켠다.
  /// (프로필 사진 변경 후, 토큰 유효성 확인 등)
  static Future<Map<String, dynamic>> getMe({bool refresh = false}) {
    if (!refresh) {
      final cached = _cachedMe;
      if (cached != null) return Future.value(cached);
      final inFlight = _meInFlight;
      if (inFlight != null) return inFlight;
    }
    final future = _fetchMe();
    _meInFlight = future;
    return future;
  }

  static Future<Map<String, dynamic>> _fetchMe() async {
    try {
      final res = await _send(
        (token) => http.get(
          Uri.parse('$kBaseUrl/users/me'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );
      _checkStatus(res);
      final me = jsonDecode(res.body) as Map<String, dynamic>;
      _cachedMe = me;
      return me;
    } finally {
      _meInFlight = null;
    }
  }

  static Future<String> uploadProfileImage(String filePath) async {
    final res = await _send((token) async {
      final request =
          http.MultipartRequest(
              'PATCH',
              Uri.parse('$kBaseUrl/users/me/profile-image'),
            )
            ..headers['Authorization'] = 'Bearer $token'
            ..files.add(await http.MultipartFile.fromPath('image', filePath));
      final streamed = await request.send();
      return http.Response.fromStream(streamed);
    });
    _checkStatus(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final imageUrl = body['profile_image'] as String;
    _cachedMe?['profile_image'] = imageUrl;
    return imageUrl;
  }

  /// 서버에 프로필 사진 삭제가 생겼는지.
  ///
  /// 아직 없다. 백엔드에 `DELETE /users/me/profile-image` 로 요청해 두었고,
  /// 올라오면 true 로 바꾼다. 그 전까지 화면은 '준비 중' 을 안내한다.
  static const canDeleteProfileImage = false;

  static Future<void> deleteProfileImage() async {
    final res = await _send(
      (token) => http.delete(
        Uri.parse('$kBaseUrl/users/me/profile-image'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    _checkStatus(res);
    _cachedMe?['profile_image'] = null;
  }

  static Future<void> sendContact({
    required String subject,
    required String message,
  }) async {
    final res = await _send(
      (token) => http.post(
        Uri.parse('$kBaseUrl/contact'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'subject': subject, 'message': message}),
      ),
    );
    _checkStatus(res);
  }

  static Future<List<dynamic>> getMeritLogs() async {
    final res = await _send(
      (token) => http.get(
        Uri.parse('$kBaseUrl/merit-logs/me'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ),
    );
    _checkStatus(res);
    return jsonDecode(res.body) as List<dynamic>;
  }

  static Future<int> getMeritSummary() async {
    final res = await _send(
      (token) => http.get(
        Uri.parse('$kBaseUrl/merit-logs/me/summary'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ),
    );
    _checkStatus(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return body['total_merit_score'] as int;
  }

  /// 내 잔류/외박 신청 내역 (최신 주 순).
  static Future<List<dynamic>> getMyStayStatus() async {
    final res = await _send(
      (token) => http.get(
        Uri.parse('$kBaseUrl/stay-status/me'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ),
    );
    _checkStatus(res);
    return jsonDecode(res.body) as List<dynamic>;
  }

  /// 이번 주 잔류/외박 신청. [status] 는 'STAY' 또는 'OUTING'.
  ///
  /// 대상 주(week_start)는 서버가 KST 기준 이번 주 월요일로 정한다.
  /// 잔류 대상자가 아니면 403, 이번 주에 이미 신청했으면 409 가 온다.
  /// 서버에서 parent_phone 이 필수(NOT NULL)라 빈 값은 보내지 않는다.
  static Future<void> createStayStatus(
    String status, {
    required String parentPhone,
  }) async {
    final res = await _send(
      (token) => http.post(
        Uri.parse('$kBaseUrl/stay-status'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'status': status, 'parent_phone': parentPhone}),
      ),
    );
    _checkStatus(res);
  }

  static Future<void> changePassword({
    required String oldPassword,
    required String newPassword,
  }) async {
    final res = await _send(
      (token) => http.patch(
        Uri.parse('$kBaseUrl/users/me/password'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'oldPassword': oldPassword,
          'newPassword': newPassword,
        }),
      ),
    );
    _checkStatus(res);
  }

  static Future<void> deleteAccount() async {
    final res = await _send(
      (token) => http.post(
        Uri.parse('$kBaseUrl/auth/quit'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      ),
    );
    _checkStatus(res);
    await clearTokens();
  }

  static Future<void> logout() async {
    try {
      await _send(
        (token) => http.post(
          Uri.parse('$kBaseUrl/auth/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        ),
      );
    } catch (_) {
      // 백엔드 실패해도 로컬 토큰은 반드시 삭제
    } finally {
      await clearTokens();
    }
  }

  // ── Helper ─────────────────────────────────────────────────────

  static void _checkStatus(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    final body = jsonDecode(res.body);
    final message = body['message'];
    throw ApiException(
      message is List ? message.first.toString() : message.toString(),
    );
  }
}

class ApiException implements Exception {
  const ApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class SessionExpiredException extends ApiException {
  const SessionExpiredException() : super('세션이 만료되었습니다. 다시 로그인해주세요.');
}
