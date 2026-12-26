# راهنمای توسعه
- Flutter 3.35.x، Riverpod 2.6.1 بدون codegen.
- پوشه‌های android و ios در CI ساخته می‌شوند؛ مجوزها در workflow اضافه می‌شوند.
- امضا با `ci/debug.keystore`؛ تغییرش ندهید.
- `ci/disable_nearby.sh` نسخه stub را جایگزین می‌کند؛ نام‌های عمومی دو فایل باید یکی بمانند.
- اتصال محلی: `RoomLinkBase`، `local_host_link`، `local_client_link`؛ میزبان مرجع است.
- تست: `flutter test`.
