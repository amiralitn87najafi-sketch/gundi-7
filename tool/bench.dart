// Micro-benchmarks of the pure-Dart core. Run with:  dart run tool/bench.dart
import 'dart:async';

import 'package:gundiness/core/engine/pingpong.dart';
import 'package:gundiness/core/engine/rounds.dart';
import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/networking/memory_transport.dart';
import 'package:gundiness/core/networking/peer.dart';
import 'package:gundiness/core/synchronization/local_client_link.dart';
import 'package:gundiness/core/synchronization/local_host_link.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';

List<ScoreEvent> points(int n) => [
      for (var i = 0; i < n; i++)
        ScoreEvent(
            id: 'e$i',
            matchId: 'm',
            seq: i + 1,
            ts: i,
            type: ScoreEventType.point,
            actorId: 'u',
            side: i % 2,
            delta: 1),
    ];

double ms(Stopwatch s) => s.elapsedMicroseconds / 1000;

Future<void> main() async {
  const cfg = PingPongConfig(bestOf: 99, pointsPerSet: 100000, winByTwo: false);
  for (final n in [200, 1000, 5000]) {
    final ev = points(n);
    final sw = Stopwatch()..start();
    const reps = 200;
    for (var i = 0; i < reps; i++) {
      PingPongEngine.replay(cfg, ev);
    }
    sw.stop();
    final a = Stopwatch()..start();
    for (var i = 0; i < reps; i++) {
      EventLog.activeActions(ev);
    }
    a.stop();
    print('ping-pong replay of $n events: ${(ms(sw) / reps).toStringAsFixed(3)} ms | '
        'activeActions: ${(ms(a) / reps).toStringAsFixed(3)} ms');
  }
  final rounds = [
    for (var i = 0; i < 1000; i++)
      ScoreEvent(
          id: 'r$i',
          matchId: 'm',
          seq: i + 1,
          ts: i,
          type: ScoreEventType.round,
          payload: {
            'deltas': [1, 0],
            'label': ''
          })
  ];
  const rc = RoundsConfig(target: 1000000);
  final r = Stopwatch()..start();
  for (var i = 0; i < 100; i++) {
    RoundsEngine.replay(rc, rounds);
  }
  r.stop();
  print('rounds replay of 1000 events: ${(ms(r) / 100).toStringAsFixed(3)} ms');

  // local room: 4 phones x 1000 events
  final net = MemoryNetwork();
  final host = LocalHostLink(
    kind: 'lan',
    roomId: 'lan:b',
    uid: 'H',
    transport: net.hostTransport(),
    advert: const HostAdvert(roomId: 'lan:b', hostName: 'h', title: 't', gameType: 'pingpong'),
    meta: RoomMeta(
        hostUid: 'H',
        roomId: 'lan:b',
        gameType: 'pingpong',
        status: 'lobby',
        expiresAt: 0,
        config: const {},
        sideCount: 2,
        title: 't',
        code: 'ABC234',
        sides: const []),
    self: const RoomMember(uid: 'H', name: 'h', animal: 'خر', beat: 0, side: 0),
  );
  await host.start();
  final clients = <LocalClientLink>[];
  for (final (i, u) in ['A', 'B', 'C'].indexed) {
    final c = LocalClientLink(
      kind: 'lan',
      uid: u,
      name: u,
      animal: 'گاو',
      code: 'ABC234',
      connector: () => net.clientTransport().connect(
          const DiscoveredHost(id: 'm', name: 'h', title: '', gameType: '', method: 'lan')),
    )..start();
    await c.firstReady;
    await c.setSide(u, i % 2);
    clients.add(c);
  }
  await Future<void>.delayed(const Duration(milliseconds: 50));
  await host.startMatch(const []);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  const per = 1000;
  var k = 0;
  final sw = Stopwatch()..start();
  void burst(dynamic l, int side) {
    for (var i = 0; i < per; i++) {
      l.pushEvent(ScoreEvent(
          id: 'x${k++}', matchId: 'm', seq: 0, ts: 0, type: ScoreEventType.point, actorId: l.uid as String, side: side, delta: 1));
    }
  }

  burst(host, 0);
  for (final (i, c) in clients.indexed) {
    burst(c, i % 2);
  }
  while (host.events.length < per * 4 || clients.any((c) => c.events.length < per * 4)) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    if (sw.elapsed.inSeconds > 60) throw 'too slow';
  }
  sw.stop();
  print('local room: ${per * 4} events from 4 phones delivered to all 4 in '
      '${ms(sw).toStringAsFixed(0)} ms (${(per * 4 / (ms(sw) / 1000)).toStringAsFixed(0)} events/s)');
  for (final c in clients) {
    c.dispose();
  }
  host.dispose();
}
