import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/profile/edit_player_screen.dart';
import 'package:gundiness/features/profile/stats_screen.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/services/repositories.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class PlayersScreen extends ConsumerWidget {
  const PlayersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final players = ref.watch(playersProvider).value ?? const <Player>[];
    final teams = ref.watch(teamsProvider).value ?? const <Team>[];
    final byId = {for (final pl in players) pl.id: pl};

    return DefaultTabController(
      length: 2,
      child: AppScaffold(
        title: 'بازیکنان و تیم‌ها',
        body: Column(
          children: [
            const TabBar(
              tabs: [
                Tab(text: 'بازیکنان'),
                Tab(text: 'تیم‌ها'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      PrimaryButton(
                        label: 'بازیکن جدید',
                        icon: Icons.person_add_alt_1_rounded,
                        onPressed: () async {
                          await pushScreen<bool>(
                            context,
                            const EditPlayerScreen(),
                          );
                          ref.invalidate(playersProvider);
                        },
                      ),
                      const SizedBox(height: 12),
                      for (final pl in players)
                        AppCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          onTap: () async {
                            await pushScreen<bool>(
                              context,
                              EditPlayerScreen(player: pl),
                            );
                            ref.invalidate(playersProvider);
                          },
                          child: Row(
                            children: [
                              Avatar(
                                animal: pl.animal,
                                photoPath: pl.photoPath,
                                size: 44,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  pl.displayName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              if (pl.isSelf)
                                const Pill(label: 'شما', color: Colors.blue),
                              IconButton(
                                tooltip: 'آمار',
                                icon: Icon(
                                  Icons.bar_chart_rounded,
                                  color: p.primary,
                                ),
                                onPressed: () => pushScreen<void>(
                                  context,
                                  PlayerStatsScreen(player: pl),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      PrimaryButton(
                        label: 'تیم جدید',
                        icon: Icons.group_add_rounded,
                        onPressed: () => _editTeam(context, ref, null, players),
                      ),
                      const SizedBox(height: 12),
                      if (teams.isEmpty)
                        const EmptyState(
                          icon: Icons.groups_2_outlined,
                          text: 'هنوز تیمی نساخته‌اید',
                        ),
                      for (final t in teams)
                        AppCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          onTap: () => _editTeam(context, ref, t, players),
                          child: Row(
                            children: [
                              SideAvatars(
                                players: [
                                  for (final id in t.memberIds)
                                    if (byId[id] != null)
                                      MatchPlayer.fromPlayer(byId[id]!),
                                ],
                                size: 38,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      t.name,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      '${faDigits(t.memberIds.length)} عضو',
                                      style: TextStyle(
                                        color: p.textDim,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: p.textDim,
                              ),
                            ],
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

  Future<void> _editTeam(
    BuildContext context,
    WidgetRef ref,
    Team? team,
    List<Player> players,
  ) async {
    final user = ref.read(authProvider);
    if (user == null) return;
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.pal.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _TeamEditorSheet(team: team, players: players),
    );
    final repo = ref.read(playerRepoProvider);
    if (result is Team) {
      await repo.saveTeam(
        Team(
          id: result.id,
          ownerUserId: user.id,
          name: result.name,
          memberIds: result.memberIds,
        ),
      );
    } else if (result == 'delete' && team != null) {
      await repo.deleteTeam(team.id);
    } else {
      return;
    }
    ref.invalidate(teamsProvider);
  }
}

class _TeamEditorSheet extends StatefulWidget {
  const _TeamEditorSheet({required this.team, required this.players});
  final Team? team;
  final List<Player> players;

  @override
  State<_TeamEditorSheet> createState() => _TeamEditorSheetState();
}

class _TeamEditorSheetState extends State<_TeamEditorSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.team?.name ?? '',
  );
  late final Set<String> _sel = {...?widget.team?.memberIds};
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.team == null ? 'تیم جدید' : 'ویرایش تیم',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: 24,
              decoration: inputDeco(
                context,
                'نام تیم',
              ).copyWith(counterText: ''),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final pl in widget.players)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _sel.contains(pl.id),
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _sel.add(pl.id);
                        } else {
                          _sel.remove(pl.id);
                        }
                      }),
                      secondary: Avatar(
                        animal: pl.animal,
                        photoPath: pl.photoPath,
                        size: 36,
                      ),
                      title: Text(
                        pl.displayName,
                        style: const TextStyle(fontSize: 14),
                      ),
                    ),
                ],
              ),
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: p.danger, fontSize: 12.5)),
            const SizedBox(height: 8),
            Row(
              children: [
                if (widget.team != null)
                  TextButton(
                    onPressed: () => Navigator.pop(context, 'delete'),
                    child: Text('حذف تیم', style: TextStyle(color: p.danger)),
                  ),
                const Spacer(),
                FilledButton(
                  onPressed: () {
                    final name = _name.text.trim();
                    if (name.isEmpty) {
                      setState(() => _error = 'نام تیم را وارد کنید');
                      return;
                    }
                    if (_sel.length < 2) {
                      setState(() => _error = 'حداقل دو عضو انتخاب کنید');
                      return;
                    }
                    Navigator.pop(
                      context,
                      Team(
                        id: widget.team?.id ?? PlayerRepository.newId(),
                        ownerUserId: widget.team?.ownerUserId ?? '',
                        name: name,
                        memberIds: _sel.toList(),
                      ),
                    );
                  },
                  child: const Text('ذخیره'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
