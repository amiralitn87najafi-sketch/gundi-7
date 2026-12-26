import 'package:flutter/material.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/features/about/about_screen.dart';
import 'package:gundiness/features/players/players_screen.dart';
import 'package:gundiness/features/profile/stats_screen.dart';
import 'package:gundiness/features/settings/account_settings_screen.dart';
import 'package:gundiness/features/settings/general_settings_screen.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class MorePage extends StatelessWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    Widget item(IconData icon, String title, Widget screen) => AppCard(
      margin: const EdgeInsets.only(bottom: 10),
      onTap: () => pushScreen<void>(context, screen),
      child: Row(
        children: [
          Icon(icon, color: p.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: p.textDim),
        ],
      ),
    );

    return AppScaffold(
      title: 'بیشتر',
      showBack: false,
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          item(
            Icons.groups_rounded,
            'بازیکنان و تیم‌ها',
            const PlayersScreen(),
          ),
          item(
            Icons.leaderboard_rounded,
            'آمار و رتبه‌بندی',
            const StatsScreen(),
          ),
          item(
            Icons.manage_accounts_rounded,
            'تنظیمات حساب کاربری',
            const AccountSettingsScreen(),
          ),
          item(
            Icons.tune_rounded,
            'تنظیمات عمومی',
            const GeneralSettingsScreen(),
          ),
          item(
            Icons.info_outline_rounded,
            'درباره برنامه و سازنده',
            const AboutScreen(),
          ),
          const AppFooter(),
        ],
      ),
    );
  }
}
