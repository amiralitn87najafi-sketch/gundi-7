import 'dart:async';

/// One message channel between two phones (a WebSocket, a Nearby endpoint…).
/// Messages are JSON-compatible maps; the transport handles framing.
abstract class PeerConnection {
  String get id;

  /// Single-subscription stream; completes when the connection is closed.
  Stream<Map<String, dynamic>> get messages;
  bool get isClosed;
  void send(Map<String, dynamic> message);
  Future<void> close();
}

/// What a host announces to nearby phones (never the join code).
class HostAdvert {
  const HostAdvert({
    required this.roomId,
    required this.hostName,
    required this.title,
    required this.gameType,
  });
  final String roomId;
  final String hostName;
  final String title;
  final String gameType;
}

class DiscoveredHost {
  const DiscoveredHost({
    required this.id,
    required this.name,
    required this.title,
    required this.gameType,
    required this.method,
    this.address,
    this.port,
  });

  /// Transport-level id (Nearby endpoint id, or "ip:port" on LAN).
  final String id;
  final String name;
  final String title;
  final String gameType;

  /// 'lan' | 'nearby'
  final String method;
  final String? address;
  final int? port;
}

abstract class HostTransport {
  Stream<PeerConnection> get incoming;

  /// Addresses players can type to join manually (LAN only).
  List<String> get addresses => const [];
  Future<void> start(HostAdvert advert);
  Future<void> stop();
}

abstract class ClientTransport {
  /// Emits the current list of hosts every time it changes.
  Stream<List<DiscoveredHost>> discover();
  Future<PeerConnection> connect(DiscoveredHost host);
  Future<void> stopDiscovery();
}
