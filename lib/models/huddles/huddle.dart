import 'package:cloud_firestore/cloud_firestore.dart';

//===================================================
// NUB HUDDLES — DATA MODELS
//
// These only describe what Firestore stores. The live
// audio goes through LiveKit. Huddles are audio only.
//===================================================

DateTime? _date(Object? value) => value is Timestamp ? value.toDate() : null;

String _text(Object? value) => (value ?? '').toString();

//===================================================
// ROLES
//===================================================

enum HuddleRole {
  host('host', 'Host'),
  coHost('cohost', 'Co-host'),
  speaker('speaker', 'Speaker'),
  listener('listener', 'Listener');

  const HuddleRole(this.value, this.label);

  final String value;
  final String label;

  bool get canSpeak => this != listener;
  bool get canManage => this == host || this == coHost;

  static HuddleRole from(Object? value) => HuddleRole.values.firstWhere(
        (role) => role.value == value,
    orElse: () => HuddleRole.listener,
  );
}

//===================================================
// WHO CAN JOIN
//===================================================

enum HuddlePrivacy {
  everyone('everyone', 'Everyone on Nubify'),
  followers('followers', 'Followers & following'),
  inviteOnly('invite', 'Invite only');

  const HuddlePrivacy(this.value, this.label);

  final String value;
  final String label;

  static HuddlePrivacy from(Object? value) => HuddlePrivacy.values.firstWhere(
        (privacy) => privacy.value == value,
    orElse: () => HuddlePrivacy.everyone,
  );
}

//===================================================
// HUDDLE
//===================================================

class Huddle {
  const Huddle({
    required this.id,
    required this.title,
    required this.description,
    required this.topic,
    required this.privacy,
    required this.status,
    required this.hostId,
    required this.hostName,
    required this.hostPhotoUrl,
    required this.coHostIds,
    required this.allowSpeakerRequests,
    required this.chatEnabled,
    required this.participantCount,
    required this.speakerCount,
    required this.peakParticipants,
    required this.previewPhotos,
    required this.startedAt,
    required this.endedAt,
    required this.durationSeconds,
    this.category = 'general',
    this.expiresAt,
    this.maxSpeakers = 7,
    this.maxListeners = 100,
    this.warnMinutesBeforeEnd = 5,
  });

  factory Huddle.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final Map<String, dynamic> data = doc.data() ?? <String, dynamic>{};

    return Huddle(
      id: doc.id,
      title: _text(data['title']),
      description: _text(data['description']),
      topic: _text(data['topic']),
      privacy: HuddlePrivacy.from(data['privacy']),
      status: _text(data['status']),
      hostId: _text(data['hostId']),
      hostName: _text(data['hostName']),
      hostPhotoUrl: _text(data['hostPhotoUrl']),
      coHostIds: List<String>.from(data['coHostIds'] ?? const <String>[]),
      allowSpeakerRequests: data['allowSpeakerRequests'] != false,
      chatEnabled: data['chatEnabled'] != false,
      participantCount: (data['participantCount'] as num?)?.toInt() ?? 0,
      speakerCount: (data['speakerCount'] as num?)?.toInt() ?? 0,
      peakParticipants: (data['peakParticipants'] as num?)?.toInt() ?? 0,
      previewPhotos: List<String>.from(
        data['previewPhotos'] ?? const <String>[],
      ),
      startedAt: _date(data['startedAt']),
      endedAt: _date(data['endedAt']),
      durationSeconds: (data['durationSeconds'] as num?)?.toInt(),
      category: _text(data['category']).isEmpty ? 'general' : _text(data['category']),
      expiresAt: _date(data['expiresAt']),
      maxSpeakers: (data['maxSpeakers'] as num?)?.toInt() ?? 7,
      maxListeners: (data['maxListeners'] as num?)?.toInt() ?? 100,
      warnMinutesBeforeEnd: (data['warnMinutesBeforeEnd'] as num?)?.toInt() ?? 5,
    );
  }

  final String id;
  final String title;
  final String description;
  final String topic;
  final HuddlePrivacy privacy;
  final String status;
  final String hostId;
  final String hostName;
  final String hostPhotoUrl;
  final List<String> coHostIds;
  final bool allowSpeakerRequests;
  final bool chatEnabled;
  final int participantCount;
  final int speakerCount;
  final int peakParticipants;
  final List<String> previewPhotos;
  final DateTime? startedAt;
  final DateTime? endedAt;
  final int? durationSeconds;

  /// One of [huddleCategories].
  final String category;

  /// When the room ends on its own (60 minutes after it
  /// started, set by the server).
  final DateTime? expiresAt;
  final int maxSpeakers;
  final int maxListeners;
  final int warnMinutesBeforeEnd;

  bool get isLive => status == 'live';

  /// Time left before the room ends (null when unknown).
  Duration? timeLeft([DateTime? now]) {
    final DateTime? end = expiresAt;
    if (end == null) return null;
    final Duration left = end.difference(now ?? DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// True in the last few minutes (the warning time).
  bool endsSoon([DateTime? now]) {
    final Duration? left = timeLeft(now);
    return left != null && left <= Duration(minutes: warnMinutesBeforeEnd);
  }

  int get listenerCount =>
      (participantCount - speakerCount).clamp(0, participantCount);

  // How long it has been live (or how long it lasted).
  Duration get elapsed {
    if (durationSeconds != null) {
      return Duration(seconds: durationSeconds!);
    }
    if (startedAt == null) {
      return Duration.zero;
    }
    final DateTime end = endedAt ?? DateTime.now();
    final Duration value = end.difference(startedAt!);
    return value.isNegative ? Duration.zero : value;
  }

  String get link => 'https://nubify.app/huddle/$id';
}

//===================================================
// PARTICIPANT
//===================================================

class HuddleParticipant {
  const HuddleParticipant({
    required this.uid,
    required this.name,
    required this.username,
    required this.photoUrl,
    required this.role,
    required this.handRaisedAt,
    required this.speakerInviteBy,
    required this.speakerInviteByName,
    required this.joinedAt,
  });

  factory HuddleParticipant.fromDoc(
      DocumentSnapshot<Map<String, dynamic>> doc,
      ) {
    final Map<String, dynamic> data = doc.data() ?? <String, dynamic>{};

    return HuddleParticipant(
      uid: doc.id,
      name: _text(data['name']),
      username: _text(data['username']),
      photoUrl: _text(data['photoUrl']),
      role: HuddleRole.from(data['role']),
      handRaisedAt: _date(data['handRaisedAt']),
      speakerInviteBy: _text(data['speakerInviteBy']),
      speakerInviteByName: _text(data['speakerInviteByName']),
      joinedAt: _date(data['joinedAt']),
    );
  }

  final String uid;
  final String name;
  final String username;
  final String photoUrl;
  final HuddleRole role;
  final DateTime? handRaisedAt;
  final String speakerInviteBy;
  final String speakerInviteByName;
  final DateTime? joinedAt;

  bool get handRaised => handRaisedAt != null;
  bool get hasSpeakerInvite => speakerInviteBy.isNotEmpty;

  // Host first, then co-hosts, speakers and listeners;
  // earliest arrivals first inside each group.
  static int compare(HuddleParticipant a, HuddleParticipant b) {
    final int byRole = a.role.index.compareTo(b.role.index);
    if (byRole != 0) {
      return byRole;
    }
    final DateTime far = DateTime(2100);
    return (a.joinedAt ?? far).compareTo(b.joinedAt ?? far);
  }
}

//===================================================
// CHAT MESSAGE (belongs only to this Huddle)
//===================================================

class HuddleChatMessage {
  const HuddleChatMessage({
    required this.id,
    required this.uid,
    required this.name,
    required this.photoUrl,
    required this.text,
    required this.replyToName,
    required this.replyToText,
    required this.createdAt,
  });

  factory HuddleChatMessage.fromDoc(
      DocumentSnapshot<Map<String, dynamic>> doc,
      ) {
    final Map<String, dynamic> data = doc.data() ?? <String, dynamic>{};

    return HuddleChatMessage(
      id: doc.id,
      uid: _text(data['uid']),
      name: _text(data['name']),
      photoUrl: _text(data['photoUrl']),
      text: _text(data['text']),
      replyToName: _text(data['replyToName']),
      replyToText: _text(data['replyToText']),
      createdAt: _date(data['createdAt']),
    );
  }

  final String id;
  final String uid;
  final String name;
  final String photoUrl;
  final String text;
  final String replyToName;
  final String replyToText;
  final DateTime? createdAt;
}

//===================================================
// JOIN TICKET (what the server gives back on join)
//===================================================

class HuddleTicket {
  const HuddleTicket({
    required this.huddleId,
    required this.url,
    required this.token,
    required this.role,
  });

  factory HuddleTicket.fromMap(Map<String, dynamic> data) => HuddleTicket(
    huddleId: _text(data['huddleId']),
    url: _text(data['url']),
    token: _text(data['token']),
    role: HuddleRole.from(data['role']),
  );

  final String huddleId;
  final String url;
  final String token;
  final HuddleRole role;
}
//===================================================
// CATEGORIES (the server accepts these only)
//===================================================

const List<(String, String)> huddleCategories = <(String, String)>[
  ('general', 'General'),
  ('study', 'Study'),
  ('campus', 'Campus life'),
  ('sports', 'Sports'),
  ('music', 'Music'),
  ('tech', 'Tech'),
  ('faith', 'Faith'),
  ('fun', 'Fun'),
];

String huddleCategoryLabel(String value) {
  for (final (String v, String label) in huddleCategories) {
    if (v == value) return label;
  }
  return 'General';
}

//===================================================
// ROOMS YOU CAN START TODAY (UTC day)
//===================================================

class HuddleAllowance {
  const HuddleAllowance({
    required this.limit,
    required this.remaining,
    required this.resetsAt,
    required this.busy,
    required this.enabled,
  });

  factory HuddleAllowance.fromMap(Map<String, dynamic> data) => HuddleAllowance(
    limit: (data['limit'] as num?)?.toInt() ?? 3,
    remaining: (data['remaining'] as num?)?.toInt() ?? 0,
    resetsAt: DateTime.tryParse(_text(data['resetsAt']))?.toLocal(),
    busy: data['busy'] == true,
    enabled: data['enabled'] != false,
  );

  final int limit;
  final int remaining;

  /// Midnight UTC, shown in the phone's own time.
  final DateTime? resetsAt;

  /// The server is full right now (new rooms wait).
  final bool busy;
  final bool enabled;
}
