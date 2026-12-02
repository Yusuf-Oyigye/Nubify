import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:video_player/video_player.dart';

import '../../models/stories/story.dart';
import '../../models/stories/story_drawing.dart';
import '../../services/stories/story_service.dart';
import '../../services/stories/story_sticker_service.dart';
import 'story_people_picker_screen.dart';
import '../../widgets/stories/draggable_story_tags.dart';
import '../../widgets/stories/story_link_preview_overlay.dart';
import '../../widgets/stories/story_drawing_canvas.dart';
import '../../widgets/chat/nubify_chat_style.dart';
import '../../widgets/common/dispose_when_closed.dart';
import '../../l10n/nubify_text.dart';

//===================================================
// STORY STUDIO LOOK
//
// A deep night background, frosted glass panels and the
// Nubify sky → royal → violet gradient for anything that
// is selected or important.
//===================================================

class _Studio {
  _Studio._();

  static const Color sky = Color(0xFF29B6F6);

  static const Color night = Color(0xFF070B16);

  // Bottom sheets and menus.
  static const Color sheet = Color(0xFF101727);

  // Frosted glass panels and their thin edges.
  static const Color glass = Color(0x14FFFFFF);
  static const Color glassEdge = Color(0x1FFFFFFF);

  static const LinearGradient backdrop = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[Color(0xFF111A3A), Color(0xFF0A0F22), Color(0xFF05070E)],
  );

  static BoxDecoration glassPanel({double radius = 22}) => BoxDecoration(
    color: glass,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: glassEdge),
  );
}

//===================================================
// CREATE STORY SCREEN
//===================================================

class CreateStoryScreen extends StatefulWidget {
  const CreateStoryScreen({
    super.key,
    this.initialLinkUrl = '',
    this.initialText = '',
    this.initialCaption = '',
    this.initialBackgroundColor = 0xFF102A43,
  });

  final String initialLinkUrl;
  final String initialText;
  final String initialCaption;
  final int initialBackgroundColor;

  @override
  State<CreateStoryScreen> createState() => _CreateStoryScreenState();
}

//===================================================
// CREATE STORY STATE
//===================================================

class _CreateStoryScreenState extends State<CreateStoryScreen> {
  //===================================================
  // STORY LINK STATE
  //===================================================

  String _storyLinkUrl = '';

  final String _storyLinkStyle = 'medium';

  double _storyLinkX = 0.50;

  double _storyLinkY = 0.52;

  double _storyLinkScale = 1.0;
  //===================================================
  // SERVICES
  //===================================================

  final StoryService _storyService = StoryService();

  final StoryStickerService _storyStickerService = StoryStickerService();

  final ImagePicker _imagePicker = ImagePicker();

  final AudioRecorder _audioRecorder = AudioRecorder();

  final AudioPlayer _audioPlayer = AudioPlayer();

  //===================================================
  // CONTROLLERS
  //===================================================

  final TextEditingController _storyTextController = TextEditingController();

  final TextEditingController _captionController = TextEditingController();

  final TextEditingController _pollQuestionController = TextEditingController();

  final List<TextEditingController> _pollOptionControllers =
      <TextEditingController>[TextEditingController(), TextEditingController()];

  //===================================================
  // MODE
  //===================================================

  String _mode = 'media';

  //===================================================
  // MEDIA
  //===================================================

  XFile? _mediaFile;

  bool _mediaIsVideo = false;

  int _mediaVideoDurationSeconds = 15;

  //===================================================
  // LAYOUT
  //===================================================

  List<XFile> _layoutFiles = <XFile>[];

  int _layoutCount = 2;

  String _layoutStyle = 'vertical';

  //===================================================
  // POST
  //===================================================

  bool _isPosting = false;

  //===================================================
  // VOICE RECORDING
  //===================================================

  bool _isRecording = false;

  String? _voicePath;

  int _voiceSeconds = 0;

  //===================================================
  // VOICE RECORDING LIMIT
  //
  // THIS IS WHERE YOU CHANGE MINUTES + SECONDS.
  //
  // 5:00
  // minutes = 5
  // seconds = 0
  //
  // 2:30
  // minutes = 2
  // seconds = 30
  //===================================================

  static const int _voiceLimitMinutes = 3;

  static const int _voiceLimitSeconds = 0;

  static const int _maxVoiceSeconds =
      (_voiceLimitMinutes * 60) + _voiceLimitSeconds;

  Timer? _voiceTimer;

  StreamSubscription<Amplitude>? _waveformTimer;

  //===================================================
  // VOICE PLAYER
  //===================================================

  bool _isVoicePlaying = false;

  bool _isVoicePaused = false;

  bool _voiceCompleted = false;

  Duration _voicePosition = Duration.zero;

  Duration _voiceDuration = Duration.zero;

  StreamSubscription<Duration>? _voicePositionSubscription;

  StreamSubscription<Duration>? _voiceDurationSubscription;

  StreamSubscription<void>? _audioCompleteSubscription;

  //===================================================
  // WAVEFORM
  //===================================================

  final List<double> _waveformHeights = List<double>.filled(22, 10);

  //===================================================
  // DESIGN
  //===================================================

  int _backgroundColor = 0xFF101114;

  int _textColor = 0xFFFFFFFF;

  String _textStyle = 'bold';

  String _textAlign = 'center';

  double _textSize = 34;

  double _textStartSize = 34;

  double _textX = 0.50;

  double _textY = 0.50;

  //===================================================
  // FINGER DRAWING
  //===================================================

  bool _isDrawing = false;

  int _drawingColor = 0xFFFFFFFF;

  double _drawingWidth = 5.0;

  List<StoryDrawingStroke> _drawingStrokes = <StoryDrawingStroke>[];

  String _sticker = '';
  //=============================
  // STICKER POSITION
  //=============================

  double _stickerX = 0.80;

  double _stickerY = 0.14;

  //=============================
  // STICKER SIZE
  //=============================

  double _stickerSize = 54.0;

  double _stickerStartSize = 54.0;

  //===================================================
  // RECENT STORY STICKERS
  //===================================================

  List<String> _recentStickers = <String>[];

  //===================================================
  // TAGGED PEOPLE
  //===================================================

  List<StoryPerson> _taggedPeople = <StoryPerson>[];

  //===================================================
  // COLORS
  //===================================================

  final List<int> _backgroundColors = <int>[
    0xFF0B0D12,
    0xFF15243A,
    0xFF173C3A,
    0xFF3C3151,
    0xFF542E3A,
    0xFF4B3B2A,
    0xFF243238,
    0xFF1B2C46,
  ];

  final List<int> _textColors = <int>[
    0xFFFFFFFF,
    0xFF29B6F6,
    0xFFE0C27A,
    0xFFE88978,
    0xFF9ED0B2,
    0xFFB89AD8,
    0xFF111111,
  ];

  final List<int> _drawingColors = <int>[
    0xFFFFFFFF,
    0xFF29B6F6,
    0xFFE0C27A,
    0xFFE88978,
    0xFFB89AD8,
    0xFF111111,
  ];

  //===================================================
  // MANUALLY ARRANGED STORY EMOJIS / STICKERS
  //
  // NORMAL UNICODE EMOJIS ARE USED SO THE PHONE
  // RENDERS THEM USING ITS OWN EMOJI FONT.
  //===================================================

  static const Map<String, List<String>> _storyEmojiGroups =
      <String, List<String>>{
        'Smileys': <String>[
          '😀',
          '😃',
          '😄',
          '😁',
          '😆',
          '😅',
          '😂',
          '🤣',
          '😊',
          '😇',
          '🙂',
          '🙃',
          '😉',
          '😌',
          '😍',
          '🥰',
          '😘',
          '😗',
          '😙',
          '😚',
          '😋',
          '😛',
          '😝',
          '😜',
          '🤪',
          '🤨',
          '🧐',
          '🤓',
          '😎',
          '🥸',
          '🤩',
          '🥳',
          '😏',
          '😒',
          '😞',
          '😔',
          '😟',
          '😕',
          '🙁',
          '☹️',
          '😣',
          '😖',
          '😫',
          '😩',
          '🥺',
          '😢',
          '😭',
          '😤',
          '😠',
          '😡',
          '🤬',
          '🤯',
          '😳',
          '🥵',
          '🥶',
          '😱',
          '😨',
          '😰',
          '😥',
          '😓',
          '🤗',
          '🤔',
          '🫣',
          '🤭',
          '🫢',
          '🫡',
          '🤫',
          '🫠',
          '🤥',
          '😶',
          '🫥',
          '😐',
          '🫤',
          '😑',
          '😬',
          '🙄',
          '😯',
          '😦',
          '😧',
          '😮',
          '😲',
          '🥱',
          '😴',
          '🤤',
          '😪',
          '😵',
          '😵‍💫',
          '🤐',
          '🥴',
          '🤢',
          '🤮',
          '🤧',
          '😷',
          '🤒',
          '🤕',
          '🤑',
          '🤠',
          '😈',
          '👿',
          '👹',
          '👺',
          '🤡',
          '💩',
          '👻',
          '💀',
          '☠️',
          '👽',
          '👾',
          '🤖',
          '🎃',
          '😺',
          '😸',
          '😹',
          '😻',
          '😼',
          '😽',
          '🙀',
          '😿',
          '😾',
        ],

        'Gestures': <String>[
          '👋',
          '🤚',
          '🖐️',
          '✋',
          '🖖',
          '🫱',
          '🫲',
          '🫳',
          '🫴',
          '👌',
          '🤌',
          '🤏',
          '✌️',
          '🤞',
          '🫰',
          '🤟',
          '🤘',
          '🤙',
          '👈',
          '👉',
          '👆',
          '🖕',
          '👇',
          '☝️',
          '👍',
          '👎',
          '✊',
          '👊',
          '🤛',
          '🤜',
          '👏',
          '🙌',
          '🫶',
          '👐',
          '🤲',
          '🤝',
          '🙏',
          '✍️',
          '💅',
          '🤳',
          '💪',
          '🦾',
          '🦿',
          '🦵',
          '🦶',
          '👂',
          '🦻',
          '👃',
          '🧠',
          '🫀',
          '🫁',
          '🦷',
          '🦴',
          '👀',
          '👁️',
          '👅',
          '👄',
          '🫦',
          '💋',
          '🩸',
        ],

        'People': <String>[
          '👶',
          '🧒',
          '👦',
          '👧',
          '🧑',
          '👱',
          '👨',
          '🧔',
          '👩',
          '🧓',
          '👴',
          '👵',
          '🙍',
          '🙎',
          '🙅',
          '🙆',
          '💁',
          '🙋',
          '🧏',
          '🙇',
          '🤦',
          '🤷',
          '👮',
          '👷',
          '💂',
          '🕵️',
          '👩‍⚕️',
          '👨‍⚕️',
          '👩‍🎓',
          '👨‍🎓',
          '👩‍🏫',
          '👨‍🏫',
          '👩‍⚖️',
          '👨‍⚖️',
          '👩‍🌾',
          '👨‍🌾',
          '👩‍🍳',
          '👨‍🍳',
          '👩‍🔧',
          '👨‍🔧',
          '👩‍🏭',
          '👨‍🏭',
          '👩‍💻',
          '👨‍💻',
          '👩‍🔬',
          '👨‍🔬',
          '👩‍🎨',
          '👨‍🎨',
          '👩‍🚒',
          '👨‍🚒',
          '👩‍✈️',
          '👨‍✈️',
          '👩‍🚀',
          '👨‍🚀',
          '🧕',
          '👳',
          '👲',
          '🧔‍♀️',
          '🧔‍♂️',
          '🤵',
          '👰',
          '🤰',
          '🫃',
          '🫄',
          '🤱',
          '👼',
          '🎅',
          '🤶',
          '🦸',
          '🦹',
          '🧙',
          '🧚',
          '🧛',
          '🧜',
          '🧝',
          '🧞',
          '🧟',
          '🧌',
        ],

        'Hearts': <String>[
          '❤️',
          '🩷',
          '🧡',
          '💛',
          '💚',
          '💙',
          '🩵',
          '💜',
          '🤎',
          '🖤',
          '🩶',
          '🤍',
          '💔',
          '❤️‍🔥',
          '❤️‍🩹',
          '❣️',
          '💕',
          '💞',
          '💓',
          '💗',
          '💖',
          '💘',
          '💝',
          '💟',
          '♥️',
          '💌',
          '💋',
          '💯',
          '🔥',
          '✨',
          '⭐',
          '🌟',
          '💫',
          '⚡',
          '💥',
          '💢',
          '💦',
          '💨',
          '🕳️',
          '💬',
          '👁️‍🗨️',
          '🗨️',
          '🗯️',
          '💭',
          '💤',
        ],

        'Animals': <String>[
          '🐶',
          '🐱',
          '🐭',
          '🐹',
          '🐰',
          '🦊',
          '🐻',
          '🐼',
          '🐻‍❄️',
          '🐨',
          '🐯',
          '🦁',
          '🐮',
          '🐷',
          '🐽',
          '🐸',
          '🐵',
          '🙈',
          '🙉',
          '🙊',
          '🐒',
          '🐔',
          '🐧',
          '🐦',
          '🐤',
          '🐣',
          '🐥',
          '🦆',
          '🦅',
          '🦉',
          '🦇',
          '🐺',
          '🐗',
          '🐴',
          '🦄',
          '🐝',
          '🪱',
          '🐛',
          '🦋',
          '🐌',
          '🐞',
          '🐜',
          '🪰',
          '🪲',
          '🪳',
          '🦟',
          '🦗',
          '🕷️',
          '🦂',
          '🐢',
          '🐍',
          '🦎',
          '🦖',
          '🦕',
          '🐙',
          '🦑',
          '🦐',
          '🦞',
          '🦀',
          '🐡',
          '🐠',
          '🐟',
          '🐬',
          '🐳',
          '🐋',
          '🦈',
          '🦭',
          '🐊',
          '🐅',
          '🐆',
          '🦓',
          '🦍',
          '🦧',
          '🐘',
          '🦛',
          '🦏',
          '🐪',
          '🐫',
          '🦒',
          '🦘',
          '🦬',
          '🐃',
          '🐂',
          '🐄',
          '🐎',
          '🐖',
          '🐏',
          '🐑',
          '🦙',
          '🐐',
          '🦌',
          '🐕',
          '🐩',
          '🦮',
          '🐕‍🦺',
          '🐈',
        ],

        'Nature': <String>[
          '🌵',
          '🎄',
          '🌲',
          '🌳',
          '🌴',
          '🪵',
          '🌱',
          '🌿',
          '☘️',
          '🍀',
          '🎍',
          '🪴',
          '🎋',
          '🍃',
          '🍂',
          '🍁',
          '🍄',
          '🐚',
          '🪨',
          '🌾',
          '💐',
          '🌷',
          '🌹',
          '🥀',
          '🪻',
          '🌺',
          '🌸',
          '🌼',
          '🌻',
          '🌞',
          '🌝',
          '🌛',
          '🌜',
          '🌚',
          '🌕',
          '🌖',
          '🌗',
          '🌘',
          '🌑',
          '🌒',
          '🌓',
          '🌔',
          '🌙',
          '🌎',
          '🌍',
          '🌏',
          '🪐',
          '💫',
          '⭐',
          '🌟',
          '✨',
          '⚡',
          '☄️',
          '💥',
          '🔥',
          '🌪️',
          '🌈',
          '☀️',
          '🌤️',
          '⛅',
          '🌥️',
          '☁️',
          '🌦️',
          '🌧️',
          '⛈️',
          '🌩️',
          '🌨️',
          '❄️',
          '☃️',
          '⛄',
          '🌬️',
          '💨',
          '💧',
          '💦',
          '☔',
          '☂️',
          '🌊',
          '🌫️',
        ],

        'Food': <String>[
          '🍏',
          '🍎',
          '🍐',
          '🍊',
          '🍋',
          '🍋‍🟩',
          '🍌',
          '🍉',
          '🍇',
          '🍓',
          '🫐',
          '🍈',
          '🍒',
          '🍑',
          '🥭',
          '🍍',
          '🥥',
          '🥝',
          '🍅',
          '🍆',
          '🥑',
          '🥦',
          '🫛',
          '🥬',
          '🥒',
          '🌶️',
          '🫑',
          '🌽',
          '🥕',
          '🫒',
          '🧄',
          '🧅',
          '🥔',
          '🍠',
          '🫚',
          '🥐',
          '🥯',
          '🍞',
          '🥖',
          '🥨',
          '🧀',
          '🥚',
          '🍳',
          '🧈',
          '🥞',
          '🧇',
          '🥓',
          '🥩',
          '🍗',
          '🍖',
          '🌭',
          '🍔',
          '🍟',
          '🍕',
          '🫓',
          '🥪',
          '🥙',
          '🧆',
          '🌮',
          '🌯',
          '🫔',
          '🥗',
          '🥘',
          '🫕',
          '🥫',
          '🍝',
          '🍜',
          '🍲',
          '🍛',
          '🍣',
          '🍱',
          '🥟',
          '🦪',
          '🍤',
          '🍙',
          '🍚',
          '🍘',
          '🍥',
          '🥠',
          '🥮',
          '🍢',
          '🍡',
          '🍧',
          '🍨',
          '🍦',
          '🥧',
          '🧁',
          '🍰',
          '🎂',
          '🍮',
          '🍭',
          '🍬',
          '🍫',
          '🍿',
          '🍩',
          '🍪',
          '🌰',
          '🥜',
          '🍯',
          '🥛',
          '🍼',
          '🫖',
          '☕',
          '🍵',
          '🧃',
          '🥤',
          '🧋',
          '🧉',
          '🧊',
          '🥄',
          '🍴',
          '🥣',
        ],

        'Activities': <String>[
          '⚽',
          '🏀',
          '🏈',
          '⚾',
          '🥎',
          '🎾',
          '🏐',
          '🏉',
          '🥏',
          '🎱',
          '🪀',
          '🏓',
          '🏸',
          '🏒',
          '🏑',
          '🥍',
          '🏏',
          '🪃',
          '🥅',
          '⛳',
          '🪁',
          '🏹',
          '🎣',
          '🤿',
          '🥊',
          '🥋',
          '🎽',
          '🛹',
          '🛼',
          '🛷',
          '⛸️',
          '🥌',
          '🎿',
          '⛷️',
          '🏂',
          '🪂',
          '🏋️',
          '🤼',
          '🤸',
          '⛹️',
          '🤺',
          '🤾',
          '🏌️',
          '🏇',
          '🧘',
          '🏄',
          '🏊',
          '🤽',
          '🚣',
          '🧗',
          '🚵',
          '🚴',
          '🏆',
          '🥇',
          '🥈',
          '🥉',
          '🏅',
          '🎖️',
          '🏵️',
          '🎗️',
          '🎫',
          '🎟️',
          '🎪',
          '🤹',
          '🎭',
          '🩰',
          '🎨',
          '🎬',
          '🎤',
          '🎧',
          '🎼',
          '🎹',
          '🥁',
          '🪘',
          '🎷',
          '🎺',
          '🪗',
          '🎸',
          '🪕',
          '🎻',
          '🎲',
          '♟️',
          '🎯',
          '🎳',
          '🎮',
          '🎰',
          '🧩',
        ],

        'Travel': <String>[
          '🚗',
          '🚕',
          '🚙',
          '🚌',
          '🚎',
          '🏎️',
          '🚓',
          '🚑',
          '🚒',
          '🚐',
          '🛻',
          '🚚',
          '🚛',
          '🚜',
          '🏍️',
          '🛵',
          '🚲',
          '🛴',
          '🚏',
          '🛣️',
          '🛤️',
          '⛽',
          '🛞',
          '🚨',
          '🚥',
          '🚦',
          '🛑',
          '🚧',
          '⚓',
          '🛟',
          '⛵',
          '🛶',
          '🚤',
          '🛳️',
          '⛴️',
          '🛥️',
          '🚢',
          '✈️',
          '🛩️',
          '🛫',
          '🛬',
          '🪂',
          '💺',
          '🚁',
          '🚟',
          '🚠',
          '🚡',
          '🛰️',
          '🚀',
          '🛸',
          '🏠',
          '🏡',
          '🏢',
          '🏥',
          '🏦',
          '🏨',
          '🏪',
          '🏫',
          '🏬',
          '🏭',
          '🏰',
          '🏯',
          '🏟️',
          '🗼',
          '🗽',
          '⛪',
          '🕌',
          '🛕',
          '🕍',
          '⛩️',
          '🕋',
          '⛲',
          '⛺',
          '🌁',
          '🌃',
          '🏙️',
          '🌄',
          '🌅',
          '🌆',
          '🌇',
          '🌉',
          '♨️',
          '🎠',
          '🛝',
          '🎡',
          '🎢',
          '💈',
          '🎪',
        ],

        'Objects': <String>[
          '⌚',
          '📱',
          '📲',
          '💻',
          '⌨️',
          '🖥️',
          '🖨️',
          '🖱️',
          '🖲️',
          '🕹️',
          '🗜️',
          '💽',
          '💾',
          '💿',
          '📀',
          '📼',
          '📷',
          '📸',
          '📹',
          '🎥',
          '📽️',
          '🎞️',
          '📞',
          '☎️',
          '📟',
          '📠',
          '📺',
          '📻',
          '🎙️',
          '🎚️',
          '🎛️',
          '🧭',
          '⏱️',
          '⏲️',
          '⏰',
          '🕰️',
          '⌛',
          '⏳',
          '📡',
          '🔋',
          '🪫',
          '🔌',
          '💡',
          '🔦',
          '🕯️',
          '🪔',
          '🧯',
          '🛢️',
          '💸',
          '💵',
          '💴',
          '💶',
          '💷',
          '🪙',
          '💰',
          '💳',
          '💎',
          '⚖️',
          '🪜',
          '🧰',
          '🪛',
          '🔧',
          '🔨',
          '⚒️',
          '🛠️',
          '⛏️',
          '🪚',
          '🔩',
          '⚙️',
          '🪤',
          '🧱',
          '⛓️',
          '🧲',
          '🔫',
          '💣',
          '🧨',
          '🪓',
          '🔪',
          '🗡️',
          '⚔️',
          '🛡️',
          '🚬',
          '⚰️',
          '🪦',
          '⚱️',
          '🏺',
          '🔮',
          '📿',
          '🧿',
          '🪬',
          '💈',
          '⚗️',
          '🔭',
          '🔬',
          '🕳️',
          '🩹',
          '🩺',
          '💊',
          '💉',
          '🩸',
          '🧬',
          '🦠',
          '🧫',
          '🧪',
          '🌡️',
          '🧹',
          '🪠',
          '🧺',
          '🧻',
          '🚽',
          '🚿',
          '🛁',
          '🪥',
          '🪒',
          '🧴',
          '🧷',
          '🛒',
          '🎁',
          '🎈',
        ],

        'Symbols': <String>[
          '✅',
          '☑️',
          '✔️',
          '❌',
          '❎',
          '➕',
          '➖',
          '➗',
          '✖️',
          '♾️',
          '‼️',
          '⁉️',
          '❓',
          '❔',
          '❕',
          '❗',
          '〰️',
          '💱',
          '💲',
          '⚕️',
          '♻️',
          '⚜️',
          '🔱',
          '📛',
          '🔰',
          '⭕',
          '🟢',
          '🔵',
          '🟣',
          '🟡',
          '🟠',
          '🔴',
          '⚫',
          '⚪',
          '🟤',
          '🟥',
          '🟧',
          '🟨',
          '🟩',
          '🟦',
          '🟪',
          '⬛',
          '⬜',
          '◼️',
          '◻️',
          '◾',
          '◽',
          '▪️',
          '▫️',
          '🔶',
          '🔷',
          '🔸',
          '🔹',
          '🔺',
          '🔻',
          '💠',
          '🔘',
          '🔳',
          '🔲',
          '⬆️',
          '⬇️',
          '⬅️',
          '➡️',
          '↗️',
          '↘️',
          '↙️',
          '↖️',
          '↕️',
          '↔️',
          '↩️',
          '↪️',
          '⤴️',
          '⤵️',
          '🔃',
          '🔄',
          '🔙',
          '🔚',
          '🔛',
          '🔜',
          '🔝',
          '🆕',
          '🆓',
          '🆒',
          '🆗',
          '🆙',
          '🆘',
          '⭐',
          '💯',
        ],

        'Flags': <String>[
          '🇳🇬',
          '🇪🇬',
          '🇬🇭',
          '🇿🇦',
          '🇰🇪',
          '🇪🇹',
          '🇹🇿',
          '🇺🇬',
          '🇷🇼',
          '🇸🇳',
          '🇨🇲',
          '🇨🇮',
          '🇩🇿',
          '🇲🇦',
          '🇹🇳',
          '🇸🇩',
          '🇸🇴',
          '🇦🇪',
          '🇸🇦',
          '🇶🇦',
          '🇰🇼',
          '🇧🇭',
          '🇴🇲',
          '🇯🇴',
          '🇱🇧',
          '🇹🇷',
          '🇵🇸',
          '🇬🇧',
          '🇺🇸',
          '🇨🇦',
          '🇫🇷',
          '🇩🇪',
          '🇮🇹',
          '🇪🇸',
          '🇵🇹',
          '🇳🇱',
          '🇧🇪',
          '🇨🇭',
          '🇸🇪',
          '🇳🇴',
          '🇩🇰',
          '🇫🇮',
          '🇵🇱',
          '🇺🇦',
          '🇷🇺',
          '🇮🇳',
          '🇵🇰',
          '🇧🇩',
          '🇨🇳',
          '🇯🇵',
          '🇰🇷',
          '🇮🇩',
          '🇲🇾',
          '🇸🇬',
          '🇹🇭',
          '🇵🇭',
          '🇦🇺',
          '🇳🇿',
          '🇧🇷',
          '🇦🇷',
          '🇲🇽',
          '🇯🇲',
          '🏳️',
          '🏴',
          '🏁',
          '🚩',
          '🏳️‍🌈',
          '🏴‍☠️',
        ],
      };
  //===================================================
  // VOICE PLAYBACK AUDIO ROUTE
  //
  // AFTER RECORDING, FORCE PLAYBACK BACK TO THE
  // NORMAL MEDIA / SPEAKER OUTPUT.
  //===================================================

  Future<void> _configureVoicePlayback() async {
    try {
      await _audioPlayer.setPlayerMode(PlayerMode.mediaPlayer);

      await _audioPlayer.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            isSpeakerphoneOn: true,
            audioMode: AndroidAudioMode.normal,
            stayAwake: true,
            contentType: AndroidContentType.speech,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gain,
          ),
        ),
      );

      await _audioPlayer.setReleaseMode(ReleaseMode.stop);

      await _audioPlayer.setVolume(1.0);
    } catch (error) {
      debugPrint('Voice playback configuration error: $error');
    }
  }
  //===================================================
  // INIT
  //===================================================

  @override
  void initState() {
    super.initState();

    if (widget.initialLinkUrl.trim().isNotEmpty) {
      _storyLinkUrl = widget.initialLinkUrl.trim();
      _storyTextController.text = widget.initialText.trim();
      _captionController.text = widget.initialCaption.trim();
      _backgroundColor = widget.initialBackgroundColor;
      _mode = 'text';
    }

    _loadRecentStickers();

    unawaited(_configureVoicePlayback());

    _voicePositionSubscription = _audioPlayer.onPositionChanged.listen((
      Duration position,
    ) {
      if (!mounted) {
        return;
      }

      setState(() {
        _voicePosition = position;
      });
    });

    _voiceDurationSubscription = _audioPlayer.onDurationChanged.listen((
      Duration duration,
    ) {
      if (!mounted) {
        return;
      }

      setState(() {
        _voiceDuration = duration;
      });
    });

    _audioCompleteSubscription = _audioPlayer.onPlayerComplete.listen((_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isVoicePlaying = false;

        _isVoicePaused = false;

        _voiceCompleted = true;

        if (_voiceDuration > Duration.zero) {
          _voicePosition = _voiceDuration;
        }
      });
    });
  }

  //===================================================
  // SELECT MODE
  //
  // ONLY ONE PRIMARY STORY TYPE CAN BE ACTIVE.
  // USER MUST DELETE/CLEAR CURRENT CONTENT BEFORE
  // CHANGING TO ANOTHER PRIMARY MODE.
  //===================================================

  Future<void> _selectMode(String mode) async {
    if (mode == _mode) {
      if (mode == 'media' && _mediaFile == null) {
        await _showMediaPicker();
      }

      if (mode == 'layout' && _layoutFiles.isEmpty) {
        await _pickLayoutImages();
      }

      return;
    }

    if (_modeHasContent(_mode)) {
      _showMessage(
        context.tr('Delete the current {mode} first before choosing {mode2}.', {'mode': _modeLabel(_mode), 'mode2': _modeLabel(mode)}),
      );

      return;
    }

    if (_isRecording) {
      await _stopRecording();
    }

    if (_isVoicePlaying || _isVoicePaused) {
      await _audioPlayer.pause();
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _mode = mode;

      if (mode != 'voice') {
        _isVoicePlaying = false;

        _isVoicePaused = false;
      }
    });

    if (mode == 'media' && _mediaFile == null) {
      await _showMediaPicker();
    }

    if (mode == 'layout' && _layoutFiles.isEmpty) {
      await _pickLayoutImages();
    }
  }

  //===================================================
  // MODE HAS CONTENT
  //===================================================

  bool _modeHasContent(String mode) {
    switch (mode) {
      case 'media':
        return _mediaFile != null;

      case 'layout':
        return _layoutFiles.isNotEmpty;

      case 'voice':
        return _isRecording ||
            (_voicePath?.trim().isNotEmpty ?? false) ||
            _voiceSeconds > 0;

      case 'text':
        return _storyTextController.text.trim().isNotEmpty;

      case 'poll':
        return _pollQuestionController.text.trim().isNotEmpty ||
            _pollOptionControllers.any(
              (TextEditingController controller) =>
                  controller.text.trim().isNotEmpty,
            );

      default:
        return false;
    }
  }

  //===================================================
  // MODE LABEL
  //===================================================

  String _modeLabel(String mode) {
    switch (mode) {
      case 'media':
        return NubifyText.tr('photo/video');

      case 'layout':
        return NubifyText.tr('layout');

      case 'voice':
        return NubifyText.tr('voice');

      case 'text':
        return NubifyText.tr('text');

      case 'poll':
        return NubifyText.tr('poll');

      default:
        return 'story';
    }
  }

  //===================================================
  // MEDIA PICKER
  //===================================================

  Future<void> _showMediaPicker() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Wrap(
            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: Text(context.tr('Photo from gallery')),
                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _pickImage(ImageSource.gallery);
                },
              ),

              ListTile(
                leading: const Icon(Icons.video_library_outlined),
                title: Text(context.tr('Video from gallery')),
                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _pickVideo(ImageSource.gallery);
                },
              ),

              ListTile(
                leading: const Icon(Icons.camera_alt_outlined),
                title: Text(context.tr('Take photo')),
                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _pickImage(ImageSource.camera);
                },
              ),

              ListTile(
                leading: const Icon(Icons.videocam_outlined),
                title: Text(context.tr('Record video')),
                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _pickVideo(ImageSource.camera);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  //===================================================
  // PICK IMAGE
  //===================================================

  Future<void> _pickImage(ImageSource source) async {
    final XFile? file = await _imagePicker.pickImage(
      source: source,
      imageQuality: 92,
    );

    if (file == null || !mounted) {
      return;
    }

    setState(() {
      _mode = 'media';

      _mediaFile = file;

      _mediaIsVideo = false;
    });
  }

  //===================================================
  // PICK VIDEO
  //
  // STORY VIDEO = MAXIMUM 3 MIN.
  // LONGER GALLERY VIDEOS ARE REFUSED WITH A MESSAGE.
  //===================================================

  static const int _maxVideoSeconds = 180;

  Future<void> _pickVideo(ImageSource source) async {
    final XFile? file = await _imagePicker.pickVideo(
      source: source,
      maxDuration: const Duration(seconds: _maxVideoSeconds),
    );

    if (file == null) {
      return;
    }

    int durationSeconds = 15;

    try {
      final VideoPlayerController controller = VideoPlayerController.file(
        File(file.path),
      );

      await controller.initialize();

      durationSeconds = controller.value.duration.inSeconds;

      await controller.dispose();
    } catch (_) {}

    if (!mounted) {
      return;
    }

    // One second of slack for rounding.
    if (durationSeconds > _maxVideoSeconds + 1) {
      _showMessage(
        context.tr('Story videos can be up to 3 minutes. Please choose a shorter video.'),
      );
      return;
    }

    durationSeconds = durationSeconds.clamp(3, _maxVideoSeconds).toInt();

    setState(() {
      _mode = 'media';

      _mediaFile = file;

      _mediaIsVideo = true;

      _mediaVideoDurationSeconds = durationSeconds;
    });
  }

  //===================================================
  // DELETE SELECTED MEDIA
  //
  // AFTER DELETE, OTHER STORY MODES ARE UNLOCKED.
  //===================================================

  Future<void> _deleteSelectedMedia() async {
    if (_isVoicePlaying || _isVoicePaused) {
      await _audioPlayer.stop();
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _mediaFile = null;

      _mediaIsVideo = false;

      _mediaVideoDurationSeconds = 15;
    });
  }

  //===================================================
  // PICK LAYOUT PHOTOS
  //===================================================

  Future<void> _pickLayoutImages() async {
    final List<XFile> files = await _imagePicker.pickMultiImage(
      imageQuality: 92,
    );

    if (files.isEmpty || !mounted) {
      return;
    }

    final List<XFile> limited = files.take(4).toList();

    setState(() {
      _mode = 'layout';

      _layoutFiles = limited;
    });
  }

  //===================================================
  // DELETE LAYOUT
  //
  // ONLY PHOTOS ARE REMOVED.
  // LAYOUT COUNT + STYLE ARE KEPT.
  //===================================================

  void _deleteLayout() {
    setState(() {
      //===================================================
      // REMOVE ONLY THE SELECTED PHOTOS.
      //
      // KEEP THE USER'S CHOSEN:
      // - 2 / 3 / 4 PANEL COUNT
      // - LAYOUT STYLE
      //
      // SO WHEN THEY PICK REPLACEMENT PHOTOS, THE SAME
      // LAYOUT DESIGN IS STILL SELECTED.
      //===================================================

      _layoutFiles = <XFile>[];
    });
  }

  //===================================================
  // LAYOUT FILE FOR SLOT
  //
  // 1 PHOTO IN 4 = 1 1 1 1
  // 2 PHOTOS IN 4 = 1 2 1 2
  // 3 PHOTOS IN 4 = 1 2 3 1
  //===================================================

  XFile _layoutFileForSlot(int index) {
    return _layoutFiles[index % _layoutFiles.length];
  }

  //===================================================
  // LAYOUT SETTINGS
  //===================================================

  Future<void> _showLayoutSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _Studio.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder:
              (
                BuildContext context,
                void Function(void Function()) setSheetState,
              ) {
                void updateLayout({int? count, String? style}) {
                  setState(() {
                    if (count != null) {
                      _layoutCount = count;

                      _layoutStyle = _defaultLayoutStyle(count);
                    }

                    if (style != null) {
                      _layoutStyle = style;
                    }
                  });

                  setSheetState(() {});
                }

                final List<Map<String, String>> styles = _layoutStylesForCount(
                  _layoutCount,
                );

                return SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 18, 18, 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Center(
                          child: Container(
                            width: 45,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white30,
                              borderRadius: BorderRadius.circular(20),
                            ),
                          ),
                        ),

                        const SizedBox(height: 18),

                        Text(context.tr('Layout'),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 6),

                        Text(context.tr('Choose 2, 3 or 4 panels. One photo can fill every panel.'),
                          style: TextStyle(color: Colors.white60),
                        ),

                        const SizedBox(height: 20),

                        Row(
                          children: <Widget>[
                            for (final int count in <int>[2, 3, 4])
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: _layoutCount == count
                                          ? const Color(0xFF29B6F6)
                                          : Colors.white10,
                                    ),
                                    onPressed: () {
                                      updateLayout(count: count);
                                    },
                                    child: Text('$count'),
                                  ),
                                ),
                              ),
                          ],
                        ),

                        const SizedBox(height: 20),

                        Text(context.tr('Style'),
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 10),

                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: styles.map((Map<String, String> item) {
                            final String id = item['id']!;

                            final bool selected = _layoutStyle == id;

                            return ChoiceChip(
                              selected: selected,
                              selectedColor: const Color(0xFF29B6F6),
                              backgroundColor: Colors.white10,
                              label: Text(
                                context.tr(item['label']!),
                                style: TextStyle(
                                  color: selected ? Colors.black : Colors.white,
                                ),
                              ),
                              onSelected: (_) {
                                updateLayout(style: id);
                              },
                            );
                          }).toList(),
                        ),

                        const SizedBox(height: 22),

                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: () {
                              Navigator.pop(sheetContext);
                            },
                            child: Text(context.tr('Done')),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
        );
      },
    );
  }

  //===================================================
  // DEFAULT LAYOUT STYLE
  //===================================================

  String _defaultLayoutStyle(int count) {
    switch (count) {
      case 3:
        return 'big_top';

      case 4:
        return 'grid';

      default:
        return 'vertical';
    }
  }

  //===================================================
  // LAYOUT STYLES
  //===================================================

  List<Map<String, String>> _layoutStylesForCount(int count) {
    if (count == 2) {
      return const <Map<String, String>>[
        <String, String>{'id': 'vertical', 'label': 'Left / Right'},
        <String, String>{'id': 'horizontal', 'label': 'Top / Bottom'},
      ];
    }

    if (count == 3) {
      return const <Map<String, String>>[
        <String, String>{'id': 'big_top', 'label': 'Big Top'},
        <String, String>{'id': 'big_left', 'label': 'Big Left'},
        <String, String>{'id': 'three_vertical', 'label': '3 Vertical'},
        <String, String>{'id': 'three_horizontal', 'label': '3 Horizontal'},
      ];
    }

    return const <Map<String, String>>[
      <String, String>{'id': 'grid', 'label': '2 × 2'},
      <String, String>{'id': 'four_vertical', 'label': '4 Vertical'},
      <String, String>{'id': 'four_horizontal', 'label': '4 Horizontal'},
      <String, String>{'id': 'big_left_three', 'label': 'Big Left + 3'},
    ];
  }

  //===================================================
  // START VOICE RECORDING
  //===================================================

  Future<void> _startRecording() async {
    if (_isRecording) {
      return;
    }

    try {
      await _audioPlayer.stop();

      await _deleteOldVoiceFileOnly();

      final bool allowed = await _audioRecorder.hasPermission();

      if (!allowed) {
        _showMessage(NubifyText.tr('Microphone permission is required.'));

        return;
      }

      final Directory directory = await getTemporaryDirectory();

      final String path =
          '${directory.path}/nubify_story_'
          '${DateTime.now().millisecondsSinceEpoch}.m4a';

      await _audioRecorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,

          bitRate: 128000,

          sampleRate: 44100,

          numChannels: 1,

          // Louder, cleaner voice: the phone boosts quiet
          // speech and removes background noise.
          autoGain: true,

          noiseSuppress: true,

          //===================================================
          // ANDROID AUDIO
          //===================================================
          androidConfig: AndroidRecordConfig(
            manageBluetooth: false,
            audioSource: AndroidAudioSource.mic,
          ),
        ),

        path: path,
      );

      _voiceTimer?.cancel();

      _waveformTimer?.cancel();

      if (!mounted) {
        return;
      }

      setState(() {
        _mode = 'voice';

        _voicePath = null;

        _voiceSeconds = 0;

        _voicePosition = Duration.zero;

        _voiceDuration = Duration.zero;

        _isRecording = true;

        _isVoicePlaying = false;

        _isVoicePaused = false;

        _voiceCompleted = false;

        for (int index = 0; index < _waveformHeights.length; index++) {
          _waveformHeights[index] = 10;
        }
      });

      //===================================================
      // RECORDING TIMER
      //
      // AUTO-STOPS AT 5:00
      //===================================================

      _voiceTimer = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
        if (!mounted || !_isRecording) {
          return;
        }

        setState(() {
          _voiceSeconds++;
        });

        if (_voiceSeconds >= _maxVoiceSeconds) {
          _stopRecording();
        }
      });

      //===================================================
      // LIVE WAVEFORM
      //===================================================

      _waveformTimer = _audioRecorder
          .onAmplitudeChanged(const Duration(milliseconds: 80))
          .listen((Amplitude amplitude) {
            if (!mounted || !_isRecording) {
              return;
            }

            // Most phone microphones report roughly -55 dB for silence and move
            // toward 0 dB as the voice becomes louder. Using the stronger of the
            // current/peak readings makes the animation responsive without fake
            // random movement.
            final double decibels = amplitude.current > amplitude.max
                ? amplitude.current
                : amplitude.max;
            final double normalized = ((decibels + 55) / 55)
                .clamp(0.06, 1.0)
                .toDouble();
            final double nextHeight = 8 + normalized * 50;

            setState(() {
              _waveformHeights.removeAt(0);
              _waveformHeights.add(nextHeight);
            });
          });
    } catch (error) {
      _voiceTimer?.cancel();

      _waveformTimer?.cancel();

      if (mounted) {
        setState(() {
          _isRecording = false;
        });
      }

      _showMessage(context.tr('Unable to start voice recording: {error}', {'error': error}));
    }
  }

  //===================================================
  // STOP RECORDING
  //===================================================

  Future<void> _stopRecording() async {
    if (!_isRecording) {
      return;
    }

    try {
      final String? path = await _audioRecorder.stop();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      _voiceTimer?.cancel();

      _waveformTimer?.cancel();

      if (!mounted) {
        return;
      }

      if (path == null || path.trim().isEmpty) {
        setState(() {
          _isRecording = false;

          _voicePath = null;
        });

        _showMessage(context.tr('No audio recording was created.'));

        return;
      }

      final File file = File(path);

      if (!await file.exists() || await file.length() <= 0) {
        setState(() {
          _isRecording = false;

          _voicePath = null;
        });

        _showMessage(NubifyText.tr('The recorded audio is empty.'));

        return;
      }
      final int safeSeconds = _voiceSeconds < 1 ? 1 : _voiceSeconds;

      //===================================================
      // RETURN AUDIO TO SPEAKER / MEDIA MODE
      //===================================================

      await _configureVoicePlayback();

      setState(() {
        _isRecording = false;

        _isVoicePlaying = false;

        _isVoicePaused = false;

        _voiceCompleted = false;

        _voicePath = path;

        _voiceSeconds = safeSeconds;

        _voicePosition = Duration.zero;

        _voiceDuration = Duration(seconds: safeSeconds);
      });
    } catch (error) {
      _voiceTimer?.cancel();

      _waveformTimer?.cancel();

      if (mounted) {
        setState(() {
          _isRecording = false;
        });
      }

      _showMessage(NubifyText.tr('Unable to stop voice recording: {error}', {'error': error}));
    }
  }

  //===================================================
  // PLAY / PAUSE VOICE REVIEW
  //===================================================

  Future<void> _toggleVoicePreview() async {
    final String? path = _voicePath;

    if (path == null || path.trim().isEmpty) {
      return;
    }

    final File file = File(path);

    if (!await file.exists()) {
      _showMessage(NubifyText.tr('The recorded audio file is no longer available.'));

      return;
    }

    try {
      //===================================================
      // PLAYING -> PAUSE
      //===================================================

      if (_isVoicePlaying) {
        await _audioPlayer.pause();

        if (!mounted) {
          return;
        }

        setState(() {
          _isVoicePlaying = false;

          _isVoicePaused = true;
        });

        return;
      }

      //===================================================
      // PAUSED -> RESUME
      //===================================================

      if (_isVoicePaused && !_voiceCompleted) {
        await _audioPlayer.resume();

        if (!mounted) {
          return;
        }

        setState(() {
          _isVoicePlaying = true;

          _isVoicePaused = false;
        });

        return;
      }

      //===================================================
      // NEW PLAY / REPLAY
      //===================================================

      Duration startPosition = _voicePosition;

      if (_voiceCompleted ||
          (_voiceDuration > Duration.zero &&
              _voicePosition >= _voiceDuration)) {
        startPosition = Duration.zero;
      }

      //===================================================
      // MAKE SURE VOICE COMES FROM SPEAKER
      //===================================================

      await _configureVoicePlayback();

      await _audioPlayer.stop();

      await _audioPlayer.setVolume(1.0);

      await _audioPlayer.play(DeviceFileSource(path));

      if (startPosition > Duration.zero) {
        await _audioPlayer.seek(startPosition);
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _voicePosition = startPosition;

        _isVoicePlaying = true;

        _isVoicePaused = false;

        _voiceCompleted = false;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isVoicePlaying = false;

        _isVoicePaused = false;
      });

      _showMessage(context.tr('Unable to play recording: {error}', {'error': error}));
    }
  }

  //===================================================
  // SEEK VOICE
  //===================================================

  Future<void> _seekVoice(double value) async {
    final Duration duration = _effectiveVoiceDuration;

    if (duration <= Duration.zero) {
      return;
    }

    final Duration newPosition = Duration(
      milliseconds: (duration.inMilliseconds * value).round(),
    );

    setState(() {
      _voicePosition = newPosition;

      _voiceCompleted = false;
    });

    try {
      if (_isVoicePlaying || _isVoicePaused) {
        await _audioPlayer.seek(newPosition);
      }
    } catch (_) {}
  }

  //===================================================
  // EFFECTIVE VOICE DURATION
  //===================================================

  Duration get _effectiveVoiceDuration {
    if (_voiceDuration > Duration.zero) {
      return _voiceDuration;
    }

    return Duration(seconds: _voiceSeconds);
  }

  //===================================================
  // VOICE SLIDER
  //===================================================

  double get _voiceSliderValue {
    final Duration duration = _effectiveVoiceDuration;

    if (duration.inMilliseconds <= 0) {
      return 0;
    }

    return (_voicePosition.inMilliseconds / duration.inMilliseconds)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  //===================================================
  // DELETE VOICE
  //===================================================

  Future<void> _deleteVoiceRecording() async {
    _voiceTimer?.cancel();

    _waveformTimer?.cancel();

    try {
      if (_isRecording) {
        await _audioRecorder.stop();
      }
    } catch (_) {}

    try {
      await _audioPlayer.stop();
    } catch (_) {}

    await _deleteOldVoiceFileOnly();

    if (!mounted) {
      return;
    }

    setState(() {
      _voicePath = null;

      _voiceSeconds = 0;

      _voicePosition = Duration.zero;

      _voiceDuration = Duration.zero;

      _isRecording = false;

      _isVoicePlaying = false;

      _isVoicePaused = false;

      _voiceCompleted = false;

      for (int index = 0; index < _waveformHeights.length; index++) {
        _waveformHeights[index] = 10;
      }
    });
  }

  //===================================================
  // DELETE TEMP VOICE FILE
  //===================================================

  Future<void> _deleteOldVoiceFileOnly() async {
    final String? path = _voicePath;

    if (path == null || path.trim().isEmpty) {
      return;
    }

    try {
      final File file = File(path);

      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  //===================================================
  // TAG PEOPLE
  //===================================================

  Future<void> _pickTaggedPeople() async {
    final List<StoryPerson>? result = await Navigator.push<List<StoryPerson>>(
      context,
      MaterialPageRoute<List<StoryPerson>>(
        builder: (_) => StoryPeoplePickerScreen(
          title: context.tr('Tag People'),
          initialSelected: _taggedPeople,
          maxSelection: 20,
        ),
      ),
    );

    if (result == null || !mounted) {
      return;
    }

    setState(() {
      _taggedPeople = result;
    });
  }

  //===================================================
  // ADD POLL OPTION
  //===================================================

  void _addPollOption() {
    if (_pollOptionControllers.length >= 4) {
      _showMessage(context.tr('A story poll can have up to 4 options.'));

      return;
    }

    setState(() {
      _pollOptionControllers.add(TextEditingController());
    });
  }

  //===================================================
  // REMOVE POLL OPTION
  //===================================================

  void _removePollOption(int index) {
    if (_pollOptionControllers.length <= 2) {
      return;
    }

    final TextEditingController controller = _pollOptionControllers.removeAt(
      index,
    );

    setState(() {});

    // Dispose only after this frame has removed its text
    // field; disposing first breaks the field's clean-up.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      controller.dispose();
    });
  }

  //===================================================
  // CLEAR TEXT STORY
  //===================================================

  void _clearTextStory() {
    _storyTextController.clear();

    setState(() {});
  }

  //===================================================
  // CLEAR POLL STORY
  //===================================================

  void _clearPollStory() {
    _pollQuestionController.clear();

    for (final TextEditingController controller in _pollOptionControllers) {
      controller.clear();
    }

    setState(() {});
  }

  //===================================================
  // LOAD RECENT STICKERS
  //===================================================

  Future<void> _loadRecentStickers() async {
    final List<String> recent = await _storyStickerService.getRecentStickers();

    if (!mounted) {
      return;
    }

    setState(() {
      _recentStickers = recent;
    });
  }

  //===================================================
  // SELECT + REMEMBER STICKER
  //===================================================

  Future<void> _selectSticker(String sticker) async {
    final String cleanSticker = sticker.trim();

    if (cleanSticker.isEmpty) {
      return;
    }

    if (mounted) {
      setState(() {
        _sticker = cleanSticker;
      });
    }

    try {
      final List<String> recent = await _storyStickerService.rememberSticker(
        cleanSticker,
      );

      if (!mounted) {
        return;
      }

      setState(() {
        _recentStickers = recent;
      });
    } catch (_) {}
  }

  //===================================================
  // STICKERS
  //
  // TAB 1 = MANUALLY ARRANGED STANDARD EMOJIS
  // TAB 2 = RECENTLY SELECTED STICKERS
  //===================================================

  Future<void> _showStickers() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _Studio.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext sheetContext) {
        return DefaultTabController(
          length: 2,
          child: SafeArea(
            child: SizedBox(
              height: MediaQuery.of(sheetContext).size.height * 0.78,
              child: Column(
                children: <Widget>[
                  const SizedBox(height: 10),

                  Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),

                  Padding(
                    padding: EdgeInsets.fromLTRB(18, 14, 18, 8),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.emoji_emotions_outlined,
                          color: Color(0xFF29B6F6),
                        ),
                        SizedBox(width: 8),
                        Text(context.tr('Story Stickers'),
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  TabBar(
                    indicatorColor: Color(0xFF29B6F6),
                    labelColor: Color(0xFF29B6F6),
                    unselectedLabelColor: Colors.white60,
                    tabs: <Tab>[
                      Tab(text: context.tr('Stickers')),
                      Tab(text: context.tr('Recent')),
                    ],
                  ),

                  Expanded(
                    child: TabBarView(
                      children: <Widget>[
                        //===================================================
                        // MANUALLY ARRANGED EMOJI CATEGORIES
                        //===================================================

                        DefaultTabController(
                          length: _storyEmojiGroups.length,
                          child: Column(
                            children: <Widget>[
                              Container(
                                height: 49,
                                color: _Studio.night,
                                child: TabBar(
                                  isScrollable: true,
                                  tabAlignment: TabAlignment.start,
                                  indicatorColor: const Color(0xFF29B6F6),
                                  labelColor: const Color(0xFF29B6F6),
                                  unselectedLabelColor: Colors.white60,
                                  labelPadding: const EdgeInsets.symmetric(
                                    horizontal: 13,
                                  ),
                                  tabs: _storyEmojiGroups.keys
                                      .map((String group) => Tab(text: context.tr(group)))
                                      .toList(),
                                ),
                              ),

                              Expanded(
                                child: TabBarView(
                                  children: _storyEmojiGroups.entries.map((
                                    MapEntry<String, List<String>> entry,
                                  ) {
                                    final List<String> emojis = entry.value;

                                    return GridView.builder(
                                      padding: const EdgeInsets.fromLTRB(
                                        12,
                                        14,
                                        12,
                                        18,
                                      ),
                                      gridDelegate:
                                          const SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: 7,
                                            mainAxisSpacing: 4,
                                            crossAxisSpacing: 4,
                                          ),
                                      itemCount: emojis.length,
                                      itemBuilder:
                                          (BuildContext context, int index) {
                                            final String emoji = emojis[index];

                                            return InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              onTap: () async {
                                                await _selectSticker(emoji);

                                                if (sheetContext.mounted) {
                                                  Navigator.pop(sheetContext);
                                                }
                                              },
                                              child: Center(
                                                child: Text(
                                                  emoji,
                                                  style: const TextStyle(
                                                    fontSize: 31,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                    );
                                  }).toList(),
                                ),
                              ),
                            ],
                          ),
                        ),

                        //===================================================
                        // RECENT STICKERS
                        //===================================================
                        _recentStickers.isEmpty
                            ? Center(
                                child: Text(context.tr('No recent stickers yet.\nChoose one from Stickers.'),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 14,
                                  ),
                                ),
                              )
                            : Column(
                                children: <Widget>[
                                  Align(
                                    alignment: Alignment.centerRight,
                                    child: TextButton(
                                      onPressed: () async {
                                        await _storyStickerService
                                            .clearRecentStickers();

                                        if (!mounted) {
                                          return;
                                        }

                                        setState(() {
                                          _recentStickers = <String>[];
                                        });
                                      },
                                      child: Text(context.tr('Clear recent')),
                                    ),
                                  ),

                                  Expanded(
                                    child: GridView.builder(
                                      padding: const EdgeInsets.all(14),
                                      gridDelegate:
                                          const SliverGridDelegateWithFixedCrossAxisCount(
                                            crossAxisCount: 7,
                                            mainAxisSpacing: 6,
                                            crossAxisSpacing: 6,
                                          ),
                                      itemCount: _recentStickers.length,
                                      itemBuilder:
                                          (BuildContext context, int index) {
                                            final String sticker =
                                                _recentStickers[index];

                                            return InkWell(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                              onTap: () async {
                                                await _selectSticker(sticker);

                                                if (sheetContext.mounted) {
                                                  Navigator.pop(sheetContext);
                                                }
                                              },
                                              child: Center(
                                                child: Text(
                                                  sticker,
                                                  style: const TextStyle(
                                                    fontSize: 31,
                                                  ),
                                                ),
                                              ),
                                            );
                                          },
                                    ),
                                  ),
                                ],
                              ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  //===================================================
  // TEXT OVERLAY EDITOR
  //===================================================

  Future<void> _openOverlayTextEditor() async {
    final TextEditingController controller = TextEditingController(
      text: _storyTextController.text,
    );
    double size = _textSize;

    final Map<String, dynamic>?
    result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _Studio.sheet,
      showDragHandle: true,
      // The sheet owns the text box's controller: it is
      // disposed only once the sheet has fully closed.
      builder: (BuildContext sheetContext) => DisposeWhenClosed(
        disposables: <ChangeNotifier>[controller],
        child: StatefulBuilder(
          builder:
              (
                BuildContext context,
                void Function(void Function()) setSheetState,
              ) {
                return SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      18,
                      4,
                      18,
                      MediaQuery.viewInsetsOf(context).bottom + 18,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(Icons.title_rounded, color: Color(0xFF29B6F6)),
                            SizedBox(width: 10),
                            Text(context.tr('Add text to your story'),
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(context.tr('After adding it, drag with one finger and pinch with two fingers to resize.'),
                          style: TextStyle(color: Colors.white60, height: 1.35),
                        ),
                        const SizedBox(height: 16),
                        TextField(
                          controller: controller,
                          autofocus: true,
                          maxLength: 220,
                          minLines: 2,
                          maxLines: 5,
                          style: TextStyle(
                            color: Color(_textColor),
                            fontSize: size.clamp(20.0, 38.0),
                            fontWeight: FontWeight.w700,
                          ),
                          decoration: InputDecoration(
                            hintText: context.tr('Write something...'),
                            hintStyle: const TextStyle(color: Colors.white38),
                            filled: true,
                            fillColor: Colors.white.withValues(alpha: 0.06),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(18),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            const Icon(
                              Icons.text_increase_rounded,
                              color: Colors.white60,
                            ),
                            Expanded(
                              child: Slider(
                                min: 18,
                                max: 72,
                                divisions: 18,
                                value: size.clamp(18.0, 72.0),
                                activeColor: const Color(0xFF29B6F6),
                                inactiveColor: Colors.white24,
                                onChanged: (double value) {
                                  setSheetState(() {
                                    size = value;
                                  });
                                },
                              ),
                            ),
                            SizedBox(
                              width: 42,
                              child: Text(
                                size.round().toString(),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            if (_storyTextController.text.trim().isNotEmpty)
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(sheetContext, <String, dynamic>{
                                    'text': '',
                                    'size': size,
                                  });
                                },
                                child: Text(context.tr('Remove text'),
                                  style: TextStyle(color: Color(0xFFE88978)),
                                ),
                              ),
                            const Spacer(),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF29B6F6),
                                foregroundColor: const Color(0xFF071310),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 13,
                                ),
                              ),
                              onPressed: () {
                                Navigator.pop(sheetContext, <String, dynamic>{
                                  'text': controller.text.trim(),
                                  'size': size,
                                });
                              },
                              icon: const Icon(Icons.check_rounded),
                              // Puts the text on the canvas; the
                              // story is only posted with Share.
                              label: Text(context.tr('Done'),
                                style: TextStyle(fontWeight: FontWeight.w800),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
        ),
      ),
    );

    // No controller.dispose() here: the sheet is still
    // closing (see DisposeWhenClosed above).

    if (result == null || !mounted) {
      return;
    }

    setState(() {
      _storyTextController.text = (result['text'] ?? '').toString();
      _textSize = ((result['size'] as num?)?.toDouble() ?? _textSize)
          .clamp(18.0, 72.0)
          .toDouble();
      _textStartSize = _textSize;
    });
  }

  void _undoDrawingStroke() {
    if (_drawingStrokes.isEmpty) {
      return;
    }

    setState(() {
      _drawingStrokes = _drawingStrokes
          .take(_drawingStrokes.length - 1)
          .toList(growable: true);
    });
  }

  void _clearDrawing() {
    setState(() {
      _drawingStrokes = <StoryDrawingStroke>[];
    });
  }

  //===================================================
  // POST STORY
  //===================================================

  Future<void> _postStory() async {
    if (_isPosting) {
      return;
    }

    if (_isRecording) {
      await _stopRecording();
    }

    if (_mode == 'media' && _mediaFile == null) {
      _showMessage(NubifyText.tr('Choose a photo or video first.'));

      return;
    }

    if (_mode == 'layout' && _layoutFiles.isEmpty) {
      _showMessage(NubifyText.tr('Choose at least 1 photo for your layout.'));

      return;
    }

    if (_mode == 'text' && _storyTextController.text.trim().isEmpty) {
      _showMessage(NubifyText.tr('Write something for your story.'));

      return;
    }

    if (_mode == 'poll') {
      final String question = _pollQuestionController.text.trim();

      final List<String> options = _pollOptionControllers
          .map((TextEditingController controller) {
            return controller.text.trim();
          })
          .where((String text) {
            return text.isNotEmpty;
          })
          .toList();

      if (question.isEmpty || options.length < 2) {
        _showMessage(NubifyText.tr('Add a poll question and at least 2 options.'));

        return;
      }
    }

    if (_mode == 'voice' &&
        (_voicePath == null || _voicePath!.trim().isEmpty)) {
      _showMessage(NubifyText.tr('Record your voice first.'));

      return;
    }

    bool storyPublished = false;

    try {
      await _audioPlayer.stop();
    } catch (_) {}

    if (mounted) {
      setState(() {
        _isVoicePlaying = false;

        _isVoicePaused = false;

        _isPosting = true;
      });
    }

    try {
      final String storyId = _storyService.newStoryId();

      String mediaUrl = '';
      String thumbnailUrl = '';

      final List<String> mediaUrls = <String>[];

      String type = _mode;

      StoryPoll? poll;

      int durationSeconds = 8;

      //===================================================
      // MEDIA
      //===================================================

      if (_mode == 'media') {
        mediaUrl = await _storyService.uploadStoryMedia(
          storyId: storyId,
          file: _mediaFile!,
        );

        type = _mediaIsVideo ? 'video' : 'image';
        if (_mediaIsVideo) {
          thumbnailUrl = await _storyService.uploadStoryVideoThumbnail(
            storyId: storyId,
            videoFile: _mediaFile!,
          );
        }

        durationSeconds = _mediaIsVideo ? _mediaVideoDurationSeconds : 8;
      }

      //===================================================
      // LAYOUT
      //===================================================

      if (_mode == 'layout') {
        for (int index = 0; index < _layoutFiles.length; index++) {
          final String url = await _storyService.uploadStoryMedia(
            storyId: storyId,
            file: _layoutFiles[index],
            folder: 'layout_$index',
          );

          mediaUrls.add(url);
        }

        type = 'layout';

        durationSeconds = 10;
      }

      //===================================================
      // VOICE
      //===================================================

      if (_mode == 'voice') {
        mediaUrl = await _storyService.uploadVoiceStory(
          storyId: storyId,
          filePath: _voicePath!,
        );

        type = 'voice';

        durationSeconds = _effectiveVoiceDuration.inSeconds > 0
            ? _effectiveVoiceDuration.inSeconds
                  .clamp(3, _maxVoiceSeconds)
                  .toInt()
            : _voiceSeconds.clamp(3, _maxVoiceSeconds).toInt();
      }

      //===================================================
      // POLL
      //===================================================

      if (_mode == 'poll') {
        final List<StoryPollOption> options = _pollOptionControllers
            .map((TextEditingController controller) {
              return controller.text.trim();
            })
            .where((String text) {
              return text.isNotEmpty;
            })
            .map((String text) {
              return StoryPollOption(text: text, votes: 0);
            })
            .toList();

        poll = StoryPoll(
          question: _pollQuestionController.text.trim(),
          options: options,
          totalVotes: 0,
        );

        durationSeconds = 15;
      }

      //===================================================
      // STORY TEXT
      //
      // STICKER IS NOW SAVED SEPARATELY SO ITS
      // POSITION + SIZE CAN BE PRESERVED.
      //===================================================

      final String storyText = _storyTextController.text.trim();

      //===================================================
      // CREATE STORY
      //===================================================

      await _storyService.createStory(
        storyId: storyId,
        type: type,
        mediaUrl: mediaUrl,
        mediaUrls: mediaUrls,
        text: storyText,
        linkUrl: _storyLinkUrl,
        linkStyle: _storyLinkStyle,
        linkX: _storyLinkX,
        linkY: _storyLinkY,
        linkScale: _storyLinkScale,
        thumbnailUrl: thumbnailUrl,
        //=============================
        // STICKER
        //=============================

        sticker: _sticker,

        stickerX: _stickerX,

        stickerY: _stickerY,

        stickerSize: _stickerSize,
        caption: _captionController.text.trim(),
        backgroundColor: _backgroundColor,
        textColor: _textColor,
        textStyle: _textStyle,
        textAlign: _textAlign,
        textSize: _textSize,
        textX: _textX,
        textY: _textY,
        drawings: _drawingStrokes,
        durationSeconds: durationSeconds,
        layoutCount: _layoutCount,
        layoutStyle: _layoutStyle,
        taggedPeople: _taggedPeople,
        poll: poll,
      );

      if (!mounted) {
        return;
      }

      // Stop listening to the keyboard before the route is removed. More
      // importantly, do not call setState from finally after Navigator.pop:
      // the inherited widgets are already deactivating at that point and that
      // caused the red `_dependents.isEmpty` framework assertion for text
      // stories.
      storyPublished = true;
      FocusManager.instance.primaryFocus?.unfocus();
      _isPosting = false;
      Navigator.of(context).pop(true);
    } catch (error) {
      _showMessage(NubifyText.tr('Unable to post story: {error}', {'error': error}));
    } finally {
      if (!storyPublished && mounted) {
        setState(() {
          _isPosting = false;
        });
      }
    }
  }

  //===================================================
  // BUILD
  //===================================================

  //===================================================
  // SHARE BUTTON
  //===================================================

  Widget _buildShareButton() {
    final bool busy = _isPosting;

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 12, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: busy ? null : NubifyChatStyle.brand,
          color: busy ? Colors.white12 : null,
          borderRadius: BorderRadius.circular(22),
          boxShadow: busy
              ? null
              : <BoxShadow>[
                  BoxShadow(
                    color: NubifyChatStyle.royal.withValues(alpha: 0.45),
                    blurRadius: 16,
                    offset: const Offset(0, 5),
                  ),
                ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: busy ? null : _postStory,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (busy)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  else
                    const Icon(
                      Icons.send_rounded,
                      color: Colors.white,
                      size: 17,
                    ),
                  const SizedBox(width: 7),
                  Text(
                    busy ? context.tr('Sharing…') : context.tr('Share'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  //===================================================
  // BACKGROUND GLOW
  //===================================================

  Widget _glow(Alignment alignment, Color color, double size) {
    return Align(
      alignment: alignment,
      child: IgnorePointer(
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(
              colors: <Color>[
                color.withValues(alpha: 0.22),
                color.withValues(alpha: 0),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: _Studio.backdrop),
      child: Stack(
        children: <Widget>[
          _glow(const Alignment(-1.4, -1.1), NubifyChatStyle.sky, 360),
          _glow(const Alignment(1.5, 0.4), NubifyChatStyle.violet, 420),
          Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              backgroundColor: Colors.transparent,
              foregroundColor: Colors.white,
              surfaceTintColor: Colors.transparent,
              titleSpacing: 0,
              title: Row(
                children: <Widget>[
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      gradient: NubifyChatStyle.brand,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.auto_awesome_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(context.tr('Story Studio'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 20,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(context.tr('Create something worth watching'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white60,
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: <Widget>[_buildShareButton()],
            ),
            body: SafeArea(
              child: Column(
                children: <Widget>[
                  _buildModeBar(),

                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
                      child: Container(
                        // A thin gradient edge with a soft glow around the canvas.
                        padding: const EdgeInsets.all(1.5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: <Color>[
                              NubifyChatStyle.sky.withValues(alpha: 0.65),
                              Colors.white.withValues(alpha: 0.08),
                              NubifyChatStyle.violet.withValues(alpha: 0.65),
                            ],
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: NubifyChatStyle.royal.withValues(
                                alpha: 0.25,
                              ),
                              blurRadius: 28,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(26.5),
                          child: Container(
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: Color(_backgroundColor),
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: <Widget>[
                                _buildCanvasContent(),

                                if (_storyLinkUrl.trim().isNotEmpty)
                                  Positioned.fill(
                                    child: StoryLinkPreviewOverlay(
                                      url: _storyLinkUrl,
                                      style: _storyLinkStyle,
                                      x: _storyLinkX,
                                      y: _storyLinkY,
                                      scale: _storyLinkScale,
                                      editable: !_isDrawing,
                                      onChanged:
                                          (double x, double y, double scale) {
                                            setState(() {
                                              _storyLinkX = x;
                                              _storyLinkY = y;
                                              _storyLinkScale = scale;
                                            });
                                          },
                                    ),
                                  ),

                                if (_mode != 'text' &&
                                    _storyTextController.text.trim().isNotEmpty)
                                  _buildEditableTextOverlay(),
                                //=============================
                                // DRAGGABLE + RESIZABLE STICKER
                                //
                                // ONE FINGER = MOVE
                                // TWO FINGERS = RESIZE
                                //=============================

                                if (_sticker.isNotEmpty)
                                  Positioned.fill(
                                    child: LayoutBuilder(
                                      builder:
                                          (
                                            BuildContext context,
                                            BoxConstraints constraints,
                                          ) {
                                            return Stack(
                                              clipBehavior: Clip.none,
                                              children: <Widget>[
                                                Positioned(
                                                  left:
                                                      (_stickerX *
                                                              constraints
                                                                  .maxWidth)
                                                          .clamp(
                                                            0.0,
                                                            constraints
                                                                .maxWidth,
                                                          )
                                                          .toDouble(),

                                                  top:
                                                      (_stickerY *
                                                              constraints
                                                                  .maxHeight)
                                                          .clamp(
                                                            0.0,
                                                            constraints
                                                                .maxHeight,
                                                          )
                                                          .toDouble(),

                                                  child: Transform.translate(
                                                    offset: Offset(
                                                      -_stickerSize * 0.55,
                                                      -_stickerSize * 0.55,
                                                    ),

                                                    child: GestureDetector(
                                                      behavior: HitTestBehavior
                                                          .translucent,

                                                      //=============================
                                                      // START MOVE / RESIZE
                                                      //=============================
                                                      onScaleStart:
                                                          (
                                                            ScaleStartDetails
                                                            details,
                                                          ) {
                                                            _stickerStartSize =
                                                                _stickerSize;
                                                          },

                                                      //=============================
                                                      // MOVE + RESIZE
                                                      //=============================
                                                      onScaleUpdate:
                                                          (
                                                            ScaleUpdateDetails
                                                            details,
                                                          ) {
                                                            if (!mounted) {
                                                              return;
                                                            }

                                                            setState(() {
                                                              if (constraints
                                                                      .maxWidth >
                                                                  0) {
                                                                _stickerX =
                                                                    (_stickerX +
                                                                            details.focalPointDelta.dx /
                                                                                constraints.maxWidth)
                                                                        .clamp(
                                                                          0.04,
                                                                          0.96,
                                                                        )
                                                                        .toDouble();
                                                              }

                                                              if (constraints
                                                                      .maxHeight >
                                                                  0) {
                                                                _stickerY =
                                                                    (_stickerY +
                                                                            details.focalPointDelta.dy /
                                                                                constraints.maxHeight)
                                                                        .clamp(
                                                                          0.04,
                                                                          0.96,
                                                                        )
                                                                        .toDouble();
                                                              }

                                                              _stickerSize =
                                                                  (_stickerStartSize *
                                                                          details
                                                                              .scale)
                                                                      .clamp(
                                                                        28.0,
                                                                        120.0,
                                                                      )
                                                                      .toDouble();
                                                            });
                                                          },

                                                      //=============================
                                                      // FINISH MOVE / RESIZE
                                                      //=============================
                                                      onScaleEnd:
                                                          (
                                                            ScaleEndDetails
                                                            details,
                                                          ) {
                                                            _stickerStartSize =
                                                                _stickerSize;
                                                          },

                                                      child: Padding(
                                                        padding:
                                                            const EdgeInsets.all(
                                                              12,
                                                            ),

                                                        child: Text(
                                                          _sticker,

                                                          style: TextStyle(
                                                            fontSize:
                                                                _stickerSize,

                                                            height: 1,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            );
                                          },
                                    ),
                                  ),
                                if (_taggedPeople.isNotEmpty)
                                  Positioned.fill(
                                    child: DraggableStoryTags(
                                      people: _taggedPeople,

                                      editable: true,

                                      onChanged: (List<StoryPerson> people) {
                                        setState(() {
                                          _taggedPeople = people;
                                        });
                                      },
                                    ),
                                  ),

                                Positioned.fill(
                                  child: StoryDrawingCanvas(
                                    strokes: _drawingStrokes,
                                    editing: _isDrawing,
                                    color: _drawingColor,
                                    strokeWidth: _drawingWidth,
                                    onChanged:
                                        (List<StoryDrawingStroke> strokes) {
                                          setState(() {
                                            _drawingStrokes = strokes;
                                          });
                                        },
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: _isDrawing
                        ? _buildDrawingControls()
                        : _buildEditingControls(),
                  ),
                  if (!_isDrawing)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                      child: TextField(
                        controller: _captionController,
                        maxLength: 160,
                        maxLines: 1,
                        style: const TextStyle(color: Colors.white),
                        cursorColor: _Studio.sky,
                        decoration: InputDecoration(
                          counterText: '',
                          hintText: context.tr('Add a caption for your viewers...'),
                          hintStyle: const TextStyle(color: Colors.white54),
                          filled: true,
                          fillColor: _Studio.glass,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 14,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: const BorderSide(
                              color: _Studio.glassEdge,
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: const BorderSide(
                              color: _Studio.glassEdge,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(24),
                            borderSide: BorderSide(
                              color: _Studio.sky.withValues(alpha: 0.7),
                              width: 1.3,
                            ),
                          ),
                          prefixIcon: Padding(
                            padding: const EdgeInsets.all(7),
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: const BoxDecoration(
                                gradient: NubifyChatStyle.brand,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.short_text_rounded,
                                color: Colors.white,
                                size: 19,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // MODE BAR
  //===================================================

  Widget _buildModeBar() {
    final List<Map<String, dynamic>> modes = <Map<String, dynamic>>[
      <String, dynamic>{
        'id': 'media',
        'label': 'Media',
        'icon': Icons.photo_camera_back_outlined,
      },
      <String, dynamic>{
        'id': 'layout',
        'label': 'Layout',
        'icon': Icons.grid_view_rounded,
      },
      <String, dynamic>{
        'id': 'text',
        'label': 'Text',
        'icon': Icons.text_fields_rounded,
      },
      <String, dynamic>{
        'id': 'poll',
        'label': 'Poll',
        'icon': Icons.poll_outlined,
      },
      <String, dynamic>{
        'id': 'voice',
        'label': 'Voice',
        'icon': Icons.mic_none_rounded,
      },
    ];

    return SizedBox(
      height: 54,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        itemCount: modes.length,
        itemBuilder: (BuildContext context, int index) {
          final String id = modes[index]['id'] as String;

          final bool selected = id == _mode;

          final bool locked = _modeHasContent(_mode) && id != _mode;

          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Opacity(
              opacity: locked ? 0.35 : 1,
              child: Semantics(
                button: true,
                selected: selected,
                child: GestureDetector(
                  onTap: locked
                      ? () {
                          _showMessage(
                            context.tr('Delete the current {mode} first before choosing {id}.', {'mode': _modeLabel(_mode), 'id': _modeLabel(id)}),
                          );
                        }
                      : () {
                          _selectMode(id);
                        },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(horizontal: 15),
                    decoration: BoxDecoration(
                      gradient: selected ? NubifyChatStyle.brand : null,
                      color: selected ? null : _Studio.glass,
                      borderRadius: BorderRadius.circular(21),
                      border: Border.all(
                        color: selected
                            ? Colors.transparent
                            : _Studio.glassEdge,
                      ),
                      boxShadow: selected
                          ? <BoxShadow>[
                              BoxShadow(
                                color: NubifyChatStyle.royal.withValues(
                                  alpha: 0.40,
                                ),
                                blurRadius: 14,
                                offset: const Offset(0, 4),
                              ),
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          modes[index]['icon'] as IconData,
                          color: selected ? Colors.white : Colors.white70,
                          size: 18,
                        ),
                        const SizedBox(width: 7),
                        Text(
                          context.tr(modes[index]['label'] as String),
                          style: TextStyle(
                            color: selected ? Colors.white : Colors.white70,
                            fontSize: 13,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  //===================================================
  // CANVAS ROUTER
  //===================================================

  Widget _buildCanvasContent() {
    switch (_mode) {
      case 'media':
        return _buildMediaCanvas();

      case 'layout':
        return _buildLayoutCanvas();

      case 'poll':
        return _buildPollCanvas();

      case 'voice':
        return _buildVoiceCanvas();

      case 'text':
      default:
        return _buildTextCanvas();
    }
  }

  //===================================================
  // MEDIA CANVAS
  //===================================================

  Widget _buildMediaCanvas() {
    final XFile? file = _mediaFile;

    if (file == null) {
      return _emptyCanvasButton(
        icon: Icons.add_photo_alternate_outlined,
        label: context.tr('Choose a photo or video'),
        onTap: _showMediaPicker,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (_mediaIsVideo)
          _LocalVideoPreview(filePath: file.path)
        else
          Image.file(File(file.path), fit: BoxFit.cover),

        Positioned(
          top: 12,
          left: 12,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _smallGlassButton(
                icon: Icons.swap_horiz,
                label: context.tr('Replace'),
                onTap: _showMediaPicker,
              ),

              const SizedBox(width: 7),

              _smallGlassButton(
                icon: Icons.delete_outline_rounded,
                label: context.tr('Delete'),
                onTap: _deleteSelectedMedia,
              ),
            ],
          ),
        ),
      ],
    );
  }

  //===================================================
  // LAYOUT CANVAS
  //===================================================

  Widget _buildLayoutCanvas() {
    if (_layoutFiles.isEmpty) {
      return _emptyCanvasButton(
        icon: Icons.grid_view_rounded,
        label: context.tr('Choose 1–4 photos'),
        onTap: _pickLayoutImages,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        _buildLayoutPreview(),

        Positioned(
          top: 12,
          left: 12,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _smallGlassButton(
                icon: Icons.photo_library_outlined,
                label: context.tr('Replace'),
                onTap: _pickLayoutImages,
              ),

              const SizedBox(width: 7),

              _smallGlassButton(
                icon: Icons.delete_outline_rounded,
                label: context.tr('Delete'),
                onTap: _deleteLayout,
              ),
            ],
          ),
        ),

        Positioned(
          top: 12,
          right: 12,
          child: _smallGlassButton(
            icon: Icons.dashboard_customize_outlined,
            label: '$_layoutCount panels',
            onTap: _showLayoutSettings,
          ),
        ),
      ],
    );
  }

  //===================================================
  // LAYOUT PREVIEW
  //===================================================

  Widget _buildLayoutPreview() {
    Widget slot(int index) {
      return Padding(
        padding: const EdgeInsets.all(1.5),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.file(
            File(_layoutFileForSlot(index).path),
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
          ),
        ),
      );
    }

    //===================================================
    // 2 PANELS
    //===================================================

    if (_layoutCount == 2) {
      if (_layoutStyle == 'horizontal') {
        return Column(
          children: <Widget>[
            Expanded(child: slot(0)),
            Expanded(child: slot(1)),
          ],
        );
      }

      return Row(
        children: <Widget>[
          Expanded(child: slot(0)),
          Expanded(child: slot(1)),
        ],
      );
    }

    //===================================================
    // 3 PANELS
    //===================================================

    if (_layoutCount == 3) {
      if (_layoutStyle == 'big_left') {
        return Row(
          children: <Widget>[
            Expanded(flex: 2, child: slot(0)),
            Expanded(
              child: Column(
                children: <Widget>[
                  Expanded(child: slot(1)),
                  Expanded(child: slot(2)),
                ],
              ),
            ),
          ],
        );
      }

      if (_layoutStyle == 'three_vertical') {
        return Row(
          children: <Widget>[
            for (int index = 0; index < 3; index++)
              Expanded(child: slot(index)),
          ],
        );
      }

      if (_layoutStyle == 'three_horizontal') {
        return Column(
          children: <Widget>[
            for (int index = 0; index < 3; index++)
              Expanded(child: slot(index)),
          ],
        );
      }

      return Column(
        children: <Widget>[
          Expanded(flex: 2, child: slot(0)),
          Expanded(
            child: Row(
              children: <Widget>[
                Expanded(child: slot(1)),
                Expanded(child: slot(2)),
              ],
            ),
          ),
        ],
      );
    }

    //===================================================
    // 4 PANELS
    //===================================================

    if (_layoutStyle == 'four_vertical') {
      return Row(
        children: <Widget>[
          for (int index = 0; index < 4; index++) Expanded(child: slot(index)),
        ],
      );
    }

    if (_layoutStyle == 'four_horizontal') {
      return Column(
        children: <Widget>[
          for (int index = 0; index < 4; index++) Expanded(child: slot(index)),
        ],
      );
    }

    if (_layoutStyle == 'big_left_three') {
      return Row(
        children: <Widget>[
          Expanded(flex: 2, child: slot(0)),
          Expanded(
            child: Column(
              children: <Widget>[
                Expanded(child: slot(1)),
                Expanded(child: slot(2)),
                Expanded(child: slot(3)),
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      children: <Widget>[
        Expanded(
          child: Row(
            children: <Widget>[
              Expanded(child: slot(0)),
              Expanded(child: slot(1)),
            ],
          ),
        ),
        Expanded(
          child: Row(
            children: <Widget>[
              Expanded(child: slot(2)),
              Expanded(child: slot(3)),
            ],
          ),
        ),
      ],
    );
  }

  //===================================================
  // TEXT CANVAS
  //===================================================

  Widget _buildTextCanvas() {
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: TextField(
              controller: _storyTextController,
              maxLength: 500,
              minLines: 1,
              maxLines: 8,
              textAlign: _selectedTextAlign,
              onChanged: (_) {
                setState(() {});
              },
              style: _buildTextStyle(),
              decoration: InputDecoration(
                hintText: context.tr('Type something...'),
                hintStyle: TextStyle(color: Colors.white54),
                border: InputBorder.none,
                counterText: '',
              ),
            ),
          ),
        ),

        if (_storyTextController.text.trim().isNotEmpty)
          Positioned(
            top: 12,
            right: 12,
            child: _smallGlassButton(
              icon: Icons.delete_outline_rounded,
              label: context.tr('Delete'),
              onTap: _clearTextStory,
            ),
          ),
      ],
    );
  }

  //===================================================
  // POLL CANVAS
  //===================================================

  Widget _buildPollCanvas() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 50, 24, 50),
      child: Column(
        children: <Widget>[
          Align(
            alignment: Alignment.centerRight,
            child: _smallGlassButton(
              icon: Icons.delete_outline_rounded,
              label: context.tr('Delete Poll'),
              onTap: _clearPollStory,
            ),
          ),

          const SizedBox(height: 8),

          TextField(
            controller: _pollQuestionController,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 22,
            ),
            decoration: InputDecoration(
              hintText: context.tr('Ask a question...'),
              hintStyle: TextStyle(color: Colors.white54),
            ),
          ),

          const SizedBox(height: 20),

          for (int index = 0; index < _pollOptionControllers.length; index++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _pollOptionControllers[index],
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        hintText: context.tr('Option {index}', {'index': index + 1}),
                        hintStyle: const TextStyle(color: Colors.white54),
                        filled: true,
                        fillColor: Colors.white10,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(15),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),

                  if (_pollOptionControllers.length > 2)
                    IconButton(
                      onPressed: () {
                        _removePollOption(index);
                      },
                      icon: const Icon(Icons.close, color: Colors.white70),
                    ),
                ],
              ),
            ),

          TextButton.icon(
            onPressed: _addPollOption,
            icon: const Icon(Icons.add),
            label: Text(context.tr('Add option')),
          ),
        ],
      ),
    );
  }

  //===================================================
  // VOICE CANVAS
  //===================================================

  Widget _buildVoiceCanvas() {
    //===================================================
    // NO RECORDING
    //===================================================

    if (_voicePath == null && !_isRecording) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            GestureDetector(
              onTap: _startRecording,
              child: Container(
                width: 128,
                height: 128,
                decoration: BoxDecoration(
                  color: const Color(0xFF29B6F6).withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0xFF29B6F6), width: 3),
                ),
                child: const Icon(
                  Icons.mic_rounded,
                  color: Colors.white,
                  size: 60,
                ),
              ),
            ),

            const SizedBox(height: 18),

            Text(context.tr('Tap to record'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 6),

            Text(
              context.tr('Maximum {maxVoiceSeconds}', {'maxVoiceSeconds': _formatDuration(Duration(seconds: _maxVoiceSeconds))}),
              style: const TextStyle(color: Colors.white54),
            ),
          ],
        ),
      );
    }

    //===================================================
    // RECORDING
    //===================================================

    if (_isRecording) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GestureDetector(
                onTap: _stopRecording,
                child: Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(
                    color: Colors.red.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.redAccent, width: 3),
                  ),
                  child: const Icon(
                    Icons.stop_rounded,
                    size: 57,
                    color: Colors.white,
                  ),
                ),
              ),

              const SizedBox(height: 18),

              Text(context.tr('Recording...'),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 15),

              _buildWaveform(recording: true),

              const SizedBox(height: 12),

              Text(
                _formatDuration(Duration(seconds: _voiceSeconds)),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),

              const SizedBox(height: 4),

              Text(
                context.tr('Maximum {maxVoiceSeconds}', {'maxVoiceSeconds': _formatDuration(Duration(seconds: _maxVoiceSeconds))}),
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),

              const SizedBox(height: 12),

              Text(context.tr('Tap the red button to stop'),
                style: TextStyle(color: Colors.white54),
              ),
            ],
          ),
        ),
      );
    }

    //===================================================
    // PLAY REVIEW
    //===================================================

    return _buildVoiceReview();
  }

  //===================================================
  // VOICE REVIEW
  //===================================================

  Widget _buildVoiceReview() {
    final Duration total = _effectiveVoiceDuration;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                color: const Color(0xFF29B6F6).withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.graphic_eq_rounded,
                size: 46,
                color: Color(0xFF29B6F6),
              ),
            ),

            const SizedBox(height: 12),

            Text(context.tr('Play Review'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),

            const SizedBox(height: 14),

            _buildWaveform(recording: false),

            const SizedBox(height: 16),

            Container(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.28),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: <Widget>[
                  //===================================================
                  // PLAY / PAUSE
                  //===================================================

                  GestureDetector(
                    onTap: _toggleVoicePreview,
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: const BoxDecoration(
                        color: Color(0xFF29B6F6),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        _isVoicePlaying
                            ? Icons.pause_rounded
                            : _voiceCompleted
                            ? Icons.replay_rounded
                            : Icons.play_arrow_rounded,
                        size: 32,
                        color: Colors.white,
                      ),
                    ),
                  ),

                  const SizedBox(width: 10),

                  //===================================================
                  // SLIDER + TIME
                  //===================================================
                  Expanded(
                    child: Column(
                      children: <Widget>[
                        SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 4,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 7,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 14,
                            ),
                            activeTrackColor: const Color(0xFF29B6F6),
                            thumbColor: const Color(0xFF29B6F6),
                            inactiveTrackColor: Colors.white24,
                          ),
                          child: Slider(
                            min: 0,
                            max: 1,
                            value: _voiceSliderValue,
                            onChanged: _seekVoice,
                          ),
                        ),

                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 5),
                          child: Row(
                            children: <Widget>[
                              Text(
                                _formatDuration(_voicePosition),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),

                              const Spacer(),

                              Text(
                                _formatDuration(total),
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white38),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _startRecording,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(context.tr('Record Again')),
                  ),
                ),

                const SizedBox(width: 10),

                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                      side: const BorderSide(color: Colors.redAccent),
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    onPressed: _deleteVoiceRecording,
                    icon: const Icon(Icons.delete_outline_rounded),
                    label: Text(context.tr('Delete')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  //===================================================
  // WAVEFORM
  //===================================================

  Widget _buildWaveform({required bool recording}) {
    return SizedBox(
      height: 62,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: _waveformHeights.map((double height) {
          return AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: 3,
            height: recording ? height : height.clamp(10, 48).toDouble(),
            margin: const EdgeInsets.symmetric(horizontal: 2),
            decoration: BoxDecoration(
              color: recording ? Colors.redAccent : const Color(0xFF29B6F6),
              borderRadius: BorderRadius.circular(5),
            ),
          );
        }).toList(),
      ),
    );
  }

  //===================================================
  // MOVABLE + RESIZABLE TEXT OVERLAY
  //===================================================

  Widget _buildEditableTextOverlay() {
    return Positioned.fill(
      child: IgnorePointer(
        ignoring: _isDrawing,
        child: LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            return Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                Positioned(
                  left: (_textX * constraints.maxWidth)
                      .clamp(0.0, constraints.maxWidth)
                      .toDouble(),
                  top: (_textY * constraints.maxHeight)
                      .clamp(0.0, constraints.maxHeight)
                      .toDouble(),
                  child: FractionalTranslation(
                    translation: const Offset(-0.5, -0.5),
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _openOverlayTextEditor,
                      onScaleStart: (_) {
                        _textStartSize = _textSize;
                      },
                      onScaleUpdate: (ScaleUpdateDetails details) {
                        setState(() {
                          if (constraints.maxWidth > 0) {
                            _textX =
                                (_textX +
                                        details.focalPointDelta.dx /
                                            constraints.maxWidth)
                                    .clamp(0.10, 0.90)
                                    .toDouble();
                          }

                          if (constraints.maxHeight > 0) {
                            _textY =
                                (_textY +
                                        details.focalPointDelta.dy /
                                            constraints.maxHeight)
                                    .clamp(0.12, 0.88)
                                    .toDouble();
                          }

                          _textSize = (_textStartSize * details.scale)
                              .clamp(18.0, 72.0)
                              .toDouble();
                        });
                      },
                      onScaleEnd: (_) {
                        _textStartSize = _textSize;
                      },
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth * 0.84,
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.28),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14),
                            ),
                          ),
                          child: Text(
                            _storyTextController.text.trim(),
                            textAlign: _selectedTextAlign,
                            style: _buildTextStyle(),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  //===================================================
  // PEN TOOLBAR
  //===================================================

  Widget _buildDrawingControls() {
    return Container(
      key: const ValueKey<String>('story-drawing-controls'),
      height: 74,
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: _Studio.glassPanel(radius: 26),
      child: Row(
        children: <Widget>[
          Tooltip(
            message: context.tr('Finish drawing'),
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _isDrawing = false;
                });
              },
              child: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  gradient: NubifyChatStyle.brand,
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: NubifyChatStyle.royal.withValues(alpha: 0.45),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: const Icon(Icons.check_rounded, color: Colors.white),
              ),
            ),
          ),
          IconButton(
            tooltip: context.tr('Undo last line'),
            onPressed: _drawingStrokes.isEmpty ? null : _undoDrawingStroke,
            icon: const Icon(Icons.undo_rounded),
          ),
          IconButton(
            tooltip: context.tr('Clear drawing'),
            onPressed: _drawingStrokes.isEmpty ? null : _clearDrawing,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
          const SizedBox(width: 3),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _drawingColors.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (BuildContext context, int index) {
                final int value = _drawingColors[index];
                final bool selected = value == _drawingColor;

                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _drawingColor = value;
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    width: selected ? 34 : 28,
                    height: selected ? 34 : 28,
                    margin: const EdgeInsets.symmetric(vertical: 18),
                    decoration: BoxDecoration(
                      color: Color(value),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected ? Colors.white : Colors.white30,
                        width: selected ? 3 : 1,
                      ),
                      boxShadow: selected
                          ? <BoxShadow>[
                              BoxShadow(
                                color: Color(value).withValues(alpha: 0.6),
                                blurRadius: 10,
                              ),
                            ]
                          : null,
                    ),
                  ),
                );
              },
            ),
          ),
          PopupMenuButton<double>(
            tooltip: context.tr('Pen thickness'),
            initialValue: _drawingWidth,
            color: _Studio.sheet,
            onSelected: (double value) {
              setState(() {
                _drawingWidth = value;
              });
            },
            itemBuilder: (_) => <PopupMenuEntry<double>>[
              for (final double width in <double>[3, 5, 8, 12])
                PopupMenuItem<double>(
                  value: width,
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 42,
                        height: width,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Text('${width.round()} px'),
                    ],
                  ),
                ),
            ],
            icon: const Icon(Icons.line_weight_rounded),
          ),
        ],
      ),
    );
  }

  //===================================================
  // EDITING CONTROLS
  //===================================================

  Widget _buildEditingControls() {
    return SizedBox(
      key: const ValueKey<String>('story-editing-controls'),
      height: 76,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: <Widget>[
          _controlButton(
            icon: Icons.person_add_alt,
            label: context.tr('Tag'),
            onTap: _pickTaggedPeople,
          ),

          _controlButton(
            icon: Icons.emoji_emotions_outlined,
            label: context.tr('Sticker'),
            onTap: _showStickers,
          ),

          _controlButton(
            icon: Icons.title_rounded,
            label: _mode == 'text'
                ? context.tr('Text size')
                : _storyTextController.text.trim().isEmpty
                ? context.tr('Add text')
                : context.tr('Edit text'),
            onTap: _openOverlayTextEditor,
          ),

          _controlButton(
            icon: Icons.draw_rounded,
            label: context.tr('Draw'),
            onTap: () {
              setState(() {
                _isDrawing = true;
              });
            },
          ),

          if (_mode == 'layout')
            _controlButton(
              icon: Icons.dashboard_customize_outlined,
              label: context.tr('Layout'),
              onTap: _showLayoutSettings,
            ),
          _controlButton(
            icon: Icons.format_align_center,
            label: context.tr('Align'),
            onTap: _cycleTextAlignment,
          ),

          _controlButton(
            icon: Icons.format_bold,
            label: context.tr('Style'),
            onTap: _showTextStylePicker,
          ),

          _controlButton(
            icon: Icons.palette_outlined,
            label: context.tr('Background'),
            onTap: _showBackgroundColorPicker,
          ),

          _controlButton(
            icon: Icons.format_color_text,
            label: context.tr('Text colour'),
            onTap: _showTextColorPicker,
          ),
        ],
      ),
    );
  }

  //===================================================
  // CONTROL BUTTON
  //===================================================

  Widget _controlButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 70,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Container(
                width: 46,
                height: 46,
                decoration: _Studio.glassPanel(radius: 16),
                child: ShaderMask(
                  blendMode: BlendMode.srcIn,
                  shaderCallback: (Rect bounds) =>
                      NubifyChatStyle.brand.createShader(bounds),
                  child: Icon(icon, color: Colors.white, size: 23),
                ),
              ),
              const SizedBox(height: 5),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  //===================================================
  // GLASS BUTTON
  //===================================================

  Widget _smallGlassButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.black54,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: _Studio.glassEdge),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, color: Colors.white, size: 16),
              const SizedBox(width: 5),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  //===================================================
  // EMPTY CANVAS BUTTON
  //===================================================

  Widget _emptyCanvasButton({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Center(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  gradient: NubifyChatStyle.brand,
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: NubifyChatStyle.royal.withValues(alpha: 0.45),
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Icon(icon, color: Colors.white, size: 44),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: Colors.black38,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: _Studio.glassEdge),
                ),
                child: Text(
                  label,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  //===================================================
  // TEXT STYLE
  //===================================================

  TextStyle _buildTextStyle() {
    return TextStyle(
      color: Color(_textColor),
      fontSize: _textSize,
      fontWeight: _textStyle == 'bold' ? FontWeight.w800 : FontWeight.w500,
      fontStyle: _textStyle == 'italic' ? FontStyle.italic : FontStyle.normal,
      fontFamily: _textStyle == 'mono' ? 'monospace' : null,
      shadows: const <Shadow>[Shadow(color: Colors.black45, blurRadius: 5)],
    );
  }

  //===================================================
  // TEXT ALIGN
  //===================================================

  TextAlign get _selectedTextAlign {
    switch (_textAlign) {
      case 'left':
        return TextAlign.left;

      case 'right':
        return TextAlign.right;

      default:
        return TextAlign.center;
    }
  }

  //===================================================
  // CYCLE ALIGNMENT
  //===================================================

  void _cycleTextAlignment() {
    setState(() {
      if (_textAlign == 'center') {
        _textAlign = 'left';
      } else if (_textAlign == 'left') {
        _textAlign = 'right';
      } else {
        _textAlign = 'center';
      }
    });
  }

  //===================================================
  // TEXT STYLE PICKER
  //
  // SHOW ALL AVAILABLE STYLES AT ONCE.
  //===================================================

  Future<void> _showTextStylePicker() async {
    final List<Map<String, dynamic>> styles = <Map<String, dynamic>>[
      <String, dynamic>{
        'value': 'regular',
        'label': 'Regular',
        'icon': Icons.text_fields_rounded,
      },
      <String, dynamic>{
        'value': 'bold',
        'label': 'Bold',
        'icon': Icons.format_bold_rounded,
      },
      <String, dynamic>{
        'value': 'italic',
        'label': 'Italic',
        'icon': Icons.format_italic_rounded,
      },
      <String, dynamic>{
        'value': 'mono',
        'label': 'Mono',
        'icon': Icons.code_rounded,
      },
    ];

    final String? selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: _Studio.sheet,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(context.tr('Text Style'),
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 13),

                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.95,
                  ),
                  itemCount: styles.length,
                  itemBuilder: (BuildContext context, int index) {
                    final Map<String, dynamic> item = styles[index];

                    final String value = item['value'] as String;

                    final String label = context.tr(item['label'] as String);

                    final IconData icon = item['icon'] as IconData;

                    final bool active = _textStyle == value;

                    TextStyle previewStyle = const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                    );

                    if (value == 'bold') {
                      previewStyle = previewStyle.copyWith(
                        fontWeight: FontWeight.w800,
                      );
                    } else if (value == 'italic') {
                      previewStyle = previewStyle.copyWith(
                        fontStyle: FontStyle.italic,
                      );
                    } else if (value == 'mono') {
                      previewStyle = previewStyle.copyWith(
                        fontFamily: 'monospace',
                      );
                    }

                    return InkWell(
                      borderRadius: BorderRadius.circular(15),
                      onTap: () {
                        Navigator.pop(sheetContext, value);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: active
                              ? const Color(0xFF29B6F6).withValues(alpha: 0.14)
                              : Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(15),
                          border: Border.all(
                            color: active
                                ? const Color(0xFF29B6F6)
                                : Colors.white24,
                            width: active ? 2 : 1,
                          ),
                        ),
                        child: Stack(
                          children: <Widget>[
                            Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Icon(
                                    icon,
                                    color: active
                                        ? const Color(0xFF29B6F6)
                                        : Colors.white70,
                                    size: 22,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(label, style: previewStyle),
                                ],
                              ),
                            ),
                            if (active)
                              const Positioned(
                                top: 7,
                                right: 7,
                                child: Icon(
                                  Icons.check_circle,
                                  color: Color(0xFF29B6F6),
                                  size: 18,
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );

    if (selected == null || !mounted) {
      return;
    }

    setState(() {
      _textStyle = selected;
    });
  }

  //===================================================
  // BACKGROUND COLOR PICKER
  //===================================================

  Future<void> _showBackgroundColorPicker() async {
    final int? selected = await _showColorPickerSheet(
      title: context.tr('Background Color'),
      colors: _backgroundColors,
      selectedColor: _backgroundColor,
      previewTextColor: Colors.white,
    );

    if (selected == null || !mounted) {
      return;
    }

    setState(() {
      _backgroundColor = selected;
    });
  }

  //===================================================
  // TEXT COLOR PICKER
  //===================================================

  Future<void> _showTextColorPicker() async {
    final int? selected = await _showColorPickerSheet(
      title: context.tr('Text Color'),
      colors: _textColors,
      selectedColor: _textColor,
      previewTextColor: Color(_textColor),
    );

    if (selected == null || !mounted) {
      return;
    }

    setState(() {
      _textColor = selected;
    });
  }

  //===================================================
  // SHARED COLOR PICKER SHEET
  //===================================================

  Future<int?> _showColorPickerSheet({
    required String title,
    required List<int> colors,
    required int selectedColor,
    required Color previewTextColor,
  }) async {
    return showModalBottomSheet<int>(
      context: context,
      backgroundColor: _Studio.sheet,
      showDragHandle: true,
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 16),

                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 4,
                    mainAxisSpacing: 13,
                    crossAxisSpacing: 13,
                    childAspectRatio: 1,
                  ),
                  itemCount: colors.length,
                  itemBuilder: (BuildContext context, int index) {
                    final int value = colors[index];

                    final Color color = Color(value);

                    final bool active = value == selectedColor;

                    final bool veryLight = color.computeLuminance() > 0.72;

                    return InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () {
                        Navigator.pop(sheetContext, value);
                      },
                      child: Container(
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: active
                                ? const Color(0xFF29B6F6)
                                : Colors.white38,
                            width: active ? 4 : 1.5,
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.25),
                              blurRadius: 5,
                            ),
                          ],
                        ),
                        child: active
                            ? Icon(
                                Icons.check_rounded,
                                color: veryLight ? Colors.black : Colors.white,
                                size: 27,
                              )
                            : null,
                      ),
                    );
                  },
                ),

                const SizedBox(height: 17),

                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 31,
                        height: 31,
                        decoration: BoxDecoration(
                          color: Color(selectedColor),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white38),
                        ),
                      ),

                      const SizedBox(width: 10),

                      Expanded(
                        child: Text(context.tr('Current selection'),
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  //===================================================
  // FORMAT DURATION
  //
  // 0:01
  // 1:05
  // 2:30
  // 5:00
  //===================================================

  String _formatDuration(Duration duration) {
    int seconds = duration.inSeconds;

    if (seconds < 0) {
      seconds = 0;
    }

    final int minutes = seconds ~/ 60;

    final int remaining = seconds % 60;

    return '$minutes:${remaining.toString().padLeft(2, '0')}';
  }

  //===================================================
  // MESSAGE
  //===================================================

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  //===================================================
  // DISPOSE
  //===================================================

  @override
  void dispose() {
    _voiceTimer?.cancel();

    _waveformTimer?.cancel();

    _voicePositionSubscription?.cancel();

    _voiceDurationSubscription?.cancel();

    _audioCompleteSubscription?.cancel();

    _audioPlayer.dispose();

    _audioRecorder.dispose();

    _storyTextController.dispose();

    _captionController.dispose();

    _pollQuestionController.dispose();

    for (final TextEditingController controller in _pollOptionControllers) {
      controller.dispose();
    }

    super.dispose();
  }
}

//===================================================
// LOCAL VIDEO PREVIEW
//===================================================

class _LocalVideoPreview extends StatefulWidget {
  const _LocalVideoPreview({required this.filePath});

  final String filePath;

  @override
  State<_LocalVideoPreview> createState() => _LocalVideoPreviewState();
}

class _LocalVideoPreviewState extends State<_LocalVideoPreview> {
  VideoPlayerController? _controller;

  bool _loading = true;

  //===================================================
  // INIT
  //===================================================

  @override
  void initState() {
    super.initState();

    _initialize();
  }

  //===================================================
  // INITIALIZE
  //===================================================

  Future<void> _initialize() async {
    try {
      final VideoPlayerController controller = VideoPlayerController.file(
        File(widget.filePath),
      );

      await controller.initialize();

      await controller.setLooping(true);

      await controller.setVolume(1);

      await controller.play();

      if (!mounted) {
        await controller.dispose();

        return;
      }

      setState(() {
        _controller = controller;

        _loading = false;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _loading = false;
      });
    }
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    final VideoPlayerController? controller = _controller;

    if (_loading || controller == null || !controller.value.isInitialized) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }

    return GestureDetector(
      onTap: () {
        if (controller.value.isPlaying) {
          controller.pause();
        } else {
          controller.play();
        }

        setState(() {});
      },
      child: Center(
        child: AspectRatio(
          aspectRatio: controller.value.aspectRatio,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }

  //===================================================
  // DISPOSE
  //===================================================

  @override
  void dispose() {
    _controller?.dispose();

    super.dispose();
  }
}
