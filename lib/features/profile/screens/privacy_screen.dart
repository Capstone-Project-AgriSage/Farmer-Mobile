import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';

/// Short version of the privacy and permission parts of the farmer web's /chinh-sach page: change both together.
class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('Chính sách bảo mật')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF0FDF4),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Row(
                children: [
                  const Icon(Icons.security, color: AppColors.statusSuccess, size: 28),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Bản tóm tắt, cập nhật 03/12/2026. Bản đầy đủ nằm trên web AgriSage, mục "Chính sách & điều khoản".',
                      style: AppTextStyles.bodySmall.copyWith(color: const Color(0xFF1B5E20), fontWeight: FontWeight.w600, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            _buildSection(
              '1. Dữ liệu chúng tôi thu thập',
              '• Tài khoản: họ tên, số điện thoại, email (nếu có). Mật khẩu chỉ được lưu dưới dạng băm, không ai đọc được mật khẩu gốc.\n'
              '• Địa chỉ giao hàng. Toạ độ chỉ được lưu khi bạn bấm "Dùng vị trí hiện tại".\n'
              '• Đơn hàng, thanh toán, hoá đơn, đổi trả, hạn mức mua chịu và sổ nợ.\n'
              '• Tên ngân hàng, số tài khoản và chủ tài khoản: chỉ khi bạn chọn nhận tiền hoàn đổi hàng bằng chuyển khoản; '
              'chỉ bạn và cửa hàng xem được.\n'
              '• Ảnh cây trồng, loại cây và ghi chú khi bạn chẩn đoán.',
            ),
            _buildSection(
              '2. Dữ liệu được gửi cho ai',
              'Đại lý (cửa hàng) quản lý tài khoản và giao dịch của bạn. Ngoài Đại lý, dữ liệu chỉ đi tới dịch vụ cần thiết: '
              'Supabase (lưu trữ), Google Gemini hoặc Anthropic Claude (chỉ ảnh, loại cây và ghi chú, để nhận diện bệnh; thanh long '
              'dùng mô hình riêng của AgriSage), payOS (số tiền và mã thanh toán), dịch vụ SMS (mã xác minh, nhắc nợ). '
              'AgriSage không bán dữ liệu của bạn và hiện không dùng ảnh của bạn để huấn luyện AI.',
            ),
            _buildSection(
              '3. Quyền của bạn',
              'Sửa hồ sơ, địa chỉ và mật khẩu trong mục Tài khoản. Muốn biết cửa hàng đang lưu gì về bạn, sửa, ngừng xử lý dữ liệu '
              'hoặc khoá tài khoản, bạn liên hệ Đại lý.',
            ),
            _buildSection(
              '4. Quyền ứng dụng xin',
              '• Vị trí: chỉ khi bạn bấm "Dùng vị trí hiện tại" lúc nhập địa chỉ; ứng dụng không theo dõi vị trí của bạn.\n'
              '• Camera, thư viện ảnh: mở khi bạn chụp hoặc chọn ảnh để chẩn đoán; chỉ ảnh bạn chọn được gửi đi.\n'
              '• Internet: để kết nối máy chủ AgriSage.',
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(String title, String content) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: AppTextStyles.labelLarge),
          const SizedBox(height: 8),
          Text(
            content,
            style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary, height: 1.6),
          ),
        ],
      ),
    );
  }
}
