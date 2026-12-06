import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'nubify_avatar.dart';

//===================================================
// SOMEONE'S PICTURE, EVERYWHERE THE SAME
//
// Posts, stories, comments and chats keep a copy of the
// author's photo. When that copy is empty (it was saved
// before the person had a picture) or cannot load, the
// person's own profile is read instead: their photo, or
// else their faculty avatar (male, female, hijab or
// neutral) in their faculty colour. So nobody shows up as
// a plain grey person anywhere in the app.
//===================================================

/// What a person's profile says about their picture.
class PersonPictureInfo {
  const PersonPictureInfo({
    required this.photoUrl,
    required this.style,
    required this.faculty,
    this.badge = '',
  });

  factory PersonPictureInfo.fromProfile(Map<String, dynamic> data) {
    return PersonPictureInfo(
      photoUrl: (data['photoUrl'] ?? '').toString().trim(),
      style: NubifyAvatarStyle.fromProfile(data),
      faculty: (data['faculty'] ?? '').toString().trim(),
      badge: (data['verifiedBadge'] ?? '').toString().trim(),
    );
  }

  final String photoUrl;
  final String style;
  final String faculty;

  /// Their verification badge ('blue', 'green' or '').
  final String badge;
}

abstract final class PersonPictures {
  static final Map<String, PersonPictureInfo> _known =
      <String, PersonPictureInfo>{};
  static final Map<String, Future<PersonPictureInfo?>> _loading =
      <String, Future<PersonPictureInfo?>>{};

  /// Already read this session, else null.
  static PersonPictureInfo? cached(String uid) => _known[uid.trim()];

  /// Remembers a profile that was read anyway (e.g. your own).
  static void remember(String uid, Map<String, dynamic> data) {
    if (uid.trim().isEmpty) return;
    _known[uid.trim()] = PersonPictureInfo.fromProfile(data);
  }

  /// Reads the person's profile once per session.
  static Future<PersonPictureInfo?> load(String uid) {
    final String key = uid.trim();
    if (key.isEmpty) return Future<PersonPictureInfo?>.value();
    final PersonPictureInfo? known = _known[key];
    if (known != null) return Future<PersonPictureInfo?>.value(known);
    return _loading.putIfAbsent(key, () async {
      try {
        final DocumentSnapshot<Map<String, dynamic>> user =
            await FirebaseFirestore.instance.collection('users').doc(key).get();
        final Map<String, dynamic>? data = user.data();
        if (data == null) return null;
        final PersonPictureInfo info = PersonPictureInfo.fromProfile(data);
        _known[key] = info;
        return info;
      } catch (error) {
        debugPrint('Person picture: $error');
        return null;
      } finally {
        _loading.remove(key);
      }
    });
  }
}

//===================================================
// THE PICTURE (fills its parent; the parent gives the
// shape: circle, heart, rounded square…)
//===================================================

class PersonPicture extends StatelessWidget {
  const PersonPicture({
    super.key,
    required this.uid,
    this.photoUrl = '',
  });

  /// Whose picture.
  final String uid;

  /// The copy saved on the post, story, comment… if any.
  final String photoUrl;

  @override
  Widget build(BuildContext context) {
    final String url = photoUrl.trim();
    if (url.isEmpty) {
      return _ProfilePicture(uid: uid);
    }
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      placeholder: (_, _) => const _Blank(),
      errorWidget: (_, _, _) => _ProfilePicture(uid: uid, skipUrl: url),
    );
  }
}

/// A [PersonPicture] in a circle, in place of a
/// CircleAvatar.
class PersonCircle extends StatelessWidget {
  const PersonCircle({
    super.key,
    required this.uid,
    required this.radius,
    this.photoUrl = '',
  });

  final String uid;
  final String photoUrl;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return ClipOval(
      child: SizedBox.square(
        dimension: radius * 2,
        child: PersonPicture(uid: uid, photoUrl: photoUrl),
      ),
    );
  }
}

class _Blank extends StatelessWidget {
  const _Blank();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Theme.of(context).brightness == Brightness.dark
          ? const Color(0xFF1E2A3A)
          : const Color(0xFFE7F0FB),
    );
  }
}

// The picture from the person's own profile.
class _ProfilePicture extends StatefulWidget {
  const _ProfilePicture({required this.uid, this.skipUrl = ''});

  final String uid;

  /// A copy that failed to load (not tried again).
  final String skipUrl;

  @override
  State<_ProfilePicture> createState() => _ProfilePictureState();
}

class _ProfilePictureState extends State<_ProfilePicture> {
  PersonPictureInfo? _info;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(_ProfilePicture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _info = null;
      _done = false;
      _read();
    }
  }

  void _read() {
    final PersonPictureInfo? known = PersonPictures.cached(widget.uid);
    if (known != null || widget.uid.trim().isEmpty) {
      _info = known;
      _done = true;
      return;
    }
    PersonPictures.load(widget.uid).then((PersonPictureInfo? info) {
      if (!mounted) return;
      setState(() {
        _info = info;
        _done = true;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_done) {
      return const _Blank();
    }
    final PersonPictureInfo? info = _info;
    final String url = info?.photoUrl ?? '';
    final Widget avatar = _FacultyAvatar(
      style: info?.style ?? NubifyAvatarStyle.neutral,
      faculty: info?.faculty ?? '',
    );
    if (url.isEmpty || url == widget.skipUrl) {
      return avatar;
    }
    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      width: double.infinity,
      height: double.infinity,
      placeholder: (_, _) => const _Blank(),
      errorWidget: (_, _, _) => avatar,
    );
  }
}

// The faculty avatar, filling any shape.
class _FacultyAvatar extends StatelessWidget {
  const _FacultyAvatar({required this.style, required this.faculty});

  final String style;
  final String faculty;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox.square(
        dimension: 120,
        child: CustomPaint(
          painter: NubifyAvatarPainter(
            style: style,
            color: NubifyAvatarColors.forFaculty(faculty),
            fill: true,
          ),
        ),
      ),
    );
  }
}
