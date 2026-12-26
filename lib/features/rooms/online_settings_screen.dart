import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/networking/online_config.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class OnlineSettingsScreen extends ConsumerStatefulWidget {
  const OnlineSettingsScreen({super.key});

  @override
  ConsumerState<OnlineSettingsScreen> createState() =>
      _OnlineSettingsScreenState();
}

class _OnlineSettingsScreenState extends ConsumerState<OnlineSettingsScreen> {
  late final TextEditingController _key = TextEditingController(
    text: ref.read(onlineConfigProvider).apiKey,
  );
  late final TextEditingController _url = TextEditingController(
    text: ref.read(onlineConfigProvider).databaseUrl,
  );
  bool _busy = false;
  String? _result;
  bool _ok = false;

  @override
  void dispose() {
    _key.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _saveOnly() => ref
      .read(onlineConfigProvider.notifier)
      .save(OnlineConfig(apiKey: _key.text, databaseUrl: _url.text));

  Future<void> _test() async {
    setState(() {
      _busy = true;
      _result = null;
    });
    await _saveOnly();
    final svc = ref.read(roomServiceProvider);
    final msg = svc == null
        ? 'کلید API و آدرس دیتابیس (که با https شروع می‌شود) را وارد کنید.'
        : await svc.testConnection();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ok = svc != null && msg == null;
      _result =
          msg ?? 'اتصال موفق بود: ورود ناشناس و دیتابیس درست کار می‌کنند.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppScaffold(
      title: 'تنظیمات آنلاین (Firebase)',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            child: Text(
              'برای بازی چندگوشی یک پروژه رایگان Firebase لازم است. مراحل ساخت در فایل docs/FIREBASE_SETUP.md هست؛ خلاصه:\n'
              '۱) پروژه بسازید و Realtime Database را فعال کنید.\n'
              '۲) در Authentication ورود «Anonymous» را فعال کنید.\n'
              '۳) محتوای فایل database.rules.json را در تب Rules بگذارید و Publish کنید.\n'
              '۴) آدرس دیتابیس و Web API Key را اینجا وارد کنید.',
              style: TextStyle(color: p.textDim, height: 1.9, fontSize: 12.5),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _url,
            autocorrect: false,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.url,
            decoration: inputDeco(
              context,
              'آدرس دیتابیس (Database URL)',
              hint: 'https://…firebaseio.com',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            autocorrect: false,
            textDirection: TextDirection.ltr,
            decoration: inputDeco(context, 'Web API Key'),
          ),
          const SizedBox(height: 16),
          PrimaryButton(
            label: 'ذخیره و آزمایش اتصال',
            icon: Icons.wifi_tethering_rounded,
            busy: _busy,
            onPressed: _test,
          ),
          if (_result != null)
            Padding(
              padding: const EdgeInsets.only(top: 14),
              child: AppCard(
                color: tint(_ok ? p.success : p.danger, 0.12),
                child: Row(
                  children: [
                    Icon(
                      _ok
                          ? Icons.check_circle_rounded
                          : Icons.error_outline_rounded,
                      color: _ok ? p.success : p.danger,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _result!,
                        style: const TextStyle(height: 1.7),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 14),
          Text(
            'این دو مقدار محرمانه نیستند؛ امنیت را قوانین دیتابیس تأمین می‌کند. اگر Firebase در شبکه شما فیلتر یا ناپایدار است، بازی چندگوشی از طریق اینترنت کار نمی‌کند (ارتباط محلی در فاز ۵ می‌آید).',
            style: TextStyle(color: p.textDim, fontSize: 12, height: 1.7),
          ),
          const AppFooter(),
        ],
      ),
    );
  }
}
