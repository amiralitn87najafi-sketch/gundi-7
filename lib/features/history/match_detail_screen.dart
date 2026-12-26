import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/engine/pingpong.dart';
import 'package:gundiness/core/engine/rounds.dart';
import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/scoreboard/scoring_screen.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class _Bundle {
  _Bundle(this.match, this.events);
  final MatchRecord match;
  final List<ScoreEvent> events;
}

String _signed(int v) =>
    v > 0 ? '+${faDigits(v)}' : (v < 0 ? '-${faDigits(-v)}' : faDigits(0));

/// Match details (history) and final result screen (celebrate = true).
class MatchDetailScreen extends ConsumerStatefulWidget {
  const MatchDetailScreen({
    super.key,
    required this.matchId,
    this.celebrate = false,
  });
  final String matchId;
  final bool celebrate;

  @override
  ConsumerState<MatchDetailScreen> createState() => _MatchDetailScreenState();
}

class _MatchDetailScreenState extends ConsumerState<MatchDetailScreen> {
  late final Future<_Bundle?> _future = _load();
  bool _busy = false;

  Future<_Bundle?> _load() async {
    final repo = ref.read(matchRepoProvider);
    final m = await repo.getMatch(widget.matchId);
    if (m == null) return null;
    return _Bundle(m, await repo.events(m.id));
  }

  Future<void> _delete() async {
    final ok = await showConfirm(
      context,
      title: 'حذف مسابقه',
      message: 'این مسابقه و تمام رویدادهایش برای همیشه حذف می‌شود.',
      confirmLabel: 'حذف',
      danger: true,
    );
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    await ref.read(matchRepoProvider).deleteMatch(widget.matchId);
    ref.invalidate(matchesProvider);
    nav.pop();
  }

  Future<void> _rematch(MatchRecord m) async {
    final user = ref.read(authProvider);
    if (user == null) return;
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    final created = await ref
        .read(matchRepoProvider)
        .createMatch(
          ownerUserId: user.id,
          gameType: m.gameType,
          config: m.config,
          sides: m.sides,
        );
    ref.invalidate(matchesProvider);
    nav.popUntil((r) => r.isFirst);
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => ScoringScreen(matchId: created.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AppScaffold(
      title: widget.celebrate ? 'نتیجه مسابقه' : 'جزئیات مسابقه',
      actions: [
        if (!widget.celebrate)
          IconButton(
            tooltip: 'حذف',
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline_rounded),
          ),
      ],
      body: FutureBuilder<_Bundle?>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final b = snap.data;
          if (b == null) {
            return const EmptyState(
              icon: Icons.search_off_rounded,
              text: 'مسابقه پیدا نشد',
            );
          }
          return _body(context, b);
        },
      ),
    );
  }

  Widget _body(BuildContext context, _Bundle b) {
    final p = context.pal;
    final m = b.match;
    final g = gameById(m.gameType);
    final pingPong = m.isPingPong;
    final PingPongState? pp = pingPong
        ? PingPongEngine.replay(m.pingPongConfig, b.events)
        : null;
    final RoundsState? rs = pingPong
        ? null
        : RoundsEngine.replay(m.roundsConfig, b.events);
    final scores = pingPong ? m.setsWon : (rs!.totals);
    final seqById = {for (final e in b.events) e.id: e.seq};
    final winnerName = (m.winnerSide != null && m.winnerSide! < m.sides.length)
        ? m.sides[m.winnerSide!].name
        : null;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        AppCard(
          gradient: m.finished
              ? LinearGradient(colors: [tint(p.gold, 0.22), tint(p.gold, 0.06)])
              : null,
          child: Column(
            children: [
              Text(g.emoji, style: const TextStyle(fontSize: 34)),
              const SizedBox(height: 4),
              Text(m.title, style: TextStyle(color: p.textDim)),
              const SizedBox(height: 10),
              if (m.finished && winnerName != null) ...[
                Icon(Icons.emoji_events_rounded, color: p.gold, size: 36),
                Text(
                  widget.celebrate ? 'تبریک! برنده:' : 'برنده:',
                  style: TextStyle(color: p.textDim, fontSize: 12),
                ),
                Text(
                  winnerName,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ] else
                const Pill(
                  label: 'مسابقه هنوز تمام نشده',
                  color: Colors.orange,
                ),
              const SizedBox(height: 14),
              _scoreHeader(context, m, scores),
            ],
          ),
        ),
        if (pingPong)
          ..._pingPongSections(context, m, pp!, seqById)
        else
          ..._roundsSections(context, m, rs!, seqById),
        const SizedBox(height: 18),
        if (m.finished)
          PrimaryButton(
            label: 'بازی مجدد با همین تنظیمات',
            icon: Icons.replay_rounded,
            busy: _busy,
            onPressed: () => _rematch(m),
          ),
        if (widget.celebrate) ...[
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
            child: const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('بازگشت به خانه'),
            ),
          ),
        ],
        const AppFooter(),
      ],
    );
  }

  Widget _scoreHeader(BuildContext context, MatchRecord m, List<int> scores) {
    final p = context.pal;
    final n = m.sides.length;
    if (n > 3) {
      return Wrap(
        alignment: WrapAlignment.center,
        spacing: 12,
        runSpacing: 12,
        children: [
          for (var i = 0; i < n; i++)
            SizedBox(width: 96, child: _sideSummary(context, m, i, scores[i])),
        ],
      );
    }
    return Row(
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < n; i++) ...[
          if (i > 0)
            Padding(
              padding: const EdgeInsets.only(top: 40),
              child: Text(
                '-',
                style: TextStyle(color: p.textDim, fontSize: 22),
              ),
            ),
          Expanded(child: _sideSummary(context, m, i, scores[i])),
        ],
      ],
    );
  }

  List<Widget> _timesCard(BuildContext context, MatchRecord m) {
    final p = context.pal;
    return [
      Divider(color: p.border),
      Row(
        children: [
          Text('شروع', style: TextStyle(color: p.textDim)),
          const Spacer(),
          Text(
            '${formatJalaliDate(m.startedDate)} ${formatClock(m.startedDate)}',
            style: const TextStyle(fontSize: 13),
          ),
        ],
      ),
      if (m.endedAt != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Text('پایان', style: TextStyle(color: p.textDim)),
              const Spacer(),
              Text(
                '${formatJalaliDate(DateTime.fromMillisecondsSinceEpoch(m.endedAt!))} ${formatClock(DateTime.fromMillisecondsSinceEpoch(m.endedAt!))}',
                style: const TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _pingPongSections(
    BuildContext context,
    MatchRecord m,
    PingPongState state,
    Map<String, int> seqById,
  ) {
    final p = context.pal;
    return [
      SectionTitle('نتیجه ست‌ها'),
      AppCard(
        child: Column(
          children: [
            if (state.finishedSets.isEmpty)
              Text('هنوز ستی تمام نشده', style: TextStyle(color: p.textDim)),
            for (var i = 0; i < state.finishedSets.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Text(
                      'ست ${faDigits(i + 1)}',
                      style: TextStyle(color: p.textDim),
                    ),
                    const Spacer(),
                    Text(
                      '${faDigits(state.finishedSets[i][0])} - ${faDigits(state.finishedSets[i][1])}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ..._timesCard(context, m),
          ],
        ),
      ),
      SectionTitle(
        'تاریخچه تغییرات (همه رویدادها)',
        trailing: Text(
          faDigits(state.timeline.length),
          style: TextStyle(color: p.textDim),
        ),
      ),
      for (final t in state.timeline) _pingPongEventRow(context, m, t, seqById),
    ];
  }

  List<Widget> _roundsSections(
    BuildContext context,
    MatchRecord m,
    RoundsState state,
    Map<String, int> seqById,
  ) {
    final p = context.pal;
    final c = m.roundsConfig;
    String rule;
    switch (c.endMode) {
      case 'rounds':
        rule = '${faDigits(c.roundsLimit)} دور';
        break;
      case 'manual':
        rule = 'پایان دستی';
        break;
      default:
        rule = 'هدف ${faDigits(c.target)} امتیاز';
    }
    return [
      SectionTitle('خلاصه'),
      AppCard(
        child: Column(
          children: [
            Row(
              children: [
                Text('قانون پایان', style: TextStyle(color: p.textDim)),
                const Spacer(),
                Text(
                  rule + (c.lowerWins ? ' • کمترین برنده' : ''),
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Text('تعداد دورها', style: TextStyle(color: p.textDim)),
                const Spacer(),
                Text(
                  faDigits(state.roundsPlayed),
                  style: const TextStyle(fontSize: 13),
                ),
              ],
            ),
            ..._timesCard(context, m),
          ],
        ),
      ),
      SectionTitle(
        'تاریخچه تغییرات (همه رویدادها)',
        trailing: Text(
          faDigits(state.log.length),
          style: TextStyle(color: p.textDim),
        ),
      ),
      for (final r in state.log) _roundsEventRow(context, m, r, seqById),
    ];
  }

  Widget _sideSummary(BuildContext context, MatchRecord m, int i, int value) {
    final p = context.pal;
    final color = p.sideColor(i);
    final side = m.sides[i];
    return Column(
      children: [
        SideAvatars(players: side.players, size: 44, ring: color),
        const SizedBox(height: 6),
        Text(
          side.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        ),
        Text(
          faDigits(value),
          style: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _rowShell(BuildContext context, List<Widget> children) {
    final p = context.pal;
    return Container(
      margin: const EdgeInsets.only(bottom: 5),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Row(children: children),
    );
  }

  Widget _seqCell(BuildContext context, int seq) => SizedBox(
    width: 34,
    child: Text(
      '#${faDigits(seq)}',
      textDirection: TextDirection.ltr,
      style: TextStyle(color: context.pal.textDim, fontSize: 11),
    ),
  );

  Widget _pingPongEventRow(
    BuildContext context,
    MatchRecord m,
    TimelineEntry t,
    Map<String, int> seqById,
  ) {
    final p = context.pal;
    final e = t.event;
    late final String text;
    var color = p.text;
    var deco = TextDecoration.none;
    late final IconData icon;
    if (e.type == ScoreEventType.undo) {
      final target = seqById[e.targetEventId];
      text =
          'اصلاح: لغو رویداد ${target == null ? '' : '#${faDigits(target)}'}';
      icon = Icons.undo_rounded;
      color = p.warning;
    } else {
      final side = e.side ?? 0;
      final name = side < m.sides.length ? m.sides[side].name : '';
      text = '${e.delta >= 0 ? '+' : '-'}${faDigits(e.delta.abs())}  $name';
      icon = Icons.circle;
      color = p.sideColor(side);
      if (t.voided) {
        deco = TextDecoration.lineThrough;
        color = p.textDim;
      }
    }
    final score = t.scoreAfter;
    return _rowShell(context, [
      _seqCell(context, e.seq),
      Icon(icon, size: icon == Icons.circle ? 9 : 16, color: color),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12.5, color: color, decoration: deco),
        ),
      ),
      if (t.voided)
        Text('لغو شد', style: TextStyle(color: p.warning, fontSize: 11)),
      if (score != null)
        Text(
          '${faDigits(score[0])} - ${faDigits(score[1])}',
          textDirection: TextDirection.ltr,
          style: TextStyle(
            color: p.textDim,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
    ]);
  }

  Widget _roundsEventRow(
    BuildContext context,
    MatchRecord m,
    RoundEntry r,
    Map<String, int> seqById,
  ) {
    final p = context.pal;
    final e = r.event;
    if (r.kind == 'undo') {
      final target = seqById[e.targetEventId];
      return _rowShell(context, [
        _seqCell(context, e.seq),
        Icon(Icons.undo_rounded, size: 16, color: p.warning),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'اصلاح: لغو رویداد ${target == null ? '' : '#${faDigits(target)}'}',
            style: TextStyle(fontSize: 12.5, color: p.warning),
          ),
        ),
      ]);
    }
    if (r.kind == 'finish') {
      return _rowShell(context, [
        _seqCell(context, e.seq),
        Icon(Icons.flag_rounded, size: 16, color: p.textDim),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'پایان دستی مسابقه',
            style: TextStyle(
              fontSize: 12.5,
              color: r.voided ? p.textDim : p.text,
              decoration: r.voided ? TextDecoration.lineThrough : null,
            ),
          ),
        ),
        if (r.voided)
          Text('لغو شد', style: TextStyle(color: p.warning, fontSize: 11)),
      ]);
    }
    final d = r.deltas ?? const <int>[];
    final t = r.totalsAfter;
    return _rowShell(context, [
      _seqCell(context, e.seq),
      if (r.label.isNotEmpty)
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Pill(label: r.label, color: r.voided ? p.textDim : p.warning),
        ),
      Expanded(
        child: Row(
          textDirection: TextDirection.ltr,
          children: [
            for (var i = 0; i < d.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              Text(
                _signed(d[i]),
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  color: r.voided
                      ? p.textDim
                      : (d[i] == 0
                            ? p.textDim
                            : (d[i] > 0 ? p.sideColor(i) : p.danger)),
                  decoration: r.voided ? TextDecoration.lineThrough : null,
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ],
          ],
        ),
      ),
      if (r.voided)
        Text('لغو شد', style: TextStyle(color: p.warning, fontSize: 11)),
      if (t != null)
        Text(
          t.map(faDigits).join(' - '),
          textDirection: TextDirection.ltr,
          style: TextStyle(
            color: p.textDim,
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
    ]);
  }
}
