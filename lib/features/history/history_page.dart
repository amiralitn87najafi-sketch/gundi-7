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

class HistoryPage extends ConsumerStatefulWidget {
  const HistoryPage({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  int _filter = 0; // 0 all, 1 wins, 2 losses
  String _query = '';
  String? _game; // null = all games
  int? _days; // null = all time
  bool _newestFirst = true;

  bool _matches(MatchRecord m, String myId) {
    if (_game != null && m.gameType != _game) return false;
    if (_filter != 0) {
      if (!m.finished) return false;
      final mine = m.sideOf(myId);
      if (mine == null) return false;
      final win = mine == m.winnerSide;
      if (_filter == 1 && !win) return false;
      if (_filter == 2 && win) return false;
    }
    final q = _query.trim();
    if (q.isEmpty) return true;
    final hay = StringBuffer(m.title);
    for (final s in m.sides) {
      hay.write(' ${s.name}');
      for (final pl in s.players) {
        hay.write(' ${pl.displayName}');
      }
    }
    return hay.toString().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final account = ref.watch(authProvider);
    if (account == null) return const SizedBox.shrink();
    final async = ref.watch(matchesProvider);
    final all = async.value ?? const <MatchRecord>[];
    final myId = account.player.id;
    final list = filterByDays(
      all,
      _days,
    ).where((m) => _matches(m, myId)).toList();
    if (!_newestFirst) list.sort((a, b) => a.startedAt.compareTo(b.startedAt));
    final stats = computeStats(all, myId);

    return AppScaffold(
      title: 'تاریخچه',
      showBack: false,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: inputDeco(
                context,
                'جست‌وجو (بازیکن، تیم یا بازی)',
              ).copyWith(prefixIcon: const Icon(Icons.search_rounded)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final e in const [
                  [0, 'همه'],
                  [1, 'بردها'],
                  [2, 'باخت‌ها'],
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(e[1] as String),
                      selected: _filter == e[0],
                      onSelected: (_) => setState(() => _filter = e[0] as int),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              children: [
                for (final e in const <(String, int?)>[
                  ('همه زمان‌ها', null),
                  ('امروز', 1),
                  ('۷ روز اخیر', 7),
                  ('۳۰ روز اخیر', 30),
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(e.$1),
                      selected: _days == e.$2,
                      onSelected: (_) => setState(() => _days = e.$2),
                    ),
                  ),
                ActionChip(
                  avatar: Icon(
                    _newestFirst
                        ? Icons.arrow_downward_rounded
                        : Icons.arrow_upward_rounded,
                    size: 16,
                  ),
                  label: Text(_newestFirst ? 'جدیدترین' : 'قدیمی‌ترین'),
                  onPressed: () => setState(() => _newestFirst = !_newestFirst),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 46,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              children: [
                for (final g in kGames)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: FilterChip(
                      label: Text('${g.emoji} ${g.title}'),
                      selected: _game == g.id,
                      onSelected: (v) =>
                          setState(() => _game = v ? g.id : null),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: async.isLoading && all.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : list.isEmpty
                ? const Center(
                    child: EmptyState(
                      icon: Icons.history_rounded,
                      text: 'مسابقه‌ای پیدا نشد',
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    children: [
                      for (final m in list)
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
                    ],
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: AppCard(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              child: Row(
                children: [
                  _stat(context, 'کل بازی‌ها', stats.played, p.text),
                  _stat(context, 'بردها', stats.wins, p.success),
                  _stat(context, 'باخت‌ها', stats.losses, p.danger),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(BuildContext context, String label, int v, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(
            faDigits(v),
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
          Text(
            label,
            style: TextStyle(color: context.pal.textDim, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
