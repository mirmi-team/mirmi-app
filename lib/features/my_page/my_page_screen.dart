import 'dart:io';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/services/auth_service.dart';
import '../../core/services/theme_service.dart';
import '../../shared/app_sub_page_bar.dart';
import '../../shared/app_banner.dart';
import '../../shared/app_colors.dart';
import '../../shared/app_palette.dart';
import '../../shared/image_pick.dart';
import '../../shared/app_refresh.dart';
import 'profile_photo_viewer.dart';

class MyPageScreen extends StatefulWidget {
  const MyPageScreen({super.key});

  @override
  State<MyPageScreen> createState() => _MyPageScreenState();
}

class _MyPageScreenState extends State<MyPageScreen> with AppBannerMixin {
  Map<String, dynamic>? _user;
  bool _loading = true;
  bool _uploading = false;
  File? _localImage;

  /// 스위치가 부드럽게 움직이도록 지역 상태로 들고 있는다.
  /// 실제 테마는 ThemeService 가 관리한다.
  late bool _darkMode = ThemeService.mode.value != ThemeMode.light;

  static const _teal = AppBrand.primary;
  AppPalette get _palette => AppPalette.of(context);
  Color get _textColor => _palette.textPrimary;

  Color get _errorColor => _palette.statusError;

  @override
  void initState() {
    super.initState();
    _loadUser();
  }

  Future<void> _loadUser() async {
    try {
      final user = await AuthService.getMe(refresh: true);
      if (mounted) {
        setState(() {
          _user = user;
          _loading = false;
        });
      }
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// 프로필 사진을 꾹 눌러 클로즈업한다. 사진 변경·삭제는 거기서만 한다.
  Future<void> _openPhoto() async {
    final edit = await showProfilePhotoViewer(
      context,
      image: _profileImageProvider(),
    );
    if (!mounted || edit == null) return;
    switch (edit) {
      case PickedProfilePhoto(:final path):
        await _uploadImage(path);
      case DeleteProfilePhoto():
        await _deleteImage();
    }
  }

  Future<void> _uploadImage(String filePath) async {
    setState(() => _uploading = true);
    try {
      final uploadPath = await compressImage(filePath);

      if (mounted) setState(() => _localImage = File(uploadPath));

      final oldPath = _user?['profile_image'] as String?;
      if (oldPath != null) {
        PaintingBinding.instance.imageCache.evict(NetworkImage(oldPath));
      }

      final newPath = await AuthService.uploadProfileImage(uploadPath);
      if (mounted) {
        PaintingBinding.instance.imageCache.evict(NetworkImage(newPath));
        setState(() => _user = {...?_user, 'profile_image': newPath});
      }
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } catch (e) {
      if (mounted) {
        setState(() => _localImage = null);
        showErrorBanner('프로필 사진을 올리지 못했습니다.');
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _deleteImage() async {
    if (!AuthService.canDeleteProfileImage) {
      showInfoBanner('사진 삭제는 서버 준비 중입니다.');
      return;
    }
    setState(() => _uploading = true);
    try {
      final oldPath = _user?['profile_image'] as String?;
      await AuthService.deleteProfileImage();
      if (oldPath != null) {
        PaintingBinding.instance.imageCache.evict(NetworkImage(oldPath));
      }
      if (!mounted) return;
      setState(() {
        _localImage = null;
        _user = {...?_user, 'profile_image': null};
      });
      showSuccessBanner('프로필 사진을 삭제했습니다.');
    } on SessionExpiredException {
      if (mounted) context.go('/login');
    } on ApiException catch (e) {
      if (mounted) showErrorBanner(e.message);
    } catch (_) {
      if (mounted) showErrorBanner('프로필 사진을 삭제하지 못했습니다.');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  ImageProvider? _profileImageProvider() {
    if (_localImage != null) return FileImage(_localImage!);
    final path = _user?['profile_image'] as String?;
    if (path == null || path.isEmpty) return null;
    return NetworkImage(path);
  }

  /// 사감 계정. 학생용 메뉴(상벌점·건의·문의·비밀번호)는 보여주지 않는다.
  bool get _isAdmin => _user?['role'] == 'ADMIN';

  void _logout() => context.push('/logout');

  void _deleteAccount() => context.push('/delete-account');

  Future<void> _inquiry() async {
    final message = await context.push<String>('/inquiry');
    if (mounted && message != null) showSuccessBanner(message);
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final name = _user?['username'] as String? ?? '';
    final grade = _user?['grade'] as int?;
    final classNo = _user?['class_no'] as int?;
    final roomNumber = _user?['room_number'] as int?;
    final demerits = _user?['total_merit_score'] as int?;
    final imageProvider = _profileImageProvider();

    return Scaffold(
      // 배경색은 ThemeData.scaffoldBackgroundColor 가 정한다.
      appBar: AppSubPageBar(title: _loading ? '' : '$name님의 정보'),
      body: Stack(
        children: [
          _loading
              ? const AppLoadingIndicator()
              : SingleChildScrollView(
                  child: Column(
                    children: [
                      const SizedBox(height: 32),

                      // ── 프로필 사진 ────────────────────────────────
                      Stack(
                        children: [
                          GestureDetector(
                            onLongPress: _uploading ? null : _openPhoto,
                            child: Hero(
                              tag: 'profile_photo',
                              child: Container(
                                width: 100,
                                height: 100,
                                decoration: const BoxDecoration(
                                  color: AppColors.avatarBg,
                                  shape: BoxShape.circle,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: imageProvider == null
                                    ? const Icon(
                                        Icons.person,
                                        size: 50,
                                        color: Colors.white,
                                      )
                                    : Image(
                                        image: imageProvider,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => const Icon(
                                          Icons.person,
                                          size: 50,
                                          color: Colors.white,
                                        ),
                                      ),
                              ),
                            ),
                          ),
                          // 사진 변경은 클로즈업에서만 한다. 여기에는 올리는
                          // 중일 때만 진행 표시를 띄운다.
                          if (_uploading)
                            Positioned(
                              right: 0,
                              bottom: 0,
                              child: Container(
                                width: 28,
                                height: 28,
                                padding: const EdgeInsets.all(5),
                                decoration: BoxDecoration(
                                  color: _teal,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: palette.bgCanvas,
                                    width: 2,
                                  ),
                                ),
                                child: const CircularProgressIndicator(
                                  color: Colors.white,
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                        ],
                      ),

                      const SizedBox(height: 14),

                      // ── 이름 ──────────────────────────────────────
                      Text(
                        name,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: _textColor,
                        ),
                      ),

                      const SizedBox(height: 28),

                      // ── 호실·학년반·상벌점 ────────────────────────
                      IntrinsicHeight(
                        child: Row(
                          children: [
                            _InfoCell(
                              value: roomNumber != null ? '$roomNumber호' : '-',
                              label: '호실',
                            ),
                            _InfoCell(
                              value: (grade != null && classNo != null)
                                  ? '$grade학년 $classNo반'
                                  : '-',
                              label: '학년•반',
                            ),
                            _InfoCell(
                              value: demerits != null ? '$demerits점' : '-',
                              label: '상벌점',
                              valueColor: demerits != null && demerits < 0
                                  ? _errorColor
                                  : _textColor,
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 48),

                      // ── 메뉴 리스트 ───────────────────────────────
                      if (!_isAdmin) ...[
                        _MenuItem(
                          label: '상벌점 내역',
                          onTap: () => context.push('/merit-logs'),
                        ),
                        const SizedBox(height: 20),
                        _MenuItem(
                          label: '내 건의사항 보기',
                          onTap: () => context.push('/my-suggestions'),
                        ),
                        const SizedBox(height: 20),
                        _MenuItem(label: '문의하기', onTap: _inquiry),
                        const SizedBox(height: 20),
                        _MenuItem(
                          label: '비밀번호 변경',
                          onTap: () => context.push('/change-password'),
                        ),
                        const SizedBox(height: 20),
                      ],
                      _MenuItem(label: '로그아웃', onTap: _logout),
                      const SizedBox(height: 20),
                      _ToggleItem(
                        label: '다크모드',
                        value: _darkMode,
                        onChanged: (v) {
                          setState(() => _darkMode = v);
                          ThemeService.setDark(v);
                        },
                      ),
                      const SizedBox(height: 20),
                      _MenuItem(
                        label: '회원 탈퇴',
                        onTap: _deleteAccount,
                        labelColor: _errorColor,
                      ),
                    ],
                  ),
                ),
          buildBanner(),
        ],
      ),
    );
  }
}

class _InfoCell extends StatelessWidget {
  const _InfoCell({required this.value, required this.label, this.valueColor});
  final String value;
  final String label;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: valueColor ?? palette.textPrimary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(fontSize: 13, color: palette.textTertiary),
          ),
        ],
      ),
    );
  }
}

class _ToggleItem extends StatelessWidget {
  const _ToggleItem({
    required this.label,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 16, color: palette.textPrimary),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: AppBrand.primary,
            inactiveThumbColor: Colors.white,
            // 라이트에서 bgSurfaceHover 는 흰색이라 흰 썸과 구분이 안 된다.
            inactiveTrackColor: palette.borderDefault,
            trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
          ),
        ],
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({required this.label, required this.onTap, this.labelColor});
  final String label;
  final VoidCallback onTap;
  final Color? labelColor;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 5),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 16,
                color: labelColor ?? palette.textPrimary,
              ),
            ),
            Icon(Icons.chevron_right, color: palette.textPrimary, size: 26),
          ],
        ),
      ),
    );
  }
}

// ── 이미지 프리뷰 오버레이 ─────────────────────────────────────────────
