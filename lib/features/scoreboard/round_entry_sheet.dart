import 'package:flutter/material.dart';
import 'package:gundiness/core/engine/rounds.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class RoundEntryResult {
  const RoundEntryResult(this.deltas, this.label);
  final List<int> deltas;
  final String label;
}

/// Free-points entry with optional quick-add chips (Chaharbarg) and the
/// contract helper (Shelem). All numbers stay editable before saving.
class RoundEntrySheet extends StatefulWidget {
  const RoundEntrySheet({super.key, required this.config, required this.sides});
  final RoundsConfig config;
  final List<MatchSide> sides;

  @override
  State<RoundEntrySheet> createState() => _RoundEntrySheetState();
}

class _RoundEntrySheetState extends State<RoundEntrySheet> {
  late final List<TextEditingController> _cs = [
    for (var i = 0; i < widget.config.sideCount; i++) TextEditingController(),
  ];
  String? _error;

  // contract helper
  int _bidder = 0;
  late int _bid = widget.config.minBid;
  final TextEditingController _made = TextEditingController();
  bool _slam = false;

  RoundsConfig get c => widget.config;

  @override
  void dispose() {
    for (final x in _cs) {
      x.dispose();
    }
    _made.dispose();
    super.dispose();
  }

  void _recomputeContract() {
    final made = parseIntFa(_made.text) ?? 0;
    final d = RoundsEngine.contractDeltas(
      c,
      bidder: _bidder,
      bid: _bid,
      made: made,
      slam: _slam,
    );
    setState(() {
      for (var i = 0; i < d.length; i++) {
        _cs[i].text = d[i] == 0 ? '' : '${d[i]}';
      }
      _error = null;
    });
  }

  void _quickAdd(int side, int points) {
    final cur = parseIntFa(_cs[side].text) ?? 0;
    setState(() {
      _cs[side].text = '${cur + points}';
      _error = null;
    });
  }

  void _save() {
    final deltas = <int>[];
    for (final x in _cs) {
      final t = x.text.trim();
      final v = t.isEmpty ? 0 : parseIntFa(t);
      if (v == null) {
        setState(() => _error = 'فقط عدد وارد کنید');
        return;
      }
      if (v < 0 && !c.allowNegative) {
        setState(() => _error = 'امتیاز منفی برای این بازی مجاز نیست');
        return;
      }
      deltas.add(v);
    }
    if (deltas.every((d) => d == 0)) {
      setState(() => _error = 'حداقل برای یک طرف امتیاز وارد کنید');
      return;
    }
    Navigator.pop(
      context,
      RoundEntryResult(deltas, c.contract ? 'قرارداد ${faDigits(_bid)}' : ''),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final bottom = MediaQuery.of(context).viewInsets.bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.9,
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'ثبت دور جدید',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            if (c.contract) ..._contractHelper(context),
            const SizedBox(height: 12),
            Text(
              'امتیاز هر طرف در این دور',
              style: TextStyle(color: p.textDim, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < c.sideCount; i++) _sideField(context, i),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  _error!,
                  style: TextStyle(color: p.danger, fontSize: 12.5),
                ),
              ),
            const SizedBox(height: 12),
            PrimaryButton(
              label: 'ثبت دور',
              icon: Icons.check_rounded,
              onPressed: _save,
            ),
          ],
        ),
      ),
    );
  }

  Widget _sideField(BuildContext context, int i) {
    final p = context.pal;
    final color = p.sideColor(i);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  widget.sides[i].name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _cs[i],
                  textAlign: TextAlign.center,
                  textDirection: TextDirection.ltr,
                  keyboardType: const TextInputType.numberWithOptions(
                    signed: true,
                  ),
                  onChanged: (_) => setState(() => _error = null),
                  decoration: inputDeco(context, 'امتیاز'),
                ),
              ),
            ],
          ),
          if (c.quickAdds.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 0,
                children: [
                  for (final q in c.quickAdds)
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(
                        '${q.label} ${signed2(q.points)}',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      onPressed: () => _quickAdd(i, q.points),
                    ),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('پاک', style: TextStyle(fontSize: 11.5)),
                    onPressed: () => setState(() => _cs[i].clear()),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  String signed2(int v) => v >= 0 ? '+${faDigits(v)}' : '-${faDigits(-v)}';

  List<Widget> _contractHelper(BuildContext context) {
    final p = context.pal;
    return [
      const SizedBox(height: 12),
      AppCard(
        color: p.cardAlt,
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'کمک‌محاسبه قرارداد',
              style: TextStyle(color: p.textDim, fontSize: 12.5),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (var i = 0; i < c.sideCount; i++)
                  ChoiceChip(
                    label: Text(
                      'قرارداد: ${widget.sides[i].name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    selected: _bidder == i,
                    onSelected: (_) {
                      _bidder = i;
                      _recomputeContract();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                const Text('مقدار قرارداد'),
                const Spacer(),
                RoundButton(
                  icon: Icons.remove_rounded,
                  color: p.primary,
                  filled: false,
                  size: 36,
                  onPressed: _bid > c.minBid
                      ? () {
                          _bid -= c.bidStep;
                          _recomputeContract();
                        }
                      : null,
                ),
                SizedBox(
                  width: 64,
                  child: Text(
                    faDigits(_bid),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                ),
                RoundButton(
                  icon: Icons.add_rounded,
                  color: p.primary,
                  filled: false,
                  size: 36,
                  onPressed: _bid < c.maxBid
                      ? () {
                          _bid += c.bidStep;
                          _recomputeContract();
                        }
                      : null,
                ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('شلم (همه دست‌ها) = ${faDigits(c.slamPoints)}'),
              value: _slam,
              onChanged: (v) {
                _slam = v;
                _recomputeContract();
              },
            ),
            if (!_slam)
              TextField(
                controller: _made,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.number,
                onChanged: (_) => _recomputeContract(),
                decoration: inputDeco(
                  context,
                  'امتیازی که تیم قراردهنده گرفت (از ${faDigits(c.totalPoints)})',
                ),
              ),
            const SizedBox(height: 6),
            Text(
              'اگر قرارداد برده شود تیم قراردهنده همان امتیاز گرفته‌شده را می‌گیرد، وگرنه مقدار قرارداد از او کم می‌شود؛ حریف همان امتیازی را می‌گیرد که برداشته است. اعداد پایین قابل ویرایش‌اند.',
              style: TextStyle(color: p.textDim, fontSize: 11.5, height: 1.6),
            ),
          ],
        ),
      ),
    ];
  }
}
