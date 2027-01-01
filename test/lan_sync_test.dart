import 'dart:convert';
import 'dart:io';

import 'package:bpmine/core/config_store.dart';
import 'package:bpmine/core/db/app_database.dart';
import 'package:bpmine/data/innertube/innertube_client.dart';
import 'package:bpmine/data/sync/lan_sync_service.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('LanSyncService.parseDiscoveryPacket parses valid peers and ignores self', () {
    final packet = utf8.encode(jsonEncode({
      'magic': 'bpmine_lan_v1',
      'type': 'announce',
      'id': 'peer_b',
      'name': 'Pixel 8',
      'platform': 'android',
      'httpPort': 54321,
      'songs': 42,
      'playlists': 3,
      'artists': 5,
      'nowPlaying': 'Nightfall — Kavinsky',
    }));

    final peer = LanSyncService.parseDiscoveryPacket(packet, '192.168.1.25', 'peer_a');
    expect(peer, isNotNull);
    expect(peer!.id, 'peer_b');
    expect(peer.name, 'Pixel 8');
    expect(peer.host, '192.168.1.25');
    expect(peer.httpPort, 54321);
    expect(peer.songsCount, 42);

    // Ignores self
    expect(LanSyncService.parseDiscoveryPacket(packet, '192.168.1.25', 'peer_b'), isNull);
    // Ignores invalid
    expect(LanSyncService.parseDiscoveryPacket(utf8.encode('{}'), '192.168.1.25', 'peer_a'), isNull);
  });

  test('LanSyncService performs PIN-authenticated two-way library sync over loopback', () async {
    final dirA = await Directory.systemTemp.createTemp('bpmine_sync_a_');
    final dirB = await Directory.systemTemp.createTemp('bpmine_sync_b_');
    final dbA = AppDatabase(NativeDatabase.memory());
    final dbB = AppDatabase(NativeDatabase.memory());
    final cfgA = ConfigStore(
      dirA.path,
      const AppConfig(deviceId: 'node_a', deviceName: 'PC', syncPin: '1111'),
    );
    final cfgB = ConfigStore(
      dirB.path,
      const AppConfig(deviceId: 'node_b', deviceName: 'Phone', syncPin: '2222'),
    );
    final svcA = LanSyncService(db: dbA, configStore: cfgA, enableUdp: false);
    final svcB = LanSyncService(db: dbB, configStore: cfgB, enableUdp: false);

    try {
      await svcA.start();
      await svcB.start();

      // Seed Node A and Node B with distinct data
      final plA = await dbA.createPlaylist('Desktop Mix');
      await dbA.addTracksToPlaylist(plA, const [
        TrackItem(id: 'song_a', title: 'Track A', artists: 'Artist A'),
      ]);
      await dbA.toggleLiked('song_a');

      final plB = await dbB.createPlaylist('Mobile Mix');
      await dbB.addTracksToPlaylist(plB, const [
        TrackItem(id: 'song_b', title: 'Track B', artists: 'Artist B'),
      ]);
      await dbB.toggleArtistSubscription(name: 'Kavinsky', browseId: 'UC_kav');

      final peerB = await svcA.probePeer('127.0.0.1', svcB.httpPort);
      expect(peerB.id, 'node_b');
      expect(peerB.songsCount, 1);

      // Wrong PIN rejected
      expect(
        () => svcA.syncWithPeer(peerB, pin: '9999'),
        throwsA(isA<LanSyncAuthException>()),
      );

      // Valid PIN performs bidirectional merge
      final res = await svcA.syncWithPeer(peerB, pin: '2222');
      expect(res.pulledSongs, 1);
      expect(res.pushedSongs, 2);

      expect((await dbA.watchAllSongs().first).length, 2);
      expect((await dbB.watchAllSongs().first).length, 2);
      expect((await dbA.watchSubscribedArtists().first).first.id, 'UC_kav');
      expect((await dbB.watchFavorites().first).first.id, 'song_a');
      expect((await dbA.watchPlaylists().first).length, 2);
      expect((await dbB.watchPlaylists().first).length, 2);
    } finally {
      await svcA.stop();
      await svcB.stop();
      await dbA.close();
      await dbB.close();
      try {
        await dirA.delete(recursive: true);
        await dirB.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('LanSyncService.rankLocalIps prioritizes physical LAN over virtual and VPN adapters', () {
    final ranked = LanSyncService.rankLocalIps(const [
      (name: 'Ethernet 6', ip: '192.168.56.1'),
      (name: 'vEthernet (Default Switch)', ip: '172.18.80.1'),
      (name: 'Radmin VPN', ip: '26.6.24.196'),
      (name: 'VMware Network Adapter VMnet8', ip: '192.168.64.1'),
      (name: 'VMware Network Adapter VMnet1', ip: '192.168.153.1'),
      (name: 'test', ip: '10.8.1.2'),
      (name: 'Ethernet 4', ip: '192.168.0.110'),
    ]);

    expect(ranked.first, '192.168.0.110');
  });

  test('POST /announce registers remote peer and lossless merge preserves likes', () async {
    final dirA = await Directory.systemTemp.createTemp('bpmine_ann_a_');
    final dirB = await Directory.systemTemp.createTemp('bpmine_ann_b_');
    final dbA = AppDatabase(NativeDatabase.memory());
    final dbB = AppDatabase(NativeDatabase.memory());
    final cfgA = ConfigStore(
      dirA.path,
      const AppConfig(deviceId: 'ann_a', deviceName: 'PC', syncPin: '1111'),
    );
    final cfgB = ConfigStore(
      dirB.path,
      const AppConfig(deviceId: 'ann_b', deviceName: 'Phone', syncPin: '2222'),
    );
    final svcA = LanSyncService(db: dbA, configStore: cfgA, enableUdp: false);
    final svcB = LanSyncService(db: dbB, configStore: cfgB, enableUdp: false);

    try {
      await svcA.start();
      await svcB.start();

      // Same song on both devices, liked only on A
      final plA = await dbA.createPlaylist('Shared');
      await dbA.addTracksToPlaylist(plA, const [
        TrackItem(id: 'shared_1', title: 'Shared Song', artists: 'Artist'),
      ]);
      await dbA.toggleLiked('shared_1');

      final plB = await dbB.createPlaylist('Shared');
      await dbB.addTracksToPlaylist(plB, const [
        TrackItem(id: 'shared_1', title: 'Shared Song', artists: 'Artist'),
      ]);

      // Sync A <- -> B: like on A must NOT be erased by unliked copy on B
      final peerB = await svcA.probePeer('127.0.0.1', svcB.httpPort);
      await svcA.syncWithPeer(peerB, pin: '2222');

      expect((await dbA.watchFavorites().first).map((s) => s.id), contains('shared_1'));
      expect((await dbB.watchFavorites().first).map((s) => s.id), contains('shared_1'));
    } finally {
      await svcA.stop();
      await svcB.stop();
      await dbA.close();
      await dbB.close();
      try {
        await dirA.delete(recursive: true);
        await dirB.delete(recursive: true);
      } catch (_) {}
    }
  });
}
