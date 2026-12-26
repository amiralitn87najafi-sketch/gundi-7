import 'package:flutter/material.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/engine/rounds.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/scoreboard/match_session.dart';
import 'package:gundiness/features/scoreboard/round_entry_sheet.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

String signed(int v) =>
    v > 0 ? '+${faDigits(v)}' : (v < 0 ? '-${faDigits(-v)}' : faDigits(0));

/// Scoring body for round-based games (Hokm, Chaharbarg, Shelem, Backgammon, custom).
class RoundsView extends StatelessWidget {
  const RoundsView({
    super.key,
    required this.session,
    required this.onShowResult,
  });
  final RoundsSession session;
  final VoidCallback onShowResult;

  String _goalText(RoundsConfig c, RoundsState st) {
    switch (c.endMode) {
      case 'rounds':
        return 'دور ${faDigits(st.roundsPlayed + 1)} از ${faDigits(c.roundsLimit)}';
      case 'manual':
        return 'پایان دستی • ${faDigits(st.roundsPlayed)} دور ثبت شده';
      default:
        final dir = c.lowerWins ? 'کمترین امتیاز برنده' : 'اولین رسیدن به';
        return '$dir ${faDigits(c.target)} امتیاز';
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final s = session;
    final st = s.state;
    final c = s.config;
    final g = gameById(s.match.gameType);
    final rounds = st.rounds.reversed.take(40).toList();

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
                  s.match.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                _goalText(c, st),
                style: TextStyle(color: p.textDim, fontSize: 11.5),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _scoreCards(context, s),
        const SizedBox(height: 14),
        if (!st.finished) ...[
          if (c.entryStyle == 'winnerType') _winnerButtons(context, s),
          if (c.entryStyle != 'winnerType' && s.canEnterFree)
            PrimaryButton(
              label: 'ثبت دور جدید',
              icon: Icons.add_rounded,
              onPressed: () => _openEntry(context, s),
            ),
          if (c.entryStyle != 'winnerType' && !s.canEnterFree)
            AppCard(
              child: Text(
                'در مسابقه آنلاین، ثبت این نوع دور فقط با میزبان است.',
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textDim, fontSize: 12.5),
              ),
            ),
          const SizedBox(height: 10),
        ],
        Material(
          color: tint(p.primary, 0.14),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: s.canUndoNow ? s.undo : null,
            child: Opacity(
              opacity: s.canUndoNow ? 1 : 0.45,
              child: SizedBox(
                height: 48,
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
        if (c.endMode == 'manual' && !st.finished && s.canEnterFree) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: s.canFinishManually
                ? () async {
                    final ok = await showConfirm(
                      context,
                      title: 'پایان مسابقه',
                      message: 'مسابقه با امتیازهای فعلی تمام می‌شود و نفر اول برنده است.',
                      confirmLabel: 'پایان',
                    );
                    if (ok) s.finishManually();
                  }
                : null,
            icon: const Icon(Icons.flag_rounded),
            label: Text(
              st.roundsPlayed == 0
                  ? 'پایان مسابقه (ابتدا یک دور ثبت کنید)'
                  : (s.canFinishManually
                        ? 'پایان مسابقه'
                        : 'پایان مسابقه (امتیاز اول مساوی است)'),
            ),
          ),
        ],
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
                  onPressed: onShowResult,
                ),
              ],
            ),
          ),
        ],
        SectionTitle(
          'دورهای ثبت‌شده',
          trailing: Text(
            faDigits(st.roundsPlayed),
            style: TextStyle(color: p.textDim),
          ),
        ),
        if (rounds.isEmpty)
          const EmptyState(
            icon: Icons.table_rows_rounded,
            text: 'هنوز دوری ثبت نشده',
          ),
        for (final r in rounds) _roundRow(context, s, r),
        const AppFooter(),
      ],
    );
  }

  Future<void> _openEntry(BuildContext context, RoundsSession s) async {
    final result = await showModalBottomSheet<RoundEntryResult>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.pal.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => RoundEntrySheet(config: s.config, sides: s.match.sides),
    );
    if (result != null) s.addRound(result.deltas, label: result.label);
  }

  Widget _scoreCards(BuildContext context, RoundsSession s) {
    final p = context.pal;
    final st = s.state;
    final n = s.config.sideCount;
    final last = st.rounds.isEmpty ? null : st.rounds.last;
    final bestIdx = RoundsEngine.bestSide(s.config, st.totals);
    final cols = n <= 3 ? n : 2;
    final width =
        (MediaQuery.of(context).size.width - 32 - 10.0 * (cols - 1)) / cols;

    Widget card(int i) {
      final color = p.sideColor(i);
      final side = s.match.sides[i];
      final delta = last?.deltas?[i] ?? 0;
      final leading = bestIdx == i && st.roundsPlayed > 0;
      return SizedBox(
        width: width,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: tint(color, leading ? 0.9 : 0.5),
              width: leading ? 2 : 1.5,
            ),
          ),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 6),
                color: color,
                child: Text(
                  kSideLabels[i % kSideLabels.length],
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 10, 8, 12),
                child: Column(
                  children: [
                    SideAvatars(
                      players: side.players,
                      size: n > 3 ? 38 : 46,
                      ring: color,
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 36,
                      child: Center(
                        child: Text(
                          side.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 160),
                      transitionBuilder: (c, a) => ScaleTransition(
                        scale: a,
                        child: FadeTransition(opacity: a, child: c),
                      ),
                      child: Text(
                        faDigits(st.totals[i]),
                        key: ValueKey<int>(st.totals[i]),
                        style: TextStyle(
                          fontSize: n > 3 ? 36 : 46,
                          height: 1.15,
                          fontWeight: FontWeight.w800,
                          color: p.text,
                        ),
                      ),
                    ),
                    SizedBox(
                      height: 22,
                      child: last == null || delta == 0
                          ? null
                          : Text(
                              signed(delta),
                              textDirection: TextDirection.ltr,
                              style: TextStyle(
                                color: delta > 0 ? p.success : p.danger,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Wrap(
      textDirection: TextDirection.ltr,
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [for (var i = 0; i < n; i++) card(i)],
    );
  }

  /// Hokm / Backgammon: one tap = winner + result type.
  Widget _winnerButtons(BuildContext context, RoundsSession s) {
    final p = context.pal;
    final c = s.config;
    return Row(
      textDirection: TextDirection.ltr,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < c.sideCount; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Column(
              children: [
                for (final t in c.resultTypes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Opacity(
                      opacity: s.canScoreSide(i) ? 1 : 0.4,
                      child: Material(
                        color: tint(p.sideColor(i), 0.18),
                        borderRadius: BorderRadius.circular(16),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: !s.canScoreSide(i)
                              ? null
                              : () {
                                  haptic();
                                  s.addRound(
                                    RoundsEngine.winnerDeltas(
                                      c.sideCount,
                                      i,
                                      t.points,
                                    ),
                                    label: t.label,
                                    side: i,
                                  );
                                },
                          child: Container(
                            height: 56,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: tint(p.sideColor(i), 0.7),
                                width: 1.4,
                              ),
                            ),
                            child: Text(
                              '${t.label}  ${signed(t.points)}',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: p.sideColor(i),
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _roundRow(BuildContext context, RoundsSession s, RoundEntry r) {
    final p = context.pal;
    final d = r.deltas ?? const <int>[];
    final t = r.totalsAfter ?? const <int>[];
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
          SizedBox(
            width: 28,
            child: Text(
              '#${faDigits(r.roundNumber ?? 0)}',
              textDirection: TextDirection.ltr,
              style: TextStyle(color: p.textDim, fontSize: 11),
            ),
          ),
          if (r.label.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Pill(label: r.label, color: p.warning),
            ),
          Expanded(
            child: Row(
              textDirection: TextDirection.ltr,
              children: [
                for (var i = 0; i < d.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Text(
                    signed(d[i]),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      color: d[i] == 0
                          ? p.textDim
                          : (d[i] > 0 ? p.sideColor(i) : p.danger),
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (t.isNotEmpty)
            Text(
              t.map(faDigits).join(' - '),
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: p.textDim,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
        ],
      ),
    );
  }
}
