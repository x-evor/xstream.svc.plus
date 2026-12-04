import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'network_access_policy.dart';

/// Session lifecycle states for account authentication.
enum SessionStatus { unknown, loggedOut, mfaRequired, loggedIn }

class LoginResult {
  final bool success;
  final bool mfaRequired;
  final String message;

  const LoginResult({
    required this.success,
    required this.message,
    this.mfaRequired = false,
  });
}

class SessionRefreshUnavailableException implements Exception {
  const SessionRefreshUnavailableException();
}

class SessionStatusNotifier extends ValueNotifier<SessionStatus> {
  SessionStatusNotifier(super.value);

  void notify() => notifyListeners();
}

/// Handles xc_session cookie and bearer token persistence.
class SessionManager {
  SessionManager._();

  static final SessionManager instance = SessionManager._();

  static const _prefsBaseUrlKey = 'session.baseUrl';
  static const _prefsCookieKey = 'session.cookie';
  static const _prefsTokenKey = 'session.token';
  static const _prefsRefreshKey = 'session.refreshToken';
  static const _prefsUserKey = 'session.username';

  final SessionStatusNotifier status = SessionStatusNotifier(
    SessionStatus.unknown,
  );
  final ValueNotifier<String?> currentUser = ValueNotifier<String?>(null);
  final ValueNotifier<String?> lastError = ValueNotifier<String?>(null);
  final ValueNotifier<bool> loading = ValueNotifier<bool>(false);
  // No default endpoint: this is a self-hosted connector, the app must not
  // ship pre-pointed at any specific commercial service.
  final ValueNotifier<String> baseUrl = ValueNotifier<String>('');

  int generation = 0;
  Future<void> Function()? onSessionReset;

  String? _cookie;
  String? _sessionToken;
  String? _refreshToken;
  String? _mfaTicket;

  bool get isLoggedIn => status.value == SessionStatus.loggedIn;
  bool get isMfaRequired => status.value == SessionStatus.mfaRequired;
  String? get cookie => _cookie;
  String? get sessionToken => _sessionToken;
  String? get mfaTicket => _mfaTicket;

  Future<void> init() async {
    lastError.value = null;
    await NetworkAccessPolicy.instance.init();
    final prefs = await SharedPreferences.getInstance();
    baseUrl.value =
        normalizeWorkspaceEndpoint(prefs.getString(_prefsBaseUrlKey) ?? '') ??
            '';

    _cookie = prefs.getString(_prefsCookieKey);
    _sessionToken = prefs.getString(_prefsTokenKey);
    _refreshToken = prefs.getString(_prefsRefreshKey);
    currentUser.value = prefs.getString(_prefsUserKey);

    if (baseUrl.value.isNotEmpty &&
        ((_sessionToken ?? '').isNotEmpty || (_cookie ?? '').isNotEmpty)) {
      NetworkAccessPolicy.instance.invalidate(signedIn: true);
      await NetworkAccessPolicy.instance.restoreCachedAccess(
        '${baseUrl.value}|${currentUser.value}',
      );
      status.value = SessionStatus.loggedIn;
    } else {
      NetworkAccessPolicy.instance.invalidate(signedIn: false);
      status.value = SessionStatus.loggedOut;
    }
  }

  Future<void> setBaseUrl(String url) async {
    final normalized = normalizeWorkspaceEndpoint(url);
    if (normalized == null) {
      throw const FormatException('invalid_workspace_endpoint');
    }
    if (baseUrl.value == normalized) return;
    await logout();
    baseUrl.value = normalized;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsBaseUrlKey, normalized);
  }

  /// Accept an HTTP(S) base URL or a bare host, optionally with a port or path.
  /// A registration URL and a VLESS connection link serve different purposes.
  static String? normalizeWorkspaceEndpoint(String url) {
    final value = url.trim();
    if (value.isEmpty || RegExp(r'[\s\\]').hasMatch(value)) return null;

    final hasScheme = RegExp(
      r'^[a-z][a-z0-9+.-]*://',
      caseSensitive: false,
    ).hasMatch(value);
    final withoutScheme =
        hasScheme ? value.substring(value.indexOf('://') + 3) : value;
    if (withoutScheme.split('/').first.endsWith(':')) return null;

    final uri = Uri.tryParse(hasScheme ? value : 'https://$value');
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        RegExp(r'[\s/#?@]').hasMatch(uri.host) ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
      return null;
    }
    final endpoint = uri.toString().replaceFirst(RegExp(r'/+$'), '');
    if (endpoint == 'https://xconnect.svc.plus/register' ||
        endpoint ==
            'https://github.com/ai-workspace-xstream/xconnect-edge-agent') {
      return null;
    }
    return endpoint;
  }

  Uri buildEndpoint(String path) {
    final root = normalizeWorkspaceEndpoint(baseUrl.value);
    if (root == null) {
      throw const FormatException('invalid_workspace_endpoint');
    }
    return Uri.parse('$root$path');
  }

  /// Retry only with credentials issued by the same connector. Never log out,
  /// prompt for credentials, or treat an HTTP failure as successful recovery.
  Future<http.Response> getWithSessionRecovery(
    http.Client client,
    Uri endpoint,
    Map<String, String> headers,
  ) async {
    final requestGeneration = generation;
    Future<http.Response> get(Map<String, String> requestHeaders) => client
        .get(endpoint, headers: requestHeaders)
        .timeout(const Duration(seconds: 20));
    var response = await get(headers);
    if (response.statusCode != 401 || requestGeneration != generation) {
      return response;
    }
    final cookieToken =
        RegExp(r'xc_session=([^;\s,]+)').firstMatch(_cookie ?? '')?.group(1);
    if (cookieToken != null && cookieToken != _sessionToken) {
      final cookieHeaders = Map<String, String>.from(headers)
        ..remove('Authorization');
      response = await get(cookieHeaders);
      if (requestGeneration != generation) return response;
      if (response.statusCode == 200) {
        await _saveRecoveredToken(cookieToken, requestGeneration);
        headers['Authorization'] = 'Bearer $cookieToken';
        return response;
      }
      if (response.statusCode != 401) return response;
    }
    final refreshToken = _refreshToken;
    if (refreshToken != null && refreshToken.isNotEmpty) {
      final refreshed = await client
          .post(
            buildEndpoint('/api/auth/token/refresh'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'refresh_token': refreshToken}),
          )
          .timeout(const Duration(seconds: 20));
      if (requestGeneration != generation) return response;
      if (refreshed.statusCode == 200) {
        final token = _extractSessionToken(_parseBody(refreshed.body));
        if (token != null) {
          await _saveRecoveredToken(token, requestGeneration);
          if (requestGeneration != generation) return response;
          headers['Authorization'] = 'Bearer $token';
          return get(headers);
        }
      } else if (refreshed.statusCode == 408 ||
          refreshed.statusCode == 429 ||
          refreshed.statusCode >= 500) {
        // A refresh endpoint failure is neither a rejected session nor an
        // authoritative network policy response from the requested endpoint.
        throw const SessionRefreshUnavailableException();
      }
    }
    // One bounded retry also permits recovery from a transient rejected read.
    if (requestGeneration != generation) return response;
    return get(headers);
  }

  Future<void> _saveRecoveredToken(String token, int expectedGeneration) async {
    final prefs = await SharedPreferences.getInstance();
    if (expectedGeneration != generation) return;
    _sessionToken = token;
    await prefs.setString(_prefsTokenKey, token);
  }

  Future<LoginResult> login({
    required String identifier,
    required String password,
  }) async {
    if (normalizeWorkspaceEndpoint(baseUrl.value) == null) {
      return _loginFailure('workspaceEndpointInvalid');
    }
    loading.value = true;
    lastError.value = null;
    try {
      final response = await http
          .post(
            buildEndpoint('/api/auth/login'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'identifier': identifier,
              'username': identifier,
              'email': identifier,
              'password': password,
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode >= 500) {
        return _loginFailure('connectorLoginServerUnavailable');
      }
      if (response.statusCode == 404) {
        final payload = _parseBody(response.body);
        return _loginFailure(
          payload['error'] == 'user_not_found'
              ? 'connectorLoginCredentialsRejected'
              : 'connectorLoginEndpointUnavailable',
        );
      }

      final payload = _parseBody(response.body);
      if (_isMfaRequired(payload)) {
        final ticket = _extractMfaTicket(payload);
        if (ticket == null || ticket.isEmpty) {
          return _loginFailure('connectorMfaRestart');
        }
        _mfaTicket = ticket;
        currentUser.value = identifier;
        status.value = SessionStatus.mfaRequired;
        return const LoginResult(
          success: false,
          mfaRequired: true,
          message: 'mfaRequiredHint',
        );
      }

      if (response.statusCode != 200) {
        return _loginFailure(switch (response.statusCode) {
          400 || 401 || 403 => 'connectorLoginCredentialsRejected',
          408 => 'connectorLoginTimedOut',
          429 => 'connectorLoginTryLater',
          _ => 'connectorLoginFailed',
        });
      }

      return await _completeLogin(
        payload: payload,
        responseHeaders: response.headers,
        fallbackUsername: identifier,
      );
    } on TimeoutException {
      return _loginFailure('connectorLoginTimedOut');
    } catch (_) {
      return _loginFailure('connectorLoginFailed');
    } finally {
      loading.value = false;
    }
  }

  Future<LoginResult> verifyMfaCode(String code) async {
    final ticket = (_mfaTicket ?? '').trim();
    final normalizedCode = code.trim();
    if (ticket.isEmpty) {
      return _loginFailure('connectorMfaRestart');
    }
    if (normalizedCode.isEmpty) {
      return _loginFailure('mfaCodeMissing');
    }

    loading.value = true;
    lastError.value = null;
    try {
      final response = await http
          .post(
            buildEndpoint('/api/auth/mfa/verify'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'mfa_ticket': ticket,
              'code': normalizedCode,
              'method': 'totp',
            }),
          )
          .timeout(const Duration(seconds: 20));

      if (response.statusCode != 200) {
        return _loginFailure(switch (response.statusCode) {
          408 => 'connectorLoginTimedOut',
          429 => 'connectorLoginTryLater',
          >= 500 => 'connectorLoginServerUnavailable',
          _ => 'connectorMfaVerificationFailed',
        });
      }

      return await _completeLogin(
        payload: _parseBody(response.body),
        responseHeaders: response.headers,
        fallbackUsername: currentUser.value ?? '',
      );
    } on TimeoutException {
      return _loginFailure('connectorLoginTimedOut');
    } catch (_) {
      return _loginFailure('connectorMfaVerificationFailed');
    } finally {
      loading.value = false;
    }
  }

  LoginResult _loginFailure(String messageKey) {
    lastError.value = messageKey;
    return LoginResult(success: false, message: messageKey);
  }

  Future<LoginResult> _completeLogin({
    required Map<String, dynamic> payload,
    required Map<String, String> responseHeaders,
    required String fallbackUsername,
  }) async {
    final token = _extractSessionToken(payload);
    final cookie = _extractSessionCookie(responseHeaders);
    if ((token ?? '').isEmpty && (cookie ?? '').isEmpty) {
      return _loginFailure('connectorLoginSessionMissing');
    }

    var prefs = await SharedPreferences.getInstance();
    final previousPersistedUser = prefs.getString(_prefsUserKey);
    final savedUser = _extractLoginIdentity(payload, fallbackUsername);
    final sameAccount = previousPersistedUser != null &&
        previousPersistedUser.trim().isNotEmpty &&
        previousPersistedUser.trim().toLowerCase() ==
            savedUser.trim().toLowerCase();
    if (!sameAccount) {
      await logout();
      prefs = await SharedPreferences.getInstance();
    }

    _sessionToken = token;
    _refreshToken = payload['refresh_token'] is String
        ? payload['refresh_token'] as String
        : null;
    _cookie = cookie;
    _mfaTicket = null;
    currentUser.value = savedUser;
    lastError.value = null;
    generation++;
    if (sameAccount) {
      NetworkAccessPolicy.instance.authenticated = true;
      if (!NetworkAccessPolicy.instance.active) {
        await NetworkAccessPolicy.instance.restoreCachedAccess(
          '${baseUrl.value}|$savedUser',
        );
      }
    } else {
      NetworkAccessPolicy.instance.invalidate(signedIn: true);
    }
    if (status.value == SessionStatus.loggedIn) {
      status.notify();
    } else {
      status.value = SessionStatus.loggedIn;
    }

    if (_cookie != null && _cookie!.isNotEmpty) {
      await prefs.setString(_prefsCookieKey, _cookie!);
    } else {
      await prefs.remove(_prefsCookieKey);
    }
    if (_sessionToken != null && _sessionToken!.isNotEmpty) {
      await prefs.setString(_prefsTokenKey, _sessionToken!);
    } else {
      await prefs.remove(_prefsTokenKey);
    }
    if ((_refreshToken ?? '').isNotEmpty) {
      await prefs.setString(_prefsRefreshKey, _refreshToken!);
    } else {
      await prefs.remove(_prefsRefreshKey);
    }
    await prefs.setString(_prefsUserKey, savedUser);

    return const LoginResult(success: true, message: 'loginSuccess');
  }

  Future<void> logout() async {
    generation++;
    NetworkAccessPolicy.instance.invalidate(signedIn: false);
    _cookie = null;
    _sessionToken = null;
    _refreshToken = null;
    _mfaTicket = null;
    currentUser.value = null;
    status.value = SessionStatus.loggedOut;
    lastError.value = null;
    try {
      await onSessionReset?.call();
    } finally {
      await _clearPrefs();
    }
  }

  Future<void> _clearPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsCookieKey);
    await prefs.remove(_prefsTokenKey);
    await prefs.remove(_prefsRefreshKey);
    await prefs.remove(_prefsUserKey);
    await NetworkAccessPolicy.instance.clearCachedAccess();
  }

  Map<String, dynamic> _parseBody(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
      return {};
    } catch (_) {
      return {};
    }
  }

  bool _isMfaRequired(Map<String, dynamic> payload) {
    return payload['mfa_required'] == true || payload['mfaRequired'] == true;
  }

  String? _extractMfaTicket(Map<String, dynamic> payload) {
    final candidates = [
      payload['mfa_ticket'],
      payload['mfaTicket'],
      payload['mfaToken'],
    ];
    for (final candidate in candidates) {
      if (candidate is String && candidate.trim().isNotEmpty) {
        return candidate.trim();
      }
    }
    return null;
  }

  String? _extractSessionToken(Map<String, dynamic> payload) {
    final candidates = [payload['token'], payload['access_token']];
    for (final candidate in candidates) {
      if (candidate is String && candidate.trim().isNotEmpty) {
        return candidate.trim();
      }
    }
    return null;
  }

  String? _extractSessionCookie(Map<String, String> headers) {
    final setCookie = headers['set-cookie'];
    if (setCookie == null) return null;

    final match = RegExp(r'xc_session=([^;\s,]+)').firstMatch(setCookie);
    if (match != null) return 'xc_session=${match.group(1)}';
    return null;
  }

  String _extractLoginIdentity(
    Map<String, dynamic> payload,
    String fallbackUsername,
  ) {
    final user = payload['user'];
    if (user is Map) {
      final normalized = user.cast<Object?, Object?>();
      final candidates = [
        normalized['email'],
        normalized['username'],
        normalized['name'],
      ];
      for (final candidate in candidates) {
        if (candidate is String && candidate.trim().isNotEmpty) {
          return candidate.trim();
        }
      }
    }
    return fallbackUsername;
  }
}
