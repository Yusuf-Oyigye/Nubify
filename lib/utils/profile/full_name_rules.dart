//===================================================
// FULL NAME RULES
//
// A full name is written in English letters:
// - capital and small letters A-Z, a-z
// - spaces
// - the marks names use: - ' ’ .
// No Arabic or other alphabets, letters with accents,
// numbers, emojis or other symbols.
// Names saved before this rule (e.g. in Arabic) stay as
// they are until their owner edits them; they are shown
// in English letters to other readers (NubifyNames).
//===================================================

abstract final class FullNameRules {
  static const int maxLength = 60;

  static final RegExp _allowed = RegExp(r"^[A-Za-z '’.\-]+$");

  static final RegExp _letter = RegExp(r'[A-Za-z]');

  static const String empty = 'Please enter your full name';
  static const String invalidCharacters =
      "Your name can only use English letters (A-Z, a-z), spaces and the marks - ' .";
  static const String needsLetter = 'Your name must contain letters.';
  static const String tooLong = 'Your name cannot exceed 60 characters.';

  /// Shown above the name box.
  static const String note =
      "Write your full name in English letters. Capital and small letters (A-Z, a-z), spaces and the marks - ' . are allowed. Arabic and other alphabets cannot be used.";

  /// Shown inside the empty name box, as an example.
  static const String example = 'Yusuf Muhammad';

  /// Trimmed, with each run of spaces made one space.
  static String clean(String input) =>
      input.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// The first rule [input] breaks, or null when it is valid.
  static String? validate(String input) {
    final String value = clean(input);

    if (value.isEmpty) return empty;
    if (!_allowed.hasMatch(value)) return invalidCharacters;
    if (!_letter.hasMatch(value)) return needsLetter;
    if (value.length > maxLength) return tooLong;

    return null;
  }

  static bool isValid(String input) => validate(input) == null;
}
