import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../models/stories/story.dart';
import '../../screens/profile/profile_screen.dart';
import '../../screens/stories/story_viewer_screen.dart';
import '../common/full_photo_viewer.dart';
import 'nubify_chat_style.dart';
import '../../l10n/nubify_text.dart';

//===================================================
// STORY RING FOR ONE PERSON
//
// Blue if any of their stories is new to you, grey if
// you watched them all, none if they have no story or
// it is older than 24 hours.
//===================================================

NubifyStoryRing storyRingFor(List<NubifyStory> stories, String uid) {
  final String viewerUid = FirebaseAuth.instance.currentUser?.uid ?? '';
  bool hasStory = false;

  for (final NubifyStory story in stories) {
    if (story.uid != uid || story.isExpired) {
      continue;
    }

    if (!story.viewerIds.contains(viewerUid)) {
      return NubifyStoryRing.unviewed;
    }

    hasStory = true;
  }

  return hasStory ? NubifyStoryRing.viewed : NubifyStoryRing.none;
}

//===================================================
// STORY OR PROFILE?
//
// Tapping a photo with a story ring asks which one to
// open: the story, or the profile (or the photo).
//===================================================

Future<void> showStoryOrProfile(
  BuildContext context, {
  required String name,
  required VoidCallback onStory,
  required VoidCallback onProfile,
  String? profileLabel,
}) async {
  final String? choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (BuildContext sheetContext) {
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (name.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ListTile(
              leading: const Icon(
                Icons.amp_stories_outlined,
                color: NubifyChatStyle.sky,
              ),
              title: Text(context.tr('View story')),
              onTap: () => Navigator.pop(sheetContext, 'story'),
            ),
            ListTile(
              leading: const Icon(
                Icons.account_circle_outlined,
                color: NubifyChatStyle.sky,
              ),
              title: Text(profileLabel ?? context.tr('View profile')),
              onTap: () => Navigator.pop(sheetContext, 'profile'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
  if (choice == 'story') {
    onStory();
  } else if (choice == 'profile') {
    onProfile();
  }
}

//===================================================
// CHAT STORY AVATAR
//
// The photo in the chat and call lists. Tapping it
// opens their story when they have one, otherwise the
// full-size photo.
//===================================================

class NubifyChatStoryAvatar extends StatelessWidget {
  const NubifyChatStoryAvatar({
    super.key,
    required this.uid,
    required this.name,
    required this.photoUrl,
    required this.stories,
    this.radius = 25,
  });

  final String uid;

  final String name;

  final String photoUrl;

  // All active stories, from StoryService.watchActiveStories().
  final List<NubifyStory> stories;

  final double radius;

  void _openStories(BuildContext context) {
    final String viewerUid = FirebaseAuth.instance.currentUser?.uid ?? '';

    final List<NubifyStory> theirs =
        stories
            .where((NubifyStory story) => story.uid == uid && !story.isExpired)
            .toList()
          ..sort(
            (NubifyStory a, NubifyStory b) =>
                b.createdAt.compareTo(a.createdAt),
          );

    if (theirs.isEmpty) {
      return;
    }

    // Start at the newest story they have not watched yet.
    final int firstNew = theirs.indexWhere(
      (NubifyStory story) => !story.viewerIds.contains(viewerUid),
    );

    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => StoryViewerScreen(
          stories: theirs,
          initialIndex: firstNew < 0 ? 0 : firstNew,
        ),
      ),
    );
  }

  void _openProfile(BuildContext context) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => ProfileScreen(userId: uid)),
    );
  }

  void _openPhoto(BuildContext context) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => FullPhotoViewer(title: name, photoUrl: photoUrl),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final NubifyStoryRing ring = storyRingFor(stories, uid);

    return Semantics(
      button: true,
      label: ring == NubifyStoryRing.none
          ? context.tr('Profile photo of {name}', {'name': name})
          : context.tr('Story from {name}', {'name': name}),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (ring == NubifyStoryRing.none) {
            _openPhoto(context);
          } else {
            showStoryOrProfile(
              context,
              name: name,
              onStory: () => _openStories(context),
              onProfile: () => _openProfile(context),
            );
          }
        },
        child: NubifyChatAvatar(
          photoUrl: photoUrl,
          uid: uid,
          radius: radius,
          story: ring,
        ),
      ),
    );
  }
}
