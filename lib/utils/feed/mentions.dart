import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';

//===================================================
// @MENTIONS
//
// "@username" in posts, NUBuzz, comments and bios. A
// mention is not counted inside an email address
// (name@example.com) and a full stop right after the
// name ends the sentence, not the name.
//===================================================

/// The "@nam" being typed right before the cursor.
class MentionQuery {
  const MentionQuery({required this.start, required this.end, required this.query});

  /// Index of the "@".
  final int start;

  /// The cursor.
  final int end;

  /// What has been typed after "@" (may be empty).
  final String query;
}

abstract final class Mentions {
  static final RegExp pattern = RegExp(
    r'(?<![A-Za-z0-9_.@])@([A-Za-z][A-Za-z0-9_.]{1,19})',
  );

  static final RegExp _typing = RegExp(r'^[A-Za-z0-9_.]{0,20}$');
  static final RegExp _wordChar = RegExp(r'[A-Za-z0-9_.@]');

  /// The username in a match, without a closing full stop.
  static String nameOf(RegExpMatch match) {
    String name = match.group(1) ?? '';
    while (name.endsWith('.')) {
      name = name.substring(0, name.length - 1);
    }
    return name;
  }

  /// Every username mentioned in [text], lowercase, once.
  static List<String> usernamesIn(String text) {
    final Set<String> names = <String>{};
    for (final RegExpMatch match in pattern.allMatches(text)) {
      final String name = nameOf(match).toLowerCase();
      if (name.length >= 3) names.add(name);
    }
    return names.toList();
  }

  /// [text] without a leading "@[username]" (replies used
  /// to start with the name of the person answered; the
  /// "Replying to" line already says who it is).
  static String withoutLeading(String text, String username) {
    final String name = username.trim();
    if (name.isEmpty) return text;
    final String trimmed = text.trimLeft();
    final String at = '@$name';
    if (trimmed.length < at.length ||
        trimmed.substring(0, at.length).toLowerCase() != at.toLowerCase()) {
      return text;
    }
    final String rest = trimmed.substring(at.length);
    // A whole username only (not @username2).
    if (rest.isNotEmpty && RegExp(r'[A-Za-z0-9_]').hasMatch(rest[0])) {
      return text;
    }
    return rest.trimLeft();
  }

  /// The mention being typed at the cursor, or null.
  static MentionQuery? typingAt(TextEditingValue value) {
    final int cursor = value.selection.baseOffset;
    if (!value.selection.isCollapsed || cursor < 1 || cursor > value.text.length) {
      return null;
    }
    final String before = value.text.substring(0, cursor);
    final int at = before.lastIndexOf('@');
    if (at < 0) return null;
    if (at > 0 && _wordChar.hasMatch(before[at - 1])) return null;
    final String query = before.substring(at + 1);
    if (!_typing.hasMatch(query)) return null;
    return MentionQuery(start: at, end: cursor, query: query);
  }

  //===================================================
  // THE NAME TO SHOW FOR @USERNAME
  //
  // Mentions are saved as @username but shown as the
  // person's full name.
  //===================================================

  static final Map<String, String> _names = <String, String>{};
  static final Map<String, Future<void>> _loading = <String, Future<void>>{};

  /// The full name for [username] once it is known ('' when
  /// the person has none or does not exist), else null.
  static String? cachedName(String username) => _names[username.toLowerCase()];

  /// Looks up the full name for [username] (once).
  static Future<void> loadName(String username) {
    final String key = username.trim().toLowerCase();
    if (key.isEmpty || _names.containsKey(key)) return Future<void>.value();
    return _loading.putIfAbsent(key, () async {
      try {
        final String? uid = await uidFor(key);
        String name = '';
        if (uid != null) {
          final DocumentSnapshot<Map<String, dynamic>> user =
              await FirebaseFirestore.instance.collection('users').doc(uid).get();
          name = (user.data()?['fullName'] ?? '').toString().trim();
        }
        _names[key] = name;
      } catch (error) {
        debugPrint('Mention name: $error');
      } finally {
        _loading.remove(key);
      }
    });
  }

  //===================================================
  // WHO IS @USERNAME?
  //===================================================

  static final Map<String, Future<String?>> _uids = <String, Future<String?>>{};

  /// The uid that owns [username] (from the username
  /// locks), or null when nobody has it.
  static Future<String?> uidFor(String username) {
    final String key = username.trim().toLowerCase();
    if (key.isEmpty) return Future<String?>.value();
    return _uids.putIfAbsent(key, () async {
      try {
        final DocumentSnapshot<Map<String, dynamic>> lock =
            await FirebaseFirestore.instance.collection('usernames').doc(key).get();
        final String uid = (lock.data()?['uid'] ?? '').toString().trim();
        if (uid.isNotEmpty) return uid;
        // Older profiles from before the locks existed.
        final QuerySnapshot<Map<String, dynamic>> older = await FirebaseFirestore
            .instance
            .collection('users')
            .where('usernameLower', isEqualTo: key)
            .limit(1)
            .get();
        return older.docs.isEmpty ? null : older.docs.first.id;
      } catch (error) {
        debugPrint('Mention lookup: $error');
        _uids.remove(key);
        return null;
      }
    });
  }
}
