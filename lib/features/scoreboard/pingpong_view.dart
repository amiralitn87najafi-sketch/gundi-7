import 'package:flutter/material.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/engine/pingpong.dart';
import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/scoreboard/match_session.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

/// Ping-pong scoring body (points and sets).
class PingPongView extends StatelessWidget {
  const PingPongView({
    super.key,
    required this.session,
    required this.onShowResult,
  });
  final PingPongSession session;
  final VoidCallback onShowResult;

  @override
  Widget build(BuildContext context) => _content(context, session);

  Widget _content(BuildContext context, PingPongSession s) {
    final p = context.pal;
    final st = s.state;
    final cfg = s.config;
    final g = gameById(s.match.gameType);
    final recent = st.timeline
        .where((t) => !t.voided && t.event.type == ScoreEventType.point)
        .toList()
        .reversed
        .take(30)
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      children: [
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Text(g.emoji, style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  st.finished
                      ? 'مسابقه تمام شد'
                      : 'ست ${faDigits(st.currentSetNumber)} از ${faDigits(cfg.bestOf)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                'تا ${faDigits(cfg.pointsPerSet)} امتیاز • اولین رسیدن به ${faDigits(cfg.setsToWin)} ست',
                style: TextStyle(color: p.textDim, fontSize: 11.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          textDirection: TextDirection.ltr,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _sideCard(context, s, 0)),
            const SizedBox(width: 10),
            Expanded(child: _sideCard(context, s, 1)),
          ],
        ),
        const SizedBox(height: 14),
        Material(
          color: tint(p.primary, 0.14),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: s.canUndoNow ? s.undo : null,
            child: Opacity(
              opacity: s.canUndoNow ? 1 : 0.45,
              child: SizedBox(
                height: 50,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.undo_rounded, color: p.primary),
                    const SizedBox(width: 8),
                    Text(
                      'بازگشت (لغو آخرین ثبت)',
                      style: TextStyle(
                        color: p.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (st.finished) ...[
          const SizedBox(height: 14),
          AppCard(
            gradient: LinearGradient(
              colors: [tint(p.gold, 0.25), tint(p.gold, 0.08)],
            ),
            child: Column(
              children: [
                Icon(Icons.emoji_events_rounded, color: p.gold, size: 40),
                const SizedBox(height: 6),
                Text(
                  'برنده: ${s.match.sides[st.winner!].name}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 17,
                  ),
                ),
                const SizedBox(height: 12),
                PrimaryButton(
                  label: 'نمایش نتیجه نهایی',
                  icon: Icons.emoji_events_outlined,
                  onPressed: () => onShowResult(),
                ),
              ],
            ),
          ),
        ],
        SectionTitle(
          'تاریخچه این بازی',
          trailing: Text(
            faDigits(recent.length),
            style: TextStyle(color: p.textDim),
          ),
        ),
        if (recent.isEmpty)
          const EmptyState(
            icon: Icons.sports_score_rounded,
            text: 'هنوز امتیازی ثبت نشده',
          ),
        for (final t in recent) _timelineRow(context, s, t),
        const AppFooter(),
      ],
    );
  }

  Widget _timelineRow(
    BuildContext context,
    PingPongSession s,
    TimelineEntry t,
  ) {
    final p = context.pal;
    final side = t.event.side ?? 0;
    final color = side == 0 ? p.sideA : p.sideB;
    final sign = t.event.delta >= 0 ? '+' : '-';
    final score = t.scoreAfter;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '$sign${faDigits(t.event.delta.abs())}  ${s.match.sides[side].name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13),
            ),
          ),
          if (t.endedSet)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Pill(
                label: 'پایان ست ${faDigits(t.setNumber)}',
                color: p.warning,
              ),
            ),
          if (score != null)
            Text(
              '${faDigits(score[0])} - ${faDigits(score[1])}',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: p.textDim,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
        ],
      ),
    );
  }

  Widget _sideCard(BuildContext context, PingPongSession s, int i) {
    final p = context.pal;
    final color = i == 0 ? p.sideA : p.sideB;
    final side = s.match.sides[i];
    final st = s.state;
    final score = st.current[i];
    final locked = st.finished || !s.canScoreSide(i);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: tint(color, 0.55), width: 1.5),
      ),
      child: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 8),
            color: color,
            child: Text(
              i == 0 ? 'آبی' : 'قرمز',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 14),
            child: Column(
              children: [
                SideAvatars(players: side.players, size: 54, ring: color),
                const SizedBox(height: 8),
                SizedBox(
                  height: 40,
                  child: Center(
                    child: Text(
                      side.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Pill(label: 'ست‌ها: ${faDigits(st.setsWon[i])}', color: color),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  decoration: BoxDecoration(
                    color: p.isDark ? const Color(0xFF0B1226) : p.cardAlt,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 140),
                    transitionBuilder: (c, a) => ScaleTransition(
                      scale: a,
                      child: FadeTransition(opacity: a, child: c),
                    ),
                    child: Text(
                      faDigits(score),
                      key: ValueKey<int>(score),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 60,
                        height: 1.15,
                        fontWeight: FontWeight.w800,
                        color: p.text,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    RoundButton(
                      icon: Icons.remove_rounded,
                      color: color,
                      filled: false,
                      size: 48,
                      onPressed: (locked || !s.canDecrement(i))
                          ? null
                          : () {
                              haptic();
                              s.addPoint(i, -1);
                            },
                    ),
                    const SizedBox(width: 12),
                    RoundButton(
                      icon: Icons.add_rounded,
                      color: color,
                      size: 62,
                      onPressed: locked
                          ? null
                          : () {
                              haptic();
                              s.addPoint(i, 1);
                            },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
