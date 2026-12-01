import '../../shared/date_format.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../constants/api.dart';
import 'auth_service.dart';

class LaundryService {
  static Future<http.Response> _send(
    Future<http.Response> Function(String token) request,
  ) async {
    var token = await AuthService.getAccessToken() ?? '';
    var res = await request(token);
    if (res.statusCode == 401) {
      try {
        await AuthService.getMe(refresh: true);
      } on SessionExpiredException {
        rethrow;
      }
      token = await AuthService.getAccessToken() ?? '';
      res = await request(token);
    }
    return res;
  }

  /// [floor] 를 빼면 서버가 로그인한 사람의 층으로 채운다. 사감은 방이 없어서
  /// 층을 꼭 넘겨야 한다.
  static Future<List<Map<String, dynamic>>> getMachines({int? floor}) async {
    final query = floor == null ? '' : '?floor=$floor';
    final res = await _send(
      (token) => http.get(
        Uri.parse('$kBaseUrl/laundry$query'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    _checkStatus(res);
    return List<Map<String, dynamic>>.from(jsonDecode(res.body) as List);
  }

  static Future<List<Map<String, dynamic>>> getMyReservations() async {
    final res = await _send(
      (token) => http.get(
        Uri.parse('$kBaseUrl/laundry/requests/me'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    _checkStatus(res);
    return List<Map<String, dynamic>>.from(jsonDecode(res.body) as List);
  }

  static Future<List<Map<String, dynamic>>> getSchedule({
    required DateTime date,
    required int floor,
  }) async {
    final dateStr = dateKey(date);
    final res = await _send(
      (token) => http.get(
        Uri.parse('$kBaseUrl/laundry/schedule?date=$dateStr&floor=$floor'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    _checkStatus(res);
    return List<Map<String, dynamic>>.from(jsonDecode(res.body) as List);
  }

  static Future<int> createReservation({
    required int laundryId,
    required int roomNumber,
    required DateTime start,
    required DateTime end,
  }) async {
    final res = await _send(
      (token) => http.post(
        Uri.parse('$kBaseUrl/laundry/requests'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({
          'laundry_id': laundryId,
          'room_number': roomNumber,
          'start_time': start.toIso8601String(),
          'end_time': end.toIso8601String(),
        }),
      ),
    );
    _checkStatus(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return body['reservationId'] as int;
  }

  static Future<void> cancelReservation(int reservationId) async {
    final res = await _send(
      (token) => http.delete(
        Uri.parse('$kBaseUrl/laundry/reservations/$reservationId'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    _checkStatus(res);
  }

  // ── 사감용 ────────────────────────────────────────────────

  /// 한 층의 세탁기. id 순서가 곧 1호·2호·3호다. (서버가 그렇게 번호를 매긴다)
  static Future<List<LaundryMachine>> getFloorMachines(int floor) async {
    final machines = await getMachines(floor: floor);
    machines.sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));
    return [
      for (var i = 0; i < machines.length; i++)
        LaundryMachine.fromJson(machines[i], machineNo: i + 1),
    ];
  }

  /// 한 층의 그날 시간표.
  static Future<List<LaundrySlot>> getFloorSlots({
    required DateTime date,
    required int floor,
  }) async {
    final schedule = await getSchedule(date: date, floor: floor);
    return schedule.map(LaundrySlot.fromJson).toList();
  }

  /// 세탁기를 고장으로 표시하거나 되돌린다.
  static Future<void> setBroken(int machineId, {required bool broken}) async {
    final res = await _send(
      (token) => http.patch(
        Uri.parse('$kBaseUrl/admin/laundry/machines/$machineId'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'status': broken ? 'BROKEN' : 'AVAILABLE'}),
      ),
    );
    _checkStatus(res);
  }

  /// 학생이 신청한 예약을 사감이 취소한다.
  ///
  /// 서버에 아직 없다. 백엔드에 요청한 경로로 미리 맞춰 둔다. 고정 배정은
  /// 예약 행이 아니라 이 경로로는 애초에 지울 수 없다.
  static Future<void> forceCancel(int requestId) async {
    final res = await _send(
      (token) => http.delete(
        Uri.parse('$kBaseUrl/admin/laundry/requests/$requestId'),
        headers: {'Authorization': 'Bearer $token'},
      ),
    );
    _checkStatus(res);
  }

  static void _checkStatus(http.Response res) {
    if (res.statusCode >= 200 && res.statusCode < 300) return;
    final body = jsonDecode(res.body);
    final message = body['message'];
    throw ApiException(
      message is List ? message.first.toString() : message.toString(),
    );
  }
}

class LaundryMachine {
  const LaundryMachine({
    required this.id,
    required this.machineNo,
    required this.broken,
  });

  factory LaundryMachine.fromJson(
    Map<String, dynamic> json, {
    required int machineNo,
  }) => LaundryMachine(
    id: json['id'] as int,
    machineNo: machineNo,
    broken: json['status'] == 'BROKEN',
  );

  final int id;

  /// 층 안에서의 번호. 화면에 '1호' 로 나온다.
  final int machineNo;
  final bool broken;
}

enum LaundrySlotType { fixed, reserved, open }

/// 시간표의 한 칸.
class LaundrySlot {
  const LaundrySlot({
    required this.machineNo,
    required this.start,
    required this.end,
    required this.type,
    this.room,
    this.room2,
    this.requestId,
    this.username,
  });

  factory LaundrySlot.fromJson(Map<String, dynamic> json) => LaundrySlot(
    machineNo: json['machine_no'] as int,
    start: _hhmm(json['start_time'] as String),
    end: _hhmm(json['end_time'] as String),
    type: switch (json['type']) {
      'FIXED' => LaundrySlotType.fixed,
      'RESERVED' => LaundrySlotType.reserved,
      _ => LaundrySlotType.open,
    },
    room: json['room_number'] as int?,
    room2: json['room_number_2'] as int?,
    // 아래 둘은 서버에 요청해 둔 값이다. 오기 전까지는 null.
    requestId: json['request_id'] as int?,
    username: json['username'] as String?,
  );

  final int machineNo;

  /// 'HH:MM'
  final String start;
  final String end;
  final LaundrySlotType type;
  final int? room;

  /// 고정 배정을 두 호실이 나눠 쓸 때만 있다.
  final int? room2;
  final int? requestId;
  final String? username;

  String get timeRange => '$start~$end';

  /// '501' 또는 '501·502'
  String? get roomsLabel {
    if (room == null) return null;
    return room2 == null ? '$room' : '$room·$room2';
  }

  /// [at] 시각에 이 칸이 돌고 있는지. 날짜는 보지 않는다.
  bool isRunningAt(DateTime at) => spans(start, end, at);

  /// 'HH:MM' 두 개 사이에 [at] 시각이 드는지. 끝 시각은 넣지 않는다.
  static bool spans(String start, String end, DateTime at) {
    final minutes = at.hour * 60 + at.minute;
    return minutes >= _minutes(start) && minutes < _minutes(end);
  }

  static String _hhmm(String hhmmss) => hhmmss.substring(0, 5);

  static int _minutes(String hhmm) {
    final parts = hhmm.split(':');
    return int.parse(parts[0]) * 60 + int.parse(parts[1]);
  }
}
