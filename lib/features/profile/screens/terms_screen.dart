import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';

class TermsScreen extends StatelessWidget {
  const TermsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(title: const Text('Điều khoản sử dụng')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Chào mừng đến với AgriSage', style: AppTextStyles.h3),
            const SizedBox(height: 16),
            Text(
              'Bằng việc tải, cài đặt và sử dụng ứng dụng AgriSage, bạn đồng ý với các điều khoản sau đây:',
              style: AppTextStyles.bodyMedium.copyWith(color: AppColors.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 24),
            _buildSection(
              '1. Dịch vụ của chúng tôi',
              'AgriSage cung cấp nền tảng kết nối nông dân với đại lý vật tư nông nghiệp, hỗ trợ quản lý mua bán, công nợ và cung cấp công cụ nhận diện bệnh cây trồng bằng AI.',
            ),
            _buildSection(
              '2. Tài khoản người dùng',
              'Bạn có trách nhiệm bảo mật thông tin đăng nhập và mọi hoạt động diễn ra dưới tài khoản của mình. Vui lòng cung cấp thông tin chính xác khi đăng ký.',
            ),
            _buildSection(
              '3. Công nợ và Thanh toán',
              'Bạn chỉ mua ghi nợ được khi cửa hàng đã cấp hạn mức tín dụng cho bạn. Số nợ, hạn trả và các khoản thanh toán do cửa hàng và hệ thống ghi nhận; nếu thấy sai lệch, bạn có thể khiếu nại ngay trong ứng dụng. Khi đặt đơn ghi nợ, bạn chọn trả cuối tháng, trả góp hằng tháng hoặc trả cuối vụ, xem lịch trả rồi mới đồng ý. Trả cuối tháng đúng hạn thì không lãi. Với trả góp và trả cuối vụ, số tháng miễn lãi tùy hạng tín dụng và có thể bằng 0. Bạn xem lịch trả và tiền lãi từng kỳ trước khi đồng ý. Trả trễ thì lãi trả trễ tính theo số ngày trên gốc quá hạn. Khoản trễ quá số ngày cửa hàng quy định có thể khiến bạn tạm thời không được mua ghi nợ. Bạn có thể liên hệ cửa hàng để xét ngoại lệ cho từng đơn. Không có phí hay tiền phạt nào khác. Đơn ghi nợ chỉ giao một lần; phần bạn không nhận sẽ huỷ. Tiền đã trả qua payOS không tự hoàn: khi cần, cửa hàng hoàn trực tiếp cho bạn.',
            ),
            _buildSection(
              '4. Đổi trả',
              'Theo chính sách của cửa hàng: đổi hoặc trả hàng trong 7 ngày kể từ ngày nhận hàng (tính đến hết ngày thứ 7), và chỉ nhận nguyên quy cách bán (nguyên bao, chai…), không nhận phần lẻ. Tiền hàng trả được trừ trước vào khoản nợ chưa trả của đơn đó; phần còn lại cửa hàng hoàn cho bạn.',
            ),
            _buildSection(
              '5. Tính năng khám cây',
              'Ảnh cây trồng và ghi chú bạn gửi được chuyển tới dịch vụ AI để phân tích tự động (Google Gemini hoặc Anthropic Claude; với thanh long là mô hình riêng của AgriSage); kết quả và sản phẩm gợi ý là dự đoán của AI, có thể chưa chính xác và chỉ mang tính chất tham khảo, không thay thế tư vấn của cán bộ kỹ thuật. Bạn nên đọc kỹ nhãn thuốc và hỏi thêm cửa hàng trước khi quyết định mua và dùng thuốc.',
            ),
            const SizedBox(height: 24),
            Center(
              child: Text(
                'Cập nhật lần cuối: 16/12/2026. Bản đầy đủ: web AgriSage, mục "Chính sách & điều khoản".',
                textAlign: TextAlign.center,
                style: AppTextStyles.caption.copyWith(color: AppColors.textMuted),
              ),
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
