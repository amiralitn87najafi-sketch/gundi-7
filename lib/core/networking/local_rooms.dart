import 'dart:async';

import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/networking/lan_transport.dart';
import 'package:gundiness/core/networking/nearby_transport.dart';
import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:gundiness/core/networking/peer.dart';
import 'package:gundiness/core/synchronization/local_client_link.dart';
import 'package:gundiness/core/synchronization/local_host_link.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';
import 'package:gundiness/core/utilities/name_rules.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

enum LocalMethod { lan, nearby }

const int kLocalCodeLength = 6;

/// 'lan' | 'nearby' | 'internet' (decided by the room id prefix).
String roomKind(String roomId) {
  if (roomId.startsWith('lan:')) return 'lan';
  if (roomId.startsWith('nb:')) return 'nearby';
  return 'internet';
}

/// A stable id for this phone in local rooms (no account needed).
String localUid(SharedPreferences prefs) {
  final old = prefs.getString('local_uid');
  if (old != null && old.isNotEmpty) return old;
  final id = const Uuid().v4();
  prefs.setString('local_uid', id);
  return id;
}

/// Live local-room links. A room has to outlive the screen that created it
/// (the host's phone IS the server), so links are kept here.
class LocalRoomRegistry {
  final Map<String, RoomLinkBase> _links = {};

  RoomLinkBase? get(String roomId) => _links[roomId];
  bool get isEmpty => _links.isEmpty;

  void put(RoomLinkBase link) {
    _links[link.roomId] = link;
    void watch() {
      if (link.state == LinkState.closed || link.state == LinkState.denied) {
        link.removeListener(watch);
        _links.remove(link.roomId);
        // let the screens show the message first
        Timer(const Duration(seconds: 3), link.dispose);
      }
    }

    link.addListener(watch);
  }

  void closeAll() {
    for (final l in List.of(_links.values)) {
      if (l.isHost) {
        l.closeRoom();
      } else {
        l.dispose();
      }
    }
    _links.clear();
  }
}

Future<LocalHostLink> createLocalHost({
  required LocalRoomRegistry registry,
  required String uid,
  required LocalMethod method,
  required String name,
  required String animal,
  required String gameType,
  required Map<String, dynamic> rules,
  required int sideCount,
  required String title,
}) async {
  final roomId =
      '${method == LocalMethod.lan ? 'lan' : 'nb'}:${const Uuid().v4()}';
  final code = generateRoomCode(length: kLocalCodeLength);
  final meta = RoomMeta(
    hostUid: uid,
    roomId: roomId,
    gameType: gameType,
    status: 'lobby',
    expiresAt: DateTime.now()
        .add(const Duration(hours: 24))
        .millisecondsSinceEpoch,
    config: rules,
    sideCount: sideCount,
    title: title,
    code: code,
    sides: const [],
  );
  final link = LocalHostLink(
    kind: method.name,
    roomId: roomId,
    uid: uid,
    transport: method == LocalMethod.lan
        ? LanHostTransport()
        : NearbyHostTransport(),
    advert: HostAdvert(
      roomId: roomId,
      hostName: composeDisplayName(name, animal),
      title: title,
      gameType: gameType,
    ),
    meta: meta,
    self: RoomMember(uid: uid, name: name, animal: animal, beat: 0, side: 0),
  );
  try {
    await link.start();
  } catch (e) {
    link.dispose();
    if (e is RoomException) rethrow;
    throw RoomException('ساخت اتاق محلی ممکن نشد ($e).');
  }
  registry.put(link);
  return link;
}

/// Joins a room found by discovery (or typed address). [transport] is the
/// same object that did the discovery, so it can be stopped on leaving.
Future<LocalClientLink> joinLocalRoom({
  required LocalRoomRegistry registry,
  required String uid,
  required ClientTransport transport,
  required LocalMethod method,
  required DiscoveredHost host,
  required String code,
  required String name,
  required String animal,
}) async {
  final link = LocalClientLink(
    kind: method.name,
    uid: uid,
    name: name,
    animal: animal,
    code: code,
    connector: () => transport.connect(host),
    onDispose: () => transport.stopDiscovery(),
  )..start();
  try {
    await link.firstReady.timeout(const Duration(seconds: 20));
  } on TimeoutException {
    link.dispose();
    throw RoomException(
      'اتصال به میزبان برقرار نشد. نزدیک‌تر شوید یا هر دو به یک Wi-Fi وصل باشید.',
    );
  } on RoomException {
    link.dispose();
    rethrow;
  }
  registry.put(link);
  return link;
}

/// Rebuilds a host room from the saved copy of the match (app was closed).
/// Players reconnect by themselves with the same code. Returns null if the
/// saved copy has no room information.
Future<LocalHostLink?> resumeLocalHost({
  required LocalRoomRegistry registry,
  required String uid,
  required String roomId,
  required String name,
  required String animal,
  required String gameType,
  required Map<String, dynamic> config,
  required bool finished,
  required List<ScoreEvent> events,
}) async {
  final code = config['__code'];
  if (code is! String || code.isEmpty) return null;
  final sides = decodeSides(config['__sides'] as String?);
  final members = <RoomMember>[];
  var mySide = 0;
  for (var i = 0; i < sides.length; i++) {
    for (final m in sides[i].members) {
      if (m.uid == uid) {
        mySide = i;
      } else {
        members.add(
          RoomMember(
            uid: m.uid,
            name: m.name,
            animal: m.animal,
            beat: 0,
            side: i,
            online: false,
          ),
        );
      }
    }
  }
  final rules = Map<String, dynamic>.of(config)
    ..removeWhere((k, _) => k.startsWith('__'));
  final method = roomKind(roomId) == 'nearby'
      ? LocalMethod.nearby
      : LocalMethod.lan;
  final link = LocalHostLink(
    kind: method.name,
    roomId: roomId,
    uid: uid,
    transport: method == LocalMethod.lan
        ? LanHostTransport()
        : NearbyHostTransport(),
    advert: HostAdvert(
      roomId: roomId,
      hostName: composeDisplayName(name, animal),
      title: '',
      gameType: gameType,
    ),
    meta: RoomMeta(
      hostUid: uid,
      roomId: roomId,
      gameType: gameType,
      status: finished ? 'finished' : 'playing',
      expiresAt: DateTime.now()
          .add(const Duration(hours: 24))
          .millisecondsSinceEpoch,
      config: rules,
      sideCount: sides.isEmpty ? 2 : sides.length,
      title: '',
      code: code,
      sides: sides,
    ),
    self: RoomMember(
      uid: uid,
      name: name,
      animal: animal,
      beat: 0,
      side: mySide,
    ),
    initialEvents: events,
    knownMembers: members,
  );
  await link.start();
  registry.put(link);
  return link;
}
