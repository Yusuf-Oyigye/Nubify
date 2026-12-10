
import 'package:cloud_firestore/cloud_firestore.dart';

//===================================================
// NUBIFY — EGYPTIAN ARABIC SHARED MODELS
//===================================================

class EaDeck {
  const EaDeck({
    required this.id,
    required this.name,
    this.parentDeckId,
    this.createdBy = '',
    this.published = true,
  });

  final String id;
  final String name;
  final String? parentDeckId;
  final String createdBy;

  /// Students only see published decks (older decks without
  /// the field count as published).
  final bool published;

  factory EaDeck.fromSnapshot(
      DocumentSnapshot<Map<String, dynamic>> doc,
      ) {
    final data = doc.data() ?? <String, dynamic>{};

    return EaDeck(
      id: doc.id,
      name: (data['name'] ?? 'Untitled deck').toString(),
      parentDeckId: data['parentDeckId'] as String?,
      createdBy: (data['createdBy'] ?? '').toString(),
      published: data['published'] != false,
    );
  }
}

//===================================================
// SHARED CARD + PERSONAL STUDY STATE
//===================================================

class EaCard {
  const EaCard({
    required this.id,
    required this.noteId,
    required this.deckId,
    required this.front,
    required this.arabic,
    required this.transliteration,
    required this.exampleArabic,
    required this.exampleEnglish,
    required this.hint,
    required this.audioUrl,
    required this.reversed,
    required this.schedule,
    required this.dueAt,
    required this.reviewCount,
    required this.lapses,
    required this.suspended,
    this.createdBy = '',
    this.createdAt,
  });

  final String id;
  final String noteId;
  final String deckId;

  final String front;
  final String arabic;
  final String transliteration;

  final String exampleArabic;
  final String exampleEnglish;
  final String hint;

  final String audioUrl;
  final String createdBy;
  final bool reversed;

  final Map<String, dynamic> schedule;

  /// When the shared card was made (decks are learned in
  /// that order).
  final DateTime? createdAt;
  final DateTime dueAt;
  final int reviewCount;
  final int lapses;
  final bool suspended;

  bool get isNew => reviewCount == 0;

  bool get isDue =>
      !suspended &&
          (isNew || !dueAt.isAfter(DateTime.now()));

  //===================================================
  // USER REQUESTED CARD DISPLAY
  //===================================================

  String get question => front;

  // Arabic script is deliberately not displayed.
  String get answer => transliteration;

  factory EaCard.fromData(
      String id,
      Map<String, dynamic> data,
      ) {
    final rawSchedule = data['schedule'];

    return EaCard(
      id: id,
      noteId: (data['noteId'] ?? '').toString(),
      deckId: (data['deckId'] ?? '').toString(),
      front: (data['front'] ?? '').toString(),
      arabic: (data['arabic'] ?? '').toString(),
      transliteration:
      (data['transliteration'] ?? '').toString(),
      exampleArabic:
      (data['exampleArabic'] ?? '').toString(),
      exampleEnglish:
      (data['exampleEnglish'] ?? '').toString(),
      hint: (data['hint'] ?? '').toString(),
      audioUrl: (data['audioUrl'] ?? '').toString(),
      createdBy: (data['createdBy'] ?? '').toString(),
      reversed: data['reversed'] == true,
      schedule: rawSchedule is Map
          ? Map<String, dynamic>.from(rawSchedule)
          : <String, dynamic>{},
      dueAt: data['dueAt'] is Timestamp
          ? (data['dueAt'] as Timestamp).toDate()
          : DateTime.fromMillisecondsSinceEpoch(0),
      reviewCount:
      (data['reviewCount'] as num?)?.toInt() ?? 0,
      lapses: (data['lapses'] as num?)?.toInt() ?? 0,
      suspended: data['suspended'] == true,
      createdAt: data['cardCreatedAt'] is Timestamp
          ? (data['cardCreatedAt'] as Timestamp).toDate()
          : data['createdAt'] is Timestamp
          ? (data['createdAt'] as Timestamp).toDate()
          : null,
    );
  }

  factory EaCard.fromSnapshot(
      DocumentSnapshot<Map<String, dynamic>> doc,
      ) {
    return EaCard.fromData(
      doc.id,
      doc.data() ?? <String, dynamic>{},
    );
  }
}

//===================================================
// A DECK, PART BY PART
//
// A deck is learned in parts of 20 cards, in the order
// they were made. Part 1 is open; each next part opens
// once every card of the part before has been studied.
//===================================================

class EaSteps {
  EaSteps._();

  static const int size = 20;

  /// The deck's cards in parts of [size].
  static List<List<EaCard>> of(List<EaCard> deckCards) {
    final List<EaCard> sorted = List<EaCard>.from(deckCards)
      ..sort((EaCard a, EaCard b) {
        final DateTime? ca = a.createdAt;
        final DateTime? cb = b.createdAt;
        if (ca != null && cb != null && ca != cb) {
          return ca.compareTo(cb);
        }
        if (ca == null && cb != null) {
          return 1;
        }
        if (cb == null && ca != null) {
          return -1;
        }
        return a.id.compareTo(b.id);
      });
    return <List<EaCard>>[
      for (int i = 0; i < sorted.length; i += size)
        sorted.sublist(i, i + size > sorted.length ? sorted.length : i + size),
    ];
  }

  /// Cards of [step] studied at least once.
  static int studied(List<EaCard> step) =>
      step.where((EaCard card) => card.reviewCount > 0).length;

  static bool done(List<EaCard> step) =>
      step.isNotEmpty && studied(step) == step.length;

  /// How many parts are open: the first, and every part
  /// after a finished one.
  static int unlocked(List<List<EaCard>> steps) {
    if (steps.isEmpty) {
      return 0;
    }
    int open = 1;
    for (int i = 0; i < steps.length - 1; i++) {
      if (!done(steps[i])) {
        break;
      }
      open = i + 2;
    }
    return open;
  }
}
