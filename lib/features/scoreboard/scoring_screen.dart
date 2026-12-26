import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/networking/local_rooms.dart';
import 'package:gundiness/core/networking/room_service.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/history/match_detail_screen.dart';
import 'package:gundiness/features/rooms/room_lobby_screen.dart';
import 'package:gundiness/features/scoreboard/match_session.dart';
import 'package:gundiness/features/scoreboard/pingpong_view.dart';
import 'package:gundiness/features/scoreboard/rounds_view.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

/// Loads a match and shows the right scoring view for its game family.
/// Online / local-room matches (room_id set) are connected to their room.
class ScoringScreen extends ConsumerStatefulWidget {
  const ScoringScreen({super.key, required this.matchId});
  final String matchId;

  @override
  ConsumerState<ScoringScreen> createState() => _ScoringScreenState();
}

class _ScoringScreenState extends ConsumerState<ScoringScreen> {
  MatchSessionBase<dynamic>? _session;
  RoomLinkBase? _link;
  bool _ownsLink = false; // internet links belong to this screen
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<RoomLinkBase> _openLink(
    String roomId,
    bool isHost,
    String gameType,
    Map<String, dynamic> config,
    bool finished,
    List<dynamic> events,
  ) async {
    final kind = roomKind(roomId);
    if (kind == 'internet') {
      final svc = ref.read(roomServiceProvider);
      if (svc == null) {
        throw 'این مسابقه آنلاین است؛ ابتدا تنظیمات آنلاین (Firebase) را در تنظیمات عمومی وارد کنید.';
      }
      _ownsLink = true;
      return svc.openLink(roomId);
    }
    final registry = ref.read(localRoomsProvider);
    final live = registry.get(roomId);
    if (live != null) return live;
    final user = ref.read(authProvider);
    if (isHost && user != null) {
      final resumed = await resumeLocalHost(
        registry: registry,
        uid: localUid(ref.read(prefsProvider)),
        roomId: roomId,
        name: user.player.name,
        animal: user.player.animal,
        gameType: gameType,
        config: config,
        finished: finished,
        events: events.cast(),
      );
      if (resumed != null) return resumed;
    }
    throw 'اتصال محلی این مسابقه قطع است. از «ورود به اتاق» دوباره و با همان کد وارد شوید (میزبان باید برنامه را باز نگه دارد).';
  }

  Future<void> _load() async {
    try {
      final repo = ref.read(matchRepoProvider);
      final m = await repo.getMatch(widget.matchId);
      if (m == null) throw 'مسابقه پیدا نشد';
      final events = await repo.events(m.id);
      if (!mounted) return;

      RoomLinkBase? link;
      if (m.roomId != null) {
        link = await _openLink(
          m.roomId!,
          m.isHost,
          m.gameType,
          m.config,
          m.finished,
          events,
        );
        if (!mounted) {
          if (_ownsLink) link.dispose();
          return;
        }
      }

      final container = ProviderScope.containerOf(context, listen: false);
      final actor = link?.uid ?? ref.read(authProvider)?.player.id;
      void changed() => container.invalidate(matchesProvider);
      final MatchSessionBase<dynamic> session =
          gameById(m.gameType).family == 'pingpong'
          ? PingPongSession(
              repo: repo,
              match: m,
              events: events,
              actorId: actor,
              onStatusChanged: changed,
              link: link,
            )
          : RoundsSession(
              repo: repo,
              match: m,
              events: events,
              actorId: actor,
              onStatusChanged: changed,
              link: link,
            );
      setState(() {
        _link = link;
        _session = session;
      });
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    }
  }

  @override
  void dispose() {
    _session?.dispose();
    if (_ownsLink) _link?.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final ok = await showConfirm(
      context,
      title: 'حذف مسابقه',
      message: _link != null
          ? 'فقط نسخه این گوشی حذف می‌شود؛ اتاق برای بقیه می‌ماند.'
          : 'این مسابقه و تمام رویدادهایش برای همیشه حذف می‌شود.',
      confirmLabel: 'حذف',
      danger: true,
    );
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    await ref.read(matchRepoProvider).deleteMatch(widget.matchId);
    ref.invalidate(matchesProvider);
    nav.pop();
  }

  Future<void> _closeRoom() async {
    final l = _link;
    if (l == null || !l.isHost) return;
    final ok = await showConfirm(
      context,
      title: 'بستن اتاق',
      message:
          'اتاق برای همه بسته می‌شود. نسخه‌های ذخیره‌شده روی گوشی‌ها می‌ماند.',
      confirmLabel: 'بستن اتاق',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      await l.closeRoom();
      if (mounted) toast(context, 'اتاق بسته شد');
    } catch (e) {
      if (mounted) toast(context, onlineErrorText(e));
    }
  }

  Future<void> _showResult() async {
    final s = _session;
    if (s == null) return;
    final l = _link;
    if (l != null && l.isHost) {
      try {
        await l.markFinished();
      } catch (_) {}
    }
    await s.flush();
    if (!mounted) return;
    ref.invalidate(matchesProvider);
    await pushScreen<void>(
      context,
      MatchDetailScreen(matchId: widget.matchId, celebrate: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = _session;
    if (s == null) {
      return AppScaffold(
        title: 'ثبت امتیاز',
        body: Center(
          child: _loadError == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    onlineErrorText(_loadError!),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: context.pal.danger, height: 1.8),
                  ),
                ),
        ),
      );
    }
    final link = _link;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => AppScaffold(
        title: 'ثبت امتیاز',
        actions: [
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'delete') _delete();
              if (v == 'close') _closeRoom();
            },
            itemBuilder: (_) => [
              if (link != null && link.isHost)
                const PopupMenuItem(
                  value: 'close',
                  child: Text('بستن اتاق برای همه'),
                ),
              const PopupMenuItem(
                value: 'delete',
                child: Text('حذف از این گوشی'),
              ),
            ],
          ),
        ],
        body: Column(
          children: [
            if (link != null) _OnlineBar(link: link),
            Expanded(
              child: s is PingPongSession
                  ? PingPongView(session: s, onShowResult: _showResult)
                  : RoundsView(
                      session: s as RoundsSession,
                      onShowResult: _showResult,
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

String linkKindLabel(String kind) {
  switch (kind) {
    case 'lan':
      return 'Wi-Fi محلی';
    case 'nearby':
      return 'Nearby';
    default:
      return 'اینترنت';
  }
}

/// Connection status, role and pending-send count of a room match.
class _OnlineBar extends StatelessWidget {
  const _OnlineBar({required this.link});
  final RoomLinkBase link;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return ListenableBuilder(
      listenable: link,
      builder: (context, _) {
        final side = link.mySide;
        final role = link.isHost
            ? 'میزبان'
            : (side == null
                  ? 'تماشاچی'
                  : 'طرف ${kSideLabels[side % kSideLabels.length]}');
        final online = link.members.where((m) => link.isOnline(m.uid)).length;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Column(
            children: [
              Row(
                children: [
                  Pill(
                    label: linkStateText(link.state),
                    color: linkStateColor(p, link.state),
                  ),
                  const SizedBox(width: 6),
                  Pill(label: role, color: p.primary),
                  const SizedBox(width: 6),
                  Text(
                    '${linkKindLabel(link.kind)} • ${faDigits(online)} نفر آنلاین',
                    style: TextStyle(color: p.textDim, fontSize: 11.5),
                  ),
                  const Spacer(),
                  if (link.pendingCount > 0)
                    Text(
                      '${faDigits(link.pendingCount)} در صف ارسال',
                      style: TextStyle(color: p.warning, fontSize: 11.5),
                    ),
                ],
              ),
              if (link.lastError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    link.lastError!,
                    style: TextStyle(color: p.danger, fontSize: 11.5),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
