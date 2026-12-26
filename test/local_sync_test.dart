import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/networking/memory_transport.dart';
import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:gundiness/core/networking/peer.dart';
import 'package:gundiness/core/synchronization/event_merge.dart';
import 'package:gundiness/core/synchronization/local_client_link.dart';
import 'package:gundiness/core/synchronization/local_host_link.dart';
import 'package:gundiness/core/synchronization/local_protocol.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';

Future<void> until(
  bool Function() cond, {
  int ms = 5000,
  String what = 'condition',
}) async {
  final end = DateTime.now().add(Duration(milliseconds: ms));
  while (!cond()) {
    if (DateTime.now().isAfter(end))
      throw StateError('timeout waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}

int _n = 0;
ScoreEvent pointEv(String actor, int side, {int delta = 1}) {
  _n++;
  return ScoreEvent(
    id: 'e$_n',
    matchId: 'm',
    seq: 0,
    ts: 0,
    type: ScoreEventType.point,
    actorId: actor,
    side: side,
    delta: delta,
  );
}

ScoreEvent otherEv(
  String actor,
  ScoreEventType t, {
  String? target,
  int? side,
}) {
  _n++;
  return ScoreEvent(
    id: 'e$_n',
    matchId: 'm',
    seq: 0,
    ts: 0,
    type: t,
    actorId: actor,
    side: side,
    targetEventId: target,
    payload: t == ScoreEventType.round
        ? {
            'deltas': [1, 0],
            'label': '',
          }
        : null,
  );
}

const _host = DiscoveredHost(
  id: 'mem',
  name: 'h',
  title: 't',
  gameType: 'pingpong',
  method: 'lan',
);

RoomMeta _meta({
  String status = 'lobby',
  int sides = 2,
  String code = 'ABC234',
}) => RoomMeta(
  hostUid: 'H',
  roomId: 'lan:r1',
  gameType: 'pingpong',
  status: status,
  expiresAt: 0,
  config: const {},
  sideCount: sides,
  title: 't',
  code: code,
  sides: const [],
);

LocalHostLink makeHost(
  MemoryNetwork net, {
  List<ScoreEvent> events = const [],
  List<RoomMember> known = const [],
  String status = 'lobby',
}) => LocalHostLink(
  kind: 'lan',
  roomId: 'lan:r1',
  uid: 'H',
  transport: net.hostTransport(),
  advert: const HostAdvert(
    roomId: 'lan:r1',
    hostName: 'h',
    title: 't',
    gameType: 'pingpong',
  ),
  meta: _meta(status: status),
  self: const RoomMember(
    uid: 'H',
    name: 'host',
    animal: 'خر',
    beat: 0,
    side: 0,
  ),
  initialEvents: events,
  knownMembers: known,
);

LocalClientLink makeClient(
  MemoryNetwork net,
  String uid, {
  String code = 'abc-234',
}) => LocalClientLink(
  kind: 'lan',
  uid: uid,
  name: uid,
  animal: 'گاو',
  code: code,
  connector: () => net.clientTransport().connect(_host),
  initialBackoff: const Duration(milliseconds: 20),
  maxBackoff: const Duration(milliseconds: 80),
);

class Room {
  Room(this.net, this.host, this.clients);
  final MemoryNetwork net;
  final LocalHostLink host;
  final Map<String, LocalClientLink> clients;
  LocalClientLink c(String uid) => clients[uid]!;

  static Future<Room> create(List<String> uids) async {
    final net = MemoryNetwork();
    final host = makeHost(net);
    await host.start();
    final clients = <String, LocalClientLink>{};
    for (final u in uids) {
      final c = makeClient(net, u)..start();
      await c.firstReady;
      clients[u] = c;
    }
    return Room(net, host, clients);
  }

  Future<void> setSide(String uid, int side) async {
    await c(uid).setSide(uid, side);
    await until(
      () => host.members.any((m) => m.uid == uid && m.side == side),
      what: 'side of $uid',
    );
  }

  Future<void> start() async {
    await host.startMatch(const [
      RoomSideSnapshot('a', []),
      RoomSideSnapshot('b', []),
    ]);
    await until(
      () => clients.values.every((c) => c.meta?.isPlaying == true),
      what: 'status playing',
    );
  }

  void dispose() {
    for (final c in clients.values) {
      c.dispose();
    }
    host.dispose();
  }
}

void main() {
  group('authorizeEvent', () {
    ScoreEvent e(ScoreEventType t, {String actor = 'u', int? side}) =>
        otherEv(actor, t, side: side);
    String? ok({
      bool host = false,
      int? mySide = 0,
      bool playing = true,
      required ScoreEvent ev,
      String? target,
    }) => authorizeEvent(
      isHost: host,
      uid: 'u',
      memberSide: mySide,
      playing: playing,
      e: ev,
      targetActor: target,
    );

    test('rules', () {
      expect(ok(ev: e(ScoreEventType.point, side: 0)), null);
      expect(ok(ev: e(ScoreEventType.point, side: 1)), 'forbidden');
      expect(
        ok(ev: e(ScoreEventType.point, side: 0), mySide: null),
        'forbidden',
      );
      expect(
        ok(ev: e(ScoreEventType.point, side: 0), playing: false),
        'closed',
      );
      expect(ok(ev: e(ScoreEventType.point, side: 0, actor: 'x')), 'actor');
      expect(ok(ev: e(ScoreEventType.round)), 'forbidden');
      expect(ok(ev: e(ScoreEventType.round, side: 0)), null);
      expect(ok(ev: e(ScoreEventType.finish)), 'forbidden');
      expect(ok(ev: e(ScoreEventType.finish), host: true), null);
      expect(ok(ev: e(ScoreEventType.undo), target: 'u'), null);
      expect(ok(ev: e(ScoreEventType.undo), target: 'z'), 'forbidden');
      expect(ok(ev: e(ScoreEventType.undo), target: 'z', host: true), null);
    });
  });

  group('mergeEvents', () {
    ScoreEvent ev(String id, int seq) => ScoreEvent(
      id: id,
      matchId: 'm',
      seq: seq,
      ts: seq,
      type: ScoreEventType.point,
      side: 0,
      delta: 1,
    );
    test('keeps unconfirmed local events after the remote ones', () {
      final r = mergeEvents(
        local: [ev('a', 1), ev('x', 2), ev('y', 3)],
        remote: [ev('a', 1), ev('b', 2)],
        rejected: {'y'},
      );
      expect(r.events.map((e) => e.id).toList(), ['a', 'b', 'x']);
      expect(r.events.map((e) => e.seq).toList(), [1, 2, 3]);
      expect(r.localOnly.length, 1);
    });
  });

  group('local room (host + clients)', () {
    test('join, wrong code, lobby sides', () async {
      final room = await Room.create(['A', 'B']);
      expect(room.host.members.length, 3);
      expect(room.c('A').meta!.code, 'ABC234');
      expect(room.c('A').isOnline('B'), true);
      await room.setSide('A', 0);
      await room.setSide('B', 1);
      expect(room.c('B').members.firstWhere((m) => m.uid == 'A').side, 0);

      final bad = makeClient(room.net, 'Z', code: 'WRONG1')..start();
      var denied = false;
      try {
        await bad.firstReady;
      } on RoomException {
        denied = true;
      }
      expect(denied, true);
      expect(bad.state, LinkState.denied);
      expect(room.host.members.any((m) => m.uid == 'Z'), false);
      bad.dispose();
      room.dispose();
    });

    test(
      'only the right people can write (same rules as the database)',
      () async {
        final room = await Room.create(['A', 'B', 'S']);
        await room.setSide('A', 0);
        await room.setSide('B', 1);
        await room.start();
        final a = room.c('A');
        final own = pointEv('A', 0);
        final foreign = pointEv('A', 1);
        final spectator = pointEv('S', 0);
        final bOwn = pointEv('B', 1);
        a.pushEvent(own);
        a.pushEvent(foreign);
        room.c('S').pushEvent(spectator);
        room.c('B').pushEvent(bOwn);
        await until(() => room.host.events.length == 2, what: 'two accepted');
        await until(
          () => a.rejectedIds.contains(foreign.id),
          what: 'foreign rejected',
        );
        await until(
          () => room.c('S').rejectedIds.contains(spectator.id),
          what: 'spectator rejected',
        );
        expect(room.host.events.map((e) => e.id).toSet(), {own.id, bOwn.id});
        // undo: own action ok, someone else's rejected, finish is host-only
        final badUndo = otherEv('A', ScoreEventType.undo, target: bOwn.id);
        final goodUndo = otherEv('A', ScoreEventType.undo, target: own.id);
        final fin = otherEv('A', ScoreEventType.finish);
        a.pushEvent(badUndo);
        a.pushEvent(goodUndo);
        a.pushEvent(fin);
        await until(
          () => a.rejectedIds.containsAll([badUndo.id, fin.id]),
          what: 'undo/finish rejected',
        );
        await until(
          () => room.host.events.any((e) => e.id == goodUndo.id),
          what: 'own undo accepted',
        );
        // the host can do anything, including undoing a player's action
        room.host.pushEvent(otherEv('H', ScoreEventType.undo, target: bOwn.id));
        await until(
          () => room.c('B').events.length == 4,
          what: 'host undo echoed',
        );
        room.dispose();
      },
    );

    test('4 phones scoring at once: nothing lost, nothing duplicated, same order everywhere', () async {
      final room = await Room.create(['C1', 'C2', 'C3']);
      await room.setSide('C1', 0);
      await room.setSide('C2', 1);
      await room.setSide('C3', 1);
      await room.start();
      Future<void> burst(RoomLinkBase l, int side, int n) async {
        for (var i = 0; i < n; i++) {
          l.pushEvent(pointEv(l.uid, side));
          if (i % 7 == 0) await Future<void>.delayed(Duration.zero);
        }
      }

      await Future.wait([
        burst(room.host, 0, 100),
        burst(room.c('C1'), 0, 100),
        burst(room.c('C2'), 1, 100),
        burst(room.c('C3'), 1, 100),
      ]);
      await until(
        () =>
            room.host.events.length == 400 &&
            room.clients.values.every(
              (c) => c.events.length == 400 && c.pendingCount == 0,
            ),
        what: '400 events everywhere',
      );
      final ids = room.host.events.map((e) => e.id).toList();
      expect(ids.toSet().length, 400);
      expect(
        room.host.events.map((e) => e.seq).toList(),
        List<int>.generate(400, (i) => i + 1),
      );
      for (final c in room.clients.values) {
        expect(c.events.map((e) => e.id).toList(), ids);
      }
      room.dispose();
    });

    test(
      'network drop: queued events are delivered once after reconnecting',
      () async {
        final room = await Room.create(['A']);
        await room.setSide('A', 0);
        await room.start();
        final a = room.c('A');
        for (var i = 0; i < 10; i++) {
          a.pushEvent(pointEv('A', 0));
        }
        room.net.blocked = true;
        room.net.dropAll();
        await until(
          () =>
              a.state == LinkState.reconnecting || a.state == LinkState.offline,
          what: 'reconnecting',
        );
        for (var i = 0; i < 20; i++) {
          a.pushEvent(pointEv('A', 0)); // created while offline
        }
        room.host.pushEvent(pointEv('H', 0)); // host keeps scoring meanwhile
        await Future<void>.delayed(const Duration(milliseconds: 120));
        room.net.blocked = false;
        await until(
          () => a.state == LinkState.connected && a.pendingCount == 0,
          what: 'reconnected',
        );
        await until(
          () => room.host.events.length == 31 && a.events.length == 31,
          what: '31 events',
        );
        expect(room.host.events.map((e) => e.id).toSet().length, 31);
        expect(
          a.events.map((e) => e.id).toList(),
          room.host.events.map((e) => e.id).toList(),
        );
        room.dispose();
      },
    );

    test(
      'late joiner becomes a spectator and receives a long history (batched)',
      () async {
        final room = await Room.create(['A']);
        await room.setSide('A', 0);
        await room.start();
        for (var i = 0; i < 60; i++) {
          room.host.pushEvent(pointEv('H', 0));
        }
        final late = makeClient(room.net, 'L')..start();
        await late.firstReady;
        await until(() => late.events.length == 60, what: 'history');
        expect(late.mySide, null);
        final ev = pointEv('L', 0);
        late.pushEvent(ev);
        await until(
          () => late.rejectedIds.contains(ev.id),
          what: 'spectator write refused',
        );
        late.dispose();
        room.dispose();
      },
    );

    test(
      'host crash and resume: players reconnect, sides and events survive',
      () async {
        final room = await Room.create(['A']);
        await room.setSide('A', 1);
        await room.start();
        for (var i = 0; i < 5; i++) {
          room.host.pushEvent(pointEv('H', 0));
        }
        await until(
          () => room.c('A').events.length == 5,
          what: 'events at client',
        );
        final events = List<ScoreEvent>.of(room.host.events);
        final members = List<RoomMember>.of(room.host.members);
        room.host.dispose(); // crash: no "closed" message
        await until(
          () => room.c('A').state != LinkState.connected,
          what: 'client notices',
        );
        final resumed = LocalHostLink(
          kind: 'lan',
          roomId: 'lan:r1',
          uid: 'H',
          transport: room.net.hostTransport(),
          advert: const HostAdvert(
            roomId: 'lan:r1',
            hostName: 'h',
            title: 't',
            gameType: 'pingpong',
          ),
          meta: _meta(status: 'playing'),
          self: members.firstWhere((m) => m.uid == 'H'),
          initialEvents: events,
          knownMembers: members,
        );
        await resumed.start();
        await until(
          () => room.c('A').state == LinkState.connected,
          what: 'client reconnected',
        );
        expect(room.c('A').events.length, 5);
        expect(resumed.members.firstWhere((m) => m.uid == 'A').side, 1);
        final ev = pointEv('A', 1);
        room.c('A').pushEvent(ev);
        await until(
          () => resumed.events.length == 6,
          what: 'scoring after resume',
        );
        room.c('A').dispose();
        resumed.dispose();
      },
    );

    test('closing the room tells everyone', () async {
      final room = await Room.create(['A', 'B']);
      await room.host.closeRoom();
      await until(
        () => room.clients.values.every((c) => c.state == LinkState.closed),
        what: 'closed',
      );
      room.dispose();
    });

    test('a player can leave and rejoin with the same identity', () async {
      final room = await Room.create(['A']);
      await room.setSide('A', 1);
      await room.c('A').leave();
      await until(
        () => !room.host.members.any((m) => m.uid == 'A'),
        what: 'left',
      );
      final again = makeClient(room.net, 'A')..start();
      await again.firstReady;
      expect(
        room.host.members.any((m) => m.uid == 'A' && m.online == true),
        true,
      );
      again.dispose();
      room.dispose();
    });
  });
}
