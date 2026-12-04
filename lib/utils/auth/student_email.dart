//===================================================
// NAHDA STUDENT MAIL
//
// Asked at signup to show the person is a student of
// Nahda University (NUB). Student mails look like
// username@nub.edu.eg. Saved privately (userPrivate),
// lowercase; the Firestore rules check the same pattern.
// Each one can open only one account (studentEmails lock).
//===================================================

abstract final class StudentEmail {
  static const String domain = 'nub.edu.eg';

  static final RegExp _pattern = RegExp(r'^[a-z0-9._%+-]+@nub\.edu\.eg$');

  static const String empty = 'Please enter your student mail.';
  static const String wrongDomain =
      'Your student mail must end with @nub.edu.eg.';
  static const String invalid =
      'This student mail does not look right. Please check it.';
  static const String taken =
      'This student mail is already used by another Nubify account.';

  /// Trimmed and lowercase, as it is saved.
  static String clean(String input) => input.trim().toLowerCase();

  /// The first problem with [input], or null when it is a
  /// student mail.
  static String? validate(String input) {
    final String value = clean(input);

    if (value.isEmpty) return empty;
    if (!value.endsWith('@$domain')) return wrongDomain;

    final String name = value.substring(0, value.length - domain.length - 1);
    if (!_pattern.hasMatch(value) ||
        name.startsWith('.') ||
        name.endsWith('.') ||
        name.contains('..')) {
      return invalid;
    }

    return null;
  }

  static bool isValid(String input) => validate(input) == null;
}
