import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/services/auth_service.dart';
import '../../../core/services/laundry_service.dart';
import '../../../core/utils/app_clock.dart';
import '../../../shared/app_banner.dart';
import '../../../shared/app_colors.dart';
import '../../../shared/app_dialog.dart';
import '../../../shared/app_palette.dart';
import '../../../shared/app_refresh.dart';
import '../../../shared/app_skeleton.dart';
import '../../../shared/date_format.dart';
import '../../laundry/laundry_schedule_table.dart';
import '../admin_player.dart';
import '../laundry_slot_sheet.dart';

/// 세탁기 관리.
///
/// 층마다 지금 돌고 있는 세탁기와 그날 예약표를 보여준다. 신청 예약을 누르면
/// 취소할 수 있고, 고정 배정은 취소할 수 없다.
///
/// 층별 사감 계정이 생기면 한 층만 보이게 된다. 그때까지는 4층·5층을 나란히
/// 둔다. (학생 정보 관리와 같은 방식)
class AdminLaundryTab extends StatefulWidget {
  const AdminLaundryTab({super.key});

  @override
  State<AdminLaundryTab> createState() => _AdminLaundryTabState();
}

/// 한 층에서 받아 온 것.
class _FloorData {
  const _FloorData({
    required this.machines,
    required this.today,
    required this.dated,
  });

  final List<LaundryMachine> machines;

  /// 오늘 시간표. 지금 누가 돌리는지는 이걸로 본다.
  final List<LaundrySlot> today;

  /// 예약표에 띄운 날짜의 시간표. 오늘을 보고 있으면 [today] 와 같다.
  final List<LaundrySlot> dated;

  _FloorData withDated(List<LaundrySlot> slots) =>
      _FloorData(machines: machines, today: today, dated: slots);
}

class _AdminLaundryTabState extends State<AdminLaundryTab> with AppBannerMixin {
  /// 세탁실이 있는 층. 방 정보로 층을 알아낼 수 없는 사감 계정이라 직접 둔다.
  static const _floors = [4, 5];

  bool _loading = true;
  Map<int, _FloorData> _data = const {};

  /// 예약표에 띄운 날짜. 시각은 0시로 맞춰 둔다.
  DateTime _date = _dayOf(AppClock.now());

  /// 날짜를 넘길 때 표만 다시 받는 중.
  bool _dateLoading = false;

  /// '지금 사용 중' 을 시간이 흐르는 대로 갱신한다. 시간표는 이미 들고
  /// 있으니 다시 받지 않고 그리기만 한다.
  Timer? _clock;

  static DateTime _dayOf(DateTime at) => DateTime(at.year, at.month, at.day);

  bool get _isToday => isSameDay(_date, AppClock.now());

  double get _playerInset => AdminPlayerScope.of(context).isOpen ? 70.0 : 0.0;

  EdgeInsets get _listPadding =>
      EdgeInsets.fromLTRB(20, 10, 20, 120 + _playerInset);

  @override
  void initState() {
    super.initState();
    _load();
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted && _isToday) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final floors = await Future.wait([
        for (final floor in _floors) _loadFloor(floor),
      ]);
      if (!mounted) return;
      setState(() {
        _data = {
          for (var i = 0; i < _floors.length; i++) _floors[i]: floors[i],
        };
        _loading = false;
      });
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      showErrorBanner('세탁기 정보를 불러오지 못했습니다.');
    }
  }

  Future<_FloorData> _loadFloor(int floor) async {
    final today = AppClock.now();
    final date = _date;
    final results = await Future.wait<Object>([
      LaundryService.getFloorMachines(floor),
      LaundryService.getFloorSlots(date: today, floor: floor),
      if (!isSameDay(date, today))
        LaundryService.getFloorSlots(date: date, floor: floor),
    ]);
    final todaySlots = results[1] as List<LaundrySlot>;
    return _FloorData(
      machines: results[0] as List<LaundryMachine>,
      today: todaySlots,
      dated: results.length > 2 ? results[2] as List<LaundrySlot> : todaySlots,
    );
  }

  /// 예약표 날짜만 옮긴다. 세탁기 목록과 오늘 현황은 그대로 둔다.
  Future<void> _showDate(DateTime date) async {
    final next = _dayOf(date);
    if (next == _date) return;
    setState(() {
      _date = next;
      _dateLoading = true;
    });
    try {
      final slots = await Future.wait([
        for (final floor in _floors)
          isSameDay(next, AppClock.now())
              ? Future.value(_data[floor]?.today ?? const <LaundrySlot>[])
              : LaundryService.getFloorSlots(date: next, floor: floor),
      ]);
      // 빠르게 여러 번 넘기면 늦게 온 응답이 지금 날짜를 덮지 않게 한다.
      if (!mounted || _date != next) return;
      setState(() {
        _data = {
          for (var i = 0; i < _floors.length; i++)
            if (_data[_floors[i]] case final data?)
              _floors[i]: data.withDated(slots[i]),
        };
        _dateLoading = false;
      });
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } catch (_) {
      if (!mounted || _date != next) return;
      setState(() => _dateLoading = false);
      showErrorBanner('예약표를 불러오지 못했습니다.');
    }
  }

  void _moveDate(int days) =>
      _showDate(DateTime(_date.year, _date.month, _date.day + days));

  Future<void> _openSlot(int floor, LaundrySlot slot, bool running) async {
    switch (slot.type) {
      case LaundrySlotType.open:
        return;
      case LaundrySlotType.fixed:
        // 눌러도 아무 일이 없으면 고장인가 싶다. 왜 안 되는지 알려준다.
        showInfoBanner('고정 배정은 취소할 수 없습니다.');
        return;
      case LaundrySlotType.reserved:
        final canceled = await showLaundrySlotSheet(
          context,
          slot: slot,
          date: _date,
          floor: floor,
          running: running,
        );
        if (canceled != true || !mounted) return;
        await _load(silent: true);
        if (mounted) showSuccessBanner('예약을 취소했습니다.');
    }
  }

  Future<void> _toggleBroken(int floor, LaundryMachine machine) async {
    final toBroken = !machine.broken;
    final name = '$floor층 ${machine.machineNo}호';
    final ok = await showConfirmDialog(
      context,
      title: toBroken ? '$name를 고장으로 표시할까요?' : '$name를 다시 쓸 수 있게 할까요?',
      message: toBroken ? '수리가 끝나면 다시 눌러 되돌릴 수 있습니다.' : '',
      confirmText: toBroken ? '고장 표시' : '되돌리기',
      destructive: toBroken,
    );
    if (ok != true || !mounted) return;
    try {
      await LaundryService.setBroken(machine.id, broken: toBroken);
      await _load(silent: true);
      if (!mounted) return;
      showSuccessBanner(toBroken ? '$name를 고장으로 표시했습니다.' : '$name를 되돌렸습니다.');
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } on ApiException catch (e) {
      if (mounted) showErrorBanner(e.message);
    } catch (_) {
      if (mounted) showErrorBanner('세탁기 상태를 바꾸지 못했습니다.');
    }
  }

  /// 지금 [machineNo] 를 쓰고 있는 칸. 비어 있으면 null.
  LaundrySlot? _occupantOf(_FloorData data, int machineNo) {
    final now = AppClock.now();
    for (final slot in data.today) {
      if (slot.machineNo == machineNo &&
          slot.room != null &&
          slot.isRunningAt(now)) {
        return slot;
      }
    }
    return null;
  }

  int get _runningCount {
    var count = 0;
    for (final data in _data.values) {
      for (final machine in data.machines) {
        if (!machine.broken && _occupantOf(data, machine.machineNo) != null) {
          count++;
        }
      }
    }
    return count;
  }

  int get _brokenCount => _data.values.fold(
    0,
    (sum, data) => sum + data.machines.where((m) => m.broken).length,
  );

  String get _countLabel {
    final parts = ['사용 중 $_runningCount대'];
    if (_brokenCount > 0) parts.add('고장 $_brokenCount대');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── 머리말 ────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          '세탁기 관리',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w600,
                            color: palette.textPrimary,
                          ),
                        ),
                      ),
                      if (!_loading)
                        Text(
                          _countLabel,
                          style: TextStyle(
                            fontSize: 13,
                            color: palette.textTertiary,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '신청 예약을 누르면 취소할 수 있습니다.',
                    style: TextStyle(fontSize: 13, color: palette.textTertiary),
                  ),
                  const SizedBox(height: 14),
                  LaundryDateBar(
                    date: _date,
                    isToday: _isToday,
                    onPrev: () => _moveDate(-1),
                    onNext: () => _moveDate(1),
                    onToday: () => _showDate(AppClock.now()),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Expanded(child: _buildBody(palette)),
          ],
        ),
        buildBanner(),
      ],
    );
  }

  Widget _buildBody(AppPalette palette) {
    if (_loading) {
      return ListView.separated(
        padding: _listPadding,
        itemCount: 2,
        separatorBuilder: (_, _) => const SizedBox(height: 28),
        itemBuilder: (_, _) => const AppSkeleton(height: 360, radius: 12),
      );
    }

    return AppRefreshScrollView(
      onRefresh: () => _load(silent: true),
      slivers: [
        SliverPadding(
          padding: _listPadding,
          sliver: SliverList.list(
            children: [
              for (final floor in _floors)
                if (_data[floor] case final data?) ...[
                  _FloorHeader(
                    floor: floor,
                    machineCount: data.machines.length,
                  ),
                  const SizedBox(height: 12),
                  // 지금 누가 돌리는지는 오늘에만 뜻이 있다. 다른 날 예약표를
                  // 보는 동안에는 접어 둔다.
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeInOut,
                    alignment: Alignment.topCenter,
                    child: _isToday && data.machines.isNotEmpty
                        ? Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _MachineRow(
                              machines: data.machines,
                              occupantOf: (no) => _occupantOf(data, no),
                              onTap: (m) => _toggleBroken(floor, m),
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  AnimatedOpacity(
                    opacity: _dateLoading ? 0.4 : 1,
                    duration: const Duration(milliseconds: 150),
                    child: LaundryScheduleTable(
                      machineCount: data.machines.length,
                      slots: data.dated,
                      highlightNow: _isToday,
                      // 신청 예약은 전부 취소할 수 있다.
                      isActionable: (slot) =>
                          slot.type == LaundrySlotType.reserved,
                      captionOf: (slot) => slot.username,
                      onTap: _dateLoading
                          ? null
                          : (slot, running) => _openSlot(floor, slot, running),
                    ),
                  ),
                  const SizedBox(height: 28),
                ],
            ],
          ),
        ),
      ],
    );
  }
}

/// '5층 ──────── 3대'. 학생 정보 관리와 같은 모양.
class _FloorHeader extends StatelessWidget {
  const _FloorHeader({required this.floor, required this.machineCount});

  final int floor;
  final int machineCount;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Row(
      children: [
        Text(
          '$floor층',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: palette.textPrimary,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(child: Divider(color: palette.borderSubtle, height: 1)),
        const SizedBox(width: 12),
        Text(
          '$machineCount대',
          style: TextStyle(fontSize: 12, color: palette.textTertiary),
        ),
      ],
    );
  }
}

/// 세탁기 카드를 가로로 늘어놓는다. 누르면 고장 표시를 켜고 끈다.
class _MachineRow extends StatelessWidget {
  const _MachineRow({
    required this.machines,
    required this.occupantOf,
    required this.onTap,
  });

  final List<LaundryMachine> machines;
  final LaundrySlot? Function(int machineNo) occupantOf;
  final ValueChanged<LaundryMachine> onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var i = 0; i < machines.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: _MachineCard(
              machine: machines[i],
              occupant: occupantOf(machines[i].machineNo),
              onTap: () => onTap(machines[i]),
            ),
          ),
        ],
      ],
    );
  }
}

class _MachineCard extends StatelessWidget {
  const _MachineCard({
    required this.machine,
    required this.occupant,
    required this.onTap,
  });

  final LaundryMachine machine;
  final LaundrySlot? occupant;
  final VoidCallback onTap;

  /// 카드끼리 높이를 맞춘다. 두 줄짜리와 한 줄짜리가 섞여도 줄이 고르다.
  static const _height = 138.0;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final occupant = this.occupant;
    final broken = machine.broken;
    final busy = !broken && occupant != null;

    final Color iconColor;
    final String main;
    final Color mainColor;
    String? sub;
    if (broken) {
      iconColor = palette.statusError;
      main = '고장';
      mainColor = palette.statusError;
    } else if (busy) {
      iconColor = AppBrand.primary;
      main = '${occupant.roomsLabel}호';
      mainColor = palette.textPrimary;
      sub = [
        ?occupant.username,
        if (occupant.type == LaundrySlotType.fixed) '고정',
        '~${occupant.end}',
      ].join(' · ');
    } else {
      iconColor = palette.textTertiary;
      main = '비어 있음';
      mainColor = AppBrand.primary;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: _height,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: palette.bgSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: busy
                ? AppBrand.primary.withValues(alpha: 0.5)
                : palette.borderSubtle,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '${machine.machineNo}호',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: palette.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Icon(
              broken
                  ? Icons.build_circle_outlined
                  : Icons.local_laundry_service,
              size: 38,
              color: iconColor,
            ),
            const SizedBox(height: 8),
            Text(
              main,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: mainColor,
              ),
            ),
            const SizedBox(height: 2),
            // 빈 줄이라도 자리를 남겨 카드마다 글자 높이가 같게 한다.
            Text(
              sub ?? ' ',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: palette.textTertiary),
            ),
          ],
        ),
      ),
    );
  }
}
