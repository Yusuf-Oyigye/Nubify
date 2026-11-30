import 'package:flutter/material.dart';
import '../../l10n/nubify_text.dart';

typedef ProfileFeedItemBuilder<T> =
    Widget Function(BuildContext context, T item, int index);

//===================================================
// PROFILE VERTICAL FEED
//
// Opens at the grid item the user tapped and shows ONE
// post per screen, so nothing of the next post shows
// until you swipe up (next) or down (previous).
//
// A post taller than the screen scrolls inside its own
// page first; swiping past its end moves on.
//===================================================

class ProfileVerticalFeed<T> extends StatefulWidget {
  const ProfileVerticalFeed({
    super.key,
    required this.title,
    required this.items,
    required this.initialIndex,
    required this.itemBuilder,
  });

  final String title;
  final List<T> items;
  final int initialIndex;
  final ProfileFeedItemBuilder<T> itemBuilder;

  @override
  State<ProfileVerticalFeed<T>> createState() => _ProfileVerticalFeedState<T>();
}

class _ProfileVerticalFeedState<T> extends State<ProfileVerticalFeed<T>> {
  late final int _initialIndex = widget.items.isEmpty
      ? 0
      : widget.initialIndex.clamp(0, widget.items.length - 1);

  late final PageController _pages = PageController(
    initialPage: _initialIndex,
  );

  bool _turning = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  // A long post was scrolled to its end: go to the next
  // (or previous) post.
  void _turn({required bool forward}) {
    if (_turning || !_pages.hasClients) {
      return;
    }
    final int current = (_pages.page ?? _initialIndex.toDouble()).round();
    final int target = forward ? current + 1 : current - 1;
    if (target < 0 || target >= widget.items.length) {
      return;
    }
    _turning = true;
    _pages
        .animateToPage(
          target,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() => _turning = false);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(child: Text(context.tr('No posts to show.'))),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: PageView.builder(
        controller: _pages,
        scrollDirection: Axis.vertical,
        itemCount: widget.items.length,
        itemBuilder: (BuildContext context, int index) {
          return _FeedPage(
            key: ValueKey<String>('profile-feed-item-$index'),
            onEnd: _turn,
            child: widget.itemBuilder(context, widget.items[index], index),
          );
        },
      ),
    );
  }
}

//===================================================
// ONE POST, AT LEAST ONE SCREEN TALL
//===================================================

class _FeedPage extends StatelessWidget {
  const _FeedPage({super.key, required this.child, required this.onEnd});

  final Widget child;
  final void Function({required bool forward}) onEnd;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        return NotificationListener<OverscrollNotification>(
          onNotification: (OverscrollNotification notification) {
            // Only this page's own up/down scrolling, while the
            // finger is on the screen (not a photo carousel).
            if (notification.depth == 0 &&
                notification.metrics.axis == Axis.vertical &&
                notification.dragDetails != null &&
                notification.overscroll.abs() > 2) {
              onEnd(forward: notification.overscroll > 0);
            }
            return false;
          },
          // Short posts do not scroll, so the swipe goes
          // straight to the next or previous post.
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: Center(child: child),
            ),
          ),
        );
      },
    );
  }
}
