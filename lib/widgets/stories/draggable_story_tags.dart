import 'package:flutter/material.dart';

import '../../l10n/nubify_text.dart';
import '../../models/stories/story.dart';
import '../admin/nubify_verification_badge.dart';

//===================================================
// DRAGGABLE STORY TAGS
//
// The @username tags on a story. While making the story
// they can be dragged; tapping one lets you change its
// colour or remove it. Viewers tap a tag to open that
// profile.
//===================================================

/// Colours a story tag can have. null = the standard
/// dark glass tag.
const List<int?> kStoryTagColors = <int?>[
  null,
  0xFF29B6F6, // sky blue
  0xFFFFFFFF, // white
  0xFF111827, // black
  0xFFFACC15, // yellow
  0xFFF472B6, // pink
  0xFF22C55E, // green
  0xFFA855F7, // purple
  0xFFF97316, // orange
];

class DraggableStoryTags
    extends StatelessWidget {
  const DraggableStoryTags({
    super.key,
    required this.people,
    this.editable = false,
    this.onChanged,
    this.onPersonTap,
  });

  final List<StoryPerson> people;

  final bool editable;

  final ValueChanged<List<StoryPerson>>?
  onChanged;

  final ValueChanged<StoryPerson>?
  onPersonTap;

  @override
  Widget build(
      BuildContext context,
      ) {
    if (people.isEmpty) {
      return const SizedBox.shrink();
    }

    final bool canEdit = editable && onChanged != null;

    return LayoutBuilder(
      builder:
          (
          BuildContext context,
          BoxConstraints constraints,
          ) {
        final double width =
            constraints.maxWidth;

        final double height =
            constraints.maxHeight;

        return IgnorePointer(
          ignoring:
          !canEdit &&
              onPersonTap == null,

          child:
          Stack(
            clipBehavior:
            Clip.none,

            children:
            List<Widget>.generate(
              people.length,
                  (
                  int index,
                  ) {
                final StoryPerson person =
                people[index];

                final double x =
                person.tagX
                    .clamp(
                  0.06,
                  0.94,
                )
                    .toDouble();

                final double y =
                person.tagY
                    .clamp(
                  0.08,
                  0.90,
                )
                    .toDouble();

                return Positioned(
                  left:
                  x * width,

                  top:
                  y * height,

                  child:
                  Transform.translate(
                    offset:
                    const Offset(
                      -50,
                      -18,
                    ),

                    child:
                    GestureDetector(
                      behavior:
                      HitTestBehavior.opaque,

                      //===================================================
                      // EDITING: COLOUR OR REMOVE.
                      // VIEWING: OPEN TAGGED USER PROFILE.
                      //===================================================
                      onTap: canEdit
                          ? () => _editTag(context, index)
                          : onPersonTap == null
                          ? null
                          : () {
                        onPersonTap!(
                          person,
                        );
                      },

                      //===================================================
                      // MOVE TAG
                      //===================================================
                      onPanUpdate:
                      !canEdit
                          ? null
                          : (
                          DragUpdateDetails
                          details,
                          ) {
                        if (width <= 0 ||
                            height <= 0) {
                          return;
                        }

                        final double newX =
                        (person.tagX + details.delta.dx / width)
                            .clamp(0.06, 0.94)
                            .toDouble();

                        final double newY =
                        (person.tagY + details.delta.dy / height)
                            .clamp(0.08, 0.90)
                            .toDouble();

                        final List<StoryPerson>
                        updated =
                        List<StoryPerson>.from(
                          people,
                        );

                        updated[index] =
                            person.copyWith(
                              tagX:
                              newX,
                              tagY:
                              newY,
                            );

                        onChanged!(
                          updated,
                        );
                      },

                      child: StoryTagChip(person: person),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  //===================================================
  // CHANGE COLOUR OR REMOVE
  //===================================================

  Future<void> _editTag(BuildContext context, int index) async {
    final StoryPerson person = people[index];

    final Object? choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(child: StoryTagChip(person: person)),
              const SizedBox(height: 16),
              Text(
                sheetContext.tr('Tag colour'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: <Widget>[
                  for (final int? color in kStoryTagColors)
                    _ColorDot(
                      color: color,
                      selected: color == person.tagColor,
                      onTap: () => Navigator.of(sheetContext).pop(color ?? 'default'),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(sheetContext).pop('remove'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFEF4444),
                  minimumSize: const Size.fromHeight(46),
                ),
                icon: const Icon(Icons.person_remove_outlined),
                label: Text(sheetContext.tr('Remove tag')),
              ),
            ],
          ),
        ),
      ),
    );

    if (choice == null || index >= people.length) {
      return;
    }

    final List<StoryPerson> updated = List<StoryPerson>.from(people);

    if (choice == 'remove') {
      updated.removeAt(index);
    } else if (choice == 'default') {
      updated[index] = person.copyWith(clearTagColor: true);
    } else if (choice is int) {
      updated[index] = person.copyWith(tagColor: choice);
    }

    onChanged?.call(updated);
  }
}

//===================================================
// ONE TAG
//===================================================

class StoryTagChip extends StatelessWidget {
  const StoryTagChip({super.key, required this.person});

  final StoryPerson person;

  @override
  Widget build(BuildContext context) {
    final int? value = person.tagColor;
    final Color? background = value == null ? null : Color(value);
    final bool lightBackground =
        background != null && background.computeLuminance() > 0.5;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: background ?? Colors.black54,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: background == null ? Colors.white24 : Colors.white38,
        ),
      ),
      child: NameWithBadge(
        uid: person.uid,
        text: person.displayName,
        badgeSize: 12,
        bounded: false,
        style: TextStyle(
          color: lightBackground ? const Color(0xFF111827) : Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, required this.selected, required this.onTap});

  final int? color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      label: color == null ? context.tr('Standard') : null,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color == null ? Colors.black54 : Color(color!),
            border: Border.all(
              color: selected ? const Color(0xFF29B6F6) : Colors.grey.withValues(alpha: 0.5),
              width: selected ? 3 : 1.2,
            ),
          ),
          child: color == null
              ? const Icon(Icons.format_color_reset_rounded, color: Colors.white, size: 18)
              : selected
              ? Icon(
                  Icons.check_rounded,
                  size: 20,
                  color: Color(color!).computeLuminance() > 0.5 ? Colors.black : Colors.white,
                )
              : null,
        ),
      ),
    );
  }
}
