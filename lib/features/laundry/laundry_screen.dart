import '../../shared/date_format.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/laundry_service.dart';
import '../../shared/app_banner.dart';
import '../../shared/app_dialog.dart';
import '../../shared/app_palette.dart';
import '../../shared/app_skeleton.dart';
import 'laundry_reservation_screen.dart';
import 'laundry_schedule_table.dart';
import 'laundry_status_section.dart';
import '../../core/utils/app_clock.dart';
import '../../shared/app_refresh.dart';

class LaundryScreen extends StatefulWidget {
  const LaundryScreen({super.key});
  @override
  State<LaundryScreen> createState() => _LaundryScreenState();
}

class _LaundryScreenState extends State<LaundryScreen> with AppBannerMixin {
  // 테마에 따라 바뀌는 색. build 에서 현재 팔레트를 받아 쓴다.
  late AppPalette _palette;
  Color get _textColor => _palette.textPrimary;
  Color get _errorColor => _palette.statusError;

  bool _isLoading = true;
  bool _isScheduleLoading = false; // 요일 이동 시 표 안쪽만 로딩
  int _scheduleRequestId = 0;
  String? _errorMessage;
  int? _floor;
  int? _roomNumber;
  List<Map<String, dynamic>> _machines = [];

  //고정 시간표
  DateTime _selectedDate = AppClock.now();
  late DateTime _weekStart;
  late DateTime _weekEnd;

  // 요일별 세탁기 사용 시간표
  List<Map<String, dynamic>> _schedule = []; // 주간표에서 선택된 날짜 기준
  List<Map<String, dynamic>> _todaySchedule = []; // 실시간 사용 기준(오늘)

  bool get _canGoPrev => _selectedDate.isAfter(_weekStart);
  bool get _canGoNext => _selectedDate.isBefore(_weekEnd);

  void _changeDay(int delta) {
    final newDate = _selectedDate.add(Duration(days: delta));
    if (newDate.isBefore(_weekStart) || newDate.isAfter(_weekEnd)) return;
    setState(() => _selectedDate = newDate);
    _loadSchedule(newDate);
  }

  /// 날짜 줄 가운데를 눌러 오늘로 돌아온다. 오늘은 늘 이번 주 안이다.
  void _goToday() {
    final now = AppClock.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() => _selectedDate = today);
    _loadSchedule(today);
  }

  Future<void> _loadSchedule(DateTime date) async {
    if (_floor == null) return;
    final requestId = ++_scheduleRequestId;
    if (isSameDay(date, AppClock.now())) {
      setState(() {
        _schedule = _todaySchedule;
        _isScheduleLoading = false;
      });
      return;
    }
    setState(() => _isScheduleLoading = true);
    try {
      final schedule = await LaundryService.getSchedule(
        date: date,
        floor: _floor!,
      );
      if (!mounted || requestId != _scheduleRequestId) return;
      setState(() {
        _schedule = schedule;
        _isScheduleLoading = false;
      });
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } on ApiException catch (e) {
      if (!mounted || requestId != _scheduleRequestId) return;
      setState(() {
        _errorMessage = e.message;
        _isScheduleLoading = false;
      });
    } catch (_) {
      // 통신이 끊기면 ApiException 이 아니라 ClientException 이 올라온다.
      // 여기서 막지 않으면 로딩 플래그가 영영 true 로 남는다.
      if (!mounted || requestId != _scheduleRequestId) return;
      setState(() {
        _errorMessage = '시간표를 불러오지 못했습니다.';
        _isScheduleLoading = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    final now = AppClock.now();
    final daysSinceSunday = now.weekday % 7;
    _weekStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).subtract(Duration(days: daysSinceSunday));
    _weekEnd = _weekStart.add(const Duration(days: 6));
    _selectedDate = DateTime(now.year, now.month, now.day);
    _loadData();
  }

  Future<void> _loadData({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }
    try {
      // 기기 목록은 내 정보와 무관하므로 같이 보낸다.
      final meFuture = AuthService.getMe();
      final machinesFuture = LaundryService.getMachines();

      final me = await meFuture;
      final roomNumber = me['room_number'] as int;
      final floor = roomNumber ~/ 100;

      final allMachines = await machinesFuture;
      final myFloorMachines =
          allMachines.where((m) => (m['id'] as int) ~/ 10 == floor).toList()
            ..sort((a, b) => (a['id'] as int).compareTo(b['id'] as int));

      if (!mounted) return;
      setState(() {
        _floor = floor;
        _roomNumber = roomNumber;
        _machines = myFloorMachines;
        _isLoading = false;
      });

      await _loadTodaySchedule(floor);
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = '데이터를 불러오지 못했습니다: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _loadTodaySchedule(int floor) async {
    try {
      final schedule = await LaundryService.getSchedule(
        date: AppClock.now(),
        floor: floor,
      );
      if (!mounted) return;
      setState(() {
        _todaySchedule = schedule;
        if (isSameDay(_selectedDate, AppClock.now())) {
          _schedule = schedule;
        }
      });
      if (!isSameDay(_selectedDate, AppClock.now())) {
        await _loadSchedule(_selectedDate);
      }
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _errorMessage = '시간표를 불러오지 못했습니다.');
    }
  }

  /// 선택한 날짜의 이 시간대가 이미 시작됐는지 (진행 중 or 지남)
  bool _hasStarted(LaundrySlot slot) {
    final parts = slot.start.split(':');
    final start = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
    return !AppClock.now().isBefore(start);
  }

  bool _isMine(LaundrySlot slot) =>
      slot.type == LaundrySlotType.reserved && slot.room == _roomNumber;

  /// 아직 시작하지 않은 내 예약만 취소할 수 있다.
  bool _canCancel(LaundrySlot slot) => _isMine(slot) && !_hasStarted(slot);

  /// 내 예약을 눌렀을 때 취소할지 말지
  Future<void> _cancelMyReservation(LaundrySlot slot) async {
    final ok = await showConfirmDialog(
      context,
      title: '세탁기 예약을 취소하시겠습니까?',
      message: '',
      confirmText: '확인',
      destructive: true,
    );
    if (ok != true || !mounted) return;

    try {
      final laundryId = _machines[slot.machineNo - 1]['id'] as int;
      final date = dateKey(_selectedDate);
      final start = slot.start;
      final end = slot.end;

      final mine = await LaundryService.getMyReservations();
      final target = mine.where((r) {
        final status = r['status'];
        final startTime = r['start_time'] as String;
        final endTime = r['end_time'] as String;
        return r['laundry_id'] == laundryId &&
            (status == 'PENDING' || status == 'IN_USE') &&
            startTime.substring(0, 10) == date &&
            startTime.substring(11, 16) == start &&
            endTime.substring(11, 16) == end;
      });
      if (target.isEmpty) {
        throw ApiException('취소할 예약을 찾을 수 없습니다.');
      }
      await LaundryService.cancelReservation(target.first['id'] as int);
      if (!mounted) return;
      showSuccessBanner('세탁기 예약이 취소되었습니다.');
      await _loadData(silent: true);
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } on ApiException catch (e) {
      if (mounted) showErrorBanner(e.message);
    } catch (_) {
      // 통신이 끊기면 ApiException 이 아니라 ClientException 이 올라온다.
      if (mounted) showErrorBanner('예약을 취소하지 못했습니다.');
    }
  }

  Future<void> _goToReservation(Map<String, dynamic> machine) async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => LaundryReservationScreen(
          machine: {
            ...machine,
            'machine_no':
                _machines.indexWhere((m) => m['id'] == machine['id']) + 1,
          },
        ),
      ),
    );
    if (result == true) _loadData();
  }

  @override
  Widget build(BuildContext context) {
    _palette = AppPalette.of(context);
    return Scaffold(
      // 배경색은 ThemeData.scaffoldBackgroundColor 가 정한다.
      body: Stack(
        children: [
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 머리말 + 날짜 줄. 스크롤해도 제자리에 있다. ──────
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '남은 세탁기를 확인하고\n빠르게 예약해 보세요.',
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 20),
                      LaundryDateBar(
                        date: _selectedDate,
                        isToday: _isToday,
                        onPrev: _canGoPrev ? () => _changeDay(-1) : null,
                        onNext: _canGoNext ? () => _changeDay(1) : null,
                        onToday: _goToday,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: AppRefreshScrollView(
                    onRefresh: () => _loadData(silent: true),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 24, 20, 16),
                        sliver: SliverList(
                          delegate: SliverChildListDelegate([
                            if (_errorMessage != null) ...[
                              Text(
                                _errorMessage!,
                                style: TextStyle(color: _errorColor),
                              ),
                              const SizedBox(height: 12),
                            ],

                            LaundryStatusSection(
                              floor: _floor,
                              machines: _machines,
                              todaySchedule: _todaySchedule,
                              onTapMachine: _goToReservation,
                              loading: _isLoading,
                              showMachines: _isToday,
                            ),
                            const SizedBox(height: 16),

                            AppSkeletonSwitcher(
                              loading: _isLoading,
                              skeleton: const AppSkeleton(
                                height: 320,
                                radius: 10,
                              ),
                              child: _buildWeeklyScheduleTable(),
                            ),
                            const SizedBox(height: 149),
                          ]),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          buildBanner(),
        ],
      ),
    );
  }

  bool get _isToday => isSameDay(_selectedDate, AppClock.now());

  /// 예약표. 사감 세탁기 관리와 같은 위젯을 쓴다. 날짜 줄은 머리말에 있다.
  Widget _buildWeeklyScheduleTable() {
    final isToday = _isToday;
    // 날짜를 넘기는 동안에는 보던 표를 흐리게 두고 새 표가 오면 바꾼다.
    return AnimatedOpacity(
      opacity: _isScheduleLoading ? 0.4 : 1,
      duration: const Duration(milliseconds: 150),
      child: LaundryScheduleTable(
        machineCount: _machines.length,
        slots: _schedule.map(LaundrySlot.fromJson).toList(),
        highlightNow: isToday,
        isActionable: _canCancel,
        captionOf: (slot) => _isMine(slot) ? '내 예약' : null,
        onTap: _isScheduleLoading
            ? null
            : (slot, _) {
                if (_canCancel(slot)) _cancelMyReservation(slot);
              },
      ),
    );
  }
}
