import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/features/games/new_match_screen.dart';
import 'package:gundiness/features/history/match_detail_screen.dart';
import 'package:gundiness/features/rooms/join_room_screen.dart';
import 'package:gundiness/features/scoreboard/scoring_screen.dart';
import 'package:gundiness/features/settings/general_settings_screen.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/match_tile.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final account = ref.watch(authProvider);
    if (account == null) return const SizedBox.shrink();
    final matches = ref.watch(matchesProvider).value ?? const <MatchRecord>[];
    final active = matches.where((m) => !m.finished).toList();
    final recent = matches.take(3).toList();
    final myId = account.player.id;

    return AppScaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'تنظیمات',
                onPressed: () =>
                    pushScreen<void>(context, const GeneralSettingsScreen()),
                icon: const Icon(Icons.settings_outlined),
              ),
              const Spacer(),
            ],
          ),
          const Center(child: AppLogo()),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'سلام، ${account.player.displayName} 👋',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 4),
          Center(
            child: Text(
              'آماده برای یک بازی هیجان‌انگیز؟',
              style: TextStyle(color: p.textDim, fontSize: 13),
            ),
          ),
          const SizedBox(height: 18),
          if (active.isNotEmpty) ...[
            AppCard(
              color: tint(p.warning, 0.12),
              onTap: () => pushScreen<void>(
                context,
                ScoringScreen(matchId: active.first.id),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.play_circle_fill_rounded,
                    color: p.warning,
                    size: 30,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'ادامه مسابقه نیمه‌تمام',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, color: p.textDim),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          AppCard(
            gradient: LinearGradient(colors: [p.primary, tint(p.primary, 0.7)]),
            padding: const EdgeInsets.all(18),
            onTap: () => pushScreen<void>(context, const NewMatchScreen()),
            child: Row(
              children: [
                const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 40,
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'بازی جدید',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                        ),
                      ),
                      Text(
                        'شروع یک مسابقه جدید',
                        style: TextStyle(color: Colors.white70, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: Colors.white),
              ],
            ),
          ),
          const SizedBox(height: 10),
          AppCard(
            padding: const EdgeInsets.all(16),
            onTap: () => pushScreen<void>(context, const JoinRoomScreen()),
            child: Row(
              children: [
                Icon(Icons.groups_rounded, color: p.primary, size: 34),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ورود به اتاق',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        'با کد اتصال وارد شوید',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: p.textDim),
              ],
            ),
          ),
          SectionTitle('بازی‌های اخیر'),
          if (recent.isEmpty)
            const EmptyState(
              icon: Icons.sports_esports_outlined,
              text: 'هنوز بازی‌ای ثبت نشده. اولین مسابقه را شروع کنید!',
            ),
          for (final m in recent)
            MatchTile(
              match: m,
              myPlayerId: myId,
              onTap: () => pushScreen<void>(
                context,
                m.finished
                    ? MatchDetailScreen(matchId: m.id)
                    : ScoringScreen(matchId: m.id),
              ),
            ),
          SectionTitle('بازی‌ها'),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.92,
            children: [for (final g in kGames) _gameTile(context, g)],
          ),
          const AppFooter(),
        ],
      ),
    );
  }

  Widget _gameTile(BuildContext context, GameDefinition g) {
    final p = context.pal;
    return Opacity(
      opacity: g.available ? 1 : 0.55,
      child: AppCard(
        padding: const EdgeInsets.all(8),
        onTap: () {
          if (g.available) {
            pushScreen<void>(context, NewMatchScreen(gameId: g.id));
          } else {
            toast(context, '«${g.title}» در فاز ۲ اضافه می‌شود');
          }
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(g.emoji, style: const TextStyle(fontSize: 30)),
            const SizedBox(height: 6),
            Text(
              g.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            if (!g.available)
              Text('به‌زودی', style: TextStyle(color: p.textDim, fontSize: 10)),
          ],
        ),
      ),
    );
  }
}
