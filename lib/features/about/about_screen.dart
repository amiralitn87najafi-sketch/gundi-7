import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/constants.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class AboutScreen extends ConsumerWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.pal;
    final about = ref.watch(aboutTextProvider);
    return AppScaffold(
      title: 'درباره برنامه و سازنده',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Center(child: AppLogo()),
          const SizedBox(height: 6),
          Center(
            child: Text(
              'نسخه ${faDigits(AppInfo.version)}',
              style: TextStyle(color: p.textDim, fontSize: 12),
            ),
          ),
          SectionTitle('درباره سازنده'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.person_pin_rounded, color: p.primary),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        AppInfo.producer,
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'ویرایش معرفی',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () async {
                        final v = await showFieldsDialog(
                          context,
                          title: 'ویرایش معرفی',
                          fields: [
                            FieldSpec('متن معرفی', initial: about, maxLines: 5),
                          ],
                        );
                        if (v != null) {
                          await ref
                              .read(aboutTextProvider.notifier)
                              .setText(v[0]);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(about, style: const TextStyle(height: 1.8)),
              ],
            ),
          ),
          SectionTitle('هدف از تولید SCORE HUB'),
          AppCard(
            child: Text(
              AppInfo.defaultAbout,
              style: const TextStyle(height: 1.8),
            ),
          ),
          SectionTitle('اطلاعات حقوقی'),
          AppCard(
            child: Text(
              'حق مالکیت این پروژه متعلق به ${AppInfo.producer} است. فونت وزیرمتن تحت مجوز SIL Open Font License 1.1 استفاده شده است.',
              style: const TextStyle(height: 1.8, fontSize: 13),
            ),
          ),
          const AppFooter(),
        ],
      ),
    );
  }
}
