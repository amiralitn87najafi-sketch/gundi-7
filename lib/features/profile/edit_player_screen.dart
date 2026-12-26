import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/theme/palette.dart';
import 'package:gundiness/core/utilities/name_rules.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Edit own profile (player.isSelf) or create/edit a guest player.
class EditPlayerScreen extends ConsumerStatefulWidget {
  const EditPlayerScreen({super.key, this.player});
  final Player? player;

  @override
  ConsumerState<EditPlayerScreen> createState() => _EditPlayerScreenState();
}

class _EditPlayerScreenState extends ConsumerState<EditPlayerScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.player?.name ?? '',
  );
  late String _animal = widget.player?.animal ?? kAnimals.first.name;
  late String? _photo = widget.player?.photoPath;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
      if (x == null) return;
      final dir = await getApplicationDocumentsDirectory();
      final avatars = Directory(p.join(dir.path, 'avatars'));
      await avatars.create(recursive: true);
      final dest = p.join(avatars.path, '${const Uuid().v4()}.jpg');
      await File(x.path).copy(dest);
      if (mounted) setState(() => _photo = dest);
    } catch (_) {
      if (mounted) toast(context, 'انتخاب عکس انجام نشد');
    }
  }

  Future<void> _save() async {
    final user = ref.read(authProvider);
    if (user == null) return;
    setState(() => _busy = true);
    final repo = ref.read(playerRepoProvider);
    final name = sanitizeName(_name.text);
    final nav = Navigator.of(context);
    final existing = widget.player;
    if (existing == null) {
      await repo.createPlayer(
        ownerUserId: user.id,
        name: name,
        animal: _animal,
        photoPath: _photo,
      );
    } else {
      await repo.updatePlayer(
        existing.copyWith(
          name: name,
          animal: _animal,
          photoPath: _photo,
          clearPhoto: _photo == null,
        ),
      );
    }
    ref.invalidate(playersProvider);
    if (existing?.isSelf == true) {
      await ref.read(authProvider.notifier).refresh();
    }
    nav.pop(true);
  }

  Future<void> _delete() async {
    final existing = widget.player;
    if (existing == null || existing.isSelf) return;
    final ok = await showConfirm(
      context,
      title: 'حذف بازیکن',
      message:
          'این بازیکن حذف می‌شود. نام او در تاریخچه مسابقات قبلی حفظ می‌ماند.',
      confirmLabel: 'حذف',
      danger: true,
    );
    if (!ok || !mounted) return;
    final nav = Navigator.of(context);
    await ref.read(playerRepoProvider).deletePlayer(existing.id);
    ref.invalidate(playersProvider);
    ref.invalidate(teamsProvider);
    ref.invalidate(matchesProvider);
    nav.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final isNew = widget.player == null;
    final isSelf = widget.player?.isSelf == true;
    return AppScaffold(
      title: isNew
          ? 'بازیکن جدید'
          : (isSelf ? 'ویرایش پروفایل' : 'ویرایش بازیکن'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        children: [
          Center(
            child: Column(
              children: [
                Avatar(
                  animal: _animal,
                  photoPath: _photo,
                  size: 104,
                  ring: pal.primary,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _pickPhoto,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('انتخاب عکس'),
                    ),
                    if (_photo != null)
                      TextButton(
                        onPressed: () => setState(() => _photo = null),
                        child: const Text('حذف عکس'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _name,
            maxLength: 24,
            onChanged: (_) => setState(() {}),
            decoration: inputDeco(
              context,
              'نام (ایموجی هم مجاز است)',
            ).copyWith(counterText: ''),
          ),
          const SizedBox(height: 12),
          Text('حیوان لقب', style: TextStyle(color: pal.textDim, fontSize: 13)),
          const SizedBox(height: 8),
          AnimalPicker(
            selected: _animal,
            onChanged: (v) => setState(() => _animal = v),
          ),
          const SizedBox(height: 14),
          AppCard(
            child: Row(
              children: [
                Icon(Icons.badge_outlined, color: pal.textDim),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    composeDisplayName(_name.text, _animal),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          PrimaryButton(label: 'ذخیره', busy: _busy, onPressed: _save),
          if (!isNew && !isSelf) ...[
            const SizedBox(height: 10),
            TextButton(
              onPressed: _delete,
              child: Text('حذف بازیکن', style: TextStyle(color: pal.danger)),
            ),
          ],
        ],
      ),
    );
  }
}
