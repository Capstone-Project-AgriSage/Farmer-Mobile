import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/auth/session_provider.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../router/app_router.dart';
import '../../auth/providers/auth_controller.dart';
import '../../dev/dev_tools_section.dart';

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Đăng xuất'),
        content: const Text('Bạn có chắc muốn đăng xuất khỏi AgriSage?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Huỷ'),
          ),
          TextButton(
            key: const Key('logout_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Đăng xuất',
                style: TextStyle(color: AppColors.statusError)),
          ),
        ],
      ),
    );
    if (ok == true) {
      // Router guard đưa về Welcome khi phiên bị xoá.
      await ref.read(authControllerProvider).logout();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider).user;
    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      body: SingleChildScrollView(
        child: Column(
          children: [
            // Header
            Container(
              padding: const EdgeInsets.fromLTRB(20, 60, 20, 30),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.primaryDark, AppColors.primary],
                ),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
                boxShadow: [
                  BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.25),
                      blurRadius: 18,
                      offset: const Offset(0, 8)),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 4),
                    ),
                    alignment: Alignment.center,
                    child: Text(user?.initials ?? '?', style: const TextStyle(color: Color(0xFF1B5E20), fontWeight: FontWeight.bold, fontSize: 24)),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Tài khoản nông dân', style: AppTextStyles.caption.copyWith(color: Colors.white70)),
                        const SizedBox(height: 4),
                        Text(user?.fullName ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.h3.copyWith(color: Colors.white)),
                        const SizedBox(height: 4),
                        Text(user?.phoneNumber ?? user?.email ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTextStyles.bodyMedium.copyWith(color: Colors.white.withValues(alpha: 0.9))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            
            // Body
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                    _buildSection(
                      'Tài khoản',
                      [
                        _buildTile(Icons.person_outline, 'Thông tin cá nhân', () => context.push('/profile/edit')),
                        _buildTile(Icons.location_on_outlined, 'Quản lý địa chỉ', () => context.push('/profile/addresses')),
                        _buildTile(Icons.assignment_return_outlined, 'Yêu cầu trả hàng', () => context.push('/returns')),
                        _buildTile(Icons.swap_horiz_rounded, 'Yêu cầu đổi hàng', () => context.push('/exchanges')),
                        _buildTile(Icons.lock_outline, 'Đổi mật khẩu', () => context.push('/profile/password')),
                        _buildTile(Icons.devices_outlined, 'Thiết bị đăng nhập', () => context.push(AppRoutes.sessions)),
                        _buildTile(Icons.notifications_outlined, 'Cài đặt thông báo', () => context.push('/profile/notifications')),
                        if (user != null && user.phoneNumber != null && !user.phoneVerified)
                          _buildTile(Icons.sms_outlined, 'Xác minh số điện thoại', () => context.push('${AppRoutes.otpVerify}?channel=phone&to=${Uri.encodeQueryComponent(user.phoneNumber!)}')),
                        if (user != null && user.email != null && !user.emailVerified)
                          _buildTile(Icons.mark_email_unread_outlined, 'Xác minh email', () => context.push('${AppRoutes.otpVerify}?channel=email&to=${Uri.encodeQueryComponent(user.email!)}')),
                      ],
                    ),
                  const SizedBox(height: 20),
                  _buildSection(
                    'Hỗ trợ',
                    [
                      _buildTile(Icons.help_outline, 'Trợ giúp & Hỗ trợ', () => context.push('/profile/help')),
                      _buildTile(Icons.description_outlined, 'Điều khoản sử dụng', () => context.push('/profile/terms')),
                      _buildTile(Icons.privacy_tip_outlined, 'Chính sách bảo mật', () => context.push('/profile/privacy')),
                    ],
                  ),
                  const DevToolsSection(),
                  const SizedBox(height: 24),
                  
                  // Logout Button
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      key: const Key('logout'),
                      onPressed: () => _confirmLogout(context, ref),
                      icon: const Icon(Icons.logout, color: AppColors.statusError),
                      label: Text('Đăng xuất', style: AppTextStyles.labelLarge.copyWith(color: AppColors.statusError)),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        side: BorderSide(color: AppColors.statusError.withValues(alpha: 0.3)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        backgroundColor: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(height: 80),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 8),
          child: Text(title, style: AppTextStyles.h4.copyWith(fontSize: 15)),
        ),
        Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.045), blurRadius: 14, offset: const Offset(0, 4))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Material(
              color: Colors.white,
              child: Column(
                children: children.asMap().entries.map((entry) {
                  final index = entry.key;
                  final child = entry.value;
                  if (index < children.length - 1) {
                    return Column(
                      children: [
                        child,
                        const Divider(height: 1, indent: 56, endIndent: 16, color: AppColors.borderSubtle),
                      ],
                    );
                  }
                  return child;
                }).toList(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTile(IconData icon, String title, VoidCallback onTap) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppColors.primaryLight,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: AppColors.primary, size: 20),
      ),
      title: Text(title, style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.w500)),
      trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
      onTap: onTap,
    );
  }
}
