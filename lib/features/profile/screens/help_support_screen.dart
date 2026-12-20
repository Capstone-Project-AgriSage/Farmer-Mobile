import 'package:flutter/material.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';

/// Trợ giúp: hướng dẫn dùng các chức năng có thật của ứng dụng. Chưa có kênh hỗ
/// trợ trong app (không có số tổng đài hay form phản hồi), nên hướng dẫn liên hệ
/// trực tiếp cửa hàng.
class HelpSupportScreen extends StatelessWidget {
  const HelpSupportScreen({super.key});

  static const faq = <(String, String)>[
    (
      'Làm sao để thanh toán công nợ?',
      'Vào tab Công nợ, bấm "Trả nợ", nhập số tiền rồi thanh toán trên trang payOS (quét mã VietQR hoặc mở app ngân hàng). '
          'Tiền được trừ vào khoản đến hạn sớm nhất trước, hoặc bạn tự chọn khoản muốn trả. Bạn cũng có thể trả trực tiếp tại cửa hàng.',
    ),
    (
      'Khi nào tôi mua ghi nợ được?',
      'Khi cửa hàng đã cấp hạn mức tín dụng cho bạn. Hạn mức và số nợ hiện tại xem ở tab Công nợ. '
          'Nếu chưa có hạn mức, hãy liên hệ cửa hàng. Nếu có khoản trễ quá số ngày quy định, bạn cần trả khoản đó hoặc liên hệ cửa hàng để xét ngoại lệ.',
    ),
    (
      'Mua ghi nợ có những cách trả nào, lãi ra sao?',
      'Có ba cách: trả cuối tháng (đúng hạn thì không lãi), trả góp hằng tháng và trả cuối vụ. Số tháng miễn lãi khi trả góp hoặc trả cuối vụ tùy hạng tín dụng và có thể bằng 0. '
          'Khi đặt hàng, app hiện ngày trả và tiền lãi từng kỳ trước khi bạn đồng ý. Trả hết sớm thì không mất lãi của các tháng chưa tới.',
    ),
    (
      'Tôi có thể huỷ đơn hàng không?',
      'Bạn tự huỷ được khi đơn đang "Chờ xác nhận". Sau khi cửa hàng xác nhận, hãy liên hệ cửa hàng. '
          'Nếu bạn đã thanh toán, cửa hàng sẽ hoàn tiền cho bạn.',
    ),
    (
      'Làm sao để trả hàng?',
      'Mở đơn hàng đã nhận, chọn "Yêu cầu trả hàng", chọn hàng, số lượng, lý do và đính kèm ảnh. '
          'Bạn có thể nhờ cửa hàng đến lấy hoặc tự mang hàng đến sau khi được duyệt. Giá trị hàng được chấp nhận sẽ trừ vào nợ gốc còn lại của đơn trước. Cửa hàng hoàn phần dư cho bạn.',
    ),
    (
      'Chẩn đoán bệnh cây trồng hoạt động thế nào?',
      'Bạn chọn cây rồi gửi ảnh cây trồng, AI phân tích và cho kết quả ngay: bệnh, cách xử lý và sản phẩm gợi ý khi AI chắc chắn. '
          'Khi AI chưa chắc, bạn được khuyên chụp lại hoặc hỏi cửa hàng. Các ca đã gửi nằm trong "Lịch sử khám cây". '
          'Kết quả chỉ mang tính tham khảo, hãy hỏi thêm cửa hàng trước khi dùng thuốc.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(title: const Text('Trợ giúp & Hỗ trợ')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.045),
              blurRadius: 14,
              offset: const Offset(0, 4)),
        ],
              ),
              child: Column(
                children: [
                  Container(
                    width: 64,
                    height: 64,
                    decoration: const BoxDecoration(
                        color: AppColors.primaryLight, shape: BoxShape.circle),
                    child: const Icon(Icons.storefront_outlined,
                        size: 32, color: AppColors.primary),
                  ),
                  const SizedBox(height: 16),
                  Text('Cần hỗ trợ trực tiếp?', style: AppTextStyles.h3, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(
                    'Hãy liên hệ cửa hàng nơi bạn mua vật tư. Cửa hàng xử lý đơn hàng, công nợ, trả hàng và giải đáp thắc mắc của bạn.',
                    key: const Key('help_contact'),
                    textAlign: TextAlign.center,
                    style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary, height: 1.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 12),
              child: Text('Câu hỏi thường gặp', style: AppTextStyles.h4.copyWith(fontSize: 15)),
            ),
            for (final (q, a) in faq) _buildFaqItem(q, a),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _buildFaqItem(String question, String answer) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.045),
              blurRadius: 14,
              offset: const Offset(0, 4)),
        ],
      ),
      child: ExpansionTile(
        title: Text(question, style: AppTextStyles.labelLarge),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        shape: const Border(),
        collapsedShape: const Border(),
        children: [
          const Divider(height: 1, color: AppColors.borderSubtle),
          const SizedBox(height: 12),
          Text(answer,
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.textSecondary, height: 1.5)),
        ],
      ),
    );
  }
}
