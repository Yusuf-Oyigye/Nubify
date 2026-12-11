
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:crypto/crypto.dart';

//===================================================
// NUBi SERVICE
//
// The app never talks to the AI itself and holds no AI
// key. Files go to Firebase Storage first; everything AI
// runs in the europe-west1 NUBi functions, which check who
// is asking, limits and budget.
//===================================================

class NubiService {
  NubiService._();

  static final FirebaseFirestore db =
      FirebaseFirestore.instance;

  static final FirebaseFunctions functions =
  FirebaseFunctions.instanceFor(
    region: 'europe-west1',
  );

  static String get uid {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw StateError('Please sign in to Nubify.');
    }
    return user.uid;
  }

  static CollectionReference<Map<String, dynamic>>
  get sources => db
      .collection('users')
      .doc(uid)
      .collection('learningSources');

  static CollectionReference<Map<String, dynamic>>
  get sessions => db
      .collection('users')
      .doc(uid)
      .collection('tutorSessions');

  static CollectionReference<Map<String, dynamic>>
  get quizzes => db
      .collection('users')
      .doc(uid)
      .collection('quizzes');

  static CollectionReference<Map<String, dynamic>>
  get decks => db
      .collection('users')
      .doc(uid)
      .collection('flashcardDecks');

  static DocumentReference<Map<String, dynamic>>
  get progress => db
      .collection('users')
      .doc(uid)
      .collection('xpSummary')
      .doc('current');

  static const int maxUploadBytes = 20 * 1024 * 1024;
  static const int maxPhotoBytes = 10 * 1024 * 1024;

  /// MCQ and flashcard set sizes the student can pick.
  static const List<int> setSizes = <int>[3, 5, 10];

  static const Map<String, String> documentTypes = <String, String>{
    'pdf': 'application/pdf',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'txt': 'text/plain',
  };

  static const Map<String, String> photoTypes = <String, String>{
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
  };

  static Future<Map<String, dynamic>> call(
      String function,
      Map<String, dynamic> data, {
        Duration timeout = const Duration(seconds: 180),
      }) async {
    final result = await functions.httpsCallable(
      function,
      options: HttpsCallableOptions(
        timeout: timeout,
      ),
    ).call(data);

    if (result.data is! Map) {
      throw StateError(
        'Invalid response from $function',
      );
    }

    return Map<String, dynamic>.from(
      result.data as Map,
    );
  }

  static String extensionOf(String name) {
    final int dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }

  /// Adds a lecture file or a photo to NUBi:
  /// 1. its SHA-256 fingerprint names it, so the same file
  ///    is never stored or read twice;
  /// 2. the original goes to Firebase Storage (private to
  ///    this student);
  /// 3. NUBi on the server reads it once.
  /// Returns `existing: true` when it was already added.
  static Future<Map<String, dynamic>> addFile({
    required String name,
    required Uint8List bytes,
    required bool photo,
    void Function(String step)? onStep,
  }) async {
    final String ext = extensionOf(name);
    final Map<String, String> types = photo ? photoTypes : documentTypes;
    final String? contentType = types[ext];
    if (contentType == null) {
      throw StateError('Unsupported file format.');
    }
    if (bytes.isEmpty) {
      throw StateError('The file is empty.');
    }
    if (bytes.length > (photo ? maxPhotoBytes : maxUploadBytes)) {
      throw StateError(photo
          ? 'The photo exceeds the 10 MB limit.'
          : 'The file exceeds the 20 MB limit.');
    }

    final String fingerprint = sha256.convert(bytes).toString();

    // Already added and read: nothing to upload or pay for.
    final DocumentSnapshot<Map<String, dynamic>> known =
        await sources.doc(fingerprint).get();
    if (known.data()?['status'] == 'ready') {
      return <String, dynamic>{
        'sourceId': fingerprint,
        'existing': true,
      };
    }

    final String folder = photo ? 'images' : 'documents';
    final Reference ref = FirebaseStorage.instance
        .ref('students/$uid/$folder/$fingerprint/original.$ext');

    // An earlier try may have uploaded it already.
    bool uploaded = false;
    try {
      await ref.getMetadata();
      uploaded = true;
    } on FirebaseException catch (error) {
      if (error.code != 'object-not-found') rethrow;
    }
    if (!uploaded) {
      onStep?.call('upload');
      await ref.putData(
        bytes,
        SettableMetadata(
          contentType: contentType,
          customMetadata: <String, String>{'originalName': name},
        ),
      );
    }

    onStep?.call('read');
    return process(fingerprint, name, photo: photo);
  }

  /// Reads a file already in Storage (also "Try again"
  /// after a failed reading).
  static Future<Map<String, dynamic>> process(
      String sourceId,
      String filename, {
        required bool photo,
      }) {
    return call(
      'nubiProcessSource',
      <String, dynamic>{
        'sourceId': sourceId,
        'filename': filename,
        'kind': photo ? 'image' : 'document',
      },
      timeout: const Duration(minutes: 9),
    );
  }

  /// `style`: '', 'more', 'example', 'steps', 'simpler'
  /// or 'compare' (the chips under each answer).
  static Future<Map<String, dynamic>> ask({
    required String question,
    String? sourceId,
    int section = 0,
    String? sessionId,
    String style = '',
  }) {
    return call('nubiAsk', <String, dynamic>{
      'question': question,
      'sourceId': ?sourceId,
      'section': section,
      'sessionId': ?sessionId,
      if (style.isNotEmpty) 'style': style,
    });
  }

  static Future<void> deleteSource(
      String sourceId,
      ) async {
    await call('nubiDeleteSource', {
      'sourceId': sourceId,
    });
  }

  static Future<Map<String, dynamic>>
  createQuiz(
      String sourceId,
      int count, {
        int? section,
      }) {
    return call('nubiCreateQuiz', {
      'sourceId': sourceId,
      'count': count,
      'section': ?section,
    }, timeout: const Duration(minutes: 5));
  }

  static Future<Map<String, dynamic>>
  createFlashcards(
      String sourceId,
      int count, {
        int? section,
      }) {
    return call('nubiCreateFlashcards', {
      'sourceId': sourceId,
      'count': count,
      'section': ?section,
    }, timeout: const Duration(minutes: 5));
  }

  /// Deletes one saved MCQ set ('quiz') or flashcard deck
  /// ('deck') from My Deck.
  static Future<void> deleteSet(String kind, String id) async {
    await call('nubiDeleteSet', <String, dynamic>{'kind': kind, 'id': id});
  }

  /// Lets NUBi look at a photo (only when the student
  /// asks). The description is saved, so it is made once.
  static Future<Map<String, dynamic>> describePhoto(String sourceId) {
    return call('nubiDescribeImage', <String, dynamic>{'sourceId': sourceId});
  }

  static Future<Map<String, dynamic>>
  submitQuizAnswer(
      String quizId,
      int question,
      int choice,
      ) {
    return call('nubiQuizAnswer', {
      'quizId': quizId,
      'question': question,
      'choice': choice,
    });
  }

  static Future<Map<String, dynamic>>
  reviewFlashcard(
      String deckId,
      int cardIndex,
      String rating,
      ) {
    return call('nubiReviewCard', {
      'deckId': deckId,
      'cardIndex': cardIndex,
      'rating': rating,
    });
  }
}
