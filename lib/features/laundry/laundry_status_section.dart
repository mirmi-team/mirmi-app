import 'package:flutter/material.dart';

import '../../core/utils/app_clock.dart';
import '../../shared/app_colors.dart';
import '../../shared/app_palette.dart';
import '../../shared/app_skeleton.dart';

/// 세탁기 사용 현황 (제목 + 층 뱃지 + 기기 카드들).
///
/// 세탁기 페이지와 홈에서 같이 쓴다. 사용 여부는 오늘 시간표
/// (`LaundryService.getSchedule`)에서 지금 시각에 걸치는 칸으로 판단한다.
/// 사감이 고장으로 표시한 기기(`status == 'BROKEN'`)는 회색으로 잠근다.
class LaundryStatusSection extends StatelessWidget {
  const LaundryStatusSection({
    super.key,
    required this.floor,
    required this.machines,
    required this.todaySchedule,
    this.onTapMachine,
    this.loading = false,
    this.showMachines = true,
  });

  final int? floor;
  final List<Map<String, dynamic>> machines;

  /// 오늘 시간표. `machine_no`, `room_number`, `start_time`, `end_time`('HH:MM:SS').
  final List<Map<String, dynamic>> todaySchedule;

  /// 카드를 눌렀을 때. null 이면 표시 전용. (홈에서는 넘기지 않는다)
  final void Function(Map<String, dynamic> machine)? onTapMachine;

  /// true 면 기기 자리에 스켈레톤을 놓는다. 제목과 층 뱃지는 그대로 보인다.
  final bool loading;

  /// false 면 기기 카드를 접는다. 제목과 층 뱃지는 남는다.
  ///
  /// 카드는 늘 '지금' 상태라, 세탁기 페이지에서 다른 날 예약표를 보는 동안에는
  /// 접어 둔다. (사감 세탁기 관리와 같은 동작)
  final bool showMachines;

  static const _teal = AppBrand.primary;

  /// 한 층에 놓인 세탁기 수. 로딩 중 자리를 잡아둘 때 쓴다.
  static const _skeletonCount = 3;
  static const _cardHeight = 172.0;

  DateTime _timeOn(DateTime day, String hhmmss) {
    final parts = hhmmss.split(':');
    return DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(parts[0]),
      int.parse(parts[1]),
    );
  }

  /// 지금 이 기기를 쓰고 있는 사람. 없으면 null.
  Map<String, dynamic>? _occupantOf(int machineNo) {
    final now = AppClock.now();
    final matches = todaySchedule.where((s) {
      if (s['machine_no'] != machineNo || s['room_number'] == null) {
        return false;
      }
      final start = _timeOn(now, s['start_time'] as String);
      final end = _timeOn(now, s['end_time'] as String);
      return now.isAfter(start) && now.isBefore(end);
    });
    return matches.isEmpty ? null : matches.first;
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '세탁기 사용 현황',
              style: TextStyle(
                color: palette.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                // 다크는 어두운 틸, 라이트는 브랜드 틴트
                color: Theme.of(context).brightness == Brightness.dark
                    ? const Color(0xFF1E2A2E)
                    : AppBrand.subtle,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                '${floor ?? '-'}F 세탁실',
                style: const TextStyle(
                  color: _teal,
                  fontSize: 13,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
          ],
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: showMachines
              ? Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: _buildCards(palette),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }

  Widget _buildCards(AppPalette palette) {
    return AppSkeletonSwitcher(
      loading: loading,
      skeleton: Row(
        children: [
          for (int i = 0; i < _skeletonCount; i++) ...[
            const Expanded(child: AppSkeleton(height: _cardHeight, radius: 10)),
            if (i != _skeletonCount - 1) const SizedBox(width: 8),
          ],
        ],
      ),
      child: Row(
        children: [
          for (int i = 0; i < machines.length; i++) ...[
            Expanded(child: _buildMachineCard(i, machines[i], palette)),
            if (i != machines.length - 1) const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _buildMachineCard(
    int index,
    Map<String, dynamic> machine,
    AppPalette palette,
  ) {
    // 사감이 고장으로 표시한 기기. 누가 예약해 뒀더라도 쓸 수 없으니
    // 사용 중으로 보이지 않게 한다.
    final bool isBroken = machine['status'] == 'BROKEN';
    final occupant = isBroken ? null : _occupantOf(index + 1);
    final bool isOccupied = occupant != null;

    final Widget detailWidget = isBroken
        ? Text(
            '고장',
            style: TextStyle(
              color: palette.textTertiary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          )
        : isOccupied
        ? Column(
            children: [
              Text(
                '${occupant['room_number']}호',
                style: TextStyle(
                  color: palette.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '사용중',
                style: TextStyle(color: palette.textTertiary, fontSize: 12),
              ),
            ],
          )
        : const Text(
            '비어 있음',
            style: TextStyle(
              color: _teal,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          );

    final card = Container(
      height: _cardHeight,
      padding: EdgeInsets.only(top: 16, bottom: isOccupied ? 5 : 16),
      decoration: BoxDecoration(
        color: palette.bgSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: palette.borderDefault, width: 1),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${index + 1}호',
            style: TextStyle(
              color: palette.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Icon(
            Icons.local_laundry_service,
            size: 54,
            // 흰색으로 두면 라이트 모드에서 흰 카드에 묻혀 안 보인다.
            color: isOccupied ? _teal : palette.textTertiary,
          ),
          SizedBox(height: isOccupied ? 10 : 14),
          detailWidget,
        ],
      ),
    );

    // 고장 난 기기는 카드 전체를 흐리게 하고 눌러도 예약 화면으로 가지 않는다.
    if (isBroken) return Opacity(opacity: 0.4, child: card);
    if (onTapMachine == null) return card;
    return GestureDetector(onTap: () => onTapMachine!(machine), child: card);
  }
}
