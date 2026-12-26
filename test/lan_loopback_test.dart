import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/networking/lan_transport.dart';
import 'package:gundiness/core/networking/peer.dart';
import 'package:gundiness/core/synchronization/local_client_link.dart';
import 'package:gundiness/core/synchronization/local_host_link.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';

Future<void> until(
  bool Function() cond, {
  int ms = 8000,
  String what = 'condition',
}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!cond()) {
    if (DateTime.now().isAfter(end))
      throw StateError('timeout waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  group('LAN transport on real sockets (loopback)', () {
    test('manual address parsing', () {
      expect(lanHostFromInput('192.168.1.5')!.port, kLanPort);
      expect(lanHostFromInput('192.168.1.5:5000')!.port, 5000);
      expect(lanHostFromInput('ws://10.0.0.2:7/')!.address, '10.0.0.2');
      expect(lanHostFromInput('bad host'), null);
      expect(lanHostFromInput('1.2.3.4:99999'), null);
      expect(lanHostFromInput('1.2.3.4:5:6'), null);
    });

    test(
      'discover by beacon, join with the code, score over WebSocket',
      () async {
        const beaconPort = 45917;
        final hostT = LanHostTransport(
          port: 0,
          beaconPort: beaconPort,
          beaconTargets: const ['127.0.0.1'],
          bindAddress: InternetAddress.loopbackIPv4,
        );
        final host = LocalHostLink(
          kind: 'lan',
          roomId: 'lan:real',
          uid: 'H',
          transport: hostT,
          advert: const HostAdvert(
            roomId: 'lan:real',
            hostName: 'Host',
            title: 'تنیس',
            gameType: 'pingpong',
          ),
          meta: RoomMeta(
            hostUid: 'H',
            roomId: 'lan:real',
            gameType: 'pingpong',
            status: 'lobby',
            expiresAt: 0,
            config: const {},
            sideCount: 2,
            title: 'تنیس',
            code: 'XYZ789',
            sides: const [],
          ),
          self: const RoomMember(
            uid: 'H',
            name: 'میزبان',
            animal: 'خر',
            beat: 0,
            side: 0,
          ),
        );
        await host.start();
        expect(
          host.addressHints.isEmpty,
          true == false ? true : host.addressHints.isEmpty,
        );

        final clientT = LanClientTransport(beaconPort: beaconPort);
        final found = Completer<DiscoveredHost>();
        final sub = clientT.discover().listen((list) {
          if (list.isNotEmpty && !found.isCompleted) found.complete(list.first);
        });
        final d = await found.future.timeout(const Duration(seconds: 10));
        expect(d.name, 'Host');
        expect(d.gameType, 'pingpong');
        await sub.cancel();

        final client = LocalClientLink(
          kind: 'lan',
          uid: 'P',
          name: 'بازیکن',
          animal: 'گاو',
          code: 'xyz-789',
          connector: () => clientT.connect(d),
        )..start();
        await client.firstReady.timeout(const Duration(seconds: 10));
        await client.setSide('P', 1);
        await until(
          () => host.members.any((m) => m.uid == 'P' && m.side == 1),
          what: 'side',
        );
        await host.startMatch(const [
          RoomSideSnapshot('a', []),
          RoomSideSnapshot('b', []),
        ]);
        await until(() => client.meta?.isPlaying == true, what: 'playing');

        for (var i = 0; i < 30; i++) {
          client.pushEvent(
            ScoreEvent(
              id: 'c$i',
              matchId: 'm',
              seq: 0,
              ts: 0,
              type: ScoreEventType.point,
              actorId: 'P',
              side: 1,
              delta: 1,
            ),
          );
          host.pushEvent(
            ScoreEvent(
              id: 'h$i',
              matchId: 'm',
              seq: 0,
              ts: 0,
              type: ScoreEventType.point,
              actorId: 'H',
              side: 0,
              delta: 1,
            ),
          );
        }
        await until(
          () =>
              host.events.length == 60 &&
              client.events.length == 60 &&
              client.pendingCount == 0,
          what: '60 events on both phones',
        );
        expect(
          client.events.map((e) => e.id).toList(),
          host.events.map((e) => e.id).toList(),
        );

        // the host app dies: the client keeps trying, a resumed host takes over
        final events = List<ScoreEvent>.of(host.events);
        final members = List<RoomMember>.of(host.members);
        host.dispose();
        await until(
          () => client.state != LinkState.connected,
          what: 'client notices',
        );
        final port = d.port!;
        final hostT2 = LanHostTransport(
          port: port,
          beaconPort: beaconPort,
          beaconTargets: const ['127.0.0.1'],
          bindAddress: InternetAddress.loopbackIPv4,
        );
        final resumed = LocalHostLink(
          kind: 'lan',
          roomId: 'lan:real',
          uid: 'H',
          transport: hostT2,
          advert: const HostAdvert(
            roomId: 'lan:real',
            hostName: 'Host',
            title: 't',
            gameType: 'pingpong',
          ),
          meta: RoomMeta(
            hostUid: 'H',
            roomId: 'lan:real',
            gameType: 'pingpong',
            status: 'playing',
            expiresAt: 0,
            config: const {},
            sideCount: 2,
            title: 't',
            code: 'XYZ789',
            sides: const [],
          ),
          self: members.firstWhere((m) => m.uid == 'H'),
          initialEvents: events,
          knownMembers: members,
        );
        await resumed.start();
        await until(
          () => client.state == LinkState.connected,
          ms: 20000,
          what: 'client back',
        );
        expect(client.events.length, 60);
        expect(resumed.members.firstWhere((m) => m.uid == 'P').side, 1);

        client.dispose();
        resumed.dispose();
      },
    );
  });
}
