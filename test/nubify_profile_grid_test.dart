import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:nubify/models/feed/post.dart';
import 'package:nubify/widgets/profile/nubify_profile_grid.dart';

void main() {
  Post postWithMedia({
    required List<PostMedia> media,
    String thumbnailUrl = '',
    int likeCount = 0,
    int repostCount = 0,
  }) {
    return Post(
      postId: 'post-id',
      uid: 'user-id',
      username: 'user',
      fullName: 'User',
      photoUrl: '',
      caption: '',
      media: media,
      isNUBuzz: false,
      postType: 'post',
      hasPoll: false,
      poll: null,
      taggedUsers: const <TaggedUser>[],
      taggedUserIds: const <String>[],
      likeCount: likeCount,
      commentCount: 0,
      repostCount: repostCount,
      shareCount: 0,
      viewCount: 0,
      createdAt: null,
      isRepost: false,
      originalPostId: null,
      repostCaption: null,
      thumbnailUrl: thumbnailUrl,
    );
  }

  PostMedia media({
    required String type,
    required String url,
    required int order,
    String thumbnailUrl = '',
  }) {
    return PostMedia(
      url: url,
      type: type,
      fileName: 'media-$order',
      storagePath: 'posts/user/media-$order',
      order: order,
      thumbnailUrl: thumbnailUrl,
    );
  }

  test('photo post uses its first photo as the profile grid cover', () {
    final Post post = postWithMedia(
      thumbnailUrl: 'https://example.com/unrelated-thumbnail.jpg',
      media: <PostMedia>[
        media(type: 'image', url: 'https://example.com/photo.jpg', order: 0),
      ],
    );

    expect(nubifyPostCover(post), 'https://example.com/photo.jpg');
  });

  test('video post uses the thumbnail saved on its first video', () {
    final Post post = postWithMedia(
      media: <PostMedia>[
        media(
          type: 'video',
          url: 'https://example.com/video.mp4',
          thumbnailUrl: 'https://example.com/video-thumbnail.jpg',
          order: 0,
        ),
      ],
    );

    expect(nubifyPostCover(post), 'https://example.com/video-thumbnail.jpg');
  });

  test('legacy video can use its post-level thumbnail', () {
    final Post post = postWithMedia(
      thumbnailUrl: 'https://example.com/legacy-thumbnail.jpg',
      media: <PostMedia>[
        media(
          type: 'video',
          url: 'https://example.com/legacy-video.mp4',
          order: 0,
        ),
      ],
    );

    expect(nubifyPostCover(post), 'https://example.com/legacy-thumbnail.jpg');
  });

  test('mixed post keeps the first video as its preview source', () {
    final Post post = postWithMedia(
      media: <PostMedia>[
        media(
          type: 'image',
          url: 'https://example.com/second-photo.jpg',
          order: 1,
        ),
        media(
          type: 'video',
          url: 'https://example.com/first-video.mp4',
          thumbnailUrl: 'https://example.com/first-video-thumbnail.jpg',
          order: 0,
        ),
      ],
    );

    expect(
      nubifyPostCover(post),
      'https://example.com/first-video-thumbnail.jpg',
    );
  });

  testWidgets('profile tiles are plain: no like or repost counts', (
    WidgetTester tester,
  ) async {
    final Post post = postWithMedia(
      media: const <PostMedia>[],
      likeCount: 13,
      repostCount: 1,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NubifyProfileGrid(
            posts: <Post>[post, post, post],
            title: 'Posts',
            onOpen: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('Like'), findsNothing);
    expect(find.textContaining('Repost'), findsNothing);
    expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    expect(find.byIcon(Icons.repeat_rounded), findsNothing);
  });

  testWidgets('every tile is the same 3:4 size and clips its content', (
    WidgetTester tester,
  ) async {
    final Post post = postWithMedia(media: const <PostMedia>[]);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NubifyProfileGrid(
            posts: <Post>[post, post, post],
            title: 'Posts',
            onOpen: (_, _) {},
          ),
        ),
      ),
    );
    await tester.pump();

    final Finder tiles = find.descendant(
      of: find.byType(SliverGrid),
      matching: find.byWidgetPredicate(
        (Widget widget) =>
            widget is Material && widget.clipBehavior == Clip.hardEdge,
      ),
    );
    expect(tiles, findsNWidgets(3));

    final Size first = tester.getSize(tiles.first);
    expect(first.width / first.height, closeTo(3 / 4, 0.01));
    for (final Element tile in tiles.evaluate()) {
      expect(tester.getSize(find.byWidget(tile.widget)), first);
    }
  });
}
