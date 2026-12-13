import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';

class EvidencePhotoField extends StatelessWidget {
  const EvidencePhotoField(
      {super.key, this.action = 'trả', required this.photo,
      required this.enabled,
      required this.showError,
      required this.onCamera,
      required this.onGallery,
      required this.onRemove});

  final String action;
  final XFile? photo;
  final bool enabled;
  final bool showError;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
              color:
                  showError ? AppColors.statusError : AppColors.borderSubtle),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Ảnh tình trạng hàng $action *',
              style: AppTextStyles.bodyMedium
                  .copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(
              'Chụp rõ sản phẩm, bao bì và tình trạng hàng để cửa hàng xem trước khi duyệt.',
              style: AppTextStyles.bodySmall
                  .copyWith(color: AppColors.textSecondary)),
          if (photo != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.file(File(photo!.path),
                    height: 140,
                    width: 140,
                    fit: BoxFit.cover,
                    errorBuilder: (context, error, stack) => const SizedBox(
                        height: 140,
                        width: 140,
                        child: Icon(Icons.image_outlined)))),
            const SizedBox(height: 6),
            TextButton.icon(
                onPressed: enabled ? onRemove : null,
                icon: const Icon(Icons.close),
                label: const Text('Bỏ ảnh')),
          ] else ...[
            const SizedBox(height: 10),
            // The theme makes outlined buttons full width; side by side they need a finite minimum width.
            Row(children: [
              Expanded(
                  child: OutlinedButton.icon(
                      key: const Key('ret_evidence_camera'),
                      onPressed: enabled ? onCamera : null,
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Chụp ảnh'))),
              const SizedBox(width: 10),
              Expanded(
                  child: OutlinedButton.icon(
                      key: const Key('ret_evidence_gallery'),
                      onPressed: enabled ? onGallery : null,
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Chọn từ máy'))),
            ]),
          ],
          if (showError)
            Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Vui lòng chụp hoặc chọn ảnh tình trạng hàng.',
                    style: AppTextStyles.caption
                        .copyWith(color: AppColors.statusError))),
        ]),
      );
}
