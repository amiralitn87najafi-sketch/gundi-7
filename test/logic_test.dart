import 'package:flutter_test/flutter_test.dart';
import 'package:gundiness/core/engine/pingpong.dart';
import 'package:gundiness/core/engine/rounds.dart';
import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/rtdb_tree.dart';
import 'package:gundiness/core/utilities/name_rules.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/shared/models/models.dart';

int _seq = 0;

ScoreEvent pt(int side, [int delta = 1]) {
  _seq++;
  return ScoreEvent(
    id: 'e$_seq',
    matchId: 'm',
    seq: _seq,
    ts: _seq,
    type: ScoreEventType.point,
    side: side,
    delta: delta,
  );
}

ScoreEvent undoOf(ScoreEvent t) {
  _seq++;
  return ScoreEvent(
    id: 'e$_seq',
    matchId: 'm',
    seq: _seq,
    ts: _seq,
    type: ScoreEventType.undo,
    targetEventId: t.id,
  );
}

List<ScoreEvent> pts(int side, int n) => [for (var i = 0; i < n; i++) pt(side)];

void main() {
  const cfg = PingPongConfig(bestOf: 3, pointsPerSet: 11, winByTwo: true);

  group('PingPongEngine', () {
    test('set ends at 11 with a 2-point lead', () {
      _seq = 0;
      final ev = [...pts(0, 10), ...pts(1, 9), pt(0)];
      final s = PingPongEngine.replay(cfg, ev);
      expect(s.finishedSets, [
        [11, 9],
      ]);
      expect(s.setsWon, [1, 0]);
      expect(s.current, [0, 0]);
      expect(s.finished, false);
    });

    test('deuce needs a 2-point lead', () {
      _seq = 0;
      final ev = [...pts(0, 10), ...pts(1, 10), pt(0)];
      var s = PingPongEngine.replay(cfg, ev);
      expect(s.finishedSets.length, 0);
      expect(s.current, [11, 10]);
      s = PingPongEngine.replay(cfg, [...ev, pt(1), pt(0), pt(0)]);
      expect(s.finishedSets, [
        [13, 11],
      ]);
    });

    test('best of 3: winner after two sets, later events ignored', () {
      _seq = 0;
      final ev = [...pts(0, 11), ...pts(0, 11), pt(1)];
      final s = PingPongEngine.replay(cfg, ev);
      expect(s.finished, true);
      expect(s.winner, 0);
      expect(s.current, [0, 0]);
      expect(s.setsWon, [2, 0]);
    });

    test('undo reopens a finished match (event is kept, not deleted)', () {
      _seq = 0;
      final ev = [...pts(0, 11), ...pts(0, 11)];
      final withUndo = [...ev, undoOf(ev.last)];
      final s = PingPongEngine.replay(cfg, withUndo);
      expect(s.finished, false);
      expect(s.current, [10, 0]);
      expect(s.setsWon, [1, 0]);
      expect(withUndo.length, 23);
      expect(PingPongEngine.activePoints(withUndo).length, 21);
    });

    test('minus correction and clamping at zero', () {
      _seq = 0;
      var s = PingPongEngine.replay(cfg, [...pts(0, 3), pt(0, -1)]);
      expect(s.current, [2, 0]);
      s = PingPongEngine.replay(cfg, [pt(1, -1)]);
      expect(s.current, [0, 0]);
    });

    test('no win-by-two: first to target ends the set', () {
      _seq = 0;
      const c = PingPongConfig(bestOf: 1, pointsPerSet: 11, winByTwo: false);
      final s = PingPongEngine.replay(c, [...pts(0, 10), ...pts(1, 10), pt(1)]);
      expect(s.finished, true);
      expect(s.winner, 1);
    });
  });

  group('Persian utilities', () {
    test('Jalali conversion', () {
      expect(gregorianToJalali(2026, 3, 21), [1405, 1, 1]);
      expect(gregorianToJalali(2024, 3, 20), [1403, 1, 1]);
      expect(gregorianToJalali(2026, 12, 15), [1405, 9, 24]);
    });
    test('Persian digits', () {
      expect(faDigits('12:30'), '۱۲:۳۰');
    });
  });

  group('Display names', () {
    test('compose with and without name', () {
      expect(composeDisplayName('', 'خر'), '$kKoreWord خر');
      expect(composeDisplayName('علی', 'گاو'), 'علی $kKoreWord گاو');
      expect(composeDisplayName('علی', null), 'علی $kKoreWord خر');
    });
    test('emoji are kept, control and bidi characters removed', () {
      expect(sanitizeName('علی 😂'), 'علی 😂');
      expect(sanitizeName('a\u0000b\u202Ec\n d'), 'abc d');
    });
    test('length is limited by characters', () {
      expect(sanitizeName('x' * 50).length, 20);
    });
    test('20 animals, unique', () {
      expect(kAnimals.length, 20);
      expect(kAnimals.map((a) => a.name).toSet().length, 20);
    });
    test('username and password rules', () {
      expect(validateUsername('Ali_1') == null, true);
      expect(validateUsername('a b') == null, false);
      expect(validatePassword('12345') == null, false);
      expect(validatePassword('123456') == null, true);
    });
  });
  group('Stats', () {
    MatchRecord m(
      String id,
      String status,
      int? winner,
      List<List<String?>> sides,
    ) {
      return MatchRecord(
        id: id,
        gameType: 'pingpong',
        status: status,
        config: const {},
        startedAt: 0,
        summary: const {},
        winnerSide: winner,
        sides: [
          for (var i = 0; i < sides.length; i++)
            MatchSide(
              index: i,
              name: 's$i',
              players: [
                for (final pid in sides[i])
                  MatchPlayer(playerId: pid, name: 'x', animal: 'خر'),
              ],
            ),
        ],
      );
    }

    test('wins, losses and unfinished matches', () {
      final list = [
        m('1', 'finished', 0, [
          ['me'],
          ['b'],
        ]),
        m('2', 'finished', 1, [
          ['me'],
          ['b'],
        ]),
        m('3', 'finished', 1, [
          ['a'],
          ['me', 'c'],
        ]),
        m('4', 'active', null, [
          ['me'],
          ['b'],
        ]),
        m('5', 'finished', 0, [
          ['a'],
          ['b'],
        ]),
      ];
      final s = computeStats(list, 'me');
      expect(s.played, 3);
      expect(s.wins, 2);
      expect(s.losses, 1);
      expect(s.byGame['pingpong']!.played, 3);
    });
  });

  group('RoundsEngine', () {
    ScoreEvent rd(List<int> deltas, [String label = '']) {
      _seq++;
      return ScoreEvent(
        id: 'r$_seq',
        matchId: 'm',
        seq: _seq,
        ts: _seq,
        type: ScoreEventType.round,
        payload: {'deltas': deltas, 'label': label},
      );
    }

    ScoreEvent fin() {
      _seq++;
      return ScoreEvent(
        id: 'f$_seq',
        matchId: 'm',
        seq: _seq,
        ts: _seq,
        type: ScoreEventType.finish,
      );
    }

    test('Hokm: 1/2/3 points, first to 7 wins', () {
      _seq = 0;
      final c = RoundsConfig.forGame('hokm');
      expect(c.entryStyle, 'winnerType');
      final ev = [
        rd(RoundsEngine.winnerDeltas(2, 0, 1)),
        rd(RoundsEngine.winnerDeltas(2, 0, 2)),
        rd(RoundsEngine.winnerDeltas(2, 1, 3)),
        rd(RoundsEngine.winnerDeltas(2, 0, 3)),
      ];
      var s = RoundsEngine.replay(c, ev);
      expect(s.totals, [6, 3]);
      expect(s.finished, false);
      s = RoundsEngine.replay(c, [
        ...ev,
        rd(RoundsEngine.winnerDeltas(2, 0, 1)),
      ]);
      expect(s.winner, 0);
      expect(s.totals, [7, 3]);
      expect(s.roundsPlayed, 5);
    });

    test('rounds after the end are ignored; undo reopens', () {
      _seq = 0;
      final c = RoundsConfig.forGame('backgammon');
      final a = rd([5, 0]);
      final b = rd([0, 1]);
      var s = RoundsEngine.replay(c, [a, b]);
      expect(s.winner, 0);
      expect(s.totals, [5, 0]);
      final u = undoOf(a);
      s = RoundsEngine.replay(c, [a, b, u]);
      expect(s.finished, false);
      expect(s.totals, [0, 1]);
      expect(s.rounds.length, 1);
      expect(s.log.length, 3);
    });

    test('Shelem contract: made, failed and slam', () {
      final c = RoundsConfig.forGame('shelem');
      expect(
        RoundsEngine.contractDeltas(
          c,
          bidder: 0,
          bid: 100,
          made: 120,
          slam: false,
        ),
        [120, 45],
      );
      expect(
        RoundsEngine.contractDeltas(
          c,
          bidder: 1,
          bid: 110,
          made: 95,
          slam: false,
        ),
        [70, -110],
      );
      expect(
        RoundsEngine.contractDeltas(
          c,
          bidder: 0,
          bid: 100,
          made: 0,
          slam: true,
        ),
        [330, 0],
      );
    });

    test('lowest total wins when lowerWins; tie keeps playing', () {
      _seq = 0;
      const c = RoundsConfig(sideCount: 3, target: 50, lowerWins: true);
      var s = RoundsEngine.replay(c, [
        rd([30, 10, 20]),
        rd([25, 15, 20]),
      ]);
      expect(s.winner, 1);
      s = RoundsEngine.replay(c, [
        rd([30, 15, 15]),
        rd([30, 15, 15]),
      ]);
      expect(s.finished, false);
    });

    test('fixed number of rounds', () {
      _seq = 0;
      const c = RoundsConfig(endMode: 'rounds', roundsLimit: 2);
      var s = RoundsEngine.replay(c, [
        rd([3, 1]),
        rd([1, 1]),
      ]);
      expect(s.winner, 0);
      s = RoundsEngine.replay(c, [
        rd([3, 1]),
        rd([0, 2]),
      ]);
      expect(s.finished, false);
    });

    test('manual finish needs a unique leader', () {
      _seq = 0;
      const c = RoundsConfig(endMode: 'manual');
      var s = RoundsEngine.replay(c, [
        rd([5, 2]),
      ]);
      expect(RoundsEngine.canFinishManually(c, s), true);
      s = RoundsEngine.replay(c, [
        rd([5, 2]),
        fin(),
      ]);
      expect(s.winner, 0);
      s = RoundsEngine.replay(c, [
        rd([2, 2]),
      ]);
      expect(RoundsEngine.canFinishManually(c, s), false);
    });

    test('config and event JSON round-trip', () {
      final c = RoundsConfig.forGame('chaharbarg');
      final back = RoundsConfig.fromJson(c.toJson());
      expect(back.quickAdds.length, 6);
      expect(back.target, 100);
      _seq = 0;
      final e = rd([1, 2], 'x');
      final m = ScoreEvent.fromMap({
        ...e.toMap(),
        'payload': '{"deltas":[1,2],"label":"x"}',
      });
      expect(m.payload!['label'], 'x');
      expect(m.type, ScoreEventType.round);
    });
  });

  group('parseIntFa', () {
    test('digits and signs', () {
      expect(parseIntFa('۱۲۰'), 120);
      expect(parseIntFa('-۵'), -5);
      expect(parseIntFa('\u221225'), -25);
      expect(parseIntFa(''), null);
      expect(parseIntFa('abc'), null);
    });
  });

  group('Phase 3 stats', () {
    MatchRecord m(int t, int winner, List<List<String?>> sides) => MatchRecord(
      id: 'm$t',
      gameType: 'pingpong',
      status: 'finished',
      config: const {},
      startedAt: t,
      summary: const {},
      winnerSide: winner,
      sides: [
        for (var i = 0; i < sides.length; i++)
          MatchSide(
            index: i,
            name: 's$i',
            players: [
              for (final pid in sides[i])
                MatchPlayer(playerId: pid, name: pid ?? 'ghost', animal: 'خر'),
            ],
          ),
      ],
    );

    test('streaks', () {
      final list = [
        m(1, 0, [
          ['me'],
          ['b'],
        ]),
        m(2, 0, [
          ['me'],
          ['b'],
        ]),
        m(3, 0, [
          ['me'],
          ['b'],
        ]),
        m(4, 1, [
          ['me'],
          ['b'],
        ]),
        m(5, 0, [
          ['b'],
          ['me'],
        ]),
      ];
      final s = computeStreaks(list, 'me');
      expect(s.bestWin, 3);
      expect(s.currentIsWin, false);
      expect(s.current, 2);
      final s2 = computeStreaks(list.take(3), 'me');
      expect(s2.current, 3);
      expect(s2.currentIsWin, true);
    });

    test('head to head', () {
      final list = [
        m(1, 0, [
          ['me'],
          ['b'],
        ]),
        m(2, 1, [
          ['me'],
          ['b'],
        ]),
        m(3, 0, [
          ['me'],
          ['c', null],
        ]),
      ];
      final h = computeHeadToHead(list, 'me');
      expect(h.first.opponentId, 'b');
      expect(h.first.wins, 1);
      expect(h.first.losses, 1);
      expect(h.length, 2);
    });

    test('date filter', () {
      final now = DateTime(2026, 12, 20, 12);
      final all = [
        MatchRecord(
          id: 'a',
          gameType: 'pingpong',
          status: 'finished',
          config: const {},
          startedAt: DateTime(2026, 12, 20, 9).millisecondsSinceEpoch,
          summary: const {},
          sides: const [],
        ),
        MatchRecord(
          id: 'b',
          gameType: 'pingpong',
          status: 'finished',
          config: const {},
          startedAt: DateTime(2026, 12, 10).millisecondsSinceEpoch,
          summary: const {},
          sides: const [],
        ),
      ];
      expect(filterByDays(all, 1, now: now).length, 1);
      expect(filterByDays(all, 30, now: now).length, 2);
      expect(filterByDays(all, null, now: now).length, 2);
    });
  });

  group('Phase 4 sync layer', () {
    test('SSE parser and tree: put, patch, delete', () {
      final p = SseParser();
      final tree = RtdbTree();
      void feed(String event, String data) {
        expect(p.feedLine('event: $event'), null);
        expect(p.feedLine('data: $data'), null);
        final m = p.feedLine('');
        tree.applyMessage(m!);
      }

      feed(
        'put',
        '{"path":"/","data":{"meta":{"status":"lobby"},"events":{"e1":{"type":"point","ts":5}}}}',
      );
      expect(tree.hasSnapshot, true);
      expect(tree.get('meta/status'), 'lobby');
      feed('put', '{"path":"/events/e2","data":{"type":"point","ts":7}}');
      expect((tree.mapAt('events')!).length, 2);
      feed('patch', '{"path":"/meta","data":{"status":"playing"}}');
      expect(tree.get('meta/status'), 'playing');
      feed('put', '{"path":"/events/e1","data":null}');
      expect((tree.mapAt('events')!).length, 1);
      feed('keep-alive', 'null');
      var closed = false;
      try {
        feed('cancel', 'null');
      } on RtdbStreamClosed {
        closed = true;
      }
      expect(closed, true);
      feed('put', '{"path":"/","data":null}');
      expect(tree.root, null);
    });

    test('event codec and total order by server time', () {
      const e = ScoreEvent(
        id: 'x',
        matchId: 'm',
        seq: 3,
        ts: 1,
        type: ScoreEventType.round,
        actorId: 'u1',
        side: 1,
        payload: {
          'deltas': [0, 2],
          'label': 'کوت',
        },
      );
      final remote = eventToRemote(e);
      expect(remote['actor'], 'u1');
      expect(remote['side'], 1);
      expect(remote.containsKey('delta'), false);
      final back = eventFromRemote('x', 'm', {...remote, 'ts': 100})!;
      expect(back.payload!['label'], 'کوت');
      expect(back.type, ScoreEventType.round);
      final ordered = orderRemoteEvents('m', {
        'b': {'type': 'point', 'ts': 10, 'actor': 'u', 'side': 0, 'delta': 1},
        'a': {'type': 'point', 'ts': 10, 'actor': 'u', 'side': 1, 'delta': 1},
        'c': {'type': 'point', 'ts': 5, 'actor': 'u', 'side': 0, 'delta': 1},
        'bad': {'type': 'nope', 'ts': 1},
      });
      expect(ordered.map((x) => x.id).toList(), ['c', 'a', 'b']);
      expect(ordered.map((x) => x.seq).toList(), [1, 2, 3]);
    });

    test('room codes', () {
      final c = generateRoomCode();
      expect(isValidRoomCode(c), true);
      expect(formatRoomCode('ABCD2345'), 'ABCD-2345');
      expect(normalizeRoomCode(' abcd-۲۳۴۵ '), 'ABCD2345');
      expect(isValidRoomCode('ABCD0OI1'), false);
      expect(isValidRoomCode('ABC'), false);
    });

    test('room meta, members, sides', () {
      final meta = RoomMeta.fromMap({
        'hostUid': 'h',
        'gameType': 'hokm',
        'status': 'playing',
        'expiresAt': 5,
        'config': '{"target":7}',
        'sideCount': 2,
        'title': 'حکم',
        'code': 'ABCD2345',
        'sidesJson': encodeSides([
          const RoomSideSnapshot('علی', [SideMember('u1', 'علی', 'گاو')]),
          const RoomSideSnapshot('تیم', [
            SideMember('u2', 'رضا', 'خر'),
            SideMember('u3', 'سینا', 'بز'),
          ]),
        ]),
      })!;
      expect(meta.isPlaying, true);
      expect(meta.config['target'], 7);
      expect(meta.sides.length, 2);
      expect(meta.sides[1].members.length, 2);
      final ms = parseMembers({
        'u1': {'name': 'a', 'animal': 'خر', 'beat': 2, 'side': 0},
        'u2': {'name': 'b', 'animal': 'خر', 'beat': 1},
      });
      expect(ms.length, 2);
      expect(ms.first.side, 0);
      expect(ms.last.side, null);
    });

    test('presence uses the observer clock', () {
      final tr = PresenceTracker();
      final t0 = DateTime(2026, 1, 1, 12);
      const a = RoomMember(uid: 'a', name: '', animal: '', beat: 1);
      tr.observe([a], t0);
      expect(tr.isOnline('a', t0.add(const Duration(seconds: 30))), true);
      expect(tr.isOnline('a', t0.add(const Duration(seconds: 60))), false);
      tr.observe([
        const RoomMember(uid: 'a', name: '', animal: '', beat: 2),
      ], t0.add(const Duration(seconds: 50)));
      expect(tr.isOnline('a', t0.add(const Duration(seconds: 60))), true);
      expect(tr.isOnline('zzz', t0), false);
    });
  });
}
