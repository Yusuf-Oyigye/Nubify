import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../services/profile/profile_service.dart';
import '../../l10n/nubify_text.dart';
import '../../utils/profile/name_transliteration.dart';
import '../../widgets/admin/nubify_verification_badge.dart';

//===============================
// BLOCKED USERS SCREEN
//===============================

class BlockedUsersScreen
    extends StatelessWidget {
  BlockedUsersScreen({
    super.key,
  });

  final FirebaseFirestore
  _firestore =
      FirebaseFirestore.instance;

  final FirebaseAuth
  _auth =
      FirebaseAuth.instance;

  final ProfileService
  _profileService =
  ProfileService();

  //===============================
  // UNBLOCK
  //===============================

  Future<void> _unblock(
      BuildContext context,
      String uid,
      String name,
      ) async {
    final bool? confirmed =
    await showDialog<bool>(
      context:
      context,
      builder:
          (
          BuildContext context,
          ) {
        return AlertDialog(
          title:
          Text(context.tr('Unblock user?'),
          ),
          content:
          Text(
            context.tr('Unblock {name}?', {'name': name}),
          ),
          actions:
          <Widget>[
            TextButton(
              onPressed:
                  () {
                Navigator.pop(
                  context,
                  false,
                );
              },
              child:
              Text(context.tr('Cancel'),
              ),
            ),
            FilledButton(
              onPressed:
                  () {
                Navigator.pop(
                  context,
                  true,
                );
              },
              child:
              Text(context.tr('Unblock'),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed !=
        true) {
      return;
    }

    await _profileService
        .unblockUser(
      uid,
    );
  }

  //===============================
  // BUILD
  //===============================

  @override
  Widget build(
      BuildContext context,
      ) {
    final String? uid =
        _auth.currentUser
            ?.uid;

    // Follows Light / Dark like the rest of the app (it
    // opens from Chat and from Settings).
    final Color ink =
        Theme.of(context).colorScheme.onSurface;

    return Scaffold(
      appBar:
      AppBar(
        title:
        Text(context.tr('Blocked users'),
          style:
          TextStyle(
            fontWeight:
            FontWeight.w700,
          ),
        ),
      ),
      body:
      uid == null
          ? Center(
        child:
        Text(context.tr('Please log in.'),
        ),
      )
          : StreamBuilder<
          QuerySnapshot<
              Map<String,
                  dynamic>>>(
        stream:
        _firestore
            .collection(
          'users',
        )
            .doc(
          uid,
        )
            .collection(
          'blockedUsers',
        )
            .orderBy(
          'blockedAt',
          descending:
          true,
        )
            .snapshots(),
        builder:
            (
            BuildContext
            context,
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

          final docs =
              snapshot
                  .data
                  ?.docs ??
                  [];

          if (docs
              .isEmpty) {
            return Center(
              child:
              Column(
                mainAxisSize:
                MainAxisSize
                    .min,
                children:
                <Widget>[
                  Icon(
                    Icons
                        .block_rounded,
                    color:
                    ink.withValues(alpha: 0.38),
                    size:
                    48,
                  ),
                  SizedBox(
                    height:
                    10,
                  ),
                  Text(context.tr('No blocked users'),
                    style:
                    TextStyle(
                      color:
                      ink.withValues(alpha: 0.7),
                      fontWeight:
                      FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
          }

          return ListView.separated(
            itemCount:
            docs.length,
            separatorBuilder:
                (
                _,
                _,
                ) =>
            Divider(
              height:
              1,
              color:
              ink.withValues(alpha: 0.1),
            ),
            itemBuilder:
                (
                BuildContext
                context,
                int index,
                ) {
              final String
              blockedUid =
                  docs[index]
                      .id;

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
                  blockedUid,
                )
                    .get(),
                builder:
                    (
                    BuildContext
                    context,
                    AsyncSnapshot<
                        DocumentSnapshot<
                            Map<String,
                                dynamic>>>
                    userSnapshot,
                    ) {
                  final user =
                      userSnapshot
                          .data
                          ?.data() ??
                          <String,
                              dynamic>{};

                  final String
                  fullName =
                  (user['fullName'] ??
                      '')
                      .toString();

                  final String
                  username =
                  (user['username'] ??
                      '')
                      .toString();

                  final String
                  photoUrl =
                  (user['photoUrl'] ??
                      '')
                      .toString();

                  final String
                  name =
                  fullName
                      .trim()
                      .isNotEmpty
                      ? NubifyNames.display(fullName)
                      : username
                      .trim()
                      .isNotEmpty
                      ? username
                      : context.tr('Nubify user');

                  return ListTile(
                    contentPadding:
                    const EdgeInsets.symmetric(
                      horizontal:
                      16,
                      vertical:
                      4,
                    ),
                    leading:
                    CircleAvatar(
                      radius:
                      24,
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
                        Icons
                            .person_rounded,
                      )
                          : null,
                    ),
                    title:
                    NameWithBadge(
                      uid: blockedUid,
                      text: name,
                      style:
                      TextStyle(
                        color:
                        ink,
                        fontWeight:
                        FontWeight.w700,
                      ),
                    ),
                    subtitle:
                    username
                        .trim()
                        .isNotEmpty
                        ? Text(
                      '@$username',
                      style:
                      TextStyle(
                        color:
                        ink.withValues(alpha: 0.55),
                      ),
                    )
                        : null,
                    trailing:
                    TextButton(
                      onPressed:
                          () {
                        _unblock(
                          context,
                          blockedUid,
                          name,
                        );
                      },
                      child:
                      Text(context.tr('Unblock'),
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