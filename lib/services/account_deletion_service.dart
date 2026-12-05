import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'session/session_manager.dart';

class AccountDeletionSession {
  AccountDeletionSession._(this._manager, this._token)
      : _generation = _manager.generation,
        _baseUrl = _manager.baseUrl.value,
        _user = _manager.currentUser.value;

  static const enabled =
      bool.fromEnvironment('XCONNECT_ACCOUNT_DELETION_ENABLED');

  final SessionManager _manager;
  final String _token;
  final int _generation;
  final String _baseUrl;
  final String? _user;

  static AccountDeletionSession? capture(SessionManager manager) {
    final token = manager.sessionToken;
    if (!enabled ||
        !manager.isLoggedIn ||
        token == null ||
        token.isEmpty ||
        !AccountDeletionService.isTrustedEndpoint(manager.baseUrl.value)) {
      return null;
    }
    return AccountDeletionSession._(manager, token);
  }

  bool get isCurrent =>
      _manager.isLoggedIn &&
      _manager.generation == _generation &&
      _manager.baseUrl.value == _baseUrl &&
      _manager.currentUser.value == _user &&
      _manager.sessionToken == _token;

  AccountDeletionService service() =>
      AccountDeletionService(baseUrl: _baseUrl, bearer: _token);

  Future<void> logoutIfCurrent() async {
    if (isCurrent) await _manager.logout();
  }
}

enum AccountDeletionResult {
  pending,
  emailCodeSent,
  failed,
  unconfirmed,
  invalidSession,
  passwordOrCodeInvalid,
  emailCodeRequired,
  emailCodeUnavailable,
  mfaRequired,
  rateLimited,
  protectedAccount,
}

class AccountDeletionService {
  AccountDeletionService({
    required String baseUrl,
    required String bearer,
    http.Client Function()? clientFactory,
  })  : _trusted = isTrustedEndpoint(baseUrl),
        _bearer = bearer,
        _clientFactory = clientFactory ?? _createClient;

  static const _host = 'accounts.svc.plus';
  static const _path = '/api/auth/account/deletion-request';
  static const _timeout = Duration(seconds: 20);
  final bool _trusted;
  final String _bearer;
  final http.Client Function() _clientFactory;

  static http.Client _createClient() => IOClient(HttpClient());

  static bool isTrustedEndpoint(String baseUrl) =>
      baseUrl == 'https://$_host' || baseUrl == 'https://$_host/';

  Future<AccountDeletionResult> sendEmailCode() => _post(emailCode: true);

  Future<AccountDeletionResult> requestDeletion({
    String? password,
    String? emailCode,
    String? mfaCode,
  }) =>
      _post(
        body: {
          if (password != null) 'password': password,
          if (emailCode != null) 'emailCode': emailCode,
          if (mfaCode != null) 'mfaCode': mfaCode,
        },
      );

  Future<AccountDeletionResult> _post({
    bool emailCode = false,
    Map<String, String>? body,
  }) async {
    if (!_trusted || _bearer.isEmpty) return AccountDeletionResult.failed;
    final client = _clientFactory();
    try {
      final path = emailCode ? '$_path/email-code' : _path;
      final request = http.Request('POST', Uri.https(_host, path))
        ..followRedirects = false
        ..headers['Authorization'] = 'Bearer $_bearer';
      if (body != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(body);
      }

      final response = await client.send(request).timeout(_timeout);
      if (response.statusCode >= 300 && response.statusCode < 400) {
        return AccountDeletionResult.failed;
      }
      final bytes =
          await response.stream.fold<List<int>>(<int>[], (buffer, chunk) {
        if (buffer.length + chunk.length > 8192) {
          throw const FormatException('oversized deletion response');
        }
        return buffer..addAll(chunk);
      }).timeout(_timeout);
      final payload = jsonDecode(utf8.decode(bytes));
      if (payload is! Map<String, dynamic>) {
        return emailCode
            ? AccountDeletionResult.failed
            : AccountDeletionResult.unconfirmed;
      }
      if (response.statusCode == 202) {
        if (emailCode && payload['status'] == 'email_code_sent') {
          return AccountDeletionResult.emailCodeSent;
        }
        final requestId = payload['requestId'];
        if (!emailCode &&
            payload['status'] == 'pending' &&
            requestId is String &&
            requestId.trim().isNotEmpty) {
          return AccountDeletionResult.pending;
        }
        return emailCode
            ? AccountDeletionResult.failed
            : AccountDeletionResult.unconfirmed;
      }

      return switch ((response.statusCode, payload['error'])) {
        (401, 'invalid_session') => AccountDeletionResult.invalidSession,
        (401, 'reauthentication_failed') =>
          AccountDeletionResult.passwordOrCodeInvalid,
        (401, 'email_proof_required') =>
          AccountDeletionResult.emailCodeRequired,
        (401, 'mfa_proof_required') => AccountDeletionResult.mfaRequired,
        (403, 'protected_account') => AccountDeletionResult.protectedAccount,
        (409, 'email_proof_unavailable') =>
          AccountDeletionResult.emailCodeUnavailable,
        (429, _) => AccountDeletionResult.rateLimited,
        _ => AccountDeletionResult.failed,
      };
    } on Exception {
      return emailCode
          ? AccountDeletionResult.failed
          : AccountDeletionResult.unconfirmed;
    } finally {
      client.close();
    }
  }
}
