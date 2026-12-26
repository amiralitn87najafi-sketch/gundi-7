import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/engine/pingpong.dart';
import 'package:gundiness/core/engine/rounds.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/name_rules.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/core/networking/local_rooms.dart';
import 'package:gundiness/core/networking/nearby_transport.dart';
import 'package:gundiness/core/networking/room_service.dart';
import 'package:gundiness/features/profile/edit_player_screen.dart';
import 'package:gundiness/features/rooms/room_flow.dart';
import 'package:gundiness/features/rooms/room_lobby_screen.dart';
import 'package:gundiness/features/scoreboard/scoring_screen.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

String sideNameFor(List<Player> ps, List<Team> teams) {
  if (ps.isEmpty) return '';
  if (ps.length == 1) return ps.first.displayName;
  final ids = ps.map((p) => p.id).toSet();
  for (final t in teams) {
    if (t.memberIds.length == ids.length && t.memberIds.every(ids.contains)) {
      return t.name;
    }
  }
  return ps.map((p) => p.name.isEmpty ? p.displayName : p.name).join(' و ');
}

class NewMatchScreen extends ConsumerStatefulWidget {
  const NewMatchScreen({super.key, this.gameId = 'pingpong'});
  final String gameId;

  @override
  ConsumerState<NewMatchScreen> createState() => _NewMatchScreenState();
}

class _NewMatchScreenState extends ConsumerState<NewMatchScreen> {
  late String _game = widget.gameId;
  PingPongConfig _pp = const PingPongConfig();
  RoundsConfig _rc = const RoundsConfig();
  final List<List<Player>> _sides = [];
  final TextEditingController _customName = TextEditingController();
  String? _customId;
  bool _busy = false;
  bool _online = false;
  String _method = 'auto';

  @override
  void initState() {
    super.initState();
    _applyGame(_game);
  }

  @override
  void dispose() {
    _customName.dispose();
    super.dispose();
  }

  /// Side-count limits per game: (min, max).
  (int, int) _sideRange(String g) {
    switch (g) {
      case 'hokm':
        return (2, 3);
      case 'chaharbarg':
        return (2, 4);
      case 'custom':
        return (2, 6);
      default:
        return (2, 2);
    }
  }

  int get _sideCount => _game == 'pingpong' ? 2 : _rc.sideCount;

  /// Switch game: load the last used rules for it (or its defaults).
  void _applyGame(String id) {
    _game = id;
    _customId = null;
    Map<String, dynamic>? saved;
    try {
      final raw = ref.read(prefsProvider).getString('rules_$id');
      if (raw != null) saved = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    if (id == 'pingpong') {
      _pp = saved != null
          ? PingPongConfig.fromJson(saved)
          : const PingPongConfig();
    } else {
      _rc = saved != null
          ? RoundsConfig.fromJson(saved)
          : RoundsConfig.forGame(id);
      final r = _sideRange(id);
      if (_rc.sideCount < r.$1 || _rc.sideCount > r.$2) {
        _rc = _rc.copyWith(sideCount: _rc.sideCount.clamp(r.$1, r.$2).toInt());
      }
      _customName.text = id == 'custom' ? (_rc.title ?? '') : '';
    }
    _resizeSides(_sideCount);
  }

  void _resizeSides(int n) {
    if (_sides.isEmpty) {
      _sides.add([ref.read(authProvider)!.player]);
    }
    while (_sides.length < n) {
      _sides.add([]);
    }
    while (_sides.length > n) {
      _sides.removeLast();
    }
  }

  Future<void> _pick(int side) async {
    final blocked = <String>{
      for (var i = 0; i < _sides.length; i++)
        if (i != side) ..._sides[i].map((p) => p.id),
    };
    final result = await showModalBottomSheet<List<Player>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.pal.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => PlayerPickerSheet(
        title: 'بازیکنان طرف ${kSideLabels[side % kSideLabels.length]}',
        initial: _sides[side],
        blockedIds: blocked,
      ),
    );
    if (result == null) return;
    setState(() => _sides[side] = result);
  }

  Future<void> _saveCustom() async {
    final user = ref.read(authProvider);
    final name = sanitizeName(_customName.text, maxRunes: 30);
    if (user == null) return;
    if (name.isEmpty) {
      toast(context, 'ابتدا نام بازی را وارد کنید');
      return;
    }
    final id = await ref
        .read(customGameRepoProvider)
        .save(
          id: _customId,
          ownerUserId: user.id,
          name: name,
          config: _rc.copyWith(title: name),
        );
    ref.invalidate(customGamesProvider);
    if (!mounted) return;
    setState(() => _customId = id);
    toast(context, 'قانون بازی ذخیره شد');
  }

  Future<void> _deleteCustom() async {
    final id = _customId;
    if (id == null) return;
    final ok = await showConfirm(
      context,
      title: 'حذف قانون ذخیره‌شده',
      message: 'این قانون حذف می‌شود. مسابقه‌های قبلی تغییری نمی‌کنند.',
      confirmLabel: 'حذف',
      danger: true,
    );
    if (!ok || !mounted) return;
    await ref.read(customGameRepoProvider).delete(id);
    ref.invalidate(customGamesProvider);
    if (mounted) setState(() => _customId = null);
  }

  /// 'auto' = internet when Firebase is set up, otherwise the local Wi-Fi.
  String get _resolvedMethod {
    if (_method != 'auto') return _method;
    return ref.read(roomServiceProvider) != null ? 'internet' : 'lan';
  }

  String _methodHelp() {
    switch (_method) {
      case 'lan':
        return 'همه گوشی‌ها باید به یک Wi-Fi (بدون نیاز به اینترنت) یا هات‌اسپات همین گوشی وصل باشند. بقیه با کد ۶ نویسه‌ای وارد می‌شوند.';
      case 'nearby':
        return 'بدون Wi-Fi و اینترنت، با Bluetooth و Wi-Fi مستقیم؛ فقط اندروید، گوشی‌ها نزدیک هم. Bluetooth و مکان (GPS) را روشن کنید.';
      case 'internet':
        return 'از طریق Firebase؛ نیاز به اینترنت و تنظیمات آنلاین. بقیه با کد ۸ نویسه‌ای وارد می‌شوند.';
      default:
        return 'اگر تنظیمات آنلاین انجام شده باشد از اینترنت، وگرنه از Wi-Fi محلی استفاده می‌شود. هر نفر فقط دکمه‌های طرف خودش را می‌بیند.';
    }
  }

  Future<void> _createRoom() async {
    final isPP = _game == 'pingpong';
    final customTitle = sanitizeName(_customName.text, maxRunes: 30);
    if (_game == 'custom' && customTitle.isEmpty) {
      toast(context, 'نام بازی را وارد کنید');
      return;
    }
    final method = _resolvedMethod;
    final user = ref.read(authProvider);
    if (user == null) return;
    final svc = method == 'internet'
        ? await requireRoomService(context, ref)
        : null;
    if (!mounted || (method == 'internet' && svc == null)) return;
    setState(() => _busy = true);
    try {
      final Map<String, dynamic> cfg = isPP
          ? _pp.toJson()
          : (_game == 'custom' ? _rc.copyWith(title: customTitle) : _rc)
                .toJson();
      await ref.read(prefsProvider).setString('rules_$_game', jsonEncode(cfg));
      final title = _game == 'custom' ? customTitle : gameById(_game).title;
      if (svc != null) {
        final room = await svc.createRoom(
          gameType: _game,
          rules: cfg,
          sideCount: _sideCount,
          title: title,
          name: user.player.name,
          animal: user.player.animal,
        );
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => RoomLobbyScreen(roomId: room.roomId),
          ),
        );
      } else {
        final link = await createLocalHost(
          registry: ref.read(localRoomsProvider),
          uid: localUid(ref.read(prefsProvider)),
          method: method == 'nearby' ? LocalMethod.nearby : LocalMethod.lan,
          name: user.player.name,
          animal: user.player.animal,
          gameType: _game,
          rules: cfg,
          sideCount: _sideCount,
          title: title,
        );
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => RoomLobbyScreen(roomId: link.roomId, link: link),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        toast(context, onlineErrorText(e));
      }
    }
  }

  Future<void> _start() async {
    if (_online) return _createRoom();
    final isPP = _game == 'pingpong';
    final n = _sideCount;
    if (_sides.length < n || _sides.take(n).any((s) => s.isEmpty)) {
      toast(context, 'برای هر طرف حداقل یک بازیکن انتخاب کنید');
      return;
    }
    final customTitle = sanitizeName(_customName.text, maxRunes: 30);
    if (_game == 'custom' && customTitle.isEmpty) {
      toast(context, 'نام بازی را وارد کنید');
      return;
    }
    final user = ref.read(authProvider);
    if (user == null) return;
    setState(() => _busy = true);
    final nav = Navigator.of(context);
    final teams = await ref.read(teamsProvider.future);
    final Map<String, dynamic> cfg = isPP
        ? _pp.toJson()
        : (_game == 'custom' ? _rc.copyWith(title: customTitle) : _rc).toJson();
    await ref.read(prefsProvider).setString('rules_$_game', jsonEncode(cfg));
    final match = await ref
        .read(matchRepoProvider)
        .createMatch(
          ownerUserId: user.id,
          gameType: _game,
          config: cfg,
          sides: [
            for (var i = 0; i < n; i++)
              MatchSide(
                index: i,
                name: sideNameFor(_sides[i], teams),
                players: _sides[i].map(MatchPlayer.fromPlayer).toList(),
              ),
          ],
        );
    ref.invalidate(matchesProvider);
    nav.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => ScoringScreen(matchId: match.id)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppScaffold(
      title: 'تنظیمات مسابقه',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final g in kGames)
                ChoiceChip(
                  label: Text('${g.emoji} ${g.title}'),
                  selected: _game == g.id,
                  onSelected: (_) => setState(() => _applyGame(g.id)),
                ),
            ],
          ),
          SectionTitle('حالت ثبت امتیاز'),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                icon: Icon(Icons.smartphone_rounded),
                label: Text('تک‌گوشی'),
              ),
              ButtonSegment(
                value: true,
                icon: Icon(Icons.devices_rounded),
                label: Text('چندگوشی'),
              ),
            ],
            selected: {_online},
            onSelectionChanged: (s) => setState(() => _online = s.first),
          ),
          if (_online) ...[
            const SizedBox(height: 10),
            Text(
              'روش اتصال',
              style: TextStyle(color: p.textDim, fontSize: 12.5),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                ChoiceChip(
                  label: const Text('خودکار (پیشنهادی)'),
                  selected: _method == 'auto',
                  onSelected: (_) => setState(() => _method = 'auto'),
                ),
                ChoiceChip(
                  label: const Text('اینترنت'),
                  selected: _method == 'internet',
                  onSelected: (_) => setState(() => _method = 'internet'),
                ),
                ChoiceChip(
                  label: const Text('Wi-Fi محلی / هات‌اسپات'),
                  selected: _method == 'lan',
                  onSelected: (_) => setState(() => _method = 'lan'),
                ),
                if (kNearbyAvailable && nearbySupportedHere)
                  ChoiceChip(
                    label: const Text('Nearby (Bluetooth و Wi-Fi مستقیم)'),
                    selected: _method == 'nearby',
                    onSelected: (_) => setState(() => _method = 'nearby'),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _methodHelp(),
                style: TextStyle(color: p.textDim, fontSize: 12, height: 1.7),
              ),
            ),
          ] else ...[
            SectionTitle('بازیکنان'),
            _sidesGrid(context, _sideCount),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'برای بازی تیمی، چند بازیکن برای یک طرف انتخاب کنید.',
                style: TextStyle(color: p.textDim, fontSize: 12),
              ),
            ),
          ],
          SectionTitle('قوانین'),
          if (_game == 'pingpong')
            ..._pingPongRules(context)
          else
            ..._roundsRules(context),
          const SizedBox(height: 20),
          PrimaryButton(
            label: _online ? 'ساخت اتاق' : 'شروع مسابقه',
            icon: Icons.play_arrow_rounded,
            busy: _busy,
            onPressed: _start,
          ),
        ],
      ),
    );
  }

  Widget _sidesGrid(BuildContext context, int n) {
    final cols = n <= 3 ? n : 2;
    final width =
        (MediaQuery.of(context).size.width - 32 - 10.0 * (cols - 1)) / cols;
    return Wrap(
      textDirection: TextDirection.ltr,
      spacing: 10,
      runSpacing: 10,
      children: [
        for (var i = 0; i < n; i++)
          SizedBox(width: width, child: _sideBox(context, i, _sides[i])),
      ],
    );
  }

  List<Widget> _pingPongRules(BuildContext context) {
    final p = context.pal;
    return [
      Text(
        'تعداد ست‌ها (بهترین از)',
        style: TextStyle(color: p.textDim, fontSize: 12.5),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        children: [
          for (final n in const [1, 3, 5, 7])
            ChoiceChip(
              label: Text(faDigits(n)),
              selected: _pp.bestOf == n,
              onSelected: (_) => setState(
                () => _pp = PingPongConfig(
                  bestOf: n,
                  pointsPerSet: _pp.pointsPerSet,
                  winByTwo: _pp.winByTwo,
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      Text(
        'امتیاز پایان هر ست',
        style: TextStyle(color: p.textDim, fontSize: 12.5),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        children: [
          for (final n in const [7, 11, 15, 21])
            ChoiceChip(
              label: Text(faDigits(n)),
              selected: _pp.pointsPerSet == n,
              onSelected: (_) => setState(
                () => _pp = PingPongConfig(
                  bestOf: _pp.bestOf,
                  pointsPerSet: n,
                  winByTwo: _pp.winByTwo,
                ),
              ),
            ),
        ],
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('اختلاف ۲ امتیاز برای بردن ست'),
        subtitle: Text(
          'در تساوی بازی تا اختلاف دو امتیاز ادامه دارد',
          style: TextStyle(color: p.textDim, fontSize: 12),
        ),
        value: _pp.winByTwo,
        onChanged: (v) => setState(
          () => _pp = PingPongConfig(
            bestOf: _pp.bestOf,
            pointsPerSet: _pp.pointsPerSet,
            winByTwo: v,
          ),
        ),
      ),
    ];
  }

  int _targetStep() {
    switch (_game) {
      case 'hokm':
      case 'backgammon':
        return 1;
      case 'shelem':
        return 50;
      default:
        return 10;
    }
  }

  List<Widget> _roundsRules(BuildContext context) {
    final p = context.pal;
    final range = _sideRange(_game);
    final custom = _game == 'custom';
    final customs =
        ref.watch(customGamesProvider).value ?? const <CustomGame>[];
    return [
      if (custom) ...[
        if (customs.isNotEmpty) ...[
          Text(
            'قانون‌های ذخیره‌شده',
            style: TextStyle(color: p.textDim, fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final cg in customs)
                ChoiceChip(
                  label: Text(cg.name),
                  selected: _customId == cg.id,
                  onSelected: (_) => setState(() {
                    _customId = cg.id;
                    _rc = cg.config;
                    _customName.text = cg.name;
                    _resizeSides(_rc.sideCount);
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _customName,
          maxLength: 30,
          decoration: inputDeco(context, 'نام بازی').copyWith(counterText: ''),
        ),
        const SizedBox(height: 8),
      ],
      if (range.$1 != range.$2)
        _Stepper(
          label: custom ? 'تعداد بازیکنان/تیم‌ها' : 'تعداد طرف‌ها',
          value: _rc.sideCount,
          min: range.$1,
          max: range.$2,
          step: 1,
          onChanged: (v) => setState(() {
            _rc = _rc.copyWith(sideCount: v);
            _resizeSides(v);
          }),
        ),
      if (custom) ...[
        const SizedBox(height: 6),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'target', label: Text('امتیاز هدف')),
            ButtonSegment(value: 'rounds', label: Text('تعداد دور')),
            ButtonSegment(value: 'manual', label: Text('پایان دستی')),
          ],
          selected: {_rc.endMode},
          onSelectionChanged: (s) =>
              setState(() => _rc = _rc.copyWith(endMode: s.first)),
        ),
        const SizedBox(height: 6),
      ],
      if (_rc.endMode == 'target')
        _Stepper(
          label: 'امتیاز هدف',
          value: _rc.target,
          min: 1,
          max: 9999,
          step: _targetStep(),
          onChanged: (v) => setState(() => _rc = _rc.copyWith(target: v)),
        ),
      if (_rc.endMode == 'rounds')
        _Stepper(
          label: 'تعداد دورها',
          value: _rc.roundsLimit,
          min: 1,
          max: 99,
          step: 1,
          onChanged: (v) => setState(() => _rc = _rc.copyWith(roundsLimit: v)),
        ),
      for (var i = 0; i < _rc.resultTypes.length; i++)
        _Stepper(
          label: 'امتیاز «${_rc.resultTypes[i].label}»',
          value: _rc.resultTypes[i].points,
          min: 1,
          max: 20,
          step: 1,
          onChanged: (v) => setState(() {
            final list = [..._rc.resultTypes];
            list[i] = ResultType(list[i].label, v);
            _rc = _rc.copyWith(resultTypes: list);
          }),
        ),
      if (_rc.contract)
        _Stepper(
          label: 'امتیاز شلم (همه دست‌ها)',
          value: _rc.slamPoints,
          min: 165,
          max: 1000,
          step: 5,
          onChanged: (v) => setState(() => _rc = _rc.copyWith(slamPoints: v)),
        ),
      if (custom) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('امتیاز کمتر برنده است'),
          value: _rc.lowerWins,
          onChanged: (v) => setState(() => _rc = _rc.copyWith(lowerWins: v)),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('امتیاز منفی مجاز است'),
          value: _rc.allowNegative,
          onChanged: (v) =>
              setState(() => _rc = _rc.copyWith(allowNegative: v)),
        ),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _saveCustom,
                icon: const Icon(Icons.save_outlined),
                label: Text(
                  _customId == null ? 'ذخیره قانون' : 'به‌روزرسانی قانون',
                ),
              ),
            ),
            if (_customId != null) ...[
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'حذف قانون',
                onPressed: _deleteCustom,
                icon: Icon(Icons.delete_outline_rounded, color: p.danger),
              ),
            ],
          ],
        ),
      ],
      if (_game == 'chaharbarg')
        _hint(
          context,
          'میان‌برهای ثبت: خاج بیشتر ۷، ده خشت ۳، دوی خاج ۲، هر آس ۱، هر سرباز ۱، هر سور ۵ (طبق قوانین رایج پاسور؛ در هر دور قابل ویرایش).',
        ),
      if (_game == 'hokm')
        _hint(
          context,
          'طبق قانون رایج: برد دست ۱ امتیاز، کوت ۲، کوت حاکم ۳؛ اولین تیم به ۷ امتیاز برنده است. همه مقادیر قابل تغییرند.',
        ),
      if (_game == 'shelem')
        _hint(
          context,
          'قرارداد از ۱۰۰ تا ۱۶۵ (مضرب ۵). هدف مسابقه در تورنمنت‌ها متفاوت است؛ مقدار آن را تنظیم کنید.',
        ),
    ];
  }

  Widget _hint(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      text,
      style: TextStyle(color: context.pal.textDim, fontSize: 12, height: 1.6),
    ),
  );

  Widget _sideBox(BuildContext context, int i, List<Player> players) {
    final p = context.pal;
    final color = p.sideColor(i);
    return AppCard(
      onTap: () => _pick(i),
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          Pill(label: kSideLabels[i % kSideLabels.length], color: color),
          const SizedBox(height: 10),
          if (players.isEmpty) ...[
            Icon(Icons.person_add_alt_1_rounded, color: p.textDim, size: 34),
            const SizedBox(height: 6),
            Text(
              'انتخاب بازیکن',
              style: TextStyle(color: p.textDim, fontSize: 12.5),
            ),
          ] else ...[
            SideAvatars(
              players: players.map(MatchPlayer.fromPlayer).toList(),
              size: 42,
              ring: color,
            ),
            const SizedBox(height: 8),
            for (final pl in players)
              Text(
                pl.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.onChanged,
  });

  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          RoundButton(
            icon: Icons.remove_rounded,
            color: p.primary,
            filled: false,
            size: 38,
            onPressed: value - step >= min
                ? () => onChanged(value - step)
                : null,
          ),
          SizedBox(
            width: 70,
            child: Text(
              faDigits(value),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
          ),
          RoundButton(
            icon: Icons.add_rounded,
            color: p.primary,
            filled: false,
            size: 38,
            onPressed: value + step <= max
                ? () => onChanged(value + step)
                : null,
          ),
        ],
      ),
    );
  }
}

class PlayerPickerSheet extends ConsumerStatefulWidget {
  const PlayerPickerSheet({
    super.key,
    required this.title,
    required this.initial,
    required this.blockedIds,
  });

  final String title;
  final List<Player> initial;
  final Set<String> blockedIds;

  @override
  ConsumerState<PlayerPickerSheet> createState() => _PlayerPickerSheetState();
}

class _PlayerPickerSheetState extends ConsumerState<PlayerPickerSheet> {
  late final Set<String> _selected = widget.initial.map((p) => p.id).toSet();

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final players = ref.watch(playersProvider).value ?? const <Player>[];
    final teams = ref.watch(teamsProvider).value ?? const <Team>[];
    final maxH = MediaQuery.of(context).size.height * 0.8;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.title,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            const SizedBox(height: 10),
            if (teams.isNotEmpty) ...[
              Text(
                'تیم‌های ذخیره‌شده',
                style: TextStyle(color: p.textDim, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final t in teams)
                    ActionChip(
                      label: Text(t.name),
                      onPressed: () => setState(() {
                        _selected
                          ..clear()
                          ..addAll(
                            t.memberIds.where(
                              (id) => !widget.blockedIds.contains(id),
                            ),
                          );
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final pl in players)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _selected.contains(pl.id),
                      onChanged: widget.blockedIds.contains(pl.id)
                          ? null
                          : (v) => setState(() {
                              if (v == true) {
                                _selected.add(pl.id);
                              } else {
                                _selected.remove(pl.id);
                              }
                            }),
                      secondary: Avatar(
                        animal: pl.animal,
                        photoPath: pl.photoPath,
                        size: 38,
                      ),
                      title: Text(
                        pl.displayName,
                        style: const TextStyle(fontSize: 14),
                      ),
                      subtitle: widget.blockedIds.contains(pl.id)
                          ? const Text(
                              'در طرف دیگر انتخاب شده',
                              style: TextStyle(fontSize: 11),
                            )
                          : (pl.isSelf
                                ? const Text(
                                    'شما',
                                    style: TextStyle(fontSize: 11),
                                  )
                                : null),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await pushScreen<bool>(context, const EditPlayerScreen());
                      ref.invalidate(playersProvider);
                    },
                    icon: const Icon(Icons.person_add_alt_1_rounded),
                    label: const Text('بازیکن جدید'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      final chosen = players
                          .where((pl) => _selected.contains(pl.id))
                          .toList();
                      Navigator.pop(context, chosen);
                    },
                    child: Text('تأیید (${faDigits(_selected.length)} نفر)'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
