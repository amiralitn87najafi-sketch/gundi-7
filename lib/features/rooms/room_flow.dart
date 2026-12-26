import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gundiness/core/networking/room_service.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';
import 'package:gundiness/features/rooms/online_settings_screen.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/providers.dart';
import 'package:gundiness/shared/widgets/widgets.dart';

/// Returns the room service, or explains how to set up Firebase and returns null.
Future<RoomService?> requireRoomService(
  BuildContext context,
  WidgetRef ref,
) async {
  final svc = ref.read(roomServiceProvider);
  if (svc != null) return svc;
  final go = await showConfirm(
    context,
    title: 'تنظیمات آنلاین انجام نشده',
    message: 'برای بازی چندگوشی باید کلید API و آدرس دیتابیس Firebase را وارد کنید. مراحل ساده آن داخل صفحه توضیح داده شده است.',
    confirmLabel: 'باز کردن تنظیمات',
  );
  if (go && context.mounted) {
    await pushScreen<void>(context, const OnlineSettingsScreen());
  }
  return null;
}

/// Creates (once) this account's local copy of an online match, using the
/// sides frozen by the host. Returns null while the match has not started.
Future<MatchRecord?> ensureLocalMatch(WidgetRef ref, RoomLinkBase link) async {
  final user = ref.read(authProvider);
  final meta = link.meta;
  if (user == null || meta == null || meta.sides.isEmpty) return null;
  final repo = ref.read(matchRepoProvider);
  final existing = await repo.findByRoom(user.id, link.roomId);
  if (existing != null) return existing;
  final sides = [
    for (var i = 0; i < meta.sides.length; i++)
      MatchSide(
        index: i,
        name: meta.sides[i].name,
        players: [
          for (final m in meta.sides[i].members)
            MatchPlayer(
              // only this phone's own player is linked to a local profile
              playerId: m.uid == link.uid ? user.player.id : null,
              name: m.name,
              animal: m.animal,
            ),
        ],
      ),
  ];
  final created = await repo.createMatch(
    ownerUserId: user.id,
    gameType: meta.gameType,
    // local rooms keep what is needed to resume the room after a restart
    config: link.kind == 'internet'
        ? meta.config
        : {
            ...meta.config,
            '__code': meta.code,
            '__sides': encodeSides(meta.sides),
          },
    sides: sides,
    roomId: link.roomId,
    isHost: link.isHost,
  );
  ref.invalidate(matchesProvider);
  return created;
}
