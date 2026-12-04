import 'package:flutter/material.dart';

import '../../shared/app_colors.dart';
import '../../shared/app_dialog.dart';
import '../../shared/app_palette.dart';
import '../../shared/image_pick.dart';

/// 클로즈업 화면에서 고른 것. 실제 업로드·삭제는 마이페이지가 한다.
/// (진행 표시와 결과 알림바가 마이페이지에 있다)
sealed class ProfilePhotoEdit {
  const ProfilePhotoEdit();
}

/// 라이브러리에서 사진을 골랐다.
final class PickedProfilePhoto extends ProfilePhotoEdit {
  const PickedProfilePhoto(this.path);
  final String path;
}

/// 삭제를 눌렀고 한 번 더 확인까지 받았다.
final class DeleteProfilePhoto extends ProfilePhotoEdit {
  const DeleteProfilePhoto();
}

/// 프로필 사진 클로즈업.
///
/// - 아무 곳이나 누르면 마이페이지로 돌아간다.
/// - 오른쪽 아래 수정 버튼을 누르면 사진 아래로 메뉴가 펼쳐지고, 그만큼
///   사진이 위로 밀려 올라간다.
/// - 메뉴가 열린 상태에서 아무 곳이나 누르면 메뉴만 닫힌다.
///
/// [image] 가 null 이면 기본 프로필을 크게 보여준다. 사진이 없는 사람도
/// 여기서 사진을 올려야 해서 막지 않는다. 이때 메뉴에 삭제는 없다.
Future<ProfilePhotoEdit?> showProfilePhotoViewer(
  BuildContext context, {
  required ImageProvider? image,
}) {
  return Navigator.of(context).push<ProfilePhotoEdit>(
    PageRouteBuilder(
      opaque: false,
      barrierColor: Colors.black87,
      transitionDuration: const Duration(milliseconds: 350),
      reverseTransitionDuration: const Duration(milliseconds: 250),
      pageBuilder: (_, _, _) => _ProfilePhotoViewer(image: image),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

class _ProfilePhotoViewer extends StatefulWidget {
  const _ProfilePhotoViewer({required this.image});

  final ImageProvider? image;

  @override
  State<_ProfilePhotoViewer> createState() => _ProfilePhotoViewerState();
}

class _ProfilePhotoViewerState extends State<_ProfilePhotoViewer> {
  static const _size = 280.0;

  static const _defaultIcon = Icon(
    Icons.person,
    size: 140,
    color: Colors.white,
  );

  bool _menuOpen = false;

  /// 사진 고르기나 삭제 확인이 떠 있는 중. 두 번 눌려 겹치지 않게 막는다.
  bool _busy = false;

  double _scale = 1.0;
  double _startScale = 1.0;

  bool get _hasPhoto => widget.image != null;

  bool get _zoomed => _scale > 1.0;

  void _toggleMenu() => setState(() => _menuOpen = !_menuOpen);

  void _onBackgroundTap() {
    if (_menuOpen) {
      setState(() => _menuOpen = false);
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _pick() async {
    if (_busy) return;
    _busy = true;
    final path = await pickImageFile();
    _busy = false;
    // 고르다 말고 닫았으면 메뉴를 연 그대로 둔다. 다시 고르거나 바깥을 눌러 닫는다.
    if (!mounted || path == null) return;
    Navigator.of(context).pop(PickedProfilePhoto(path));
  }

  Future<void> _delete() async {
    if (_busy) return;
    _busy = true;
    final ok = await showConfirmDialog(
      context,
      title: '프로필 사진을 삭제할까요?',
      message: '기본 프로필로 바뀝니다.',
      confirmText: '삭제',
      destructive: true,
    );
    _busy = false;
    if (!mounted || ok != true) return;
    Navigator.of(context).pop(const DeleteProfilePhoto());
  }

  @override
  Widget build(BuildContext context) {
    // 수정 버튼은 사진이 다 커진 뒤에 나타나고, 닫힐 때는 먼저 사라진다.
    final routeAnimation = ModalRoute.of(context)!.animation!;
    final editFade = CurvedAnimation(
      parent: routeAnimation,
      curve: const Interval(0.6, 1, curve: Curves.easeOut),
    );

    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        onTap: _onBackgroundTap,
        behavior: HitTestBehavior.opaque,
        child: Center(
          // 사진과 메뉴를 한 덩어리로 가운데 둔다. 메뉴가 펼쳐지면 덩어리가
          // 길어지니 사진이 그 절반만큼 위로 밀려 올라간다.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: _size,
                height: _size,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    _zoomable(),
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: FadeTransition(
                        opacity: editFade,
                        // 두 손가락으로 키우는 동안엔 사진이 버튼을 덮고 커지는데
                        // 버튼만 제자리에 떠 있으면 어색하다. 키우기 시작하면 바로
                        // 숨기고, 손을 떼 원래 크기로 돌아오면 다시 보인다.
                        child: IgnorePointer(
                          ignoring: _zoomed,
                          child: AnimatedOpacity(
                            opacity: _zoomed ? 0 : 1,
                            duration: _zoomed
                                ? Duration.zero
                                : const Duration(milliseconds: 200),
                            child: _EditButton(onTap: _toggleMenu),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: _menuOpen
                    ? Padding(
                        padding: const EdgeInsets.only(top: 20),
                        child: _Menu(
                          width: _size,
                          showDelete: _hasPhoto,
                          onPick: _pick,
                          onDelete: _delete,
                        ),
                      )
                    : const SizedBox(width: _size),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 두 손가락으로 벌려 확대해 볼 수 있다. 메뉴가 열려 있으면 막는다.
  Widget _zoomable() {
    final photo = Hero(
      tag: 'profile_photo',
      child: Container(
        width: _size,
        height: _size,
        decoration: const BoxDecoration(
          color: AppColors.avatarBg,
          shape: BoxShape.circle,
        ),
        clipBehavior: Clip.antiAlias,
        child: widget.image == null
            ? _defaultIcon
            : Image(
                image: widget.image!,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _defaultIcon,
              ),
      ),
    );

    if (_menuOpen) return photo;
    return GestureDetector(
      onScaleStart: (_) => _startScale = _scale,
      onScaleUpdate: (d) =>
          setState(() => _scale = (_startScale * d.scale).clamp(1.0, 4.0)),
      onScaleEnd: (_) => setState(() => _scale = 1.0),
      child: Transform.scale(scale: _scale, child: photo),
    );
  }
}

class _EditButton extends StatelessWidget {
  const _EditButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: AppBrand.primary,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.black, width: 3),
        ),
        child: const Icon(Icons.edit, color: Colors.white, size: 20),
      ),
    );
  }
}

/// 사진 아래로 펼쳐지는 메뉴.
class _Menu extends StatelessWidget {
  const _Menu({
    required this.width,
    required this.showDelete,
    required this.onPick,
    required this.onDelete,
  });

  final double width;
  final bool showDelete;
  final VoidCallback onPick;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    // 메뉴 안의 빈 곳을 눌렀을 때 바깥 누르기로 새어 나가 메뉴가 닫히지 않게 한다.
    return GestureDetector(
      onTap: () {},
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: width,
        decoration: BoxDecoration(
          color: palette.bgSurface,
          borderRadius: BorderRadius.circular(14),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _MenuRow(
              icon: Icons.photo_library_outlined,
              label: '라이브러리에서 사진 선택하기',
              color: palette.textPrimary,
              onTap: onPick,
            ),
            if (showDelete) ...[
              Divider(color: palette.borderSubtle, height: 1),
              _MenuRow(
                icon: Icons.delete_outline,
                label: '삭제',
                color: palette.statusError,
                onTap: onDelete,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 54,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              Icon(icon, size: 22, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
