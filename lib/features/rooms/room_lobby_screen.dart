import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:gundiness/core/networking/room_service.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/name_rules.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/rooms/room_flow.dart';
import 'package:gundiness/features/scoreboard/scoring_screen.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

String linkStateText(LinkState s) {
  switch (s) {
    case LinkState.connected:
      return 'آنلاین';
    case LinkState.connecting:
      return 'در حال اتصال…';
    case LinkState.reconnecting:
      return 'در حال اتصال مجدد…';
    case LinkState.offline:
      return 'آفلاین';
    case LinkState.closed:
      return 'اتاق بسته شد';
    case LinkState.denied:
      return 'دسترسی ندارید';
  }
}

Color linkStateColor(Palette p, LinkState s) {
  switch (s) {
    case LinkState.connected:
      return p.success;
    case LinkState.connecting:
    case LinkState.reconnecting:
      return p.warning;
    default:
      return p.danger;
  }
}

/// Waiting room: share the code, pick sides, host starts the match.
class RoomLobbyScreen extends ConsumerStatefulWidget {
  const RoomLobbyScreen({super.key, required this.roomId, this.link});
  final String roomId;

  /// A local (LAN / Nearby) link created by the caller. When null, an internet
  /// link for [roomId] is opened (and owned) by this screen.
  final RoomLinkBase? link;

  @override
  ConsumerState<RoomLobbyScreen> createState() => _RoomLobbyScreenState();
}

class _RoomLobbyScreenState extends ConsumerState<RoomLobbyScreen> {
  RoomLinkBase? _link;
  bool _ownsLink = false;
  Object? _openError;
  bool _entering = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      var link = widget.link;
      if (link == null) {
        final svc = ref.read(roomServiceProvider);
        if (svc == null) throw RoomException('تنظیمات آنلاین انجام نشده است.');
        link = await svc.openLink(widget.roomId);
        _ownsLink = true;
        if (!mounted) {
          link.dispose();
          return;
        }
      }
      link.addListener(_onLink);
      setState(() => _link = link);
      _onLink(); // the room may already be playing (rejoin)
    } catch (e) {
      if (mounted) setState(() => _openError = e);
    }
  }

  void _onLink() {
    if (!mounted) return;
    setState(() {});
    final l = _link;
    final meta = l?.meta;
    if (l != null && meta != null && !meta.isLobby && !_entering) {
      _enter(l);
    }
  }

  Future<void> _enter(RoomLinkBase l) async {
    _entering = true;
    final local = await ensureLocalMatch(ref, l);
    if (!mounted) return;
    if (local == null) {
      _entering = false;
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => ScoringScreen(matchId: local.id)),
    );
  }

  @override
  void dispose() {
    _link?.removeListener(_onLink);
    if (_ownsLink) _link?.dispose();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } catch (e) {
      if (mounted) toast(context, onlineErrorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<RoomSideSnapshot> _snapshots(RoomLinkBase l) {
    final n = l.meta!.sideCount;
    return [
      for (var i = 0; i < n; i++)
        () {
          final ms = l.members.where((m) => m.side == i).toList();
          final name = ms.length == 1
              ? composeDisplayName(ms.first.name, ms.first.animal)
              : ms
                    .map(
                      (m) => m.name.isEmpty
                          ? composeDisplayName('', m.animal)
                          : m.name,
                    )
                    .join(' و ');
          return RoomSideSnapshot(name, [
            for (final m in ms) SideMember(m.uid, m.name, m.animal),
          ]);
        }(),
    ];
  }

  Future<void> _start(RoomLinkBase l) async {
    final snaps = _snapshots(l);
    if (snaps.any((s) => s.members.isEmpty)) {
      toast(context, 'برای هر طرف حداقل یک نفر باید انتخاب شده باشد');
      return;
    }
    await _guard(() => l.startMatch(snaps));
  }

  Future<void> _pickSide(RoomLinkBase l, String uid) async {
    final n = l.meta?.sideCount ?? 2;
    final p = context.pal;
    final choice = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: p.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'انتخاب طرف',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < n; i++)
                    ActionChip(
                      label: Text(kSideLabels[i % kSideLabels.length]),
                      onPressed: () => Navigator.pop(context, i),
                    ),
                  ActionChip(
                    label: const Text('تماشاچی'),
                    onPressed: () => Navigator.pop(context, -1),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (choice == null || !mounted) return;
    await _guard(() => l.setSide(uid, choice < 0 ? null : choice));
  }

  Future<void> _close(RoomLinkBase l) async {
    final ok = await showConfirm(
      context,
      title: l.isHost ? 'بستن اتاق' : 'خروج از اتاق',
      message: l.isHost
          ? 'اتاق برای همه بسته می‌شود و کد دیگر کار نمی‌کند.'
          : 'از این اتاق خارج می‌شوید.',
      confirmLabel: l.isHost ? 'بستن اتاق' : 'خروج',
      danger: true,
    );
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    try {
      if (l.isHost) {
        await l.closeRoom();
      } else {
        await l.leave();
      }
    } catch (_) {}
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final l = _link;
    if (_openError != null || l == null) {
      return AppScaffold(
        title: 'لابی',
        body: Center(
          child: _openError == null
              ? const CircularProgressIndicator()
              : Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    onlineErrorText(_openError!),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.danger),
                  ),
                ),
        ),
      );
    }
    final meta = l.meta;
    if (l.state == LinkState.closed || l.state == LinkState.denied) {
      return AppScaffold(
        title: 'لابی',
        body: EmptyState(
          icon: Icons.meeting_room_outlined,
          text: l.lastError ?? 'اتاق در دسترس نیست.',
        ),
      );
    }
    if (meta == null) {
      return AppScaffold(
        title: 'لابی',
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final n = meta.sideCount;
    final canStart = l.isHost && meta.isLobby && !_busy;
    final myUid = l.uid;
    final g = gameById(meta.gameType);

    final page = AppScaffold(
      title: l.isHost ? 'لابی میزبان' : 'لابی',
      actions: [
        IconButton(
          tooltip: l.isHost ? 'بستن اتاق' : 'خروج',
          onPressed: () => _close(l),
          icon: const Icon(Icons.logout_rounded),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Row(
            children: [
              Text(g.emoji, style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  meta.title.isEmpty ? g.title : meta.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
              ),
              Pill(
                label: linkStateText(l.state),
                color: linkStateColor(p, l.state),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            l.isHost
                ? 'وقتی همه وارد شدند، مسابقه را شروع کنید.'
                : 'منتظر شروع مسابقه توسط میزبان هستید.',
            style: TextStyle(color: p.textDim, fontSize: 13),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'کد اتاق',
                  style: TextStyle(color: p.textDim, fontSize: 12.5),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          formatRoomCode(meta.code),
                          style: const TextStyle(
                            fontSize: 30,
                            letterSpacing: 3,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'کپی کد',
                      icon: const Icon(Icons.copy_rounded),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: meta.code));
                        if (context.mounted) toast(context, 'کد کپی شد');
                      },
                    ),
                  ],
                ),
                Text(
                  l.kind == 'internet'
                      ? 'کد تا ۲۴ ساعت معتبر است.'
                      : 'کد تا زمانی که این اتاق باز است معتبر است.',
                  style: TextStyle(color: p.textDim, fontSize: 11.5),
                ),
                if (l.addressHints.isNotEmpty && l.isHost)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        'Address: ${l.addressHints.join('  •  ')}',
                        style: TextStyle(color: p.textDim, fontSize: 11.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SectionTitle('بازیکنان (${faDigits(l.members.length)})'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [for (final m in l.members) _memberTile(context, l, m)],
          ),
          if (meta.isLobby) ...[
            SectionTitle('طرف من'),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (var i = 0; i < n; i++)
                  ChoiceChip(
                    label: Text(kSideLabels[i % kSideLabels.length]),
                    selected: l.mySide == i,
                    onSelected: _busy
                        ? null
                        : (_) => _guard(() => l.setSide(myUid, i)),
                  ),
                ChoiceChip(
                  label: const Text('تماشاچی'),
                  selected: l.me != null && l.mySide == null,
                  onSelected: _busy
                      ? null
                      : (_) => _guard(() => l.setSide(myUid, null)),
                ),
              ],
            ),
          ],
          const SizedBox(height: 18),
          if (l.isHost)
            PrimaryButton(
              label: 'شروع مسابقه',
              icon: Icons.play_arrow_rounded,
              busy: _busy,
              onPressed: canStart ? () => _start(l) : null,
            )
          else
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
                      'منتظر شروع مسابقه…',
                      style: TextStyle(color: p.textDim),
                    ),
                  ),
                ],
              ),
            ),
          if (l.isHost)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'روی نام هر بازیکن بزنید تا طرفش را عوض کنید.',
                style: TextStyle(color: p.textDim, fontSize: 12),
              ),
            ),
          const AppFooter(),
        ],
      ),
    );

    // a local room dies with its host: ask before leaving the lobby by "back"
    final guard = l.kind != 'internet' && meta.isLobby;
    return PopScope(
      canPop: !guard,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(l);
      },
      child: page,
    );
  }

  Widget _memberTile(BuildContext context, RoomLinkBase l, RoomMember m) {
    final p = context.pal;
    final isHostMember = m.uid == l.meta!.hostUid;
    final color = m.side == null ? p.border : p.sideColor(m.side!);
    final online = l.isOnline(m.uid);
    final width = (MediaQuery.of(context).size.width - 32 - 10) / 2;
    return SizedBox(
      width: width,
      child: AppCard(
        padding: const EdgeInsets.all(10),
        onTap: (l.isHost && l.meta!.isLobby) ? () => _pickSide(l, m.uid) : null,
        child: Row(
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Avatar(animal: m.animal, size: 42, ring: color),
                PositionedDirectional(
                  end: -1,
                  bottom: -1,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: online ? p.success : p.textDim,
                      shape: BoxShape.circle,
                      border: Border.all(color: p.card, width: 2),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    composeDisplayName(m.name, m.animal),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      if (isHostMember) ...[
                        Pill(label: 'میزبان', color: p.primary),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          m.side == null
                              ? 'تماشاچی'
                              : kSideLabels[m.side! % kSideLabels.length],
                          style: TextStyle(
                            color: color == p.border ? p.textDim : color,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
