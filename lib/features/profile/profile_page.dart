import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/history/match_detail_screen.dart';
import 'package:gundiness/features/profile/edit_player_screen.dart';
import 'package:gundiness/features/profile/stats_screen.dart';
import 'package:gundiness/features/scoreboard/scoring_screen.dart';
import 'package:gundiness/features/settings/account_settings_screen.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/match_tile.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final account = ref.watch(authProvider);
    if (account == null) return const SizedBox.shrink();
    final me = account.player;
    final all = ref.watch(matchesProvider).value ?? const <MatchRecord>[];
    final stats = computeStats(all, me.id);
    final mine = all.where((m) => m.sideOf(me.id) != null).take(3).toList();
    final created = DateTime.fromMillisecondsSinceEpoch(account.createdAt);

    return AppScaffold(
      title: 'پروفایل',
      showBack: false,
      actions: [
        IconButton(
          tooltip: 'تنظیمات حساب',
          onPressed: () =>
              pushScreen<void>(context, const AccountSettingsScreen()),
          icon: const Icon(Icons.settings_outlined),
        ),
      ],
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(colors: [p.primary, p.gold]),
                  ),
                  child: Avatar(
                    animal: me.animal,
                    photoPath: me.photoPath,
                    size: 104,
                  ),
                ),
                PositionedDirectional(
                  end: -2,
                  bottom: -2,
                  child: RoundButton(
                    icon: Icons.edit_rounded,
                    color: p.primary,
                    size: 36,
                    onPressed: () =>
                        pushScreen<bool>(context, EditPlayerScreen(player: me)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              me.displayName,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          Center(
            child: Text(
              '@${account.username}',
              textDirection: TextDirection.ltr,
              style: TextStyle(color: p.textDim),
            ),
          ),
          Center(
            child: Text(
              'عضویت: ${formatJalaliDate(created)}',
              style: TextStyle(color: p.textDim, fontSize: 12),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              _tile(
                context,
                Icons.sports_esports_rounded,
                'کل بازی‌ها',
                stats.played,
                p.primary,
              ),
              const SizedBox(width: 8),
              _tile(
                context,
                Icons.close_rounded,
                'باخت',
                stats.losses,
                p.danger,
              ),
              const SizedBox(width: 8),
              _tile(
                context,
                Icons.emoji_events_rounded,
                'برد',
                stats.wins,
                p.success,
              ),
            ],
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () =>
                pushScreen<void>(context, PlayerStatsScreen(player: me)),
            icon: const Icon(Icons.insights_rounded),
            label: const Text('آمار کامل و رودررو'),
          ),
          SectionTitle('آمار به تفکیک بازی'),
          AppCard(child: _GameBars(stats: stats.byGame)),
          SectionTitle('بازی‌های اخیر'),
          if (mine.isEmpty)
            const EmptyState(
              icon: Icons.history_rounded,
              text: 'هنوز بازی‌ای ثبت نشده',
            ),
          for (final m in mine)
            MatchTile(
              match: m,
              myPlayerId: me.id,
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

  Widget _tile(
    BuildContext context,
    IconData icon,
    String label,
    int v,
    Color c,
  ) {
    final p = context.pal;
    return Expanded(
      child: AppCard(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          children: [
            Icon(icon, color: c),
            const SizedBox(height: 4),
            Text(
              faDigits(v),
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            ),
            Text(label, style: TextStyle(color: p.textDim, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

class _GameBars extends StatelessWidget {
  const _GameBars({required this.stats});
  final Map<String, GameStat> stats;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    if (stats.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Center(
          child: Text(
            'پس از پایان اولین مسابقه، آمار اینجا نمایش داده می‌شود',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.textDim, fontSize: 12.5),
          ),
        ),
      );
    }
    var maxV = 1;
    for (final g in stats.values) {
      maxV = math.max(maxV, math.max(g.wins, g.losses));
    }
    const h = 110.0;
    Widget bar(int v, Color c) => Container(
      width: 18,
      height: math.max(4, h * v / maxV),
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final e in stats.entries)
              Column(
                children: [
                  SizedBox(
                    height: h,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        bar(e.value.wins, p.success),
                        const SizedBox(width: 4),
                        bar(e.value.losses, p.danger),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    gameById(e.key).emoji,
                    style: const TextStyle(fontSize: 20),
                  ),
                  Text(
                    gameById(e.key).title,
                    style: TextStyle(color: p.textDim, fontSize: 11),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.circle, size: 9, color: p.success),
            const SizedBox(width: 4),
            Text('برد', style: TextStyle(color: p.textDim, fontSize: 12)),
            const SizedBox(width: 16),
            Icon(Icons.circle, size: 9, color: p.danger),
            const SizedBox(width: 4),
            Text('باخت', style: TextStyle(color: p.textDim, fontSize: 12)),
          ],
        ),
      ],
    );
  }
}
