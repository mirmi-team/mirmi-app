import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/services/auth_service.dart';
import '../../core/services/laundry_service.dart';
import '../../shared/app_banner.dart';
import '../../shared/app_colors.dart';
import '../../shared/app_dialog.dart';
import '../../shared/app_palette.dart';
import '../../shared/date_format.dart';
import '../../shared/submit_button.dart';

/// 학생이 신청한 세탁 예약을 눌렀을 때 아래에서 올라오는 시트.
///
/// 고정 배정은 여기로 오지 않는다. 취소할 수 없는 칸이라 부르는 쪽에서 막는다.
///
/// 취소가 끝나면 시트를 닫고 `true` 를 돌려준다. 목록을 다시 받을지는 부모가
/// 그걸로 판단한다.
Future<bool?> showLaundrySlotSheet(
  BuildContext context, {
  required LaundrySlot slot,
  required DateTime date,
  required int floor,
  required bool running,
}) {
  final palette = AppPalette.of(context);
  return showModalBottomSheet<bool>(
    context: context,
    backgroundColor: palette.bgSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _LaundrySlotSheet(
      slot: slot,
      date: date,
      floor: floor,
      running: running,
    ),
  );
}

class _LaundrySlotSheet extends StatefulWidget {
  const _LaundrySlotSheet({
    required this.slot,
    required this.date,
    required this.floor,
    required this.running,
  });

  final LaundrySlot slot;
  final DateTime date;
  final int floor;
  final bool running;

  @override
  State<_LaundrySlotSheet> createState() => _LaundrySlotSheetState();
}

class _LaundrySlotSheetState extends State<_LaundrySlotSheet>
    with AppBannerMixin {
  bool _canceling = false;

  LaundrySlot get _slot => widget.slot;

  String get _who {
    final name = _slot.username;
    return name == null ? '${_slot.room}호' : '${_slot.room}호 $name';
  }

  Future<void> _cancel() async {
    final requestId = _slot.requestId;
    // 서버가 예약 번호를 내려주기 전까지는 누구 예약을 지울지 지목할 수 없다.
    if (requestId == null) {
      showInfoBanner('강제 취소는 서버 준비 중입니다.');
      return;
    }

    final ok = await showConfirmDialog(
      context,
      title: '예약을 취소할까요?',
      message:
          '$_who 학생의 ${_slot.timeRange} 예약이 취소됩니다.\n'
          '되돌릴 수 없습니다.',
      confirmText: '취소하기',
      cancelText: '닫기',
      destructive: true,
    );
    if (ok != true || !mounted) return;

    setState(() => _canceling = true);
    try {
      await LaundryService.forceCancel(requestId);
      if (mounted) Navigator.of(context).pop(true);
    } on SessionExpiredException {
      if (!mounted) return;
      Navigator.of(context).pop();
      context.go('/login');
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _canceling = false);
      showErrorBanner(e.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _canceling = false);
      showErrorBanner('예약을 취소하지 못했습니다.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final date = widget.date;
    final details = [
      '${widget.floor}층 ${_slot.machineNo}호 세탁기',
      _slot.timeRange,
      '${shortDateLabel(date)} (${weekdayLabel(date)})',
    ];

    return SafeArea(
      child: Stack(
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 14),
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.borderSubtle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _who,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: palette.textPrimary,
                        ),
                      ),
                    ),
                    if (widget.running) const _RunningTag(),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                child: Text(
                  details.join(' · '),
                  style: TextStyle(fontSize: 13, color: palette.textTertiary),
                ),
              ),
              const SizedBox(height: 28),
              SubmitButton(
                text: '예약 강제 취소',
                errorButton: true,
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                loadingButton: _canceling,
                onPressed: _cancel,
              ),
            ],
          ),
          // 시트는 화면 위쪽에 붙어있지 않아서 상태바 여백을 빼야 제자리에 온다.
          MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: buildBanner(),
          ),
        ],
      ),
    );
  }
}

class _RunningTag extends StatelessWidget {
  const _RunningTag();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: AppBrand.primary.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: const Text(
        '사용 중',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppBrand.primary,
        ),
      ),
    );
  }
}
