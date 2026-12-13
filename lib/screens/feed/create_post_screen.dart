import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import '../../l10n/nubify_text.dart';
import '../../models/stories/story.dart';
import '../../services/notifications/notification_service.dart';
import '../../utils/feed/mentions.dart';
import '../../widgets/feed/mention_suggestions.dart';
import '../../widgets/links/universal_link_text.dart' show kNubifyMentionColor;
import '../stories/story_people_picker_screen.dart';
import 'post_preview_screen.dart';
import '../../widgets/common/app_guide.dart';

class CreatePostScreen extends StatefulWidget {
  const CreatePostScreen({super.key});

  @override
  State<CreatePostScreen> createState() =>
      _CreatePostScreenState();
}

class _CreatePostScreenState
    extends State<CreatePostScreen> {
  // ============================================================
  // FIREBASE
  // ============================================================

  final FirebaseAuth _auth =
      FirebaseAuth.instance;

  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  final FirebaseStorage _storage =
      FirebaseStorage.instance;

  // ============================================================
  // CONTROLLERS
  // ============================================================

  final TextEditingController _captionController =
  TextEditingController();

  final TextEditingController _pollQuestionController =
  TextEditingController();

  // ============================================================
  // IMAGE PICKER
  // ============================================================

  final ImagePicker _imagePicker =
  ImagePicker();

  // ============================================================
  // MEDIA
  // ============================================================

  List<XFile> _selectedMedia = [];

  // ============================================================
  // POLL
  // ============================================================

  bool _createPoll = false;

  final List<TextEditingController>
  _pollOptionControllers = [];

  // ============================================================
  // TAGS
  // ============================================================

  // Never you: the picker leaves you out, and so do
  // typed @mentions of your own name.
  List<StoryPerson> _tagged = <StoryPerson>[];

  // Removed in the preview: a typed @mention of them is
  // not tagged again.
  final Set<String> _untagged = <String>{};

  // ============================================================
  // @MENTION BEING TYPED
  // ============================================================

  MentionQuery? _mention;

  // The "@" whose suggestions were skipped.
  int? _skippedMentionAt;

  // ============================================================
  // LOADING
  // ============================================================

  bool _isPosting = false;

  // ============================================================
  // CONSTANTS
  // ============================================================

  static const int _maxMedia = 10;

  static const int _minPollOptions = 2;

  static const int _maxPollOptions = 10;

  // ============================================================
  // INIT
  // ============================================================

  @override
  void initState() {
    super.initState();

    // First visit: a short guide to this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        AppGuide.showOnce(context, 'createPost');
      }
    });

    _addPollOption();
    _addPollOption();

    _captionController.addListener(_onCaptionChanged);
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    _captionController.dispose();

    _pollQuestionController.dispose();

    for (final controller
    in _pollOptionControllers) {
      controller.dispose();
    }

    super.dispose();
  }

  // ============================================================
  // ADD POLL OPTION
  // ============================================================

  void _addPollOption() {
    if (_pollOptionControllers.length >=
        _maxPollOptions) {
      return;
    }

    setState(() {
      _pollOptionControllers.add(
        TextEditingController(),
      );
    });
  }

  // ============================================================
  // REMOVE POLL OPTION
  // ============================================================

  void _removePollOption(int index) {
    if (_pollOptionControllers.length <=
        _minPollOptions) {
      return;
    }

    final controller =
    _pollOptionControllers.removeAt(index);

    setState(() {});

    // Dispose only after this frame has removed its text
    // field; disposing first breaks the field's clean-up.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
    });
  }

  // ============================================================
  // MEDIA TYPE
  // ============================================================

  bool _isVideo(XFile file) {
    final String path =
    file.path.toLowerCase();

    return path.endsWith('.mp4') ||
        path.endsWith('.mov') ||
        path.endsWith('.avi') ||
        path.endsWith('.mkv') ||
        path.endsWith('.webm');
  }

  // ============================================================
  // NUBUZZ DETECTION
  //
  // EXACTLY ONE VIDEO = NUBUZZ
  //
  // 1 image            -> Feed
  // Multiple images    -> Feed
  // 1 video            -> Feed + NUBUZZ
  // Multiple videos    -> Feed
  // Image + video      -> Feed
  // ============================================================

  bool _detectNUBuzz() {
    if (_selectedMedia.length != 1) {
      return false;
    }

    return _isVideo(
      _selectedMedia.first,
    );
  }

  // ============================================================
  // VIDEO LENGTH
  //
  // FEED AND NUBUZZ VIDEOS = MAXIMUM 5 MIN.
  // ============================================================

  static const Duration _maxVideoLength =
  Duration(minutes: 5);

  Future<bool> _videoTooLong(XFile file) async {
    final VideoPlayerController controller =
    VideoPlayerController.file(
      File(file.path),
    );

    try {
      await controller.initialize();

      // One second of slack for rounding.
      return controller.value.duration >
          _maxVideoLength + const Duration(seconds: 1);
    } catch (_) {
      // Length unknown: let the upload decide.
      return false;
    } finally {
      await controller.dispose();
    }
  }

  // ============================================================
  // SELECT MEDIA
  // ============================================================

  Future<void> _selectMedia() async {
    try {
      final List<XFile> picked =
      await _imagePicker.pickMultipleMedia();

      if (picked.isEmpty) {
        return;
      }

      // Leave out videos longer than 5 minutes.
      final List<XFile> files = <XFile>[];

      for (final XFile file in picked) {
        if (_isVideo(file) && await _videoTooLong(file)) {
          continue;
        }

        files.add(file);
      }

      if (!mounted) return;

      if (files.length < picked.length) {
        _showMessage(
          context.tr('Videos can be up to 5 minutes. Longer videos were left out.'),
        );
      }

      if (!mounted || files.isEmpty) {
        return;
      }

      if (files.length > _maxMedia) {
        _showMessage(
          context.tr('You can select up to {maxMedia} photos/videos.', {'maxMedia': _maxMedia}),
        );
      }

      final List<XFile> limitedFiles =
      files.take(_maxMedia).toList();

      setState(() {
        _selectedMedia = limitedFiles;
      });
    } catch (e) {
      debugPrint(
        'Media selection error: $e',
      );

      _showMessage(
        context.tr('Unable to select media.'),
      );
    }
  }

  // ============================================================
  // REMOVE MEDIA
  // ============================================================

  void _removeMedia(int index) {
    setState(() {
      _selectedMedia.removeAt(index);
    });
  }

  // ============================================================
  // VALIDATE POLL
  // ============================================================

  bool _validatePoll() {
    if (!_createPoll) {
      return true;
    }

    final String question =
    _pollQuestionController.text.trim();

    if (question.isEmpty) {
      _showMessage(
        context.tr('Please enter a poll question.'),
      );

      return false;
    }

    if (_pollOptionControllers.length <
        _minPollOptions) {
      _showMessage(
        context.tr('A poll needs at least 2 options.'),
      );

      return false;
    }

    final List<String> options =
    _pollOptionControllers
        .map(
          (controller) =>
          controller.text.trim(),
    )
        .where(
          (text) => text.isNotEmpty,
    )
        .toList();

    if (options.length < 2) {
      _showMessage(
        context.tr('Please enter at least 2 poll options.'),
      );

      return false;
    }

    final Set<String> uniqueOptions =
    options
        .map(
          (option) =>
          option.toLowerCase(),
    )
        .toSet();

    if (uniqueOptions.length !=
        options.length) {
      _showMessage(
        context.tr('Poll options must be different.'),
      );

      return false;
    }

    return true;
  }

  //===================================================
// UPLOAD MEDIA + VIDEO THUMBNAILS
//===================================================

  Future<List<Map<String, dynamic>>>
  _uploadMedia() async {
    final User? user =
        _auth.currentUser;

    if (user == null) {
      throw Exception(
        context.tr('User is not logged in.'),
      );
    }

    final List<Map<String, dynamic>>
    uploadedMedia =
    <Map<String, dynamic>>[];

    for (
    int i = 0;
    i < _selectedMedia.length;
    i++
    ) {
      final XFile file =
      _selectedMedia[i];

      final bool video =
      _isVideo(
        file,
      );

      final String extension =
          file.path
              .split('.')
              .last;

      final String baseName =
          '${DateTime.now().microsecondsSinceEpoch}_$i';

      final String fileName =
          '$baseName.$extension';

      final String path =
          'posts/${user.uid}/$fileName';

      final Reference reference =
      _storage
          .ref()
          .child(
        path,
      );

      final TaskSnapshot snapshot =
      await reference.putFile(
        File(
          file.path,
        ),
      );

      final String downloadUrl =
      await snapshot.ref
          .getDownloadURL();

      String thumbnailUrl =
          '';

      //===================================================
      // VIDEO THUMBNAIL
      //===================================================

      if (video) {
        try {
          final Directory temp =
          await getTemporaryDirectory();

          final String? thumbnailPath =
          await VideoThumbnail
              .thumbnailFile(
            video:
            file.path,

            thumbnailPath:
            temp.path,

            imageFormat:
            ImageFormat.JPEG,

            maxWidth:
            720,

            quality:
            82,
          );

          if (thumbnailPath !=
              null) {
            final File thumbFile =
            File(
              thumbnailPath,
            );

            if (await thumbFile
                .exists()) {
              final String thumbStoragePath =
                  'posts/${user.uid}/thumbnails/$baseName.jpg';

              final TaskSnapshot thumbSnapshot =
              await _storage
                  .ref()
                  .child(
                thumbStoragePath,
              )
                  .putFile(
                thumbFile,

                SettableMetadata(
                  contentType:
                  'image/jpeg',
                ),
              );

              thumbnailUrl =
              await thumbSnapshot.ref
                  .getDownloadURL();
            }
          }
        } catch (error) {
          debugPrint(
            'Post thumbnail error: $error',
          );
        }
      }

      uploadedMedia.add(
        <String, dynamic>{
          'url':
          downloadUrl,

          'type':
          video
              ? 'video'
              : 'image',

          'path':
          path,

          'storagePath':
          path,

          'fileName':
          fileName,

          'order':
          i,

          'thumbnailUrl':
          thumbnailUrl,
        },
      );
    }

    return uploadedMedia;
  }
  // ============================================================
  // CREATE POLL DATA
  // ============================================================

  Map<String, dynamic>? _buildPollData() {
    if (!_createPoll) {
      return null;
    }

    final List<Map<String, dynamic>>
    options = [];

    for (final controller
    in _pollOptionControllers) {
      final String text =
      controller.text.trim();

      if (text.isEmpty) {
        continue;
      }

      options.add({
        'text': text,
        'votes': 0,
      });
    }

    final Timestamp now =
    Timestamp.now();

    final Timestamp expiresAt =
    Timestamp.fromDate(
      DateTime.now().add(
        const Duration(hours: 24),
      ),
    );

    return {
      'question':
      _pollQuestionController.text.trim(),
      'options': options,
      'totalVotes': 0,
      'votedUserIds': [],
      'createdAt': now,
      'expiresAt': expiresAt,
      'isExpired': false,
      'winnerOptionIndex': null,
      'winnerText': null,
      'winnerVotes': 0,
    };
  }

  // ============================================================
  // @MENTIONS WHILE TYPING
  // ============================================================

  void _onCaptionChanged() {
    final MentionQuery? typed = Mentions.typingAt(_captionController.value);

    final MentionQuery? shown =
        typed != null && typed.start != _skippedMentionAt ? typed : null;

    if (shown?.start != _mention?.start || shown?.query != _mention?.query) {
      setState(() => _mention = shown);
    }
  }

  void _pickMention(StoryPerson person) {
    final MentionQuery? typed = _mention;

    if (typed == null) {
      return;
    }

    final String insert = '@${person.username} ';

    _captionController.value = TextEditingValue(
      text: _captionController.text.replaceRange(typed.start, typed.end, insert),
      selection: TextSelection.collapsed(offset: typed.start + insert.length),
    );

    setState(() {
      _mention = null;
      _addTag(person);
    });
  }

  void _skipMention() {
    setState(() {
      _skippedMentionAt = _mention?.start;
      _mention = null;
    });
  }

  void _addTag(StoryPerson person) {
    if (person.uid == _auth.currentUser?.uid) {
      return;
    }
    _untagged.remove(person.uid);
    if (!_tagged.any((StoryPerson p) => p.uid == person.uid)) {
      _tagged.add(person);
    }
  }

  // People typed as @username but not picked from the
  // list: found by their username and tagged too.
  Future<List<StoryPerson>> _withTypedMentions(
    String caption,
    List<StoryPerson> tagged,
    String myUid,
  ) async {
    final List<StoryPerson> result = List<StoryPerson>.of(tagged);

    final Set<String> have = tagged
        .map((StoryPerson p) => p.username.toLowerCase())
        .toSet();

    for (final String name in Mentions.usernamesIn(caption)) {
      if (have.contains(name) || result.length >= 20) {
        continue;
      }

      final String? uid = await Mentions.uidFor(name);

      if (uid == null ||
          uid == myUid ||
          _untagged.contains(uid) ||
          result.any((StoryPerson p) => p.uid == uid)) {
        continue;
      }

      final Map<String, dynamic>? data =
          (await _firestore.collection('users').doc(uid).get()).data();

      if (data != null) {
        result.add(StoryPerson.fromMap(data, fallbackUid: uid));
      }
    }

    return result;
  }

  // ============================================================
  // REVIEW (POST TAPPED): CHECK, THEN THE PREVIEW SCREEN
  // ============================================================

  Future<void> _review() async {
    if (_isPosting) {
      return;
    }

    final User? user =
        _auth.currentUser;

    if (user == null) {
      _showMessage(
        context.tr('Please log in first.'),
      );

      return;
    }

    if (!_validatePoll()) {
      return;
    }

    final String caption =
    _captionController.text.trim();

    if (caption.isEmpty &&
        _selectedMedia.isEmpty &&
        !_createPoll) {
      _showMessage(
        context.tr('Write something or add media.'),
      );

      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _isPosting = true;
      _mention = null;
    });

    Map<String, dynamic> me = <String, dynamic>{};

    List<StoryPerson> tagged = _tagged
        .where((StoryPerson p) => p.uid != user.uid)
        .toList();

    try {
      me = (await _firestore.collection('users').doc(user.uid).get()).data() ??
          <String, dynamic>{};

      tagged = await _withTypedMentions(caption, tagged, user.uid);
    } catch (error) {
      debugPrint('Post review: $error');
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _isPosting = false;
      _tagged = tagged;
    });

    final Map<String, dynamic> myProfile = me;

    final String? postId = await PostPreviewScreen.open(
      context,
      PostPreviewScreen(
        uid: _auth.currentUser?.uid ?? '',
        name: (me['fullName'] ?? '').toString(),
        username: (me['username'] ?? '').toString(),
        photoUrl: (me['photoUrl'] ?? '').toString(),
        caption: caption,
        media: _selectedMedia
            .map(
              (XFile file) =>
                  PostPreviewMedia(path: file.path, isVideo: _isVideo(file)),
            )
            .toList(),
        tagged: tagged,
        pollQuestion: _createPoll ? _pollQuestionController.text.trim() : '',
        pollOptions: _createPoll
            ? _pollOptionControllers
                  .map((TextEditingController c) => c.text.trim())
                  .where((String text) => text.isNotEmpty)
                  .toList()
            : const <String>[],
        isNUBuzz: _detectNUBuzz(),
        onTaggedChanged: (List<StoryPerson> now) {
          final Set<String> kept = now.map((StoryPerson p) => p.uid).toSet();
          setState(() {
            _untagged.addAll(
              _tagged
                  .map((StoryPerson p) => p.uid)
                  .where((String uid) => !kept.contains(uid)),
            );
            _tagged = List<StoryPerson>.of(now);
          });
        },
        onShare: (List<StoryPerson> finalTags) =>
            _createPost(finalTags, myProfile),
      ),
    );

    if (postId == null || !mounted) {
      return;
    }

//==========================
// RETURN NEW POST ID
//==========================

    Navigator.pop<String>(
      context,
      postId,
    );
  }

  // ============================================================
  // CREATE POST (FROM THE PREVIEW)
  //
  // Returns the new post id, or null when it failed.
  // ============================================================

  Future<String?> _createPost(
    List<StoryPerson> tagged,
    Map<String, dynamic> userData,
  ) async {
    final User? user =
        _auth.currentUser;

    if (user == null) {
      _showMessage(
        context.tr('Please log in first.'),
      );

      return null;
    }

    final String caption =
    _captionController.text.trim();

    // Never tag yourself.
    final List<StoryPerson> finalTags = tagged
        .where((StoryPerson p) => p.uid.isNotEmpty && p.uid != user.uid)
        .toList();

    setState(() {
      _isPosting = true;
    });

    try {
      final String username =
          userData['username']
              ?.toString() ??
              '';

      final String fullName =
          userData['fullName']
              ?.toString() ??
              '';

      final String photoUrl =
          userData['photoUrl']
              ?.toString() ??
              '';

      // ----------------------------------------------------------
      // POST ID
      // ----------------------------------------------------------

      final DocumentReference postRef =
      _firestore
          .collection('posts')
          .doc();

      final String postId =
          postRef.id;

      // ----------------------------------------------------------
      // UPLOAD MEDIA
      // ----------------------------------------------------------

      final List<Map<String, dynamic>>
      uploadedMedia =
      await _uploadMedia();

      // ----------------------------------------------------------
      // NUBUZZ
      // ----------------------------------------------------------

      final bool isNUBuzz =
      _detectNUBuzz();

      // ----------------------------------------------------------
      // POLL
      // ----------------------------------------------------------

      final Map<String, dynamic>?
      pollData =
      _buildPollData();

      // ----------------------------------------------------------
      // POST TYPE
      // ----------------------------------------------------------

      String postType = 'text';

      if (uploadedMedia.isNotEmpty) {
        postType = isNUBuzz
            ? 'nubuzz'
            : 'media';
      }

      if (pollData != null) {
        postType = 'poll';
      }

      // ----------------------------------------------------------
      // FIRESTORE DATA
      // ----------------------------------------------------------

      final Map<String, dynamic>
      postData = {
        'postId': postId,
        'uid': user.uid,
        'username': username,
        'fullName': fullName,
        'photoUrl': photoUrl,
        'caption': caption,
        'media': uploadedMedia,
        'mediaCount':
        uploadedMedia.length,
        'isNUBuzz': isNUBuzz,
        'postType': postType,
        'hasPoll':
        pollData != null,
        'poll': pollData,
        'taggedUsers':
        finalTags.map((StoryPerson p) => p.username).toList(),
        'taggedUserIds':
        finalTags.map((StoryPerson p) => p.uid).toList(),
        'likes': [],
        'likeCount': 0,
        'commentCount': 0,
        'shareCount': 0,
        'repostCount': 0,
        'viewCount': 0,

//==========================
// POST TIME
//==========================

        'createdAt':
        FieldValue.serverTimestamp(),

        'clientCreatedAt':
        Timestamp.now(),
      };

      // ----------------------------------------------------------
      // SAVE POST
      // ----------------------------------------------------------

      await postRef.set(
        postData,
      );

      // ----------------------------------------------------------
      // TELL EVERYONE TAGGED (a failure must not stop the post)
      // ----------------------------------------------------------

      final NotificationService notifications =
      NotificationService();

      for (final String taggedId
          in finalTags.map((StoryPerson p) => p.uid).toSet()) {
        notifications
            .notifyTag(
          taggedUserId: taggedId,
          postId: postId,
        )
            .catchError((Object error) {
          debugPrint('Tag notification error: $error');
        });
      }

      // Shown first under "@" next time.
      MentionPeople.remember(finalTags);

      return postId;
    } catch (e) {
      debugPrint(
        'Create post error: $e',
      );

      if (mounted) {
        _showMessage(
          context.tr('Unable to create post.'),
        );
      }

      return null;
    } finally {
      if (mounted) {
        setState(() {
          _isPosting = false;
        });
      }
    }
  }

  // ============================================================
  // TAG USERS (FULL-SCREEN PICKER, WITH SEARCH)
  // ============================================================

  Future<void> _showTagUsers() async {
    final List<StoryPerson>? result =
        await Navigator.push<List<StoryPerson>>(
      context,
      MaterialPageRoute<List<StoryPerson>>(
        builder: (_) => StoryPeoplePickerScreen(
          title: context.tr('Tag People'),
          initialSelected: _tagged,
          maxSelection: 20,
        ),
      ),
    );

    if (result == null || !mounted) {
      return;
    }

    final String? me = _auth.currentUser?.uid;

    setState(() {
      final Set<String> kept = result.map((StoryPerson p) => p.uid).toSet();
      _untagged.addAll(
        _tagged.map((StoryPerson p) => p.uid).where((String uid) => !kept.contains(uid)),
      );
      _untagged.removeAll(kept);
      _tagged = result.where((StoryPerson p) => p.uid != me).toList();
    });
  }

  // ============================================================
  // TAGGED PEOPLE (TAP ✕ TO REMOVE)
  // ============================================================

  Widget _buildTaggedChips() {
    if (_tagged.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: <Widget>[
          const Icon(
            Icons.person_pin_outlined,
            color: kNubifyMentionColor,
            size: 20,
          ),
          for (final StoryPerson person in _tagged)
            InputChip(
              avatar: CircleAvatar(
                backgroundImage: person.photoUrl.isEmpty
                    ? null
                    : CachedNetworkImageProvider(person.photoUrl),
                child: person.photoUrl.isEmpty
                    ? const Icon(Icons.person, size: 14)
                    : null,
              ),
              label: Text('@${person.username}'),
              labelStyle: const TextStyle(
                color: kNubifyMentionColor,
                fontWeight: FontWeight.w700,
              ),
              backgroundColor: kNubifyMentionColor.withValues(alpha: 0.08),
              side: BorderSide(
                color: kNubifyMentionColor.withValues(alpha: 0.35),
              ),
              shape: const StadiumBorder(),
              deleteIcon: const Icon(Icons.close_rounded, size: 16),
              deleteButtonTooltipMessage: context.tr('Remove tag'),
              onDeleted: _isPosting
                  ? null
                  : () {
                      setState(() {
                        _tagged.remove(person);
                        _untagged.add(person.uid);
                      });
                    },
            ),
        ],
      ),
    );
  }

  // ============================================================
  // MESSAGE
  // ============================================================

  void _showMessage(
      String message,
      ) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context)
        .showSnackBar(
      SnackBar(
        content: Text(message),
      ),
    );
  }

  // ============================================================
  // MEDIA PREVIEW
  // ============================================================

  Widget _buildMediaPreview() {
    if (_selectedMedia.isEmpty) {
      return const SizedBox();
    }

    return SizedBox(
      height: 180,
      child: ListView.builder(
        scrollDirection:
        Axis.horizontal,
        itemCount:
        _selectedMedia.length,
        itemBuilder:
            (context, index) {
          final XFile file =
          _selectedMedia[index];

          return Container(
            width: 150,
            margin:
            const EdgeInsets.only(
              right: 10,
            ),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius:
                  BorderRadius.circular(
                    14,
                  ),
                  child: _isVideo(file)
                      ? Container(
                    width: 150,
                    height: 180,
                    color: Colors
                        .grey
                        .shade900,
                    child:
                    const Center(
                      child: Icon(
                        Icons
                            .play_circle_fill,
                        color:
                        Colors.white,
                        size: 50,
                      ),
                    ),
                  )
                      : Image.file(
                    File(file.path),
                    width: 150,
                    height: 180,
                    fit: BoxFit.cover,
                  ),
                ),

                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding:
                    const EdgeInsets
                        .symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration:
                    BoxDecoration(
                      color: Colors.black
                          .withValues(
                        alpha: 0.65,
                      ),
                      borderRadius:
                      BorderRadius
                          .circular(
                        8,
                      ),
                    ),
                    child: Text(
                      '${index + 1}/${_selectedMedia.length}',
                      style:
                      const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ),

                if (_isVideo(file))
                  Positioned(
                    bottom: 8,
                    left: 8,
                    child: Container(
                      padding:
                      const EdgeInsets
                          .symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration:
                      BoxDecoration(
                        color: Colors.black
                            .withValues(
                          alpha: 0.65,
                        ),
                        borderRadius:
                        BorderRadius
                            .circular(
                          8,
                        ),
                      ),
                      child:
                      Text(context.tr('VIDEO'),
                        style:
                        TextStyle(
                          color:
                          Colors.white,
                          fontSize: 10,
                          fontWeight:
                          FontWeight.bold,
                        ),
                      ),
                    ),
                  ),

                Positioned(
                  top: 6,
                  right: 6,
                  child:
                  GestureDetector(
                    onTap: () {
                      _removeMedia(
                        index,
                      );
                    },
                    child: Container(
                      padding:
                      const EdgeInsets
                          .all(
                        5,
                      ),
                      decoration:
                      const BoxDecoration(
                        color: Colors.black54,
                        shape:
                        BoxShape.circle,
                      ),
                      child:
                      const Icon(
                        Icons.close,
                        color:
                        Colors.white,
                        size: 18,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ============================================================
  // POLL UI
  // ============================================================

  Widget _buildPollSection() {
    if (!_createPoll) {
      return const SizedBox();
    }

    return Container(
      margin:
      const EdgeInsets.only(
        top: 12,
      ),
      padding:
      const EdgeInsets.all(
        14,
      ),
      decoration:
      BoxDecoration(
        border:
        Border.all(
          color:
          Colors.grey.shade700,
        ),
        borderRadius:
        BorderRadius.circular(
          16,
        ),
      ),
      child: Column(
        crossAxisAlignment:
        CrossAxisAlignment.start,
        children: [
          // ------------------------------------------------------
          // POLL HEADER
          // ------------------------------------------------------

          Row(
            children: [
              const Icon(
                Icons.poll_outlined,
                color:
                Color(0xFF29B6F6),
              ),

              const SizedBox(
                width: 8,
              ),

              Expanded(
                child: Text(context.tr('Poll'),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight:
                    FontWeight.bold,
                  ),
                ),
              ),

              IconButton(
                onPressed: () {
                  setState(() {
                    _createPoll = false;
                  });
                },
                icon:
                const Icon(
                  Icons.close,
                ),
              ),
            ],
          ),

          const SizedBox(
            height: 10,
          ),

          // ------------------------------------------------------
          // QUESTION
          // ------------------------------------------------------

          TextField(
            controller:
            _pollQuestionController,
            maxLength: 200,
            decoration:
            InputDecoration(
              hintText:
              context.tr('Ask a question...'),
              border:
              OutlineInputBorder(
                borderRadius:
                BorderRadius.circular(
                  12,
                ),
              ),
            ),
          ),

          const SizedBox(
            height: 8,
          ),

          // ------------------------------------------------------
          // OPTIONS
          // ------------------------------------------------------

          ...List.generate(
            _pollOptionControllers.length,
                (index) {
              return Padding(
                padding:
                const EdgeInsets.only(
                  bottom: 9,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child:
                      TextField(
                        controller:
                        _pollOptionControllers[
                        index],
                        maxLength: 100,
                        decoration:
                        InputDecoration(
                          counterText:
                          '',
                          hintText:
                          context.tr('Option {index}', {'index': index + 1}),
                          prefixIcon:
                          const Icon(
                            Icons
                                .radio_button_unchecked,
                          ),
                          border:
                          OutlineInputBorder(
                            borderRadius:
                            BorderRadius
                                .circular(
                              12,
                            ),
                          ),
                        ),
                      ),
                    ),

                    if (_pollOptionControllers
                        .length >
                        _minPollOptions)
                      IconButton(
                        onPressed: () {
                          _removePollOption(
                            index,
                          );
                        },
                        icon:
                        const Icon(
                          Icons
                              .remove_circle_outline,
                          color:
                          Colors.redAccent,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),

          // ------------------------------------------------------
          // ADD OPTION
          // ------------------------------------------------------

          if (_pollOptionControllers.length <
              _maxPollOptions)
            TextButton.icon(
              onPressed:
              _addPollOption,
              icon:
              const Icon(
                Icons.add,
              ),
              label:
              Text(
                context.tr('Add option ({count}/{maxPollOptions})', {'count': _pollOptionControllers.length, 'maxPollOptions': _maxPollOptions}),
              ),
            ),

          const SizedBox(
            height: 5,
          ),

          // ------------------------------------------------------
          // POLL DURATION
          // ------------------------------------------------------

          Row(
            children: [
              Icon(
                Icons.timer_outlined,
                color:
                Colors.grey.shade600,
                size: 19,
              ),

              const SizedBox(
                width: 7,
              ),

              Text(context.tr('Voting lasts 24 hours'),
                style:
                TextStyle(
                  color:
                  Colors.grey.shade600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    final bool isNUBuzz =
    _detectNUBuzz();

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading:
        false,

        leading: IconButton(
          icon: const Icon(
            Icons.close,
          ),
          onPressed: _isPosting
              ? null
              : () {
            Navigator.pop(
              context,
            );
          },
        ),

        title: Text(context.tr('Create Post'),
          style: TextStyle(
            fontWeight:
            FontWeight.bold,
          ),
        ),

        actions: [
          Padding(
            padding:
            const EdgeInsets.only(
              right: 10,
            ),
            child:
            TextButton(
              onPressed: _isPosting
                  ? null
                  : _review,

              child: _isPosting
                  ? const SizedBox(
                width: 18,
                height: 18,
                child:
                CircularProgressIndicator(
                  strokeWidth: 2,
                ),
              )
                  : Text(context.tr('Preview'),
                style:
                TextStyle(
                  color:
                  Color(0xFF29B6F6),
                  fontWeight:
                  FontWeight.bold,
                  fontSize: 15,
                ),
              ),
            ),
          ),
        ],
      ),

      body: SafeArea(
        child: Column(
          children: [
            // ==================================================
            // MAIN POST AREA
            // ==================================================

            Expanded(
              child:
              SingleChildScrollView(
                padding:
                const EdgeInsets
                    .symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),

                child: Column(
                  crossAxisAlignment:
                  CrossAxisAlignment
                      .start,

                  children: [
                    // ==========================================
                    // CAPTION
                    // ==========================================

                    TextField(
                      controller:
                      _captionController,
                      maxLines: null,
                      minLines: 8,
                      maxLength: 5000,
                      textAlignVertical:
                      TextAlignVertical
                          .top,

                      decoration:
                      InputDecoration(
                        hintText:
                        context.tr('What is happening on campus?'),

                        hintStyle:
                        TextStyle(
                          color: Colors
                              .grey
                              .shade500,
                          fontSize: 16,
                        ),

                        border:
                        InputBorder
                            .none,

                        counterText: '',
                      ),
                    ),

                    // ==========================================
                    // MEDIA PREVIEW
                    // ==========================================

                    _buildMediaPreview(),

                    // ==========================================
                    // TAGGED PEOPLE
                    // ==========================================

                    _buildTaggedChips(),

                    // ==========================================
                    // NUBUZZ NOTICE
                    // ==========================================

                    if (isNUBuzz)
                      Container(
                        margin:
                        const EdgeInsets
                            .only(
                          top: 12,
                        ),

                        padding:
                        const EdgeInsets
                            .all(
                          12,
                        ),

                        decoration:
                        BoxDecoration(
                          color:
                          const Color(
                            0xFF29B6F6,
                          ).withValues(
                            alpha: 0.10,
                          ),

                          borderRadius:
                          BorderRadius
                              .circular(
                            12,
                          ),
                        ),

                        child:
                        Row(
                          children: [
                            Icon(
                              Icons
                                  .play_circle_outline,
                              color:
                              Color(
                                0xFF29B6F6,
                              ),
                            ),

                            SizedBox(
                              width: 8,
                            ),

                            Expanded(
                              child:
                              Text(context.tr('This single video will also appear in NUBuzz.'),
                                style:
                                TextStyle(
                                  fontWeight:
                                  FontWeight
                                      .w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    // ==========================================
                    // POLL
                    // ==========================================

                    _buildPollSection(),
                  ],
                ),
              ),
            ),

            // ==================================================
            // "@" SUGGESTIONS (RECENT, SEARCH OR SKIP)
            // ==================================================

            if (_mention != null)
              MentionSuggestionPanel(
                query: _mention!.query,
                onPick: _pickMention,
                onSkip: _skipMention,
                alreadyTagged:
                    _tagged.map((StoryPerson p) => p.uid).toSet(),
              ),

            // ==================================================
            // BOTTOM CREATE POST OPTIONS
            // ==================================================

            Container(
              padding:
              const EdgeInsets
                  .symmetric(
                horizontal: 18,
                vertical: 12,
              ),

              decoration:
              BoxDecoration(
                border:
                Border(
                  top:
                  BorderSide(
                    color: Colors
                        .grey
                        .shade800,
                  ),
                ),
              ),

              child: Row(
                children: [
                  // ============================================
                  // PHOTO / VIDEO
                  // ============================================

                  GestureDetector(
                    onTap: _isPosting
                        ? null
                        : _selectMedia,

                    child: Row(
                      mainAxisSize:
                      MainAxisSize
                          .min,

                      children: [
                        const Icon(
                          Icons
                              .photo_library_outlined,
                          color:
                          Color(
                            0xFF29B6F6,
                          ),
                          size: 20,
                        ),

                        const SizedBox(
                          width: 5,
                        ),

                        Text(context.tr('Photo/Video'),
                          style:
                          TextStyle(
                            color:
                            Color(
                              0xFF29B6F6,
                            ),
                            fontSize: 12,
                            fontWeight:
                            FontWeight
                                .w600,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(
                    width: 16,
                  ),

                  // ============================================
                  // TAG PEOPLE
                  // ============================================

                  GestureDetector(
                    onTap: _isPosting
                        ? null
                        : _showTagUsers,

                    child: Row(
                      mainAxisSize:
                      MainAxisSize
                          .min,

                      children: [
                        const Icon(
                          Icons
                              .person_add_alt_1,
                          color:
                          Color(
                            0xFF29B6F6,
                          ),
                          size: 20,
                        ),

                        const SizedBox(
                          width: 5,
                        ),

                        Text(context.tr('Tag People'),
                          style:
                          TextStyle(
                            color:
                            Color(
                              0xFF29B6F6,
                            ),
                            fontSize: 12,
                            fontWeight:
                            FontWeight
                                .w600,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(
                    width: 16,
                  ),

                  // ============================================
                  // POLL
                  // ============================================

                  GestureDetector(
                    onTap: _isPosting
                        ? null
                        : () {
                      setState(() {
                        _createPoll =
                        !_createPoll;
                      });
                    },

                    child: Row(
                      mainAxisSize:
                      MainAxisSize
                          .min,

                      children: [
                        Icon(
                          Icons
                              .poll_outlined,

                          color: _createPoll
                              ? Colors.white
                              : const Color(
                            0xFF29B6F6,
                          ),

                          size: 20,
                        ),

                        const SizedBox(
                          width: 5,
                        ),

                        Text(context.tr('Poll'),

                          style:
                          TextStyle(
                            color: _createPoll
                                ? Colors
                                .white
                                : const Color(
                              0xFF29B6F6,
                            ),

                            fontSize: 12,

                            fontWeight:
                            FontWeight
                                .w600,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(),

                  // ============================================
                  // MEDIA COUNT
                  // ============================================

                  if (_selectedMedia
                      .isNotEmpty)
                    Text(
                      '${_selectedMedia.length}/$_maxMedia',

                      style:
                      TextStyle(
                        color: Colors
                            .grey
                            .shade500,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
