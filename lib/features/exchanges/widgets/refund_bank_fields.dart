import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../data/refund_banks.dart';
import '../data/refund_qr.dart';

class RefundBankFields extends StatefulWidget {
  const RefundBankFields(
      {super.key,
      required this.bankName,
      required this.account,
      required this.holder,
      required this.enabled,
      required this.onChanged});
  final TextEditingController bankName, account, holder;
  final bool enabled;
  final VoidCallback onChanged;
  @override
  State<RefundBankFields> createState() => _RefundBankFieldsState();
}

class _RefundBankFieldsState extends State<RefundBankFields> {
  final _focus = FocusNode();
  bool _reading = false;
  String? _notice;
  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _readQr() async {
    setState(() {
      _reading = true;
      _notice = null;
    });
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      if (await file.length() > 10 * 1024 * 1024) throw const FormatException();
      final result = await compute(decodeRefundQr, await file.readAsBytes());
      final bank = refundBanks.where((b) => b.bin == result.bin).firstOrNull;
      if (bank == null) throw const FormatException();
      if (!mounted) return;
      widget.bankName.text = bank.name;
      widget.account.text = result.account;
      // QR may omit the name. Never retain a previous account's holder.
      widget.holder.text = result.holder ?? '';
      widget.onChanged();
      setState(() => _notice =
          'Đã đọc QR. Kiểm tra ngân hàng, số tài khoản và nhập tên chủ tài khoản nếu còn trống.');
    } catch (_) {
      if (mounted) {
        setState(() => _notice =
            'Không đọc được VietQR tài khoản. Chọn ảnh rõ nét (tối đa 10 MB) hoặc nhập thông tin bên dưới.');
      }
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        OutlinedButton.icon(
            key: const Key('exc_bank_qr'),
            onPressed: widget.enabled && !_reading ? _readQr : null,
            icon: const Icon(Icons.qr_code),
            label: Text(_reading ? 'Đang đọc QR...' : 'Tải ảnh QR ngân hàng')),
        if (_notice != null)
          Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_notice!)),
        RawAutocomplete<String>(
          textEditingController: widget.bankName,
          focusNode: _focus,
          optionsBuilder: (value) => refundBanks.map((b) => b.name).where(
              (n) => n.toLowerCase().contains(value.text.trim().toLowerCase())),
          onSelected: (_) => widget.onChanged(),
          fieldViewBuilder: (context, controller, focus, submit) => TextField(
              key: const Key('exc_bank_name'),
              controller: controller,
              focusNode: focus,
              enabled: widget.enabled,
              maxLength: 100,
              onChanged: (_) => widget.onChanged(),
              decoration: const InputDecoration(
                  labelText: 'Tìm và chọn ngân hàng', counterText: '')),
          optionsViewBuilder: (context, select, options) => Align(
              alignment: Alignment.topLeft,
              child: Material(
                  elevation: 4,
                  child: SizedBox(
                      width: 280,
                      height: 200,
                      child: ListView(padding: EdgeInsets.zero, children: [
                        for (final name in options)
                          ListTile(
                              title: Text(name),
                              onTap: () {
                                select(name);
                                _focus.unfocus();
                              }),
                      ])))),
        ),
        const SizedBox(height: 8),
        TextField(
            key: const Key('exc_bank_account'),
            controller: widget.account,
            enabled: widget.enabled,
            maxLength: 30,
            keyboardType: TextInputType.number,
            onChanged: (_) => widget.onChanged(),
            decoration: const InputDecoration(
                labelText: 'Số tài khoản', counterText: '')),
        const SizedBox(height: 8),
        TextField(
            key: const Key('exc_bank_holder'),
            controller: widget.holder,
            enabled: widget.enabled,
            maxLength: 150,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => widget.onChanged(),
            decoration: const InputDecoration(
                labelText: 'Chủ tài khoản', counterText: '')),
        const SizedBox(height: 8),
        const Text(
            'Đọc QR không xác thực chủ tài khoản. Cửa hàng kiểm tra tên người nhận trên ứng dụng ngân hàng trước khi chuyển tiền.'),
      ]);
}
