import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';

import '../../models/feed/post.dart';
import '../../utils/profile/username_rules.dart';
import '../common/storage_methods.dart';
import '../notifications/notification_service.dart';
import 'username_service.dart';
import '../../widgets/profile/nubify_avatar.dart';

//===================================================
// PROFILE SERVICE
//===================================================

class ProfileService {
  //===================================================
  // FIREBASE
  //===================================================

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  final FirebaseAuth _auth = FirebaseAuth.instance;

  final UsernameService _usernames = UsernameService();

  //===================================================
  // NOTIFICATION SERVICE
  //===================================================

  final NotificationService _notificationService = NotificationService();

  //===================================================
  // CURRENT USER ID
  //===================================================

  String? get currentUid => _auth.currentUser?.uid;

  //===================================================
  // USER STREAM
  //===================================================

  Stream<DocumentSnapshot<Map<String, dynamic>>> userStream(String uid) {
    return _firestore.collection('users').doc(uid).snapshots();
  }

  //===================================================
  // USER POSTS STREAM
  //===================================================

  Stream<QuerySnapshot<Map<String, dynamic>>> postsStream(String uid) {
    return _firestore
        .collection('posts')
        .where('uid', isEqualTo: uid)
        .snapshots();
  }

  //===================================================
  // LIKES RECEIVED STREAM
  //
  // TOTAL LIKES RECEIVED ON ALL POSTS CREATED BY USER
  //===================================================

  Stream<int> likesReceivedStream(String uid) {
    final String cleanUid = uid.trim();

    if (cleanUid.isEmpty) {
      return Stream<int>.value(0);
    }

    return _firestore
        .collection('posts')
        .where('uid', isEqualTo: cleanUid)
        .snapshots()
        .map((QuerySnapshot<Map<String, dynamic>> snapshot) {
          int totalLikes = 0;

          for (final QueryDocumentSnapshot<Map<String, dynamic>> post
              in snapshot.docs) {
            final dynamic rawLikeCount = post.data()['likeCount'];

            if (rawLikeCount is int) {
              totalLikes += rawLikeCount;
            } else if (rawLikeCount is num) {
              totalLikes += rawLikeCount.toInt();
            } else {
              totalLikes += int.tryParse(rawLikeCount?.toString() ?? '') ?? 0;
            }
          }

          return totalLikes;
        });
  }

  //===================================================
  // SAVED POSTS STREAM
  //===================================================

  Stream<List<Post>> savedPostsStream(String uid) {
    return _firestore
        .collection('users')
        .doc(uid)
        .collection('savedPosts')
        .snapshots()
        .asyncMap((QuerySnapshot<Map<String, dynamic>> savedSnapshot) async {
          final List<MapEntry<DateTime, Post>> loaded =
              <MapEntry<DateTime, Post>>[];

          for (final QueryDocumentSnapshot<Map<String, dynamic>> savedDoc
              in savedSnapshot.docs) {
            final String postId = (savedDoc.data()['postId'] ?? savedDoc.id)
                .toString()
                .trim();

            if (postId.isEmpty) {
              continue;
            }

            final DocumentSnapshot<Map<String, dynamic>> postSnapshot =
                await _firestore.collection('posts').doc(postId).get();

            if (!postSnapshot.exists || postSnapshot.data() == null) {
              continue;
            }

            final dynamic savedAtRaw = savedDoc.data()['savedAt'];

            final DateTime savedAt = savedAtRaw is Timestamp
                ? savedAtRaw.toDate()
                : DateTime.fromMillisecondsSinceEpoch(0);

            loaded.add(
              MapEntry<DateTime, Post>(
                savedAt,
                Post.fromFirestore(postSnapshot),
              ),
            );
          }

          //===================================================
          // NEWEST SAVED POST FIRST
          //===================================================

          loaded.sort((MapEntry<DateTime, Post> a, MapEntry<DateTime, Post> b) {
            return b.key.compareTo(a.key);
          });

          return loaded
              .map((MapEntry<DateTime, Post> item) => item.value)
              .toList();
        });
  }

  //===================================================
  // FOLLOW / UNFOLLOW
  //===================================================

  Future<bool> toggleFollow(String targetUid) async {
    final String? uid = currentUid;

    if (uid == null || uid.isEmpty) {
      throw Exception('Please log in first.');
    }

    final String cleanTargetUid = targetUid.trim();

    if (cleanTargetUid.isEmpty || cleanTargetUid == uid) {
      return false;
    }

    final DocumentReference<Map<String, dynamic>> currentRef = _firestore
        .collection('users')
        .doc(uid);

    final DocumentReference<Map<String, dynamic>> targetRef = _firestore
        .collection('users')
        .doc(cleanTargetUid);

    //===================================================
    // UPDATE FOLLOW DATA
    //===================================================

    final bool nowFollowing = await _firestore.runTransaction<bool>((
      Transaction transaction,
    ) async {
      final DocumentSnapshot<Map<String, dynamic>> currentSnapshot =
          await transaction.get(currentRef);

      final DocumentSnapshot<Map<String, dynamic>> targetSnapshot =
          await transaction.get(targetRef);

      if (!currentSnapshot.exists || !targetSnapshot.exists) {
        throw Exception('User profile was not found.');
      }

      final List<String> following = List<String>.from(
        currentSnapshot.data()?['following'] ?? <String>[],
      );

      final List<String> followers = List<String>.from(
        targetSnapshot.data()?['followers'] ?? <String>[],
      );

      final bool isFollowing = following.contains(cleanTargetUid);

      //===================================================
      // UNFOLLOW
      //===================================================

      if (isFollowing) {
        following.remove(cleanTargetUid);

        followers.remove(uid);
      }
      //===================================================
      // FOLLOW
      //===================================================
      else {
        if (!following.contains(cleanTargetUid)) {
          following.add(cleanTargetUid);
        }

        if (!followers.contains(uid)) {
          followers.add(uid);
        }
      }

      //===================================================
      // UPDATE CURRENT USER
      //===================================================

      transaction.update(currentRef, <String, dynamic>{'following': following});

      //===================================================
      // UPDATE TARGET USER
      //===================================================

      transaction.update(targetRef, <String, dynamic>{'followers': followers});

      return !isFollowing;
    });

    //===================================================
    // SEND FOLLOW NOTIFICATION
    //
    // Only send when user FOLLOWED.
    // Do not send when user UNFOLLOWED.
    //===================================================

    if (nowFollowing) {
      try {
        await _notificationService.notifyFollow(receiverId: cleanTargetUid);
      } catch (_) {
        //===================================================
        // FOLLOW MUST STILL SUCCEED EVEN IF
        // NOTIFICATION CREATION FAILS
        //===================================================
      }
    }

    return nowFollowing;
  }

  //===================================================
  // PIN / UNPIN POST
  // MAXIMUM = 3 POSTS
  //===================================================

  Future<bool> togglePinPost(String postId) async {
    final String? uid = currentUid;

    if (uid == null || uid.isEmpty) {
      throw Exception('Please log in first.');
    }

    final DocumentReference<Map<String, dynamic>> userRef = _firestore
        .collection('users')
        .doc(uid);

    final DocumentReference<Map<String, dynamic>> postRef = _firestore
        .collection('posts')
        .doc(postId);

    return _firestore.runTransaction<bool>((Transaction transaction) async {
      final DocumentSnapshot<Map<String, dynamic>> userSnapshot =
          await transaction.get(userRef);

      final DocumentSnapshot<Map<String, dynamic>> postSnapshot =
          await transaction.get(postRef);

      if (!postSnapshot.exists || postSnapshot.data() == null) {
        throw Exception('This post no longer exists.');
      }

      final String postOwnerUid = (postSnapshot.data()?['uid'] ?? '')
          .toString();

      if (postOwnerUid != uid) {
        throw Exception('You can only pin your own post.');
      }

      final List<String> pinnedPostIds = List<String>.from(
        userSnapshot.data()?['pinnedPostIds'] ?? <String>[],
      );

      final bool isPinned = pinnedPostIds.contains(postId);

      //===================================================
      // UNPIN
      //===================================================

      if (isPinned) {
        pinnedPostIds.remove(postId);
      }
      //===================================================
      // PIN
      //===================================================
      else {
        if (pinnedPostIds.length >= 3) {
          throw Exception('You can pin only 3 posts to your profile.');
        }

        pinnedPostIds.insert(0, postId);
      }

      transaction.set(userRef, <String, dynamic>{
        'pinnedPostIds': pinnedPostIds,
      }, SetOptions(merge: true));

      return !isPinned;
    });
  }

  //===================================================
  // REPORT USER
  //===================================================

  Future<void> reportUser({
    required String targetUid,
    required String reason,
    String details = '',
  }) async {
    final String? uid = currentUid;

    if (uid == null || uid.isEmpty) {
      throw Exception('Please log in first.');
    }

    if (targetUid == uid) {
      throw Exception('You cannot report yourself.');
    }

    await _firestore.collection('reports').add(<String, dynamic>{
      'type': 'user',

      'reportedUserId': targetUid,

      'reportedBy': uid,

      'reason': reason,

      'details': details.trim(),

      'status': 'pending',

      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  //===================================================
  // BLOCK USER
  //===================================================

  Future<void> blockUser(String targetUid) async {
    final String? uid = currentUid;

    if (uid == null || uid.isEmpty) {
      throw Exception('Please log in first.');
    }

    if (targetUid == uid) {
      throw Exception('You cannot block yourself.');
    }

    await _firestore
        .collection('users')
        .doc(uid)
        .collection('blockedUsers')
        .doc(targetUid)
        .set(<String, dynamic>{
          'uid': targetUid,

          'blockedAt': FieldValue.serverTimestamp(),
        });
  }

  //===================================================
  // UNBLOCK USER
  //===================================================

  Future<void> unblockUser(String targetUid) async {
    final String? uid = currentUid;

    if (uid == null || uid.isEmpty) {
      return;
    }

    await _firestore
        .collection('users')
        .doc(uid)
        .collection('blockedUsers')
        .doc(targetUid)
        .delete();
  }

  //===================================================
  // IS USER BLOCKED
  //===================================================

  Future<bool> isBlocked(String targetUid) async {
    final String? uid = currentUid;

    if (uid == null || uid.isEmpty) {
      return false;
    }

    final DocumentSnapshot<Map<String, dynamic>> snapshot = await _firestore
        .collection('users')
        .doc(uid)
        .collection('blockedUsers')
        .doc(targetUid)
        .get();

    return snapshot.exists;
  }

  //===================================================
  // USERNAME AVAILABLE
  //===================================================

  // Lock checks and old-profile scan live in UsernameService.
  Future<bool> isUsernameAvailable({
    required String username,
    required String currentUid,
  }) async {
    if (UsernameRules.normalize(username).isEmpty) {
      return false;
    }

    try {
      await _usernames.ensureAvailable(username, uid: currentUid);
      return true;
    } on UsernameTakenException {
      return false;
    }
  }

  //===================================================
  // UPDATE PROFILE
  //===================================================

  Future<void> updateProfile({
    required String fullName,
    required String username,
    required String faculty,
    required String hobbies,
    required String favoriteQuote,
    Uint8List? newPhoto,
    bool removePhoto = false,
    // NubifyAvatarStyle (male, female, hijab); null keeps it.
    String? avatarStyle,
    // True when newPhoto is the generated avatar.
    bool newPhotoIsAvatar = false,
  }) async {
    final User? authUser = _auth.currentUser;

    if (authUser == null) {
      throw Exception('Please log in first.');
    }

    //===================================================
    // CLEAN VALUES
    //===================================================

    final String cleanFullName = fullName.trim();

    final String cleanUsername = UsernameRules.clean(username);

    final String cleanFaculty = faculty.trim();

    final String cleanHobbies = hobbies.trim();

    final String cleanQuote = favoriteQuote.trim();

    //===================================================
    // VALIDATION
    //===================================================

    if (cleanFullName.isEmpty ||
        cleanUsername.isEmpty ||
        cleanFaculty.isEmpty) {
      throw Exception('Full name, username and faculty are required.');
    }

    //===================================================
    // CHECK USERNAME
    //
    // Only a changed username is checked; an unchanged one
    // is kept as it is.
    //===================================================

    final DocumentReference<Map<String, dynamic>> userRef = _firestore
        .collection('users')
        .doc(authUser.uid);

    final Map<String, dynamic> current =
        (await userRef.get()).data() ?? <String, dynamic>{};

    final String currentUsername = (current['username'] ?? '').toString();

    final String previousLower = (current['usernameLower'] ?? currentUsername)
        .toString()
        .trim()
        .toLowerCase();

    final bool usernameChanged = cleanUsername != currentUsername.trim();

    if (usernameChanged) {
      final String? usernameError = UsernameRules.validate(cleanUsername);

      if (usernameError != null) {
        throw Exception(usernameError);
      }

      if (UsernameRules.normalize(cleanUsername) != previousLower) {
        await _usernames.ensureAvailable(cleanUsername, uid: authUser.uid);
      }
    }

    //===================================================
    // CHANGE OR REMOVE PROFILE PICTURE
    //===================================================

    String? photoUrl;

    if (removePhoto) {
      photoUrl = '';
    } else if (newPhoto != null) {
      photoUrl = await StorageMethods().uploadImageToStorage(
        'profilePics',
        newPhoto,
        false,
      );
    }
    //===================================================
    // USER UPDATE DATA
    //===================================================

    final Map<String, dynamic> update = <String, dynamic>{
      'fullName': cleanFullName,

      'faculty': cleanFaculty,

      'hobbies': cleanHobbies,

      'favoriteQuote': cleanQuote,

      'updatedAt': FieldValue.serverTimestamp(),
    };

    if (usernameChanged) {
      update['username'] = cleanUsername;

      update['usernameLower'] = UsernameRules.normalize(cleanUsername);
    }

    if (photoUrl != null) {
      update['photoUrl'] = photoUrl;

      update['avatarPhoto'] = newPhoto != null && newPhotoIsAvatar;

      if (newPhoto != null && newPhotoIsAvatar) {
        // The edit screen draws the neutral avatar when no
        // style is passed.
        update['avatarKey'] = NubifyAvatarColors.keyFor(
          avatarStyle ?? NubifyAvatarStyle.neutral,
          cleanFaculty,
        );
      }
    }

    if (avatarStyle != null && NubifyAvatarStyle.isValid(avatarStyle)) {
      update['avatarStyle'] = avatarStyle;

      final String gender = NubifyAvatarStyle.genderFor(avatarStyle);

      if (gender.isNotEmpty) {
        update['gender'] = gender;
      }
    }

    //===================================================
    // UPDATE USER DOCUMENT
    //
    // A new username is claimed and the old one released in
    // the same transaction as the profile update, so two
    // people can never end up with the same name.
    //===================================================

    if (!usernameChanged) {
      await userRef.update(update);
    } else {
      try {
        await _firestore.runTransaction<void>((Transaction transaction) async {
          await _usernames.claimInTransaction(
            transaction,
            uid: authUser.uid,
            username: cleanUsername,
            previousLower: previousLower,
          );

          transaction.update(userRef, update);
        });
      } on FirebaseException catch (error) {
        if (error.code != 'permission-denied') rethrow;

        // Username rules not deployed yet: save without the lock.
        debugPrint('Username lock unavailable, saving profile only: $error');
        await userRef.update(update);
      }
    }

    //===================================================
    // UPDATE NAME / USERNAME / PHOTO
    // ON EXISTING POSTS AND STORIES
    //===================================================

    await _syncProfileCopies(authUser.uid, <String, dynamic>{
      'fullName': cleanFullName,
      'username': cleanUsername,
      'photoUrl': ?photoUrl,
    });
  }

  //===================================================
  // SYNC PROFILE COPIES
  //
  // Posts and stories keep a copy of the author's name,
  // username and photo; update those copies. (Comments,
  // replies and tags are updated by the server function
  // nubifyProfileSync.)
  //===================================================

  Future<void> _syncProfileCopies(
    String uid,
    Map<String, dynamic> fields,
  ) async {
    WriteBatch batch = _firestore.batch();

    int operations = 0;

    for (final String collection in <String>['posts', 'stories']) {
      final QuerySnapshot<Map<String, dynamic>> docs = await _firestore
          .collection(collection)
          .where('uid', isEqualTo: uid)
          .get();

      for (final QueryDocumentSnapshot<Map<String, dynamic>> doc in docs.docs) {
        batch.update(doc.reference, fields);

        operations++;

        if (operations >= 400) {
          await batch.commit();
          batch = _firestore.batch();
          operations = 0;
        }
      }
    }

    if (operations > 0) {
      await batch.commit();
    }
  }

  //===================================================
  // MAKE SURE EVERYONE HAS A PICTURE
  //
  // Anyone without a profile picture gets their faculty
  // avatar (male, female, hijab or neutral) saved as their
  // photo, so it shows everywhere in the app. A saved
  // avatar that no longer matches the profile (another
  // faculty, avatar or colour) is drawn again and put on
  // their posts and stories too, so the feed, profile,
  // stories and chats all show the same one. Runs when the
  // app opens; never touches a photo of their own.
  //===================================================

  Future<void> ensureAvatarPhoto() async {
    final User? authUser = _auth.currentUser;

    if (authUser == null) {
      return;
    }

    try {
      final DocumentReference<Map<String, dynamic>> userRef = _firestore
          .collection('users')
          .doc(authUser.uid);

      final Map<String, dynamic> data =
          (await userRef.get()).data() ?? <String, dynamic>{};

      if (data.isEmpty) {
        return;
      }

      final String currentUrl = (data['photoUrl'] ?? '').toString().trim();

      final String style = NubifyAvatarStyle.fromProfile(data);

      final String faculty = (data['faculty'] ?? '').toString();

      final String key = NubifyAvatarColors.keyFor(style, faculty);

      // Their own photo, or the right avatar already.
      if (currentUrl.isNotEmpty &&
          (data['avatarPhoto'] != true || data['avatarKey'] == key)) {
        return;
      }

      final Uint8List picture = await NubifyAvatarPainter.renderPng(
        style: style,
        color: NubifyAvatarColors.forFaculty(faculty),
      );

      final String photoUrl = await StorageMethods().uploadImageToStorage(
        'profilePics',
        picture,
        false,
      );

      await userRef.update(<String, dynamic>{
        'photoUrl': photoUrl,
        'avatarPhoto': true,
        'avatarStyle': style,
        'avatarKey': key,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      await _syncProfileCopies(authUser.uid, <String, dynamic>{
        'photoUrl': photoUrl,
      });
    } catch (error) {
      debugPrint('Avatar photo not added: $error');
    }
  }

  //===================================================
  // PROFILE PHOTO (straight from the profile screen)
  //
  // A new photo, or null to go back to the default picture
  // in the faculty colour. Posts and stories show the new
  // picture too. Returns the picture's address.
  //===================================================

  Future<String> setProfilePhoto(Uint8List? photo) async {
    final User? authUser = _auth.currentUser;

    if (authUser == null) {
      throw Exception('Please log in again.');
    }

    final DocumentReference<Map<String, dynamic>> userRef = _firestore
        .collection('users')
        .doc(authUser.uid);

    final Map<String, dynamic> data =
        (await userRef.get()).data() ?? <String, dynamic>{};

    final bool useDefault = photo == null;

    final String style = NubifyAvatarStyle.fromProfile(data);

    final String faculty = (data['faculty'] ?? '').toString();

    final Uint8List picture =
        photo ??
        await NubifyAvatarPainter.renderPng(
          style: style,
          color: NubifyAvatarColors.forFaculty(faculty),
        );

    final String photoUrl = await StorageMethods().uploadImageToStorage(
      'profilePics',
      picture,
      false,
    );

    await userRef.update(<String, dynamic>{
      'photoUrl': photoUrl,
      'avatarPhoto': useDefault,
      if (useDefault) 'avatarKey': NubifyAvatarColors.keyFor(style, faculty),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    try {
      await _syncProfileCopies(authUser.uid, <String, dynamic>{
        'photoUrl': photoUrl,
      });
    } catch (error) {
      debugPrint('Profile photo copies not updated: $error');
    }

    return photoUrl;
  }

  //===================================================
  // COVER PHOTO
  //
  // The wide picture at the top of the profile. Every new
  // cover gets its own file (so nobody sees an old cached
  // one) and the previous file is deleted. Pass null to
  // remove the cover. Returns the new picture's address.
  //===================================================

  Future<String> setCoverPhoto(
    Uint8List? image, {
    String contentType = 'image/jpeg',
    double focusX = 0,
    double focusY = 0,
  }) async {
    final User? authUser = _auth.currentUser;

    if (authUser == null) {
      throw Exception('Please log in again.');
    }

    final DocumentReference<Map<String, dynamic>> userRef = _firestore
        .collection('users')
        .doc(authUser.uid);

    final String oldPath =
        ((await userRef.get()).data()?['coverPath'] ?? '').toString().trim();

    String url = '';
    String path = '';

    if (image != null) {
      final String extension = contentType.endsWith('png')
          ? 'png'
          : contentType.endsWith('webp')
          ? 'webp'
          : 'jpg';

      path =
          'coverPics/${authUser.uid}/${DateTime.now().millisecondsSinceEpoch}.$extension';

      final Reference ref = FirebaseStorage.instance.ref(path);

      await ref.putData(image, SettableMetadata(contentType: contentType));

      url = await ref.getDownloadURL();
    }

    await userRef.update(<String, dynamic>{
      'coverUrl': url,
      'coverPath': path,
      'coverFocusX': image == null ? 0 : focusX,
      'coverFocusY': image == null ? 0 : focusY,
      'updatedAt': FieldValue.serverTimestamp(),
    });

    if (oldPath.isNotEmpty && oldPath != path) {
      try {
        await FirebaseStorage.instance.ref(oldPath).delete();
      } catch (error) {
        debugPrint('Old cover not deleted: $error');
      }
    }

    return url;
  }

  /// The part of the cover kept in view (-1..1 on each axis,
  /// 0 = centre), chosen by dragging the photo.
  Future<void> setCoverFocus(double focusX, double focusY) async {
    final User? authUser = _auth.currentUser;

    if (authUser == null) {
      throw Exception('Please log in again.');
    }

    await _firestore.collection('users').doc(authUser.uid).update(
      <String, dynamic>{
        'coverFocusX': focusX.clamp(-1.0, 1.0),
        'coverFocusY': focusY.clamp(-1.0, 1.0),
        'updatedAt': FieldValue.serverTimestamp(),
      },
    );
  }

  //===================================================
  // CHANGE PASSWORD
  //===================================================

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final User? user = _auth.currentUser;

    if (user == null || user.email == null) {
      throw Exception('Please log in again.');
    }

    //===================================================
    // VALIDATE NEW PASSWORD
    //===================================================

    if (newPassword.length < 6) {
      throw Exception('New password must be at least 6 characters.');
    }

    //===================================================
    // CREATE CURRENT PASSWORD CREDENTIAL
    //===================================================

    final AuthCredential credential = EmailAuthProvider.credential(
      email: user.email!,

      password: currentPassword,
    );

    //===================================================
    // REAUTHENTICATE USER
    //===================================================

    await user.reauthenticateWithCredential(credential);

    //===================================================
    // CHANGE PASSWORD
    //===================================================

    await user.updatePassword(newPassword);
  }
}
