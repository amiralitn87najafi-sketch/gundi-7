/// Display-name system: "[name] کُره [animal]" and input validation.
class Animal {
  const Animal(this.name, this.emoji);
  final String name;
  final String emoji;
}

/// The mandatory word between name and animal: "کُره" (with damma).
const String kKoreWord = '\u06A9\u064F\u0631\u0647';

/// 20 animals from the spec. The first one is the default (خر).
/// Note: the donkey emoji (U+1FACF) is not available on older Android
/// versions, so a horse face is used until custom artwork is added.
const List<Animal> kAnimals = [
  Animal('خر', '🐴'),
  Animal('بز', '🐐'),
  Animal('گاو', '🐄'),
  Animal('گوسفند', '🐑'),
  Animal('شیر', '🦁'),
  Animal('ببر', '🐅'),
  Animal('پلنگ', '🐆'),
  Animal('گرگ', '🐺'),
  Animal('روباه', '🦊'),
  Animal('خرس', '🐻'),
  Animal('گربه', '🐈'),
  Animal('سگ', '🐕'),
  Animal('خرگوش', '🐰'),
  Animal('میمون', '🐒'),
  Animal('فیل', '🐘'),
  Animal('زرافه', '🦒'),
  Animal('اسب', '🐎'),
  Animal('شتر', '🐪'),
  Animal('گوزن', '🦌'),
  Animal('پاندا', '🐼'),
];

Animal animalByName(String? name) {
  for (final a in kAnimals) {
    if (a.name == name) return a;
  }
  return kAnimals.first;
}

bool _isForbidden(int r) {
  if (r < 0x20 || (r >= 0x7F && r <= 0x9F)) return true; // C0/C1 controls
  if (r >= 0x202A && r <= 0x202E) return true; // bidi embedding/override
  if (r >= 0x2066 && r <= 0x2069) return true; // bidi isolates
  if (r == 0x200E || r == 0x200F || r == 0x061C) return true; // direction marks
  if (r == 0x2028 || r == 0x2029 || r == 0xFEFF) return true;
  return false;
}

/// Removes control / bidi-spoofing characters, collapses whitespace and
/// limits the length. Emoji, Persian/Latin letters, digits and ZWNJ stay.
String sanitizeName(String input, {int maxRunes = 20}) {
  final buf = StringBuffer();
  for (final r in input.runes) {
    if (r == 9 || r == 10 || r == 13) {
      buf.write(' ');
      continue;
    }
    if (_isForbidden(r)) continue;
    buf.writeCharCode(r);
  }
  var s = buf.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = s.runes.toList();
  if (runes.length > maxRunes) {
    s = String.fromCharCodes(runes.take(maxRunes));
  }
  return s.trim();
}

/// "علی کُره گاو"; with no name: "کُره خر" (default animal).
String composeDisplayName(String userName, String? animalName) {
  final n = sanitizeName(userName);
  final a = animalByName(animalName);
  return n.isEmpty ? '$kKoreWord ${a.name}' : '$n $kKoreWord ${a.name}';
}

String? validateUsername(String value) {
  final u = value.trim().toLowerCase();
  if (!RegExp(r'^[a-z0-9_]{3,20}$').hasMatch(u)) {
    return 'نام کاربری باید ۳ تا ۲۰ نویسه انگلیسی، عدد یا _ باشد';
  }
  return null;
}

String? validatePassword(String value) {
  if (value.length < 6) return 'رمز عبور باید حداقل ۶ نویسه باشد';
  if (value.length > 64) return 'رمز عبور بیش از حد طولانی است';
  return null;
}
