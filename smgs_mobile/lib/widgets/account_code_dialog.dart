import 'package:flutter/material.dart';
import '../core/localization/app_localizations.dart';
import '../services/backend_api.dart';

Future<bool> confirmAccountCode(
  BuildContext context,
  String action, {
  String? email,
}) async {
  final isEn = context.l10n.isEn;
  final needsPassword = action != 'verify-email';
  final form = GlobalKey<FormState>();
  var code = '';
  var password = '';
  String? error;
  var busy = false;

  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text(isEn ? 'Enter email code' : 'Nhập mã từ email'),
            content: Form(
              key: form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    decoration: InputDecoration(
                      labelText: isEn ? '6-digit code' : 'Mã 6 số',
                    ),
                    keyboardType: TextInputType.number,
                    autofillHints: const [AutofillHints.oneTimeCode],
                    maxLength: 6,
                    enabled: !busy,
                    onChanged: (value) => code = value,
                    validator: (value) =>
                        RegExp(r'^[0-9]{6}$').hasMatch(value ?? '')
                        ? null
                        : (isEn
                              ? 'Enter all six digits.'
                              : 'Nhập đủ 6 chữ số.'),
                  ),
                  if (needsPassword)
                    TextFormField(
                      decoration: InputDecoration(
                        labelText: isEn ? 'New password' : 'Mật khẩu mới',
                      ),
                      obscureText: true,
                      autofillHints: const [AutofillHints.newPassword],
                      enabled: !busy,
                      onChanged: (value) => password = value,
                      validator: (value) => (value?.length ?? 0) >= 6
                          ? null
                          : (isEn
                                ? 'Use at least 6 characters.'
                                : 'Nhập ít nhất 6 ký tự.'),
                    ),
                  if (error != null) Text(error!),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(context, false),
                child: Text(isEn ? 'Cancel' : 'Hủy'),
              ),
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        if (form.currentState?.validate() != true) return;
                        setState(() {
                          busy = true;
                          error = null;
                        });
                        try {
                          await BackendApi.request(
                            'auth/$action',
                            method: 'POST',
                            body: {
                              'code': code,
                              'email': ?email,
                              if (needsPassword) 'newPassword': password,
                            },
                          );
                          if (context.mounted) Navigator.pop(context, true);
                        } catch (failure) {
                          if (context.mounted) {
                            setState(() {
                              error = BackendApi.formatErrorMessage(failure);
                              busy = false;
                            });
                          }
                        }
                      },
                child: Text(isEn ? 'Confirm' : 'Xác nhận'),
              ),
            ],
          ),
        ),
      ) ??
      false;
}
