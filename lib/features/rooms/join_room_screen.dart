import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/networking/lan_transport.dart';
import 'package:gundiness/core/networking/local_rooms.dart';
import 'package:gundiness/core/networking/nearby_transport.dart';
import 'package:gundiness/core/networking/peer.dart';
import 'package:gundiness/core/networking/room_service.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/name_rules.dart';
import 'package:gundiness/features/rooms/room_flow.dart';
import 'package:gundiness/features/rooms/room_lobby_screen.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

enum JoinMethod { internet, lan, nearby }

class JoinRoomScreen extends ConsumerStatefulWidget {
  const JoinRoomScreen({super.key});

  @override
  ConsumerState<JoinRoomScreen> createState() => _JoinRoomScreenState();
}

class _JoinRoomScreenState extends ConsumerState<JoinRoomScreen> {
  final _code = TextEditingController();
  final _addr = TextEditingController();
  late JoinMethod _method = ref.read(roomServiceProvider) != null
      ? JoinMethod.internet
      : JoinMethod.lan;
  ClientTransport? _transport;
  StreamSubscription<List<DiscoveredHost>>? _sub;
  List<DiscoveredHost> _found = const [];
  DiscoveredHost? _selected;
  String? _discoveryError;
  bool _handedOver = false; // the room link now owns the transport
  bool _busy = false;
  String? _error;

  bool get _nearbyOk => kNearbyAvailable && nearbySupportedHere;

  @override
  void initState() {
    super.initState();
    _startDiscovery();
  }

  @override
  void dispose() {
    _sub?.cancel();
    if (!_handedOver) _transport?.stopDiscovery();
    _code.dispose();
    _addr.dispose();
    super.dispose();
  }

  void _startDiscovery() {
    _sub?.cancel();
    _transport?.stopDiscovery();
    _transport = null;
    _found = const [];
    _selected = null;
    _discoveryError = null;
    _error = null;
    if (_method == JoinMethod.internet) return;
    final user = ref.read(authProvider);
    final t = _method == JoinMethod.lan
        ? LanClientTransport()
        : NearbyClientTransport(
            myName: user == null
                ? 'player'
                : composeDisplayName(user.player.name, user.player.animal),
          );
    _transport = t;
    _sub = t.discover().listen(
      (list) {
        if (!mounted) return;
        setState(() {
          _found = list;
          if (_selected != null && !list.any((h) => h.id == _selected!.id)) {
            _selected = null;
          }
        });
      },
      onError: (Object e) {
        if (mounted) setState(() => _discoveryError = '$e');
      },
    );
  }

  Future<void> _joinInternet() async {
    final svc = await requireRoomService(context, ref);
    final user = ref.read(authProvider);
    if (svc == null || user == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final room = await svc.joinByCode(
        _code.text,
        name: user.player.name,
        animal: user.player.animal,
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => RoomLobbyScreen(roomId: room.roomId),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = onlineErrorText(e);
        });
      }
    }
  }

  Future<void> _joinLocal() async {
    final user = ref.read(authProvider);
    final t = _transport;
    if (user == null || t == null) return;
    var host = _selected;
    if (host == null && _method == JoinMethod.lan)
      host = lanHostFromInput(_addr.text);
    if (host == null) {
      setState(
        () => _error = _method == JoinMethod.lan
            ? 'یک میزبان را از فهرست انتخاب کنید یا آدرس او را بنویسید.'
            : 'یک میزبان را از فهرست انتخاب کنید.',
      );
      return;
    }
    final code = normalizeRoomCode(_code.text);
    if (!isValidRoomCode(code, length: kLocalCodeLength)) {
      setState(() => _error = 'کد اتاق ۶ نویسه (حرف انگلیسی و عدد) است.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final link = await joinLocalRoom(
        registry: ref.read(localRoomsProvider),
        uid: localUid(ref.read(prefsProvider)),
        transport: t,
        method: _method == JoinMethod.lan
            ? LocalMethod.lan
            : LocalMethod.nearby,
        host: host,
        code: code,
        name: user.player.name,
        animal: user.player.animal,
      );
      _handedOver = true;
      _sub?.cancel();
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => RoomLobbyScreen(roomId: link.roomId, link: link),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = onlineErrorText(e);
        });
      }
    }
  }

  String _help() {
    switch (_method) {
      case JoinMethod.internet:
        return 'کد اتاق را از میزبان بگیرید. هر دو گوشی باید به اینترنت (و Firebase) دسترسی داشته باشند.';
      case JoinMethod.lan:
        return 'همه گوشی‌ها را به یک Wi-Fi وصل کنید (اینترنت لازم نیست) یا به هات‌اسپات میزبان. میزبان اتاق را می‌سازد؛ نامش اینجا ظاهر می‌شود.';
      case JoinMethod.nearby:
        return 'Bluetooth و مکان (GPS) گوشی را روشن کنید و نزدیک میزبان بایستید. فقط بین گوشی‌های اندروید کار می‌کند.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final internet = _method == JoinMethod.internet;
    return AppScaffold(
      title: 'ورود به اتاق',
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          SegmentedButton<JoinMethod>(
            segments: [
              const ButtonSegment(
                value: JoinMethod.internet,
                label: Text('اینترنت'),
              ),
              const ButtonSegment(
                value: JoinMethod.lan,
                label: Text('Wi-Fi محلی'),
              ),
              if (_nearbyOk)
                const ButtonSegment(
                  value: JoinMethod.nearby,
                  label: Text('Nearby'),
                ),
            ],
            selected: {_method},
            onSelectionChanged: (s) => setState(() {
              _method = s.first;
              _startDiscovery();
            }),
          ),
          const SizedBox(height: 10),
          Text(
            _help(),
            style: TextStyle(color: p.textDim, fontSize: 12.5, height: 1.8),
          ),
          if (!internet) ...[
            SectionTitle('میزبان‌های نزدیک'),
            if (_discoveryError != null)
              Text(
                _discoveryError!,
                style: TextStyle(color: p.danger, height: 1.7),
              ),
            if (_discoveryError == null && _found.isEmpty)
              AppCard(
                child: Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'در حال جست‌وجو…',
                        style: TextStyle(color: p.textDim),
                      ),
                    ),
                  ],
                ),
              ),
            for (final h in _found)
              AppCard(
                margin: const EdgeInsets.only(bottom: 8),
                color: _selected?.id == h.id ? tint(p.primary, 0.14) : null,
                onTap: () => setState(() {
                  _selected = h;
                  _error = null;
                }),
                child: Row(
                  children: [
                    Icon(
                      _selected?.id == h.id
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_unchecked_rounded,
                      color: p.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            h.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          if (h.title.isNotEmpty)
                            Text(
                              h.title,
                              style: TextStyle(color: p.textDim, fontSize: 12),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (_method == JoinMethod.lan) ...[
              const SizedBox(height: 6),
              TextField(
                controller: _addr,
                autocorrect: false,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.url,
                onChanged: (_) => setState(() => _selected = null),
                decoration: inputDeco(
                  context,
                  'یا آدرس میزبان را بنویسید',
                  hint: '192.168.1.5:45679',
                ),
              ),
            ],
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _code,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            textAlign: TextAlign.center,
            textDirection: TextDirection.ltr,
            maxLength: 12,
            style: const TextStyle(
              fontSize: 26,
              letterSpacing: 4,
              fontWeight: FontWeight.w800,
            ),
            onSubmitted: (_) => internet ? _joinInternet() : _joinLocal(),
            decoration: inputDeco(context, 'کد اتاق').copyWith(counterText: ''),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: p.danger, height: 1.7),
              ),
            ),
          const SizedBox(height: 18),
          PrimaryButton(
            label: 'ورود به اتاق',
            icon: Icons.login_rounded,
            busy: _busy,
            onPressed: internet ? _joinInternet : _joinLocal,
          ),
          const SizedBox(height: 14),
          Text(
            'با نام نمایشی و حیوان پروفایل خودتان وارد می‌شوید.',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.textDim, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
