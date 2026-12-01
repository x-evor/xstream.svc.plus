import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Cached metadata scopes managed profiles to an account. Only explicit server
/// enforcement suspends them; client session expiry never deletes the cache.
class NetworkAccessPolicy {
  NetworkAccessPolicy._();
  static final instance = NetworkAccessPolicy._();
  static const _cacheKey = 'network.cachedAccess';
  static const _snapshotOwnerKey = 'network.snapshotOwner';

  bool dedicated = false;
  bool authenticated = false;
  bool pending = false;
  bool allowed = false;
  String owner = '';
  String teamId = '';
  String teamName = '';
  Set<String> authorizedNodeIds = {};

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    dedicated = prefs.getBool('network.dedicated') ?? false;
    invalidate(signedIn: false);
    owner = '';
    teamId = '';
    teamName = '';
  }

  void invalidate({required bool signedIn}) {
    authenticated = signedIn;
    pending = signedIn;
    allowed = false;
    authorizedNodeIds = {};
  }

  /// Restore a complete snapshot only for the same authenticated login.
  Future<void> restoreCachedAccess(String sessionScope) async {
    if (!authenticated) return;
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = prefs.getString(_cacheKey);
      if (raw == null) return;
      final cache = jsonDecode(raw) as Map<String, dynamic>;
      final savedAt =
          DateTime.fromMillisecondsSinceEpoch(cache['savedAt'] as int);
      final age = DateTime.now().difference(savedAt);
      final ids = (cache['nodeIds'] as List).cast<String>().toSet();
      if (cache['sessionScope'] != sessionScope ||
          age.isNegative ||
          cache['allowed'] != true ||
          (cache['owner'] as String).isEmpty ||
          ids.isEmpty ||
          (cache['dedicated'] == true && (cache['teamId'] as String).isEmpty)) {
        await clearCachedAccess();
        return;
      }
      dedicated = cache['dedicated'] as bool;
      owner = cache['owner'] as String;
      teamId = cache['teamId'] as String;
      teamName = cache['teamName'] as String;
      authorizedNodeIds = ids;
      allowed = true;
      pending = false;
    } catch (_) {
      await clearCachedAccess();
    }
  }

  /// Save policy metadata only after every node has been persisted successfully.
  Future<void> cacheAccess({
    required String sessionScope,
    required bool Function() isCurrent,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (!isCurrent() || !active || authorizedNodeIds.isEmpty) return;
    final savedAt = DateTime.now();
    await prefs.setString(
        _cacheKey,
        jsonEncode({
          'sessionScope': sessionScope,
          'savedAt': savedAt.millisecondsSinceEpoch,
          'allowed': allowed,
          'dedicated': dedicated,
          'owner': owner,
          'teamId': teamId,
          'teamName': teamName,
          'nodeIds': authorizedNodeIds.toList(),
        }));
    // Keep the ownership binding after suspension, without keeping permission.
    // A denial before a new account syncs must not purge the old account files.
    if (isCurrent()) {
      await prefs.setString(_snapshotOwnerKey,
          jsonEncode({'sessionScope': sessionScope, 'owner': owner}));
    }
    if (!isCurrent()) await clearCachedAccess();
  }

  Future<String?> snapshotOwner(String sessionScope) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = prefs.getString(_snapshotOwnerKey);
      if (raw == null) return null;
      final binding = jsonDecode(raw);
      if (binding is Map && binding['sessionScope'] == sessionScope) {
        final owner = binding['owner'];
        if (owner is String && owner.isNotEmpty) return owner;
      }
    } catch (_) {
      // Unknown ownership is not authority to delete another account's files.
    }
    return null;
  }

  Future<void> clearCachedAccess() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cacheKey);
  }

  Future<void> apply(Map<String, dynamic> access, String accountOwner) async {
    if (access['mode'] != 'personal' && access['mode'] != 'dedicated') {
      throw const FormatException('Invalid network access mode');
    }
    final nextDedicated = access['mode'] == 'dedicated';
    final nextTeam = access['teamId'] as String? ?? '';
    final team = access['team'];
    final scopeChanged = owner != accountOwner ||
        dedicated != nextDedicated ||
        teamId != nextTeam ||
        access['allowed'] != true;
    final sameScope = !scopeChanged && active;
    dedicated = nextDedicated;
    owner = accountOwner;
    teamId = access['teamId'] as String? ?? '';
    teamName = team is Map ? team['name'] as String? ?? '' : '';
    allowed = access['allowed'] == true;
    pending = !sameScope; // publish a new scope only after its snapshot applies
    if (!sameScope) authorizedNodeIds = {};
    if (scopeChanged) await clearCachedAccess();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('network.dedicated', dedicated);
  }

  bool get active => authenticated && !pending && allowed;

  bool canUse({
    required String serviceName,
    String? nodeOwner,
    String? nodeTeamId,
    String? nodeId,
  }) {
    final managed = serviceName == 'xconnect.desktop.sync' ||
        serviceName.startsWith('xconnect.sync.');
    // Custom imports are independent user-owned connections in every account
    // mode. Managed metadata cannot be relabeled to escape account isolation.
    if (!managed) {
      return nodeOwner == null && nodeTeamId == null && nodeId == null;
    }
    if (dedicated) {
      return active &&
          teamId.isNotEmpty &&
          managed &&
          nodeOwner == owner &&
          nodeTeamId == teamId &&
          authorizedNodeIds.contains(nodeId);
    }
    if (pending) return false;
    return active && nodeOwner == owner && authorizedNodeIds.contains(nodeId);
  }
}
