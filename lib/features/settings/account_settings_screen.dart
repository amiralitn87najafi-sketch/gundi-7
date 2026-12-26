import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/features/profile/edit_player_screen.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class AccountSettingsScreen extends ConsumerWidget {
  const AccountSettingsScreen({super.key});

  Future<void> _changeUsername(
    BuildContext context,
    WidgetRef ref,
    String current,
  ) async {
    final v = await showFieldsDialog(
      context,
      title: 'تغییر نام کاربری',
      fields: [FieldSpec('نام کاربری جدید', initial: current, ltr: true)],
    );
    if (v == null || !context.mounted) return;
    final err = await ref.read(authProvider.notifier).changeUsername(v[0]);
    if (context.mounted) toast(context, err ?? 'نام کاربری تغییر کرد');
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final v = await showFieldsDialog(
      context,
      title: 'تغییر رمز عبور',
      fields: const [
        FieldSpec('رمز عبور فعلی', obscure: true, ltr: true),
        FieldSpec('رمز عبور جدید', obscure: true, ltr: true),
      ],
    );
    if (v == null || !context.mounted) return;
    final err = await ref
        .read(authProvider.notifier)
        .changePassword(v[0], v[1]);
    if (context.mounted) toast(context, err ?? 'رمز عبور تغییر کرد');
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final ok = await showConfirm(
      context,
      title: 'خروج از حساب',
      message:
          'اطلاعات شما روی این دستگاه می‌ماند و با ورود دوباره در دسترس است.',
      confirmLabel: 'خروج',
    );
    if (!ok || !context.mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await ref.read(authProvider.notifier).logout();
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final v = await showFieldsDialog(
      context,
      title: 'حذف دائمی حساب',
      message: 'حساب، بازیکنان، تیم‌ها و کل تاریخچه مسابقات شما برای همیشه پاک می‌شود. برای تأیید رمز عبور را وارد کنید.',
      confirm: 'حذف حساب',
      fields: const [FieldSpec('رمز عبور', obscure: true, ltr: true)],
    );
    if (v == null || !context.mounted) return;
    final nav = Navigator.of(context);
    final err = await ref.read(authProvider.notifier).deleteAccount(v[0]);
    if (err != null) {
      if (context.mounted) toast(context, err);
      return;
    }
    nav.popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final a = ref.watch(authProvider);
    if (a == null) return const SizedBox.shrink();

    Widget row(
      IconData icon,
      String title, {
      String? sub,
      VoidCallback? onTap,
      Color? color,
    }) => AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, color: color ?? p.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
                if (sub != null)
                  Text(
                    sub,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(color: p.textDim, fontSize: 12),
                  ),
              ],
            ),
          ),
          if (onTap != null)
            Icon(Icons.chevron_right_rounded, color: p.textDim),
        ],
      ),
    );

    return AppScaffold(
      title: 'تنظیمات حساب کاربری',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          row(Icons.alternate_email_rounded, 'نام کاربری', sub: a.username),
          row(
            Icons.fingerprint_rounded,
            'شناسه کاربر',
            sub: a.id.substring(0, 8),
          ),
          row(Icons.event_available_rounded, 'تاریخ ایجاد حساب', sub: null),
          Padding(
            padding: const EdgeInsets.only(bottom: 8, right: 4, left: 4),
            child: Text(
              formatJalaliDate(
                DateTime.fromMillisecondsSinceEpoch(a.createdAt),
              ),
              style: TextStyle(color: p.textDim, fontSize: 12),
            ),
          ),
          SectionTitle('ویرایش'),
          row(
            Icons.edit_rounded,
            'ویرایش پروفایل (نام، حیوان، عکس)',
            onTap: () =>
                pushScreen<bool>(context, EditPlayerScreen(player: a.player)),
          ),
          row(
            Icons.badge_outlined,
            'تغییر نام کاربری',
            onTap: () => _changeUsername(context, ref, a.username),
          ),
          row(
            Icons.lock_outline_rounded,
            'تغییر رمز عبور',
            onTap: () => _changePassword(context, ref),
          ),
          SectionTitle('حساب'),
          row(
            Icons.logout_rounded,
            'خروج از حساب',
            onTap: () => _logout(context, ref),
          ),
          row(
            Icons.delete_forever_rounded,
            'حذف حساب',
            color: p.danger,
            onTap: () => _delete(context, ref),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              'بازیابی رمز عبور و مدیریت دستگاه‌های متصل پس از فعال‌شدن حساب آنلاین (فاز ۴) اضافه می‌شود.',
              style: TextStyle(color: p.textDim, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
