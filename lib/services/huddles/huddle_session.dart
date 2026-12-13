import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../models/huddles/huddle.dart';
import 'huddle_service.dart';

//===================================================
// CONNECTION STATES SHOWN TO PEOPLE
//===================================================

enum HuddleConnection {
  idle,
  connecting,
  connected,
  reconnecting,
  poor,
  ended,
  failed,
}

const List<String> huddleReactionEmojis = ['❤️', '👏', '😂', '🔥', '👍'];

class HuddleReaction {
  HuddleReaction(this.emoji, this.fromName) : id = _next++;

  static int _next = 0;

  final String emoji;
  final String fromName;
  final int id;
}

//===================================================
// NUB HUDDLES — LIVE SESSION
//
// One live Huddle at a time. It lives outside any
// screen, so you can minimise the Huddle and keep
// using Nubify without disconnecting.
//
// Audio only, like X (Twitter) Spaces: no camera and
// no screen sharing.
//===================================================

class HuddleSession extends ChangeNotifier {
  HuddleSession._();

  static final HuddleSession instance = HuddleSession._();

  final HuddleService _service = HuddleService.instance;

  Room? _room;
  EventsListener<RoomEvent>? _events;

  String? huddleId;
  String title = '';
  HuddleConnection connection = HuddleConnection.idle;

  // Why the session stopped (ended, removed, lost).
  String? endMessage;

  bool micOn = false;
  Set<String> speakingIds = <String>{};

  final StreamController<HuddleReaction> _reactions =
  StreamController<HuddleReaction>.broadcast();

  Stream<HuddleReaction> get reactions => _reactions.stream;

  Room? get room => _room;

  bool get isActive =>
      huddleId != null &&
          (connection == HuddleConnection.connecting ||
              connection == HuddleConnection.connected ||
              connection == HuddleConnection.reconnecting ||
              connection == HuddleConnection.poor);

  bool isIn(String id) => isActive && huddleId == id;

  //===================================================
  // CONNECT
  //
  // The mic stays OFF. Everyone starts by just
  // listening; nothing is sent until they choose to.
  //===================================================

  Future<void> start(HuddleTicket ticket, {required String title}) async {
    if (isIn(ticket.huddleId)) {
      return;
    }
    await _teardown();

    huddleId = ticket.huddleId;
    this.title = title;
    connection = HuddleConnection.connecting;
    endMessage = null;
    notifyListeners();

    final Room room = Room(
      roomOptions: const RoomOptions(
        // Voice only, at most 24 kbps (the "speech" preset),
        // so the server and everyone's data plan carry as
        // little as possible. Silence costs no data (dtx);
        // lost sound is recovered on weak networks (red).
        // No camera, no video settings, nothing recorded.
        defaultAudioPublishOptions: AudioPublishOptions(
          encoding: AudioEncoding.presetSpeech,
          dtx: true,
          red: true,
        ),
        // Leaving the stage really stops the microphone.
        stopLocalTrackOnUnpublish: true,
      ),
    );
    _room = room;
    _events = room.createListener();
    _listen(_events!);

    try {
      await room
          .connect(ticket.url, ticket.token)
          .timeout(const Duration(seconds: 20));
      await AudioManager.instance.setSpeakerOutputPreferred(true);
      connection = HuddleConnection.connected;
      notifyListeners();
    } catch (_) {
      await _teardown();
      connection = HuddleConnection.failed;
      endMessage = 'Could not connect to the Huddle. Check your internet.';
      notifyListeners();
      rethrow;
    }
  }

  void _listen(EventsListener<RoomEvent> events) {
    events
      ..on<RoomReconnectingEvent>(
            (_) => _setConnection(HuddleConnection.reconnecting),
      )
      ..on<RoomReconnectedEvent>(
            (_) => _setConnection(HuddleConnection.connected),
      )
      ..on<RoomDisconnectedEvent>(_onDisconnected)
      ..on<ActiveSpeakersChangedEvent>((event) {
        speakingIds = event.speakers.map((p) => p.identity).toSet();
        notifyListeners();
      })
      ..on<ParticipantConnectionQualityUpdatedEvent>((event) {
        if (event.participant is! LocalParticipant) {
          return;
        }
        final bool poor =
            event.connectionQuality == ConnectionQuality.poor ||
                event.connectionQuality == ConnectionQuality.lost;
        if (poor && connection == HuddleConnection.connected) {
          _setConnection(HuddleConnection.poor);
        } else if (!poor && connection == HuddleConnection.poor) {
          _setConnection(HuddleConnection.connected);
        }
      })
      ..on<ParticipantPermissionsUpdatedEvent>(_onPermissions)
      ..on<DataReceivedEvent>(_onData)
      ..on<TrackSubscribedEvent>((_) => notifyListeners())
      ..on<TrackUnsubscribedEvent>((_) => notifyListeners())
      ..on<TrackMutedEvent>(_onMuted)
      ..on<TrackUnmutedEvent>((_) => notifyListeners())
      ..on<LocalTrackPublishedEvent>((_) => notifyListeners())
      ..on<LocalTrackUnpublishedEvent>(_onLocalUnpublished)
      ..on<ParticipantConnectedEvent>((_) => notifyListeners())
      ..on<ParticipantDisconnectedEvent>((_) => notifyListeners());
  }

  void _setConnection(HuddleConnection value) {
    if (connection != value) {
      connection = value;
      notifyListeners();
    }
  }

  Future<void> _onDisconnected(RoomDisconnectedEvent event) async {
    if (event.reason == DisconnectReason.clientInitiated) {
      return;
    }

    endMessage = switch (event.reason) {
      DisconnectReason.roomDeleted => 'This Huddle has ended.',
      DisconnectReason.participantRemoved =>
      'You were removed from this Huddle.',
      DisconnectReason.duplicateIdentity =>
      'You joined this Huddle on another device.',
      _ => 'You lost connection to the Huddle.',
    };

    final bool ended = event.reason == DisconnectReason.roomDeleted;
    await _teardown();
    connection = ended ? HuddleConnection.ended : HuddleConnection.failed;
    notifyListeners();
  }

  // The host changed what you may send (for example you
  // were moved back to the listeners).
  Future<void> _onPermissions(ParticipantPermissionsUpdatedEvent event) async {
    if (event.participant is! LocalParticipant) {
      return;
    }
    final List<TrackSource> allowed = event.permissions.canPublishSources
        .map(_source)
        .whereType<TrackSource>()
        .toList();
    final bool canPublish = event.permissions.canPublish;

    if (!canPublish || !allowed.contains(TrackSource.microphone)) {
      micOn = false;
    }
    notifyListeners();
  }

  TrackSource? _source(Object source) {
    return source.toString() == 'MICROPHONE' ? TrackSource.microphone : null;
  }

  // A host or co-host muted you.
  void _onMuted(TrackMutedEvent event) {
    if (event.participant is LocalParticipant &&
        event.publication.source == TrackSource.microphone) {
      micOn = false;
    }
    notifyListeners();
  }

  void _onLocalUnpublished(LocalTrackUnpublishedEvent event) {
    if (event.publication.source == TrackSource.microphone) {
      micOn = false;
    }
    notifyListeners();
  }

  //===================================================
  // REACTIONS — sent live, never stored
  //===================================================

  void _onData(DataReceivedEvent event) {
    if (event.topic != 'reaction') {
      return;
    }
    final String emoji = utf8.decode(event.data, allowMalformed: true);
    if (huddleReactionEmojis.contains(emoji)) {
      _reactions.add(HuddleReaction(emoji, event.participant?.name ?? ''));
    }
  }

  Future<void> sendReaction(String emoji) async {
    if (!huddleReactionEmojis.contains(emoji)) {
      return;
    }
    _reactions.add(HuddleReaction(emoji, 'You'));
    try {
      await _room?.localParticipant?.publishData(
        utf8.encode(emoji),
        reliable: false,
        topic: 'reaction',
      );
    } catch (_) {
      // A missed reaction is fine.
    }
  }

  //===================================================
  // MICROPHONE
  //
  // Permission is only asked for the first time you
  // actually turn the mic on.
  //===================================================

  Future<String?> toggleMic() async {
    final LocalParticipant? me = _room?.localParticipant;
    if (me == null) {
      return 'You are not connected yet.';
    }

    final bool turnOn = !micOn;
    if (turnOn && !await Permission.microphone.request().isGranted) {
      return 'Allow microphone access in your phone settings to speak.';
    }

    try {
      await me.setMicrophoneEnabled(turnOn);
      micOn = turnOn;
      notifyListeners();
      return null;
    } catch (_) {
      return turnOn ? 'Could not turn on your microphone.' : null;
    }
  }

  //===================================================
  // LEAVING
  //===================================================

  // Stop speaking but stay in the Huddle as a listener.
  Future<String?> leaveAsSpeaker() async {
    final String? id = huddleId;
    if (id == null) {
      return null;
    }

    // Stop sending immediately, before the server replies.
    await _stopAllMedia();
    try {
      await _service.action(id, 'leaveAsSpeaker');
      return null;
    } on HuddleException catch (error) {
      return error.message;
    }
  }

  // Leave the Huddle completely.
  Future<void> leave() async {
    final String? id = huddleId;
    if (id == null) {
      return;
    }
    unawaited(_service.action(id, 'leave').catchError((Object _) {}));
    await _teardown();
    connection = HuddleConnection.idle;
    huddleId = null;
    notifyListeners();
  }

  // Host only: closes the Huddle for everyone.
  Future<String?> end() async {
    final String? id = huddleId;
    if (id == null) {
      return null;
    }
    try {
      await _service.action(id, 'end');
    } on HuddleException catch (error) {
      if (!error.ended) {
        return error.message;
      }
    }
    await _teardown();
    connection = HuddleConnection.ended;
    endMessage = 'You ended the Huddle.';
    notifyListeners();
    return null;
  }

  // Clears the "ended" state after its screen is shown.
  void reset() {
    if (!isActive) {
      huddleId = null;
      connection = HuddleConnection.idle;
      endMessage = null;
      notifyListeners();
    }
  }

  Future<void> _stopAllMedia() async {
    final LocalParticipant? me = _room?.localParticipant;
    try {
      await me?.setMicrophoneEnabled(false);
    } catch (_) {}
    micOn = false;
    notifyListeners();
  }

  Future<void> _teardown() async {
    final Room? room = _room;
    final EventsListener<RoomEvent>? events = _events;
    _room = null;
    _events = null;

    micOn = false;
    speakingIds = <String>{};

    await events?.dispose();
    if (room != null) {
      try {
        await room.disconnect();
      } catch (_) {}
      try {
        await room.dispose();
      } catch (_) {}
    }
  }
}