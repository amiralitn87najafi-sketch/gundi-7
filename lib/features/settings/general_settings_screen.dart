import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/constants.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/rooms/online_settings_screen.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class GeneralSettingsScreen extends ConsumerWidget {
  const GeneralSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final mode = ref.watch(themeModeProvider);
    return AppScaffold(
      title: 'تنظیمات عمومی',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'تم برنامه',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          const SizedBox(height: 10),
          SegmentedButton<ThemeMode>(
            segments: const [
              ButtonSegment(value: ThemeMode.system, label: Text('سیستم')),
              ButtonSegment(value: ThemeMode.light, label: Text('روشن')),
              ButtonSegment(value: ThemeMode.dark, label: Text('تیره')),
            ],
            selected: {mode},
            onSelectionChanged: (s) =>
                ref.read(themeModeProvider.notifier).setMode(s.first),
          ),
          const SizedBox(height: 20),
          AppCard(
            onTap: () =>
                pushScreen<void>(context, const OnlineSettingsScreen()),
            child: Row(
              children: [
                Icon(Icons.cloud_outlined, color: p.primary),
                const SizedBox(width: 12),
                const Expanded(child: Text('تنظیمات آنلاین (Firebase)')),
                Text(
                  ref.watch(onlineConfigProvider).isConfigured
                      ? 'فعال'
                      : 'تنظیم نشده',
                  style: TextStyle(color: p.textDim),
                ),
                Icon(Icons.chevron_right_rounded, color: p.textDim),
              ],
            ),
          ),
          const SizedBox(height: 8),
          AppCard(
            child: Row(
              children: [
                Icon(Icons.language_rounded, color: p.primary),
                const SizedBox(width: 12),
                const Expanded(child: Text('زبان')),
                Text('فارسی (راست‌به‌چپ)', style: TextStyle(color: p.textDim)),
              ],
            ),
          ),
          const SizedBox(height: 8),
          AppCard(
            child: Row(
              children: [
                Icon(Icons.info_outline_rounded, color: p.primary),
                const SizedBox(width: 12),
                const Expanded(child: Text('نسخه برنامه')),
                Text(
                  faDigits(AppInfo.version),
                  style: TextStyle(color: p.textDim),
                ),
              ],
            ),
          ),
          const AppFooter(),
        ],
      ),
    );
  }
}
