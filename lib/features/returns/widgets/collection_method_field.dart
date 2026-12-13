import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_text_styles.dart';
import '../../../data/models/address.dart';
import '../../../router/app_router.dart';
import '../../profile/providers/profile_providers.dart';
import '../data/return_models.dart';

/// Địa chỉ mặc định trong sổ địa chỉ, nếu không có thì địa chỉ đầu tiên.
Address? defaultPickupAddress(List<Address> addresses) {
  if (addresses.isEmpty) return null;
  return addresses.firstWhere((a) => a.isDefault, orElse: () => addresses.first);
}

/// Chữ của [CollectionMethodField]: trả hàng (mặc định) hoặc đổi hàng tại nhà.
class CollectionFieldText {
  const CollectionFieldText({
    this.title = 'Cách trả hàng',
    this.pickup = 'Nhờ cửa hàng đến lấy',
    this.pickupHint = 'Nhân viên cửa hàng đến địa chỉ bạn chọn sau khi duyệt',
    this.dropOff = 'Tự mang đến cửa hàng',
    this.dropOffHint,
    this.noAddress = 'Bạn chưa có địa chỉ nào. Thêm địa chỉ để cửa hàng đến lấy hàng.',
    this.addressLabel = 'Lấy hàng tại',
  });

  final String title;
  final String pickup;
  final String pickupHint;
  final String dropOff;
  final String? dropOffHint;
  final String noAddress;
  final String addressLabel;

  /// Đổi tại nhà (EXCHANGES.md): cùng địa chỉ để lấy hàng cũ và giao hàng mới.
  static const exchange = CollectionFieldText(
    title: 'Cách đổi hàng',
    pickup: 'Đổi tại nhà',
    pickupHint: 'Cửa hàng đến lấy hàng cũ, kiểm tra rồi giao hàng mới tới cùng địa chỉ',
    dropOff: 'Mang hàng đến cửa hàng',
    dropOffHint: 'Đổi và nhận hàng mới tại quầy',
    noAddress: 'Bạn chưa có địa chỉ nào. Thêm địa chỉ để cửa hàng đến lấy và giao hàng.',
    addressLabel: 'Lấy hàng và giao hàng mới tại',
  );
}

/// Hàng về cửa hàng thế nào (FLOW_4 §6): cửa hàng cử nhân viên đến lấy tại một địa chỉ trong sổ địa chỉ, hoặc bác tự
/// mang đến. Đổi hàng dùng lại với [CollectionFieldText.exchange] và khoá `exc_` (đổi tại nhà, EXCHANGES.md).
class CollectionMethodField extends ConsumerWidget {
  const CollectionMethodField({
    super.key,
    required this.method,
    required this.selectedId,
    required this.enabled,
    required this.onMethod,
    required this.onAddress,
    this.text = const CollectionFieldText(),
    this.keyPrefix = 'ret',
    this.pickupOnly = false,
  });

  /// [ReturnCollection.staffPickup] hoặc [ReturnCollection.storeDropOff].
  final String method;
  final String? selectedId;
  final bool enabled;
  final ValueChanged<String> onMethod;
  final ValueChanged<String?> onAddress;
  final CollectionFieldText text;
  final String keyPrefix;
  final bool pickupOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final addressesAsync = ref.watch(addressesProvider);
    final addresses = addressesAsync.valueOrNull ?? const <Address>[];
    final chosen = addresses.where((a) => a.id == selectedId).firstOrNull ?? defaultPickupAddress(addresses);
    final pickup = method == ReturnCollection.staffPickup;
    // A Material (not a coloured Container) so the radio tiles keep their ink.
    return Material(
      key: Key('${keyPrefix}_collection'),
      color: AppColors.surfaceSecondary,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text.title, style: AppTextStyles.labelLarge),
            RadioGroup<String>(
              groupValue: method,
              onChanged: (v) {
                if (enabled && v != null) onMethod(v);
              },
              child: Column(
                children: [
                  RadioListTile<String>(
                    key: Key('${keyPrefix}_method_pickup'),
                    contentPadding: EdgeInsets.zero,
                    enabled: enabled,
                    value: ReturnCollection.staffPickup,
                    title: Text(text.pickup),
                    subtitle: Text(text.pickupHint),
                  ),
                  if (!pickupOnly) RadioListTile<String>(
                    key: Key('${keyPrefix}_method_drop_off'),
                    contentPadding: EdgeInsets.zero,
                    enabled: enabled,
                    value: ReturnCollection.storeDropOff,
                    title: Text(text.dropOff),
                    subtitle: text.dropOffHint == null ? null : Text(text.dropOffHint!),
                  ),
                ],
              ),
            ),
            if (pickup) ...[
              const SizedBox(height: 4),
              if (addressesAsync.isLoading && addresses.isEmpty)
                const LinearProgressIndicator()
              else if (chosen == null) ...[
                Text(text.noAddress,
                    key: Key('${keyPrefix}_no_address'),
                    style: AppTextStyles.bodySmall.copyWith(color: AppColors.statusWarning)),
                TextButton.icon(
                  key: Key('${keyPrefix}_add_address'),
                  onPressed: enabled
                      ? () async {
                          await context.push('${AppRoutes.profile}/addresses/add');
                          ref.invalidate(addressesProvider);
                        }
                      : null,
                  icon: const Icon(Icons.add_location_alt_outlined),
                  label: const Text('Thêm địa chỉ'),
                ),
              ] else
                DropdownButtonFormField<String>(
                  key: Key('${keyPrefix}_pickup_address'),
                  initialValue: chosen.id,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: text.addressLabel),
                  items: [
                    for (final a in addresses)
                      DropdownMenuItem(
                        value: a.id,
                        child: Text('${a.recipientName} · ${a.fullAddress}', overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: enabled ? onAddress : null,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
