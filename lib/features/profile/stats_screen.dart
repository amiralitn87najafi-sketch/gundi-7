import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/history/match_detail_screen.dart';
import 'package:gundiness/features/scoreboard/scoring_screen.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/match_tile.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

String percent(double v) => '${faDigits((v * 100).round())}٪';

/// Leaderboard of every saved player (all games or one game).
class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  String? _game;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final players = ref.watch(playersProvider).value ?? const <Player>[];
    final matches = ref.watch(matchesProvider).value ?? const <MatchRecord>[];
    final rows = computeLeaderboard(matches, players, gameType: _game);
    final finished = matches
        .where((m) => m.finished && (_game == null || m.gameType == _game))
        .length;

    return AppScaffold(
      title: 'آمار و رتبه‌بندی',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(
                    label: const Text('همه بازی‌ها'),
                    selected: _game == null,
                    onSelected: (_) => setState(() => _game = null),
                  ),
                ),
                for (final g in kGames)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text('${g.emoji} ${g.title}'),
                      selected: _game == g.id,
                      onSelected: (_) => setState(() => _game = g.id),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '${faDigits(finished)} مسابقه تمام‌شده',
            style: TextStyle(color: p.textDim, fontSize: 12.5),
          ),
          const SizedBox(height: 10),
          if (rows.every((r) => r.played == 0))
            const EmptyState(
              icon: Icons.leaderboard_outlined,
              text: 'هنوز مسابقه تمام‌شده‌ای برای آمار نیست',
            ),
          for (var i = 0; i < rows.length; i++)
            if (rows[i].played > 0) _row(context, i, rows[i]),
          for (final r in rows)
            if (r.played == 0) _row(context, null, r),
          const AppFooter(),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, int? rank, LeaderRow r) {
    final p = context.pal;
    final medal = rank == 0
        ? '🥇'
        : (rank == 1 ? '🥈' : (rank == 2 ? '🥉' : ''));
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      onTap: () =>
          pushScreen<void>(context, PlayerStatsScreen(player: r.player)),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              medal.isNotEmpty
                  ? medal
                  : (rank == null ? '–' : faDigits(rank + 1)),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: medal.isNotEmpty ? 20 : 14,
                color: p.textDim,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Avatar(
            animal: r.player.animal,
            photoPath: r.player.photoPath,
            size: 42,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  r.player.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  '${faDigits(r.played)} بازی • ${faDigits(r.wins)} برد • ${faDigits(r.losses)} باخت',
                  style: TextStyle(color: p.textDim, fontSize: 11.5),
                ),
              ],
            ),
          ),
          if (r.played > 0)
            Pill(
              label: percent(r.winRate),
              color: r.winRate >= 0.5 ? p.success : p.danger,
            ),
          Icon(Icons.chevron_right_rounded, color: p.textDim),
        ],
      ),
    );
  }
}

/// Full statistics of one player (guest or yourself).
class PlayerStatsScreen extends ConsumerWidget {
  const PlayerStatsScreen({super.key, required this.player});
  final Player player;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final all = ref.watch(matchesProvider).value ?? const <MatchRecord>[];
    final stats = computeStats(all, player.id);
    final streaks = computeStreaks(all, player.id);
    final h2h = computeHeadToHead(all, player.id);
    final recent = all
        .where((m) => m.sideOf(player.id) != null)
        .take(5)
        .toList();

    return AppScaffold(
      title: 'آمار بازیکن',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Center(
            child: Avatar(
              animal: player.animal,
              photoPath: player.photoPath,
              size: 92,
              ring: p.primary,
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Text(
              player.displayName,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              _tile(context, 'بازی', faDigits(stats.played), p.primary),
              const SizedBox(width: 8),
              _tile(context, 'برد', faDigits(stats.wins), p.success),
              const SizedBox(width: 8),
              _tile(context, 'باخت', faDigits(stats.losses), p.danger),
              const SizedBox(width: 8),
              _tile(
                context,
                'درصد برد',
                stats.played == 0 ? '–' : percent(stats.wins / stats.played),
                p.gold,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _tile(
                context,
                'روند فعلی',
                streaks.current == 0
                    ? '–'
                    : '${faDigits(streaks.current)} ${streaks.currentIsWin ? 'برد' : 'باخت'}',
                streaks.currentIsWin ? p.success : p.danger,
              ),
              const SizedBox(width: 8),
              _tile(
                context,
                'بهترین برد پیاپی',
                faDigits(streaks.bestWin),
                p.success,
              ),
            ],
          ),
          SectionTitle('به تفکیک بازی'),
          if (stats.byGame.isEmpty)
            const EmptyState(
              icon: Icons.bar_chart_rounded,
              text: 'هنوز بازی تمام‌شده‌ای نیست',
            ),
          for (final e in stats.byGame.entries)
            AppCard(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Text(
                    gameById(e.key).emoji,
                    style: const TextStyle(fontSize: 22),
                  ),
                  const SizedBox(width: 10),
                  Expanded(child: Text(gameById(e.key).title)),
                  Text(
                    '${faDigits(e.value.wins)} برد / ${faDigits(e.value.losses)} باخت',
                    style: TextStyle(color: p.textDim, fontSize: 12.5),
                  ),
                  const SizedBox(width: 8),
                  Pill(
                    label: percent(e.value.wins / e.value.played),
                    color: e.value.wins * 2 >= e.value.played
                        ? p.success
                        : p.danger,
                  ),
                ],
              ),
            ),
          SectionTitle('رودررو با بازیکنان'),
          if (h2h.isEmpty)
            const EmptyState(
              icon: Icons.people_outline_rounded,
              text: 'هنوز مقابل بازیکن شناخته‌شده‌ای بازی نکرده‌اید',
            ),
          for (final h in h2h.take(10))
            AppCard(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      h.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${faDigits(h.wins)}',
                    style: TextStyle(
                      color: p.success,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text('  -  ', style: TextStyle(color: p.textDim)),
                  Text(
                    '${faDigits(h.losses)}',
                    style: TextStyle(
                      color: p.danger,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          SectionTitle('بازی‌های اخیر'),
          if (recent.isEmpty)
            const EmptyState(
              icon: Icons.history_rounded,
              text: 'بازی‌ای ثبت نشده',
            ),
          for (final m in recent)
            MatchTile(
              match: m,
              myPlayerId: player.id,
              onTap: () => pushScreen<void>(
                context,
                m.finished
                    ? MatchDetailScreen(matchId: m.id)
                    : ScoringScreen(matchId: m.id),
              ),
            ),
          const AppFooter(),
        ],
      ),
    );
  }

  Widget _tile(BuildContext context, String label, String value, Color c) {
    final p = context.pal;
    return Expanded(
      child: AppCard(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        child: Column(
          children: [
            Text(
              value,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: c,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textDim, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
