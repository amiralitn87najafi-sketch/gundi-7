import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gundiness/core/constants.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/name_rules.dart';
import 'package:gundiness/core/utilities/persian.dart';
import 'package:gundiness/shared/models/models.dart';

Future<T?> pushScreen<T>(BuildContext context, Widget screen) =>
    Navigator.of(context).push<T>(MaterialPageRoute<T>(builder: (_) => screen));

void toast(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating),
    );
}

void haptic() => HapticFeedback.selectionClick();

Future<bool> showConfirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'تأیید',
  bool danger = false,
}) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('انصراف'),
        ),
        FilledButton(
          style: danger
              ? FilledButton.styleFrom(backgroundColor: ctx.pal.danger)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return r ?? false;
}

class FieldSpec {
  const FieldSpec(
    this.label, {
    this.initial = '',
    this.obscure = false,
    this.ltr = false,
    this.maxLines = 1,
  });
  final String label;
  final String initial;
  final bool obscure;
  final bool ltr;
  final int maxLines;
}

/// Dialog with one or more text fields. Returns the values, or null if cancelled.
Future<List<String>?> showFieldsDialog(
  BuildContext context, {
  required String title,
  required List<FieldSpec> fields,
  String? message,
  String confirm = 'ذخیره',
}) => showDialog<List<String>>(
  context: context,
  builder: (_) => _FieldsDialog(
    title: title,
    fields: fields,
    message: message,
    confirm: confirm,
  ),
);

class _FieldsDialog extends StatefulWidget {
  const _FieldsDialog({
    required this.title,
    required this.fields,
    required this.confirm,
    this.message,
  });
  final String title;
  final List<FieldSpec> fields;
  final String confirm;
  final String? message;

  @override
  State<_FieldsDialog> createState() => _FieldsDialogState();
}

class _FieldsDialogState extends State<_FieldsDialog> {
  late final List<TextEditingController> _cs = [
    for (final f in widget.fields) TextEditingController(text: f.initial),
  ];

  @override
  void dispose() {
    for (final c in _cs) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.message != null) ...[
              Text(
                widget.message!,
                style: TextStyle(color: context.pal.textDim, fontSize: 13),
              ),
              const SizedBox(height: 12),
            ],
            for (var i = 0; i < widget.fields.length; i++) ...[
              TextField(
                controller: _cs[i],
                obscureText: widget.fields[i].obscure,
                maxLines: widget.fields[i].obscure
                    ? 1
                    : widget.fields[i].maxLines,
                autocorrect: false,
                textDirection: widget.fields[i].ltr ? TextDirection.ltr : null,
                decoration: inputDeco(context, widget.fields[i].label),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('انصراف'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, [for (final c in _cs) c.text]),
          child: Text(widget.confirm),
        ),
      ],
    );
  }
}

InputDecoration inputDeco(BuildContext context, String label, {String? hint}) {
  final p = context.pal;
  return InputDecoration(
    labelText: label,
    hintText: hint,
    filled: true,
    fillColor: p.cardAlt,
    labelStyle: TextStyle(color: p.textDim),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: p.border),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: p.border),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: p.primary, width: 1.6),
    ),
  );
}

class AppScaffold extends StatelessWidget {
  const AppScaffold({
    super.key,
    required this.body,
    this.title,
    this.actions,
    this.showBack = true,
  });

  final Widget body;
  final String? title;
  final List<Widget>? actions;
  final bool showBack;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [p.bgTop, p.bg],
          stops: const [0, 0.5],
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: title == null
            ? null
            : AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                scrolledUnderElevation: 0,
                centerTitle: true,
                automaticallyImplyLeading: showBack,
                title: Text(
                  title!,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
                actions: actions,
              ),
        body: SafeArea(child: body),
      ),
    );
  }
}

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    this.margin,
    this.color,
    this.gradient,
    this.radius = 20,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Gradient? gradient;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final br = BorderRadius.circular(radius);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: gradient == null ? (color ?? p.card) : null,
        gradient: gradient,
        borderRadius: br,
        border: Border.all(color: p.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: br,
        child: InkWell(
          borderRadius: br,
          onTap: onTap,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.icon,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final enabled = onPressed != null && !busy;
    final br = BorderRadius.circular(16);
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Container(
        height: 54,
        decoration: BoxDecoration(
          borderRadius: br,
          gradient: LinearGradient(
            colors: [const Color(0xFF4C93FF), p.primary],
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: br,
            onTap: enabled ? onPressed : null,
            child: Center(
              child: busy
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (icon != null) ...[
                          Icon(icon, color: Colors.white, size: 22),
                          const SizedBox(width: 8),
                        ],
                        Text(
                          label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

class RoundButton extends StatelessWidget {
  const RoundButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.color,
    this.size = 52,
    this.filled = true,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final Color color;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: onPressed == null ? 0.4 : 1,
      child: Material(
        color: filled ? color : tint(color, 0.16),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Icon(
              icon,
              color: filled ? Colors.white : color,
              size: size * 0.5,
            ),
          ),
        ),
      ),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar({
    super.key,
    required this.animal,
    this.photoPath,
    this.size = 48,
    this.ring,
  });

  final String animal;
  final String? photoPath;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final emoji = Center(
      child: Text(
        animalByName(animal).emoji,
        style: TextStyle(fontSize: size * 0.52),
      ),
    );
    final path = photoPath;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: p.cardAlt,
        border: ring == null ? null : Border.all(color: ring!, width: 2.5),
      ),
      child: ClipOval(
        child: path == null
            ? emoji
            : Image.file(
                File(path),
                fit: BoxFit.cover,
                cacheWidth: 256,
                errorBuilder: (_, __, ___) => emoji,
              ),
      ),
    );
  }
}

/// Overlapping avatars for a side (1-3 players).
class SideAvatars extends StatelessWidget {
  const SideAvatars({
    super.key,
    required this.players,
    this.size = 56,
    this.ring,
  });
  final List<MatchPlayer> players;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final shown = players.take(3).toList();
    if (shown.isEmpty) return SizedBox(width: size, height: size);
    final step = size * 0.62;
    return SizedBox(
      width: size + step * (shown.length - 1),
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(
              left: i * step,
              child: Avatar(
                animal: shown[i].animal,
                photoPath: shown[i].photoPath,
                size: size,
                ring: ring,
              ),
            ),
        ],
      ),
    );
  }
}

class AnimalPicker extends StatelessWidget {
  const AnimalPicker({
    super.key,
    required this.selected,
    required this.onChanged,
  });
  final String selected;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final a in kAnimals)
          ChoiceChip(
            label: Text('${a.emoji} ${a.name}'),
            selected: selected == a.name,
            onSelected: (_) => onChanged(a.name),
          ),
      ],
    );
  }
}

class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: tint(color, 0.15),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, this.scale = 1.0, this.showTagline = true});
  final double scale;
  final bool showTagline;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.emoji_events_rounded, size: 64 * scale, color: p.gold),
        SizedBox(height: 4 * scale),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: 'SCORE ',
                  style: TextStyle(color: p.text),
                ),
                TextSpan(
                  text: 'HUB',
                  style: TextStyle(color: p.primary),
                ),
              ],
            ),
            style: TextStyle(
              fontSize: 34 * scale,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
            ),
          ),
        ),
        if (showTagline)
          Text(
            AppInfo.tagline,
            style: TextStyle(color: p.textDim, fontSize: 14 * scale),
          ),
      ],
    );
  }
}

class AppFooter extends StatelessWidget {
  const AppFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Column(
        children: [
          Text(
            'تولیدکننده: ${AppInfo.producer}',
            style: TextStyle(color: p.textDim, fontSize: 12.5),
          ),
          const SizedBox(height: 2),
          Text(
            '${AppInfo.name} • نسخه ${faDigits(AppInfo.version)}',
            style: TextStyle(color: p.textDim, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.text});
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: p.textDim),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: TextStyle(color: p.textDim),
          ),
        ],
      ),
    );
  }
}
