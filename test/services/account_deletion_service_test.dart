import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xconnect/services/account_deletion_service.dart';
import 'package:xconnect/services/session/session_manager.dart';

const _origin = 'https://accounts.svc.plus';
const _path = '/api/auth/account/deletion-request';
const _pending =
    '{"status":"pending","requestId":"receipt","requestedAt":"2026-12-05T10:00:00Z"}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('blocks lookalike, self-hosted and noncanonical endpoints before I/O',
      () async {
    for (final url in [
      'http://accounts.svc.plus',
      'https://accounts.svc.plus.evil.example',
      'https://accounts.svc.plus@evil.example',
      'https://evil.example@accounts.svc.plus',
      'https://accounts.svc.plus:8443',
      'https://accounts.svc.plus/another-service',
      'https://accounts.svc.plus/?test',
      'https://accounts.svc.plus/#fragment',
      'https://self-hosted.example',
    ]) {
      final service = AccountDeletionService(
        baseUrl: url,
        bearer: 'session',
        clientFactory: () => throw StateError('client must not be created'),
      );
      expect(await service.sendEmailCode(), AccountDeletionResult.failed);
      expect(
        await service.requestDeletion(password: 'password'),
        AccountDeletionResult.failed,
      );
    }
  });

  test('posts the password and MFA only in the body, without redirects',
      () async {
    final service = AccountDeletionService(
      baseUrl: '$_origin/',
      bearer: 'session',
      clientFactory: () => MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url, Uri.parse('$_origin$_path'));
        expect(request.followRedirects, isFalse);
        expect(request.headers['authorization'], 'Bearer session');
        expect(request.headers['cookie'], isNull);
        expect(jsonDecode(request.body), {
          'password': ' password ',
          'mfaCode': '012345',
        });
        return http.Response(_pending, 202);
      }),
    );
    expect(
      await service.requestDeletion(password: ' password ', mfaCode: '012345'),
      AccountDeletionResult.pending,
    );
  });

  test('requests the email code with an empty body and submits it separately',
      () async {
    final service = AccountDeletionService(
      baseUrl: _origin,
      bearer: 'session',
      clientFactory: () => MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer session');
        expect(request.followRedirects, isFalse);
        if (request.url.path == '$_path/email-code') {
          expect(request.body, isEmpty);
          return http.Response('{"status":"email_code_sent"}', 202);
        }
        expect(request.url.path, _path);
        expect(jsonDecode(request.body), {'emailCode': 'email-code'});
        return http.Response('{"error":"mfa_proof_required"}', 401);
      }),
    );
    expect(await service.sendEmailCode(), AccountDeletionResult.emailCodeSent);
    expect(
      await service.requestDeletion(emailCode: 'email-code'),
      AccountDeletionResult.mfaRequired,
    );
  });

  test('a redirect or incomplete receipt cannot confirm a pending request',
      () async {
    for (final (status, body) in [
      (307, _pending),
      (200, _pending),
      (202, '{"status":"pending"}'),
      (202, '<html>unexpected response</html>'),
      (401, '{"error":"invalid_session"}'),
    ]) {
      final service = AccountDeletionService(
        baseUrl: _origin,
        bearer: 'session',
        clientFactory: () => MockClient((request) async => http.Response(
              body,
              status,
              headers: {'location': 'https://other.example'},
            )),
      );
      expect(
        await service.requestDeletion(password: 'password'),
        isNot(AccountDeletionResult.pending),
      );
    }
  });

  test(
      'checks the session generation before local logout and keeps configurations',
      () async {
    SharedPreferences.setMockInitialValues({
      'session.baseUrl': _origin,
      'session.username': 'member',
      'session.token': 'session',
      'locallySavedConfiguration': 'saved',
    });
    final manager = SessionManager.instance;
    await manager.init();
    final original = AccountDeletionSession.capture(manager);
    if (!const bool.fromEnvironment('XCONNECT_ACCOUNT_DELETION_ENABLED')) {
      expect(original, isNull);
      return;
    }

    expect(original, isNotNull);
    manager.generation++;
    await original!.logoutIfCurrent();
    expect(manager.isLoggedIn, isTrue);
    expect(manager.sessionToken, 'session');

    await AccountDeletionSession.capture(manager)!.logoutIfCurrent();
    final prefs = await SharedPreferences.getInstance();
    expect(manager.isLoggedIn, isFalse);
    expect(prefs.getString('session.token'), isNull);
    expect(prefs.getString('locallySavedConfiguration'), 'saved');
    expect(prefs.getString('session.baseUrl'), _origin);
  });
}
