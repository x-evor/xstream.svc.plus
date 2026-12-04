import 'package:flutter_test/flutter_test.dart';
import 'package:xconnect/utils/native_bridge.dart';

void main() {
  group('DesktopRuntimeSnapshot', () {
    test('parses desktop runtime snapshot JSON payload', () {
      final snapshot = DesktopRuntimeSnapshot.fromJsonString('''
      {
        "running": true,
        "tunnelInterface": "XConnect",
        "tunnelInterfaceUp": true,
        "defaultRouteThroughTunnel": true,
        "lastError": null,
        "downloadBytesPerSecond": 1234,
        "uploadBytesPerSecond": 567,
        "memoryBytes": 2048,
        "cpuPercent": 18.5,
        "updatedAt": 1742097600000
      }
      ''');

      expect(snapshot.running, isTrue);
      expect(snapshot.tunnelInterface, 'XConnect');
      expect(snapshot.tunnelInterfaceUp, isTrue);
      expect(snapshot.defaultRouteThroughTunnel, isTrue);
      expect(snapshot.isTunnelReady, isTrue);
      expect(snapshot.downloadBytesPerSecond, 1234);
      expect(snapshot.uploadBytesPerSecond, 567);
      expect(snapshot.memoryBytes, 2048);
      expect(snapshot.cpuPercent, 18.5);
      expect(snapshot.updatedAt, 1742097600000);
    });

    test('requires a confirmed route teardown after the core exits', () {
      const routeStillPresent = DesktopRuntimeSnapshot(
        tunnelInterface: 'XConnect',
        defaultRouteThroughTunnel: true,
        updatedAt: 1,
      );
      const stopped = DesktopRuntimeSnapshot(updatedAt: 2);
      const queryFailed = DesktopRuntimeSnapshot(
        lastError: 'secure tunnel route query failed',
        updatedAt: 3,
      );

      expect(routeStillPresent.packetTunnelStatus.status, 'disconnecting');
      expect(routeStillPresent.packetTunnelStatus.isStopped, isFalse);
      expect(stopped.packetTunnelStatus.isStopped, isTrue);
      expect(queryFailed.packetTunnelStatus.isStopped, isFalse);
    });

    test('returns fallback snapshot for invalid payload', () {
      final snapshot = DesktopRuntimeSnapshot.fromJsonString(
        'not-a-json-payload',
      );

      expect(snapshot.running, isFalse);
      expect(snapshot.isTunnelReady, isFalse);
      expect(snapshot.downloadBytesPerSecond, isNull);
      expect(snapshot.uploadBytesPerSecond, isNull);
      expect(snapshot.memoryBytes, isNull);
      expect(snapshot.cpuPercent, isNull);
      expect(snapshot.updatedAt, isNull);
      expect(snapshot.packetTunnelStatus.isStopped, isFalse);
    });
  });
}
