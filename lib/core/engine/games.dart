class GameDefinition {
  const GameDefinition(
    this.id,
    this.title,
    this.emoji, {
    this.family = 'rounds',
    this.available = true,
  });
  final String id;
  final String title;
  final String emoji;

  /// 'pingpong' (points & sets) or 'rounds' (round-based scoring).
  final String family;
  final bool available;
}

const List<GameDefinition> kGames = [
  GameDefinition('pingpong', 'تنیس روی میز', '🏓', family: 'pingpong'),
  GameDefinition('hokm', 'حکم', '🃏'),
  GameDefinition('chaharbarg', 'چهاربرگ', '🎴'),
  GameDefinition('shelem', 'شلم', '♠️'),
  GameDefinition('backgammon', 'تخته‌نرد', '🎲'),
  GameDefinition('custom', 'بازی سفارشی', '⚙️'),
];

GameDefinition gameById(String id) {
  for (final g in kGames) {
    if (g.id == id) return g;
  }
  return kGames.first;
}

/// Side labels / colour names (colour order matches Palette.sideColor).
const List<String> kSideLabels = [
  'آبی',
  'قرمز',
  'سبز',
  'نارنجی',
  'بنفش',
  'فیروزه‌ای',
];
