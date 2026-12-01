import 'package:flutter/material.dart';

import '../../core/services/laundry_service.dart';
import '../../core/utils/app_clock.dart';
import '../../shared/app_colors.dart';
import '../../shared/app_palette.dart';
import '../../shared/date_format.dart';

/// 세탁기 예약표 날짜 이동 줄. `‹ 12.01 (화) 오늘 ›`
///
/// 학생 세탁기 페이지와 사감 세탁기 관리가 같이 쓴다.
/// [onPrev]·[onNext] 가 null 이면 화살표를 흐리게 하고 막는다.
/// 오늘이 아닐 때 가운데를 누르면 [onToday] 가 불린다.
class LaundryDateBar extends StatelessWidget {
  const LaundryDateBar({
    super.key,
    required this.date,
    required this.isToday,
    required this.onPrev,
    required this.onNext,
    required this.onToday,
  });

  final DateTime date;
  final bool isToday;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: palette.bgSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: onPrev,
            icon: const Icon(Icons.chevron_left),
            color: palette.textSecondary,
            disabledColor: palette.textDisabled,
            tooltip: '이전 날',
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: isToday ? null : onToday,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    '${shortDateLabel(date)} (${weekdayLabel(date)})',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    isToday ? '오늘' : '오늘로',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isToday ? AppBrand.primary : palette.textTertiary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          IconButton(
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right),
            color: palette.textSecondary,
            disabledColor: palette.textDisabled,
            tooltip: '다음 날',
          ),
        ],
      ),
    );
  }
}

/// 시간대 × 세탁기 예약표.
///
/// 누를 수 있는 칸([isActionable])만 틸로 칠한다. 색이 곧 '눌러도 된다' 는
/// 표시가 되도록. 사감은 신청 예약 전부, 학생은 시작 전인 내 예약만이다.
class LaundryScheduleTable extends StatelessWidget {
  const LaundryScheduleTable({
    super.key,
    required this.machineCount,
    required this.slots,
    required this.highlightNow,
    required this.isActionable,
    this.captionOf,
    this.onTap,
  });

  /// 층의 세탁기 수. 1호부터 이만큼 열을 만든다.
  final int machineCount;
  final List<LaundrySlot> slots;

  /// 오늘을 보고 있을 때만 지금 시간대 줄을 칠한다.
  final bool highlightNow;

  final bool Function(LaundrySlot slot) isActionable;

  /// 신청 예약 칸에서 호실 아래 붙일 작은 글씨. (이름, '내 예약' 등)
  final String? Function(LaundrySlot slot)? captionOf;

  /// 칸을 눌렀을 때. 빈 시간(`—`)이 아닌 칸이면 다 불린다. 무엇을 할지는
  /// 부르는 쪽이 정한다. null 이면 아무 칸도 눌리지 않는다.
  final void Function(LaundrySlot slot, bool running)? onTap;

  static const _timeWidth = 72.0;

  static String _key(int machineNo, String start, String end) =>
      '$machineNo|$start|$end';

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    // 세탁기가 목록에 없어도 시간표에 칸이 있으면 열을 만든다. 하나라도
    // 빠지면 그 기기 예약이 통째로 안 보인다.
    final columns = {
      for (var no = 1; no <= machineCount; no++) no,
      for (final s in slots) s.machineNo,
    }.toList()..sort();

    final times = {for (final s in slots) (s.start, s.end)}.toList()
      ..sort((a, b) {
        final byStart = a.$1.compareTo(b.$1);
        return byStart != 0 ? byStart : a.$2.compareTo(b.$2);
      });

    final byKey = {for (final s in slots) _key(s.machineNo, s.start, s.end): s};
    final now = AppClock.now();

    return Container(
      decoration: BoxDecoration(
        color: palette.bgSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: times.isEmpty
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  '이 날은 시간표가 없습니다.',
                  style: TextStyle(fontSize: 13, color: palette.textTertiary),
                ),
              ),
            )
          : Column(
              children: [
                // ── 머리 줄 ──────────────────────────────────
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      const SizedBox(width: _timeWidth),
                      for (final no in columns)
                        Expanded(
                          child: Text(
                            '$no호',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.textTertiary,
                            ),
                          ),
                        ),
                      const SizedBox(width: 6),
                    ],
                  ),
                ),
                for (final (start, end) in times) ...[
                  Divider(color: palette.borderSubtle, height: 1),
                  _TimeRow(
                    start: start,
                    end: end,
                    running: highlightNow && LaundrySlot.spans(start, end, now),
                    cells: [
                      for (final no in columns) byKey[_key(no, start, end)],
                    ],
                    isActionable: isActionable,
                    captionOf: captionOf,
                    onTap: onTap,
                  ),
                ],
              ],
            ),
    );
  }
}

class _TimeRow extends StatelessWidget {
  const _TimeRow({
    required this.start,
    required this.end,
    required this.running,
    required this.cells,
    required this.isActionable,
    required this.captionOf,
    required this.onTap,
  });

  final String start;
  final String end;
  final bool running;

  /// 열 순서대로. 그 세탁기에 이 시간대 칸이 없으면 null.
  final List<LaundrySlot?> cells;
  final bool Function(LaundrySlot slot) isActionable;
  final String? Function(LaundrySlot slot)? captionOf;
  final void Function(LaundrySlot slot, bool running)? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Container(
      color: running ? AppBrand.primary.withValues(alpha: 0.07) : null,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: LaundryScheduleTable._timeWidth,
            child: Padding(
              padding: const EdgeInsets.only(left: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    start,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: running ? AppBrand.primary : palette.textPrimary,
                    ),
                  ),
                  Text(
                    '~$end',
                    style: TextStyle(fontSize: 11, color: palette.textTertiary),
                  ),
                ],
              ),
            ),
          ),
          for (final slot in cells)
            Expanded(
              child: slot == null
                  // 이 세탁기에는 이 시간대가 없다.
                  ? const SizedBox(height: _Cell.height)
                  : _Cell(
                      slot: slot,
                      actionable: isActionable(slot),
                      caption: captionOf?.call(slot),
                      onTap: onTap == null || slot.type == LaundrySlotType.open
                          ? null
                          : () => onTap!(slot, running),
                    ),
            ),
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

/// 예약표 한 칸.
class _Cell extends StatelessWidget {
  const _Cell({
    required this.slot,
    required this.actionable,
    required this.caption,
    required this.onTap,
  });

  final LaundrySlot slot;
  final bool actionable;
  final String? caption;
  final VoidCallback? onTap;

  static const height = 46.0;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final slot = this.slot;

    final Widget content = switch (slot.type) {
      LaundrySlotType.open => Text(
        '—',
        style: TextStyle(fontSize: 13, color: palette.borderSubtle),
      ),
      LaundrySlotType.fixed => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            slot.roomsLabel ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.textSecondary,
            ),
          ),
          Text(
            '고정',
            style: TextStyle(fontSize: 10, color: palette.textTertiary),
          ),
        ],
      ),
      LaundrySlotType.reserved => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            slot.roomsLabel ?? '',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: actionable ? AppBrand.primary : palette.textPrimary,
            ),
          ),
          if (caption case final caption?)
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 10, color: palette.textTertiary),
            ),
        ],
      ),
    };

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: height,
        margin: const EdgeInsets.symmetric(horizontal: 3),
        alignment: Alignment.center,
        decoration: actionable
            ? BoxDecoration(
                color: AppBrand.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              )
            : null,
        child: content,
      ),
    );
  }
}
