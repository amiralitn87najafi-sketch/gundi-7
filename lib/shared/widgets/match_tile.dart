import 'package:flutter/material.dart';
import 'package:gundiness/core/engine/games.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class MatchTile extends StatelessWidget {
  const MatchTile({
    super.key,
    required this.match,
    required this.myPlayerId,
    required this.onTap,
  });

  final MatchRecord match;
  final String? myPlayerId;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final g = gameById(match.gameType);
    final score = match.scoreLine;
    final twoSides = match.sides.length == 2;
    final nameA = match.sides.isNotEmpty ? match.sides[0].name : '';
    final nameB = match.sides.length > 1 ? match.sides[1].name : '';

    late final String badgeText;
    late final Color badgeColor;
    if (!match.finished) {
      badgeText = 'در جریان';
      badgeColor = p.warning;
    } else {
      final mine = match.sideOf(myPlayerId);
      if (mine == null) {
        badgeText = 'ثبت‌شده';
        badgeColor = p.textDim;
      } else if (mine == match.winnerSide) {
        badgeText = 'برد';
        badgeColor = p.success;
      } else {
        badgeText = 'باخت';
        badgeColor = p.danger;
      }
    }

    final dimStyle = TextStyle(color: p.textDim, fontSize: 12);
    return AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.cardAlt,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(g.emoji, style: const TextStyle(fontSize: 26)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        match.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    if (match.isOnline)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(start: 6),
                        child: Icon(
                          Icons.wifi_rounded,
                          size: 15,
                          color: p.primary,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                if (twoSides)
                  Row(
                    textDirection: TextDirection.ltr,
                    children: [
                      Flexible(
                        child: Text(
                          nameA,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: dimStyle,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          '${faDigits(score[0])} - ${faDigits(score[1])}',
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            color: p.text,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          nameB,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: dimStyle,
                        ),
                      ),
                    ],
                  )
                else ...[
                  Text(
                    match.sides.map((x) => x.name).join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: dimStyle,
                  ),
                  Text(
                    score.map(faDigits).join(' - '),
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      color: p.text,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  '${formatDayLabel(match.startedDate)} • ${formatClock(match.startedDate)}',
                  style: TextStyle(color: p.textDim, fontSize: 11),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Pill(label: badgeText, color: badgeColor),
          const SizedBox(width: 4),
          Icon(Icons.chevron_right_rounded, color: p.textDim),
        ],
      ),
    );
  }
}
