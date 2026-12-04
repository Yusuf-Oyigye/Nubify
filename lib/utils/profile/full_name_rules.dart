//===================================================
// FULL NAME RULES
//
// A name may be written in any language and script:
// - upper and lower case letters
// - native letters (Arabic, Hindi, Yoruba, ...) and the
//   marks those languages put on letters
// - spaces
// - the punctuation names use: - ' ’ . ·
// No numbers, emojis or other symbols.
//===================================================

abstract final class FullNameRules {
  static const int maxLength = 60;

  // \p{L}: letters of every script. \p{M}: the marks on
  // them (Arabic vowels, Hindi vowel signs, Yoruba tones).
  // U+200C / U+200D join letters in some scripts.
  static final RegExp _allowed = RegExp(
    r"^[\p{L}\p{M}‌‍ '’ʼ.·‐-]+$",
    unicode: true,
  );

  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  static const String empty = 'Please enter your full name';
  static const String invalidCharacters =
      "Your name can only have letters (any language), spaces and the marks - ' .";
  static const String needsLetter = 'Your name must contain letters.';
  static const String tooLong = 'Your name cannot exceed 60 characters.';

  /// Shown above the name box.
  static const String note =
      "Write your name in any language. Letters, spaces and name marks like - ' . are allowed.";

  /// Trimmed, with each run of spaces made one space.
  static String clean(String input) =>
      input.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// The first rule [input] breaks, or null when it is valid.
  static String? validate(String input) {
    final String value = clean(input);

    if (value.isEmpty) return empty;
    if (!_allowed.hasMatch(value)) return invalidCharacters;
    if (!_letter.hasMatch(value)) return needsLetter;
    if (value.runes.length > maxLength) return tooLong;

    return null;
  }

  static bool isValid(String input) => validate(input) == null;
}
