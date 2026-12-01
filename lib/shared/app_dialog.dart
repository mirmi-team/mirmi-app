import 'package:flutter/material.dart';
import 'app_colors.dart';
import 'app_palette.dart';

/// 앱 공통 확인 다이얼로그.
///
/// 확인을 누르면 `true`, 취소하거나 바깥을 탭하면 `null`을 반환한다.
///
/// ```dart
/// final ok = await showConfirmDialog(
///   context,
///   title: '문의를 보낼까요?',
///   message: '...',
///   confirmText: '보내기',
/// );
/// if (ok != true) return;
/// ```
Future<bool?> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = '확인',
  String cancelText = '취소',

  /// true면 확인 버튼이 빨간색으로 표시된다 (삭제·탈퇴 같은 파괴적 동작).
  bool destructive = false,
}) {
  return showDialog<bool>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (context) => _ConfirmDialog(
      title: title,
      message: message,
      confirmText: confirmText,
      cancelText: cancelText,
      destructive: destructive,
    ),
  );
}

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.title,
    required this.message,
    required this.confirmText,
    required this.cancelText,
    required this.destructive,
  });

  final String title;
  final String message;
  final String confirmText;
  final String cancelText;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final confirmColor = destructive ? palette.statusError : AppBrand.primary;

    return Dialog(
      backgroundColor: palette.bgSurface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
            if (message.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: palette.textSecondary,
                ),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(
                        backgroundColor: palette.borderDefault,
                        foregroundColor: palette.textTertiary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      child: Text(
                        cancelText,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(true),
                      style: TextButton.styleFrom(
                        backgroundColor: confirmColor,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      child: Text(
                        confirmText,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// 할 수 없다는 걸 알리는 다이얼로그. 고를 것이 없어 버튼은 하나뿐이다.
///
/// [showConfirmDialog] 는 '할까요?' 를 묻는 모양이라 막혔다는 안내에 쓰면
/// 경고로 읽히지 않는다. 빨간 아이콘으로 막혔다는 걸 먼저 보여준다.
///
/// [highlight] 를 주면 메시지 아래 빨간 칸으로 따로 짚어준다. 왜 막혔는지
/// 가리키는 값(이미 잡힌 예약 시간 등)을 넣는다.
Future<void> showWarningDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? highlight,
  String buttonText = '확인',
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (context) => _WarningDialog(
      title: title,
      message: message,
      highlight: highlight,
      buttonText: buttonText,
    ),
  );
}

class _WarningDialog extends StatelessWidget {
  const _WarningDialog({
    required this.title,
    required this.message,
    required this.highlight,
    required this.buttonText,
  });

  final String title;
  final String message;
  final String? highlight;
  final String buttonText;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final error = palette.statusError;

    return Dialog(
      backgroundColor: palette.bgSurface,
      insetPadding: const EdgeInsets.symmetric(horizontal: 40),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: error.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.priority_high_rounded, color: error, size: 30),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: palette.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                height: 1.6,
                color: palette.textSecondary,
              ),
            ),
            if (highlight case final highlight?) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: error.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: error.withValues(alpha: 0.4)),
                ),
                child: Text(
                  highlight,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: error,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  backgroundColor: palette.borderDefault,
                  foregroundColor: palette.textPrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                ),
                child: Text(
                  buttonText,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
