import 'package:flutter/foundation.dart';
import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';

enum LinkState { connecting, connected, reconnecting, offline, closed, denied }

/// A live connection to a room, whatever carries it: internet (Firebase),
/// local Wi-Fi / hotspot (LAN) or Bluetooth + Wi-Fi Direct (Nearby).
/// The scoring session and the lobby only talk to this interface.
abstract class RoomLinkBase extends ChangeNotifier {
  /// 'internet' | 'lan' | 'nearby'
  String get kind;
  String get roomId;
  String get uid;

  RoomMeta? get meta;
  List<RoomMember> get members;

  /// All known events in total order, `seq` = 1..n. A NEW list instance is
  /// published whenever the content changes (the session relies on identity).
  List<ScoreEvent> get events;
  LinkState get state;
  String? get lastError;

  /// Events the room refused (no permission / match already finished).
  Set<String> get rejectedIds;
  int get pendingCount;
  bool get hasSnapshot;

  /// Extra addresses a player can type to join (LAN rooms only).
  List<String> get addressHints => const [];

  bool get isHost => meta?.hostUid == uid;
  bool get isLive => state == LinkState.connected;

  RoomMember? get me {
    for (final m in members) {
      if (m.uid == uid) return m;
    }
    return null;
  }

  int? get mySide => me?.side;

  bool isOnline(String memberUid);

  void pushEvent(ScoreEvent e);
  Future<void> setSide(String memberUid, int? side);
  Future<void> startMatch(List<RoomSideSnapshot> sides);
  Future<void> markFinished();
  Future<void> closeRoom();
  Future<void> leave();
}
