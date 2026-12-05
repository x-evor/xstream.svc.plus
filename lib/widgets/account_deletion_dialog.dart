import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../services/account_deletion_service.dart';

class AccountDeletionDialog extends StatefulWidget {
  const AccountDeletionDialog({super.key, required this.session});

  final AccountDeletionSession session;

  @override
  State<AccountDeletionDialog> createState() => _AccountDeletionDialogState();
}

class _AccountDeletionDialogState extends State<AccountDeletionDialog> {
  final _proof = TextEditingController();
  final _mfa = TextEditingController();
  bool _emailMode = false;
  bool _emailSent = false;
  bool _busy = false;
  bool _needsMfa = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _proof.addListener(_onInput);
    _mfa.addListener(_onInput);
  }

  void _onInput() => setState(() {});

  @override
  void dispose() {
    _proof.dispose();
    _mfa.dispose();
    super.dispose();
  }

  void _switchMethod(bool email) {
    _proof.clear();
    setState(() {
      _emailMode = email;
      _message = null;
    });
  }

  Future<void> _submit({bool sendEmail = false}) async {
    if (_busy) return;
    if (!widget.session.isCurrent) {
      setState(() => _message = 'accountDeletionSessionChanged');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    final service = widget.session.service();
    final result = sendEmail
        ? await service.sendEmailCode()
        : await service.requestDeletion(
            password: _emailMode ? null : _proof.text,
            emailCode: _emailMode ? _proof.text.trim() : null,
            mfaCode: _mfa.text.trim().isEmpty ? null : _mfa.text.trim(),
          );

    if (!mounted) return;
    if (result == AccountDeletionResult.pending) {
      _proof.clear();
      _mfa.clear();
      Navigator.of(context).pop(true);
      return;
    }

    _mfa.clear();
    setState(() {
      _busy = false;
      if (result == AccountDeletionResult.emailCodeSent) _emailSent = true;
      if (result == AccountDeletionResult.emailCodeRequired && !_emailMode) {
        _proof.clear();
        _emailMode = true;
      }
      if (result == AccountDeletionResult.mfaRequired) _needsMfa = true;
      _message = switch (result) {
        AccountDeletionResult.emailCodeSent => 'accountDeletionEmailSent',
        AccountDeletionResult.emailCodeRequired =>
          'accountDeletionEmailRequired',
        AccountDeletionResult.emailCodeUnavailable =>
          'accountDeletionEmailUnavailable',
        AccountDeletionResult.mfaRequired => 'accountDeletionMfaRequired',
        AccountDeletionResult.passwordOrCodeInvalid =>
          'accountDeletionProofInvalid',
        AccountDeletionResult.invalidSession => 'accountDeletionSessionChanged',
        AccountDeletionResult.rateLimited => 'accountDeletionRateLimited',
        AccountDeletionResult.protectedAccount => 'accountDeletionProtected',
        AccountDeletionResult.unconfirmed => 'accountDeletionUnconfirmed',
        _ => 'accountDeletionFailed',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hasProof = _emailMode
        ? _emailSent && _proof.text.trim().isNotEmpty
        : _proof.text.isNotEmpty;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(l10n.get('accountDeletionTitle')),
        scrollable: true,
        content: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.get('accountDeletionBody')),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _emailMode,
                onChanged: _busy ? null : _switchMethod,
                title: Text(l10n.get('accountDeletionUseEmail')),
              ),
              if (_emailMode)
                TextButton(
                  onPressed: _busy ? null : () => _submit(sendEmail: true),
                  child: Text(l10n.get('accountDeletionSendEmail')),
                ),
              TextField(
                controller: _proof,
                enabled: !_busy && (!_emailMode || _emailSent),
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: l10n.get(
                    _emailMode ? 'accountDeletionEmailCode' : 'password',
                  ),
                ),
              ),
              TextField(
                controller: _mfa,
                enabled: !_busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: l10n.get(
                    _needsMfa
                        ? 'accountDeletionMfaRequired'
                        : 'accountDeletionMfa',
                  ),
                ),
              ),
              if (_message case final message?)
                Semantics(
                  liveRegion: true,
                  child: Text(l10n.get(message)),
                ),
              if (_busy) const LinearProgressIndicator(),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.get('cancel')),
          ),
          FilledButton(
            onPressed:
                _busy || !hasProof || (_needsMfa && _mfa.text.trim().isEmpty)
                    ? null
                    : () => _submit(),
            child: Text(l10n.get('accountDeletionSubmit')),
          ),
        ],
      ),
    );
  }
}
