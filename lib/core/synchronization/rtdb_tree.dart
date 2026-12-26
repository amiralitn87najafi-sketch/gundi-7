import 'dart:convert';

/// One Server-Sent-Events message from the Realtime Database REST stream.
class SseMessage {
  const SseMessage(this.event, this.data);
  final String event;
  final String data;
}

/// Incremental SSE line parser (feed it one line at a time, without newline).
class SseParser {
  String? _event;
  final StringBuffer _data = StringBuffer();
  bool _hasData = false;

  SseMessage? feedLine(String line) {
    if (line.isEmpty) {
      if (_event == null && !_hasData) return null;
      final m = SseMessage(_event ?? 'message', _data.toString());
      _event = null;
      _data.clear();
      _hasData = false;
      return m;
    }
    if (line.startsWith(':')) return null;
    final i = line.indexOf(':');
    final field = i < 0 ? line : line.substring(0, i);
    var value = i < 0 ? '' : line.substring(i + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'event') {
      _event = value;
    } else if (field == 'data') {
      if (_hasData) _data.write('\n');
      _data.write(value);
      _hasData = true;
    }
    return null;
  }
}

/// Thrown when the server cancels the stream (permission lost / token revoked).
class RtdbStreamClosed implements Exception {
  RtdbStreamClosed(this.reason);
  final String reason;
  @override
  String toString() => 'RtdbStreamClosed($reason)';
}

/// Local mirror of a database subtree, rebuilt from `put` / `patch` messages.
class RtdbTree {
  Object? _root;
  bool _received = false;

  /// True after the first put (the initial snapshot) arrived.
  bool get hasSnapshot => _received;
  Object? get root => _root;

  static List<String> _segs(String path) =>
      path.split('/').where((s) => s.isNotEmpty).toList();

  void applyPut(String path, Object? data) {
    final segs = _segs(path);
    _root = _set(_root, segs, 0, data);
  }

  void applyPatch(String path, Map<String, dynamic> data) {
    for (final e in data.entries) {
      applyPut('$path/${e.key}', e.value);
    }
  }

  static Object? _set(Object? node, List<String> segs, int i, Object? data) {
    if (i == segs.length) return _clean(data);
    final map = node is Map<String, dynamic>
        ? Map<String, dynamic>.of(node)
        : <String, dynamic>{};
    final child = _set(map[segs[i]], segs, i + 1, data);
    if (child == null) {
      map.remove(segs[i]);
    } else {
      map[segs[i]] = child;
    }
    return map.isEmpty ? null : map;
  }

  /// RTDB never stores empty maps or nulls.
  static Object? _clean(Object? v) {
    if (v is Map) {
      final out = <String, dynamic>{};
      v.forEach((k, val) {
        final c = _clean(val);
        if (c != null) out['$k'] = c;
      });
      return out.isEmpty ? null : out;
    }
    return v;
  }

  Object? get(String path) {
    Object? node = _root;
    for (final s in _segs(path)) {
      if (node is Map<String, dynamic>) {
        node = node[s];
      } else {
        return null;
      }
    }
    return node;
  }

  Map<String, dynamic>? mapAt(String path) {
    final v = get(path);
    return v is Map<String, dynamic> ? v : null;
  }

  /// Applies one stream message. Returns true when the data may have changed.
  bool applyMessage(SseMessage m) {
    switch (m.event) {
      case 'put':
      case 'patch':
        final j = jsonDecode(m.data);
        if (j is! Map<String, dynamic>) return false;
        final path = (j['path'] as String?) ?? '/';
        final data = j['data'];
        if (m.event == 'put') {
          applyPut(path, data);
          _received = true;
        } else if (data is Map<String, dynamic>) {
          applyPatch(path, data);
        }
        return true;
      case 'cancel':
      case 'auth_revoked':
        throw RtdbStreamClosed(m.event);
      default:
        return false; // keep-alive
    }
  }
}
