import 'package:flutter/material.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.error});
  final Object? error;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return AppScaffold(
      body: Center(
        child: error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'راه‌اندازی برنامه با خطا روبه‌رو شد:\n$error',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.danger),
                ),
              )
            : TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.85, end: 1),
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeOutBack,
                builder: (_, v, child) => Opacity(
                  opacity: v.clamp(0.0, 1.0).toDouble(),
                  child: Transform.scale(scale: v, child: child),
                ),
                child: const AppLogo(scale: 1.2),
              ),
      ),
    );
  }
}
