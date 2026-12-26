import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/name_rules.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  bool _register = true;
  final _user = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();
  String _animal = kAnimals.first.name;
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _user.dispose();
    _pass.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    final auth = ref.read(authProvider.notifier);
    final err = _register
        ? await auth.register(
            username: _user.text,
            password: _pass.text,
            name: _name.text,
            animal: _animal,
          )
        : await auth.login(_user.text, _pass.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppScaffold(
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 24),
        children: [
          const Center(child: AppLogo()),
          const SizedBox(height: 26),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('ساخت حساب')),
              ButtonSegment(value: false, label: Text('ورود')),
            ],
            selected: {_register},
            onSelectionChanged: (s) => setState(() {
              _register = s.first;
              _error = null;
            }),
          ),
          const SizedBox(height: 18),
          if (_register) ...[
            TextField(
              controller: _name,
              maxLength: 24,
              onChanged: (_) => setState(() {}),
              decoration: inputDeco(
                context,
                'نام شما (اختیاری؛ ایموجی هم مجاز است)',
              ).copyWith(counterText: ''),
            ),
            const SizedBox(height: 12),
            Text(
              'حیوان موردعلاقه',
              style: TextStyle(color: p.textDim, fontSize: 13),
            ),
            const SizedBox(height: 8),
            AnimalPicker(
              selected: _animal,
              onChanged: (v) => setState(() => _animal = v),
            ),
            const SizedBox(height: 12),
            AppCard(
              child: Row(
                children: [
                  Avatar(animal: _animal, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'نام نمایشی شما',
                          style: TextStyle(color: p.textDim, fontSize: 12),
                        ),
                        Text(
                          composeDisplayName(_name.text, _animal),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _user,
            autocorrect: false,
            textDirection: TextDirection.ltr,
            decoration: inputDeco(context, 'نام کاربری (انگلیسی)'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _pass,
            obscureText: true,
            textDirection: TextDirection.ltr,
            onSubmitted: (_) => _submit(),
            decoration: inputDeco(context, 'رمز عبور'),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_error!, style: TextStyle(color: p.danger)),
            ),
          const SizedBox(height: 18),
          PrimaryButton(
            label: _register ? 'ساخت حساب و شروع' : 'ورود',
            busy: _busy,
            onPressed: _submit,
          ),
          const SizedBox(height: 14),
          Text(
            'حساب‌ها فعلاً فقط روی همین دستگاه ذخیره می‌شوند. ورود آنلاین و همگام‌سازی در فاز ۴ اضافه می‌شود.',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.textDim, fontSize: 12),
          ),
          const AppFooter(),
        ],
      ),
    );
  }
}
