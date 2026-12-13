import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../widgets/chat/nubify_chat_style.dart';
import '../../../l10n/nubify_text.dart';

//===============================
// AUDIO CALL SCREEN
//===============================

class AudioCallScreen extends StatefulWidget {
  const AudioCallScreen({
    super.key,
    required this.otherUserId,
    required this.otherName,
    required this.otherPhotoUrl,
    this.callId,
    this.incoming = false,
  });

  final String otherUserId;
  final String otherName;
  final String otherPhotoUrl;

  final String? callId;

  final bool incoming;

  @override
  State<AudioCallScreen> createState() =>
      _AudioCallScreenState();
}

//===============================
// AUDIO CALL STATE
//===============================

class _AudioCallScreenState
    extends State<AudioCallScreen> {
  final FirebaseFirestore _firestore =
      FirebaseFirestore.instance;

  final FirebaseAuth _auth =
      FirebaseAuth.instance;

  RTCPeerConnection?
  _peerConnection;

  MediaStream?
  _localStream;

  StreamSubscription<
      DocumentSnapshot<
          Map<String, dynamic>>>?
  _callSubscription;

  StreamSubscription<
      QuerySnapshot<
          Map<String, dynamic>>>?
  _candidateSubscription;

  String _callId =
      '';

  String _statusText =
      NubifyText.tr('Preparing call...');

  bool _muted =
  false;

  bool _speakerOn =
  false;

  bool _ending =
  false;

  bool _finishedLocally =
  false;

  bool _remoteDescriptionSet =
  false;

  //===============================
  // INIT
  //===============================

  @override
  void initState() {
    super.initState();

    _initialize();
  }

  //===============================
  // INITIALIZE
  //===============================

  Future<void> _initialize() async {
    final PermissionStatus microphone =
    await Permission
        .microphone
        .request();

    if (!microphone.isGranted) {
      _setStatus(
        NubifyText.tr('Microphone permission is required.'),
      );

      return;
    }

    try {
      await _createPeerConnection();

      if (widget.incoming) {
        await _answerIncomingCall();
      } else {
        await _startOutgoingCall();
      }
    } catch (error) {
      _setStatus(
        error
            .toString()
            .replaceFirst(
          'Exception: ',
          '',
        ),
      );
    }
  }

  //===============================
  // PEER CONNECTION
  //===============================

  Future<void>
  _createPeerConnection() async {
    final Map<String, dynamic>
    configuration =
    <String, dynamic>{
      'iceServers':
      <Map<String, dynamic>>[
        <String, dynamic>{
          'urls':
          <String>[
            'stun:stun.l.google.com:19302',
            'stun:stun1.l.google.com:19302',
          ],
        },
      ],
    };

    _peerConnection =
    await createPeerConnection(
      configuration,
    );

    _localStream =
    await navigator
        .mediaDevices
        .getUserMedia(
      <String, dynamic>{
        'audio':
        true,
        'video':
        false,
      },
    );

    for (final MediaStreamTrack track
    in _localStream!
        .getAudioTracks()) {
      await _peerConnection!
          .addTrack(
        track,
        _localStream!,
      );
    }

    _peerConnection!
        .onConnectionState =
        (
        RTCPeerConnectionState state,
        ) {
      if (!mounted) {
        return;
      }

      switch (state) {
        case RTCPeerConnectionState
            .RTCPeerConnectionStateConnected:
          _setStatus(
            context.tr('Connected'),
          );
          break;

        case RTCPeerConnectionState
            .RTCPeerConnectionStateConnecting:
          _setStatus(
            context.tr('Connecting...'),
          );
          break;

        case RTCPeerConnectionState
            .RTCPeerConnectionStateFailed:
          _setStatus(
            context.tr('Call failed'),
          );
          break;

        case RTCPeerConnectionState
            .RTCPeerConnectionStateDisconnected:
          _setStatus(
            context.tr('Disconnected'),
          );
          break;

        default:
          break;
      }
    };

    _peerConnection!.onTrack =
        (
        RTCTrackEvent event,
        ) {
      if (event.track.kind ==
          'audio') {
        _setStatus(
          context.tr('Connected'),
        );
      }
    };
  }

  //===============================
  // OUTGOING CALL
  //===============================

  Future<void>
  _startOutgoingCall() async {
    final String? callerId =
        _auth.currentUser?.uid;

    if (callerId == null ||
        callerId.isEmpty) {
      throw Exception(
        context.tr('User is not logged in.'),
      );
    }

    final DocumentReference<
        Map<String, dynamic>>
    callReference =
    _firestore
        .collection(
      'calls',
    )
        .doc();

    _callId =
        callReference.id;

    _peerConnection!
        .onIceCandidate =
        (
        RTCIceCandidate candidate,
        ) {
      if (candidate.candidate ==
          null ||
          candidate.candidate!
              .isEmpty) {
        return;
      }

      callReference
          .collection(
        'callerCandidates',
      )
          .add(
        <String, dynamic>{
          'candidate':
          candidate.candidate,

          'sdpMid':
          candidate.sdpMid,

          'sdpMLineIndex':
          candidate
              .sdpMLineIndex,

          'createdAt':
          FieldValue
              .serverTimestamp(),
        },
      );
    };

    final RTCSessionDescription offer =
    await _peerConnection!
        .createOffer(
      <String, dynamic>{
        'offerToReceiveAudio':
        1,

        'offerToReceiveVideo':
        0,
      },
    );

    await _peerConnection!
        .setLocalDescription(
      offer,
    );

    await callReference.set(
      <String, dynamic>{
        'callId':
        _callId,

        'callerId':
        callerId,

        'calleeId':
        widget.otherUserId,

        'type':
        'audio',

        'status':
        'ringing',

        'offer':
        <String, dynamic>{
          'type':
          offer.type,

          'sdp':
          offer.sdp,
        },

        'createdAt':
        FieldValue
            .serverTimestamp(),

        'updatedAt':
        FieldValue
            .serverTimestamp(),
      },
    );

    _setStatus(
      NubifyText.tr('Calling...'),
    );

    _listenToCallDocument(
      callReference,
    );

    _listenToRemoteCandidates(
      callReference.collection(
        'calleeCandidates',
      ),
    );
  }

  //===============================
  // ANSWER CALL
  //===============================

  Future<void>
  _answerIncomingCall() async {
    final String incomingCallId =
        widget.callId?.trim() ??
            '';

    if (incomingCallId.isEmpty) {
      throw Exception(
        context.tr('Invalid call.'),
      );
    }

    _callId =
        incomingCallId;

    final DocumentReference<
        Map<String, dynamic>>
    callReference =
    _firestore
        .collection(
      'calls',
    )
        .doc(
      _callId,
    );

    final DocumentSnapshot<
        Map<String, dynamic>>
    snapshot =
    await callReference.get();

    if (!snapshot.exists) {
      throw Exception(
        NubifyText.tr('This call no longer exists.'),
      );
    }

    final Map<String, dynamic>
    data =
        snapshot.data() ??
            <String, dynamic>{};

    final Map<String, dynamic>
    offer =
    Map<String, dynamic>.from(
      data['offer'] is Map
          ? data['offer'] as Map
          : <String, dynamic>{},
    );

    if ((offer['sdp'] ?? '')
        .toString()
        .isEmpty) {
      throw Exception(
        NubifyText.tr('The incoming call has no valid offer.'),
      );
    }

    _peerConnection!
        .onIceCandidate =
        (
        RTCIceCandidate candidate,
        ) {
      if (candidate.candidate ==
          null ||
          candidate.candidate!
              .isEmpty) {
        return;
      }

      callReference
          .collection(
        'calleeCandidates',
      )
          .add(
        <String, dynamic>{
          'candidate':
          candidate.candidate,

          'sdpMid':
          candidate.sdpMid,

          'sdpMLineIndex':
          candidate
              .sdpMLineIndex,

          'createdAt':
          FieldValue
              .serverTimestamp(),
        },
      );
    };

    await _peerConnection!
        .setRemoteDescription(
      RTCSessionDescription(
        offer['sdp']
            ?.toString(),

        offer['type']
            ?.toString(),
      ),
    );

    _remoteDescriptionSet =
    true;

    final RTCSessionDescription answer =
    await _peerConnection!
        .createAnswer(
      <String, dynamic>{
        'offerToReceiveAudio':
        1,

        'offerToReceiveVideo':
        0,
      },
    );

    await _peerConnection!
        .setLocalDescription(
      answer,
    );

    await callReference.update(
      <String, dynamic>{
        'answer':
        <String, dynamic>{
          'type':
          answer.type,

          'sdp':
          answer.sdp,
        },

        'status':
        'active',

        'answeredAt':
        FieldValue
            .serverTimestamp(),

        'updatedAt':
        FieldValue
            .serverTimestamp(),
      },
    );

    _setStatus(
      NubifyText.tr('Connecting...'),
    );

    _listenToCallDocument(
      callReference,
    );

    _listenToRemoteCandidates(
      callReference.collection(
        'callerCandidates',
      ),
    );
  }

  //===============================
  // CALL LISTENER
  //===============================

  void _listenToCallDocument(
      DocumentReference<
          Map<String, dynamic>>
      callReference,
      ) {
    _callSubscription
        ?.cancel();

    _callSubscription =
        callReference
            .snapshots()
            .listen(
              (
              DocumentSnapshot<
                  Map<String, dynamic>>
              snapshot,
              ) async {
            if (!snapshot.exists) {
              return;
            }

            final Map<String, dynamic>
            data =
                snapshot.data() ??
                    <String, dynamic>{};

            final String status =
            (data['status'] ?? '')
                .toString();

            if (!widget.incoming &&
                !_remoteDescriptionSet &&
                data['answer'] is Map) {
              final Map<String, dynamic>
              answer =
              Map<String, dynamic>
                  .from(
                data['answer'] as Map,
              );

              if ((answer['sdp'] ?? '')
                  .toString()
                  .isNotEmpty) {
                await _peerConnection
                    ?.setRemoteDescription(
                  RTCSessionDescription(
                    answer['sdp']
                        ?.toString(),

                    answer['type']
                        ?.toString(),
                  ),
                );

                _remoteDescriptionSet =
                true;

                _setStatus(
                  NubifyText.tr('Connecting...'),
                );
              }
            }

            if (status ==
                'declined') {
              _setStatus(
                NubifyText.tr('Call declined'),
              );

              await Future<void>.delayed(
                const Duration(
                  milliseconds:
                  700,
                ),
              );

              await _finishLocally();
            }

            if (status == 'ended' ||
                status == 'missed') {
              _setStatus(
                status == 'missed'
                    ? NubifyText.tr('Missed call')
                    : NubifyText.tr('Call ended'),
              );

              await Future<void>.delayed(
                const Duration(
                  milliseconds:
                  500,
                ),
              );

              await _finishLocally();
            }
          },
        );
  }

  //===============================
  // ICE CANDIDATES
  //===============================

  void _listenToRemoteCandidates(
      CollectionReference<
          Map<String, dynamic>>
      candidates,
      ) {
    _candidateSubscription
        ?.cancel();

    _candidateSubscription =
        candidates
            .snapshots()
            .listen(
              (
              QuerySnapshot<
                  Map<String, dynamic>>
              snapshot,
              ) {
            for (final DocumentChange<
                Map<String, dynamic>>
            change
            in snapshot.docChanges) {
              if (change.type !=
                  DocumentChangeType
                      .added) {
                continue;
              }

              final Map<String, dynamic>
              data =
                  change.doc.data() ??
                      <String, dynamic>{};

              final String candidate =
              (data['candidate'] ??
                  '')
                  .toString();

              if (candidate.isEmpty) {
                continue;
              }

              _peerConnection
                  ?.addCandidate(
                RTCIceCandidate(
                  candidate,

                  data['sdpMid']
                      ?.toString(),

                  data['sdpMLineIndex']
                  is int
                      ? data[
                  'sdpMLineIndex']
                  as int
                      : int.tryParse(
                    '${data['sdpMLineIndex']}',
                  ),
                ),
              );
            }
          },
        );
  }

  //===============================
  // MUTE
  //===============================

  void _toggleMute() {
    final List<MediaStreamTrack>
    tracks =
        _localStream
            ?.getAudioTracks() ??
            <MediaStreamTrack>[];

    setState(() {
      _muted =
      !_muted;
    });

    for (final MediaStreamTrack track
    in tracks) {
      track.enabled =
      !_muted;
    }
  }

  //===============================
  // SPEAKER
  //===============================

  Future<void>
  _toggleSpeaker() async {
    final bool value =
    !_speakerOn;

    try {
      await Helper
          .setSpeakerphoneOn(
        value,
      );
    } catch (_) {}

    if (!mounted) {
      return;
    }

    setState(() {
      _speakerOn =
          value;
    });
  }

  //===============================
  // HANG UP
  //===============================

  Future<void> _hangUp() async {
    if (_ending) {
      return;
    }

    _ending =
    true;

    if (_callId.isNotEmpty) {
      try {
        await _firestore
            .collection(
          'calls',
        )
            .doc(
          _callId,
        )
            .set(
          <String, dynamic>{
            'status':
            'ended',

            'endedBy':
            _auth
                .currentUser
                ?.uid ??
                '',

            'endedAt':
            FieldValue
                .serverTimestamp(),

            'updatedAt':
            FieldValue
                .serverTimestamp(),
          },
          SetOptions(
            merge:
            true,
          ),
        );
      } catch (_) {}
    }

    await _finishLocally();
  }

  //===============================
  // FINISH LOCALLY
  //===============================

  Future<void>
  _finishLocally() async {
    if (_finishedLocally) {
      return;
    }

    _finishedLocally =
    true;
    await _callSubscription
        ?.cancel();

    await _candidateSubscription
        ?.cancel();

    _callSubscription =
    null;

    _candidateSubscription =
    null;

    for (final MediaStreamTrack track
    in _localStream
        ?.getTracks() ??
        <MediaStreamTrack>[]) {
      track.stop();
    }

    await _localStream
        ?.dispose();

    _localStream =
    null;

    await _peerConnection
        ?.close();

    await _peerConnection
        ?.dispose();

    _peerConnection =
    null;
  //===============================
  // RETURN TO CONVERSATION
  //===============================

    if (mounted) {
      final NavigatorState navigator =
      Navigator.of(
        context,
      );

      if (navigator.canPop()) {
        navigator.pop();
      }
    }
  }

  //===============================
  // STATUS
  //===============================

  void _setStatus(
      String value,
      ) {
    if (!mounted) {
      return;
    }

    setState(() {
      _statusText =
          value;
    });
  }

  //===============================
  // BUILD
  //===============================

  @override
  Widget build(
      BuildContext context,
      ) {
    return PopScope(
      canPop:
      false,

      onPopInvokedWithResult:
          (
          bool didPop,
          Object? result,
          ) async {
        if (!didPop) {
          await _hangUp();
        }
      },

      child: Scaffold(
        backgroundColor: const Color(0xFF070D1A),
        body: Stack(
          children: <Widget>[
            const Positioned.fill(child: _CallBackdrop()),
            SafeArea(
              child: Column(
                children: <Widget>[
                  const SizedBox(height: 18),

                  //===============================
                  // CALL TYPE PILL
                  //===============================
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.graphic_eq_rounded,
                          color: NubifyChatStyle.sky,
                          size: 16,
                        ),
                        SizedBox(width: 6),
                        Text(context.tr('Nubify audio call'),
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(flex: 2),

                  //===============================
                  // PHOTO WITH PULSING RINGS
                  //===============================
                  _PulsingAvatar(photoUrl: widget.otherPhotoUrl),

                  const SizedBox(height: 24),

                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      widget.otherName,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),

                  const SizedBox(height: 10),

                  //===============================
                  // STATUS PILL
                  //===============================
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            color: NubifyChatStyle.sky,
                            shape: BoxShape.circle,
                          ),
                          child: SizedBox(width: 7, height: 7),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          _statusText,
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(flex: 3),

                  //===============================
                  // GLASS CONTROL PANEL
                  //===============================
                  Container(
                    margin: const EdgeInsets.fromLTRB(18, 0, 18, 22),
                    padding: const EdgeInsets.fromLTRB(18, 22, 18, 22),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(34),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.10),
                      ),
                    ),
                    child: Column(
                      children: <Widget>[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: <Widget>[
                            _CallActionButton(
                              icon: _muted
                                  ? Icons.mic_off_rounded
                                  : Icons.mic_rounded,
                              label: _muted ? context.tr('Unmute') : context.tr('Mute'),
                              active: _muted,
                              onTap: _toggleMute,
                            ),
                            _CallActionButton(
                              icon: _speakerOn
                                  ? Icons.volume_up_rounded
                                  : Icons.volume_down_rounded,
                              label: context.tr('Speaker'),
                              active: _speakerOn,
                              onTap: _toggleSpeaker,
                            ),
                          ],
                        ),

                        const SizedBox(height: 22),

                        _HangUpButton(onTap: _hangUp),
                      ],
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

  //===============================
  // DISPOSE
  //===============================

  @override
  void dispose() {
    _callSubscription
        ?.cancel();

    _candidateSubscription
        ?.cancel();

    for (final MediaStreamTrack track
    in _localStream
        ?.getTracks() ??
        <MediaStreamTrack>[]) {
      track.stop();
    }

    _localStream
        ?.dispose();

    _peerConnection
        ?.close();

    _peerConnection
        ?.dispose();

    super.dispose();
  }
}

//===============================
// CALL ACTION BUTTON
//===============================

class _CallActionButton extends StatelessWidget {
  const _CallActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;

  final String label;

  final VoidCallback onTap;

  final bool active;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: active ? NubifyChatStyle.brand : null,
            color: active ? null : Colors.white.withValues(alpha: 0.10),
            border: Border.all(
              color: Colors.white.withValues(alpha: active ? 0 : 0.16),
            ),
            boxShadow: active
                ? <BoxShadow>[
                    BoxShadow(
                      color: NubifyChatStyle.royal.withValues(alpha: 0.45),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: 64,
                height: 64,
                child: Icon(icon, color: Colors.white, size: 27),
              ),
            ),
          ),
        ),

        const SizedBox(height: 8),

        Text(
          label,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

//===============================
// HANG UP BUTTON
//===============================

class _HangUpButton extends StatelessWidget {
  const _HangUpButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.tr('End call'),
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[Color(0xFFFF6B81), Color(0xFFE5243F)],
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: NubifyChatStyle.danger.withValues(alpha: 0.50),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: const Icon(
            Icons.call_end_rounded,
            color: Colors.white,
            size: 34,
          ),
        ),
      ),
    );
  }
}

//===============================
// PHOTO WITH PULSING RINGS
//===============================

class _PulsingAvatar extends StatefulWidget {
  const _PulsingAvatar({required this.photoUrl});

  final String photoUrl;

  @override
  State<_PulsingAvatar> createState() => _PulsingAvatarState();
}

class _PulsingAvatarState extends State<_PulsingAvatar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();

    super.dispose();
  }

  Widget _ring(double progress) {
    return Transform.scale(
      scale: 1 + progress * 0.55,
      child: Container(
        width: 140,
        height: 140,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: NubifyChatStyle.sky.withValues(alpha: (1 - progress) * 0.5),
            width: 2,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool still = MediaQuery.of(context).disableAnimations;
    final String url = widget.photoUrl.trim();

    return SizedBox(
      width: 240,
      height: 240,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          if (!still)
            AnimatedBuilder(
              animation: _pulse,
              builder: (BuildContext context, Widget? child) {
                return Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    _ring(_pulse.value),
                    _ring((_pulse.value + 0.5) % 1),
                  ],
                );
              },
            ),

          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: NubifyChatStyle.brand,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: NubifyChatStyle.royal.withValues(alpha: 0.45),
                  blurRadius: 36,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF0B1224),
              ),
              child: CircleAvatar(
                radius: 62,
                backgroundColor: const Color(0xFF1A2540),
                backgroundImage: url.isNotEmpty ? CachedNetworkImageProvider(url) : null,
                child: url.isEmpty
                    ? const Icon(
                        Icons.person_rounded,
                        size: 60,
                        color: Colors.white70,
                      )
                    : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

//===============================
// DEEP GRADIENT BACKGROUND
//===============================

class _CallBackdrop extends StatelessWidget {
  const _CallBackdrop();

  Widget _glow(Alignment alignment, Color color, double size) {
    return Align(
      alignment: alignment,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: <Color>[
              color.withValues(alpha: 0.38),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFF0B1630),
            Color(0xFF151A45),
            Color(0xFF0A0E1C),
          ],
        ),
      ),
      child: Stack(
        children: <Widget>[
          _glow(const Alignment(-1.3, -0.7), NubifyChatStyle.sky, 380),
          _glow(const Alignment(1.4, 0.1), NubifyChatStyle.violet, 420),
        ],
      ),
    );
  }
}
