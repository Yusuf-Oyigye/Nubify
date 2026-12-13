import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import '../../utils/profile/username_rules.dart';

import '../../services/stories/story_service.dart';
import '../../utils/common/nubify_time.dart';
import '../../l10n/nubify_text.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

class StoryViewersScreen
    extends StatelessWidget {
  StoryViewersScreen({
    super.key,
    required this.storyId,
  });

  final String storyId;

  final StoryService
  _storyService =
  StoryService();

  final FirebaseFirestore
  _firestore =
      FirebaseFirestore.instance;

  //===========================================================
  // BUILD
  //===========================================================

  @override
  Widget build(
      BuildContext context,
      ) {
    return Scaffold(
      appBar:
      AppBar(
        title:
        Text(context.tr('Story Viewers'),

          style:
          TextStyle(
            fontWeight:
            FontWeight.bold,
          ),
        ),
      ),

      body:
      StreamBuilder<
          QuerySnapshot<
              Map<String,
                  dynamic>>>(
        stream:
        _storyService
            .streamViewers(
          storyId,
        ),

        builder:
            (
            BuildContext context,

            AsyncSnapshot<
                QuerySnapshot<
                    Map<String,
                        dynamic>>>
            snapshot,
            ) {
          if (snapshot
              .connectionState ==
              ConnectionState
                  .waiting) {
            return const Center(
              child:
              CircularProgressIndicator(
                color:
                Color(
                  0xFF29B6F6,
                ),
              ),
            );
          }

          final List<
              QueryDocumentSnapshot<
                  Map<String,
                      dynamic>>>
          docs =
              snapshot
                  .data
                  ?.docs ??
                  <QueryDocumentSnapshot<
                      Map<String,
                          dynamic>>>[];

          if (docs.isEmpty) {
            return Center(
              child:
              Text(context.tr('No views yet.'),
              ),
            );
          }

          return ListView
              .separated(
            itemCount:
            docs.length,

            separatorBuilder:
                (_, _) =>
            const Divider(
              height:
              1,
            ),

            itemBuilder:
                (
                BuildContext context,
                int index,
                ) {
              final QueryDocumentSnapshot<
                  Map<String, dynamic>>
              viewDoc =
              docs[index];

              final Map<String, dynamic>
              viewData =
              viewDoc.data();

              final String uid =
              (viewData['uid'] ??
                  viewDoc.id)
                  .toString();

              final Timestamp?
              viewedAt =
              viewData['viewedAt']
              is Timestamp
                  ? viewData['viewedAt']
              as Timestamp
                  : null;

              return FutureBuilder<
                  DocumentSnapshot<
                      Map<String,
                          dynamic>>>(
                future:
                _firestore
                    .collection(
                  'users',
                )
                    .doc(
                  uid,
                )
                    .get(),

                builder:
                    (
                    BuildContext context,

                    AsyncSnapshot<
                        DocumentSnapshot<
                            Map<String,
                                dynamic>>>
                    userSnapshot,
                    ) {
                  final Map<String,
                      dynamic>
                  userData =
                      userSnapshot
                          .data
                          ?.data() ??
                          <String,
                              dynamic>{};

                  final String
                  username =
                  (userData['username'] ??
                      '')
                      .toString();

                  final String
                  fullName =
                  (userData['fullName'] ??
                      '')
                      .toString();

                  final String
                  photoUrl =
                  (userData['photoUrl'] ??
                      '')
                      .toString();

                  return ListTile(
                    leading:
                    CircleAvatar(
                      backgroundImage:
                      photoUrl
                          .trim()
                          .isNotEmpty
                          ? CachedNetworkImageProvider(
                        photoUrl,
                      )
                          : null,

                      child:
                      photoUrl
                          .trim()
                          .isEmpty
                          ? const Icon(
                        Icons.person,
                      )
                          : null,
                    ),

                    title:
                    NameWithBadge(
                      uid: uid,
                      storedBadge: (userData['verifiedBadge'] ?? '').toString(),
                      text: fullName
                          .trim()
                          .isNotEmpty
                          ? NubifyNames.display(fullName)
                          : username
                          .trim()
                          .isNotEmpty
                          ? UsernameRules.at(username)
                          : context.tr('Nubify user'),
                    ),

                    subtitle:
                    Text(
                      username
                          .trim()
                          .isEmpty
                          ? ''
                          : '@$username',
                    ),

                    trailing:
                    Text(
                      NubifyTime
                          .formatTimestamp(
                        viewedAt,
                      ),

                      style:
                      const TextStyle(
                        color:
                        Colors.grey,

                        fontSize:
                        12,
                      ),
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}