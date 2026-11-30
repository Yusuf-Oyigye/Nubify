import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../../models/stories/story.dart';
import '../../models/stories/story_highlight.dart';

//===================================================
// STORY HIGHLIGHTS
//
// Saves highlights under the owner's profile and
// loads their Stories (kept forever in "stories", so
// a highlight still plays after the 24 hours).
//===================================================

class StoryHighlightService {
  StoryHighlightService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  // Only touched when a cover photo is uploaded or removed.
  FirebaseStorage get _files => FirebaseStorage.instance;

  String get _myUid => _auth.currentUser?.uid ?? '';

  CollectionReference<Map<String, dynamic>> _highlights(String uid) =>
      _firestore.collection('users').doc(uid).collection('storyHighlights');

  /// Oldest highlight first, like Instagram.
  Stream<List<StoryHighlight>> watch(String uid) {
    if (uid.trim().isEmpty) {
      return Stream<List<StoryHighlight>>.value(<StoryHighlight>[]);
    }

    return _highlights(uid).snapshots().map((snapshot) {
      final List<StoryHighlight> list = snapshot.docs
          .map((doc) => StoryHighlight.fromDoc(doc, uid))
          .where((highlight) => highlight.storyIds.isNotEmpty)
          .toList();

      // Just-created ones have no server time yet: last.
      final DateTime far = DateTime(9999);
      list.sort(
        (a, b) => (a.createdAt ?? far).compareTo(b.createdAt ?? far),
      );
      return list;
    });
  }

  static String cleanTitle(String title) {
    final String clean = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (clean.isEmpty) {
      return 'Highlights';
    }
    return clean.length > StoryHighlight.maxTitleLength
        ? clean.substring(0, StoryHighlight.maxTitleLength)
        : clean;
  }

  Future<String> create({
    required String title,
    required List<String> storyIds,
    required String coverStoryId,
    String coverUrl = '',
  }) async {
    final DocumentReference<Map<String, dynamic>> ref =
        _highlights(_myUid).doc();

    await ref.set(<String, dynamic>{
      'title': cleanTitle(title),
      'storyIds': storyIds.take(StoryHighlight.maxStories).toList(),
      'coverStoryId': coverStoryId,
      'coverUrl': coverUrl,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  Future<void> update(
    String highlightId, {
    required String title,
    required List<String> storyIds,
    required String coverStoryId,
    required String coverUrl,
  }) {
    return _highlights(_myUid).doc(highlightId).update(<String, dynamic>{
      'title': cleanTitle(title),
      'storyIds': storyIds.take(StoryHighlight.maxStories).toList(),
      'coverStoryId': coverStoryId,
      'coverUrl': coverUrl,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  //===================================================
  // COVER PHOTO FROM THE PHONE GALLERY
  //
  // Kept with your Stories' files:
  // stories/{uid}/highlight_covers/...
  //===================================================

  Future<String> uploadCover(File photo) async {
    final Reference ref = _files.ref(
      'stories/$_myUid/highlight_covers/'
      '${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    final TaskSnapshot done = await ref.putFile(
      photo,
      SettableMetadata(contentType: 'image/jpeg'),
    );
    return done.ref.getDownloadURL();
  }

  /// Removes a cover photo nobody uses any more. Never fails.
  Future<void> deleteCover(String url) async {
    if (url.trim().isEmpty) {
      return;
    }
    try {
      await _files.refFromURL(url).delete();
    } catch (error) {
      debugPrint('Old highlight cover: $error');
    }
  }

  Future<void> addStory(StoryHighlight highlight, String storyId) {
    if (highlight.storyIds.length >= StoryHighlight.maxStories) {
      throw StateError('This highlight is full.');
    }
    return _highlights(_myUid).doc(highlight.id).update(<String, dynamic>{
      'storyIds': FieldValue.arrayUnion(<String>[storyId]),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> delete(StoryHighlight highlight) async {
    await _highlights(_myUid).doc(highlight.id).delete();
    await deleteCover(highlight.coverUrl);
  }

  /// The highlight's Stories, oldest first. Stories that
  /// were deleted are skipped.
  Future<List<NubifyStory>> loadStories(List<String> storyIds) async {
    final List<String> ids = storyIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    final List<NubifyStory> stories = <NubifyStory>[];

    for (int start = 0; start < ids.length; start += 30) {
      final List<String> chunk = ids.sublist(
        start,
        start + 30 > ids.length ? ids.length : start + 30,
      );
      final QuerySnapshot<Map<String, dynamic>> snapshot = await _firestore
          .collection('stories')
          .where(FieldPath.documentId, whereIn: chunk)
          .get();

      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc
          in snapshot.docs) {
        try {
          stories.add(NubifyStory.fromFirestore(doc));
        } catch (error) {
          debugPrint('Highlight Story ${doc.id}: $error');
        }
      }
    }

    stories.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return stories;
  }
}
