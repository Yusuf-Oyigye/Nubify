import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../l10n/nubify_text.dart';
import '../../services/admin/admin_catalog.dart';
import '../../services/admin/admin_service.dart';
import '../../utils/faculties/faculty_catalog.dart';
import '../../widgets/admin/admin_ui.dart';
import '../../widgets/profile/person_picture.dart';
import '../feed/comment_screen.dart';
import '../menu/honorary_recognition_screen.dart';

//===================================================
// CONTENT: HONORARY RECOGNITION, OFFICIAL ACCOUNT,
// ANNOUNCEMENTS
//
// Every change goes through the server (nubifyAdminAction),
// which checks the permission and writes the audit record.
//===================================================

/// Picks a picture and uploads it for [purpose]
/// ('honorary', 'official', 'announcement'). Returns its
/// link, or null when cancelled.
Future<String?> adminPickAndUploadImage(BuildContext context, String purpose) async {
  final XFile? file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 85);
  if (file == null) return null;
  final String lower = file.path.toLowerCase();
  final String type = lower.endsWith('.png')
      ? 'image/png'
      : lower.endsWith('.webp')
      ? 'image/webp'
      : 'image/jpeg';
  if (context.mounted) adminSnack(context, 'Uploading the picture…');
  return AdminService().uploadImage(purpose, await file.readAsBytes(), contentType: type);
}

Widget _thumb(String url, {double size = 44}) {
  final bool network = url.startsWith('http');
  final bool asset = url.startsWith('assets/');
  return ClipRRect(
    borderRadius: BorderRadius.circular(size / 4),
    child: SizedBox.square(
      dimension: size,
      child: network
          ? Image(image: CachedNetworkImageProvider(url), fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined))
          : asset
          ? Image.asset(url, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.person_rounded))
          : const ColoredBox(color: Color(0x2229B6F6), child: Icon(Icons.person_rounded, color: AdminColors.sky)),
    ),
  );
}

Future<void> _act(BuildContext context, Future<Object?> Function() action, String done) async {
  try {
    await action();
    if (context.mounted) adminSnack(context, done);
  } catch (error) {
    if (context.mounted) adminSnack(context, adminError(error));
  }
}

//===================================================
// HONORARY RECOGNITION
//===================================================

class AdminHonoraryPage extends StatelessWidget {
  const AdminHonoraryPage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    if (!access.can('honorary.manage')) {
      return const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized);
    }
    final FirebaseFirestore db = FirebaseFirestore.instance;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('platformConfig').doc('honorary').snapshots(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> config) {
        if (!config.hasData) return const AdminSkeletonList(rows: 4);
        final bool managed = config.data!.data()?['managed'] == true;
        if (!managed) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: <Widget>[
              AdminPanel(
                title: 'Honorary Recognition',
                subtitle: 'The Wall of Honour still shows the list built into the app. Copy it here once to add, edit, reorder, publish or delete recipients.',
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                      onPressed: () => _act(
                        context,
                        () => AdminService().run('honoraryImport', <String, dynamic>{'items': honoraryBuiltInList()}),
                        'The list is now managed here.',
                      ),
                      icon: const Icon(Icons.download_rounded),
                      label: Text(context.tr('Copy the current list here')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => const HonoraryRecognitionScreen()),
                      ),
                      icon: const Icon(Icons.visibility_rounded),
                      label: Text(context.tr('View the Wall of Honour')),
                    ),
                  ],
                ),
              ),
            ],
          );
        }
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: db.collection('honoraryRecipients').orderBy('order').snapshots(),
          builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
            if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
            if (!snap.hasData) return const AdminSkeletonList(rows: 5);
            final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs = snap.data!.docs;
            final List<String> ids = docs.map((QueryDocumentSnapshot<Map<String, dynamic>> d) => d.id).toList();
            void move(int from, int to) {
              final List<String> next = List<String>.from(ids)..insert(to, ids[from]);
              next.removeAt(from < to ? from : from + 1);
              _act(context, () => AdminService().run('honoraryReorder', <String, dynamic>{'ids': next}), 'Order saved.');
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
              children: <Widget>[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => const _HonoraryEditor()),
                      ),
                      icon: const Icon(Icons.person_add_alt_1_rounded),
                      label: Text(context.tr('Add recipient')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(builder: (_) => const HonoraryRecognitionScreen()),
                      ),
                      icon: const Icon(Icons.visibility_rounded),
                      label: Text(context.tr('View the Wall of Honour')),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (docs.isEmpty) const AdminMessage(icon: Icons.military_tech_outlined, title: 'No recipients yet'),
                for (int i = 0; i < docs.length; i++)
                  Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    color: AdminColors.card(context),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                      side: BorderSide(color: AdminColors.line(context)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 6, 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              _thumb((docs[i].data()['avatarUrl'] ?? '').toString().isNotEmpty
                                  ? docs[i].data()['avatarUrl'].toString()
                                  : (docs[i].data()['imageUrl'] ?? '').toString()),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text((docs[i].data()['name'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                                    Text(
                                      <String>[
                                        (docs[i].data()['title'] ?? '').toString(),
                                        (docs[i].data()['faculty'] ?? '').toString(),
                                      ].where((String t) => t.isNotEmpty).join(' · '),
                                      style: TextStyle(color: AdminColors.muted(context), fontSize: 12.5),
                                    ),
                                  ],
                                ),
                              ),
                              AdminChip(
                                docs[i].data()['published'] == true ? 'Published' : 'Hidden',
                                color: docs[i].data()['published'] == true ? AdminColors.green : Colors.grey,
                              ),
                            ],
                          ),
                          Wrap(
                            children: <Widget>[
                              IconButton(
                                tooltip: context.tr('Move up'),
                                onPressed: i == 0 ? null : () => move(i, i - 1),
                                icon: const Icon(Icons.arrow_upward_rounded),
                              ),
                              IconButton(
                                tooltip: context.tr('Move down'),
                                onPressed: i == docs.length - 1 ? null : () => move(i, i + 2),
                                icon: const Icon(Icons.arrow_downward_rounded),
                              ),
                              TextButton.icon(
                                onPressed: () => Navigator.push(
                                  context,
                                  MaterialPageRoute<void>(builder: (_) => _HonoraryEditor(id: docs[i].id, data: docs[i].data())),
                                ),
                                icon: const Icon(Icons.edit_rounded, size: 18),
                                label: Text(context.tr('Edit')),
                              ),
                              TextButton.icon(
                                onPressed: () => _act(
                                  context,
                                  () => AdminService().run('honorarySave', <String, dynamic>{
                                    'id': docs[i].id,
                                    'recipient': <String, dynamic>{
                                      ...docs[i].data(),
                                      'published': docs[i].data()['published'] != true,
                                    }..removeWhere((String k, dynamic v) => v is Timestamp),
                                  }),
                                  docs[i].data()['published'] == true ? 'Hidden from the Wall of Honour.' : 'Published.',
                                ),
                                icon: Icon(docs[i].data()['published'] == true ? Icons.visibility_off_rounded : Icons.publish_rounded, size: 18),
                                label: Text(context.tr(docs[i].data()['published'] == true ? 'Unpublish' : 'Publish')),
                              ),
                              TextButton.icon(
                                style: TextButton.styleFrom(foregroundColor: AdminColors.red),
                                onPressed: () async {
                                  final String? ok = await adminConfirm(
                                    context,
                                    title: 'Delete recipient',
                                    message: 'This removes them from the Wall of Honour for good.',
                                    action: 'Delete',
                                    needsReason: false,
                                  );
                                  if (ok == null || !context.mounted) return;
                                  await _act(context, () => AdminService().run('honoraryDelete', <String, dynamic>{'id': docs[i].id}), 'Deleted.');
                                },
                                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                                label: Text(context.tr('Delete')),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _HonoraryEditor extends StatefulWidget {
  const _HonoraryEditor({this.id, this.data});

  final String? id;
  final Map<String, dynamic>? data;

  @override
  State<_HonoraryEditor> createState() => _HonoraryEditorState();
}

class _HonoraryEditorState extends State<_HonoraryEditor> {
  late final TextEditingController _name = TextEditingController(text: (widget.data?['name'] ?? '').toString());
  late final TextEditingController _title = TextEditingController(text: (widget.data?['title'] ?? '').toString());
  late final TextEditingController _description = TextEditingController(text: (widget.data?['description'] ?? '').toString());
  late final TextEditingController _date = TextEditingController(text: (widget.data?['date'] ?? '').toString());
  late String _faculty = (widget.data?['faculty'] ?? '').toString();
  late String _imageUrl = (widget.data?['imageUrl'] ?? '').toString();
  late String _avatarUrl = (widget.data?['avatarUrl'] ?? '').toString();
  late bool _published = widget.data?['published'] != false;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _title.dispose();
    _description.dispose();
    _date.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final String? url = await adminPickAndUploadImage(context, 'honorary');
      if (url != null && mounted) {
        setState(() {
          _imageUrl = url;
          _avatarUrl = '';
        });
      }
    } catch (error) {
      if (mounted) adminSnack(context, adminError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await AdminService().run('honorarySave', <String, dynamic>{
        if (widget.id != null) 'id': widget.id,
        'recipient': <String, dynamic>{
          'name': _name.text.trim(),
          'title': _title.text.trim(),
          'description': _description.text.trim(),
          'faculty': _faculty,
          'date': _date.text.trim(),
          'imageUrl': _imageUrl,
          'avatarUrl': _avatarUrl,
          'published': _published,
        },
      });
      if (mounted) {
        adminSnack(context, 'Saved.');
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) adminSnack(context, adminError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<String> faculties = NubifyFacultyCatalog.all.map((NubifyFaculty f) => f.name).toList();
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(widget.id == null ? 'Add recipient' : 'Edit recipient'))),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: AdminColors.sky),
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.save_rounded),
          label: Text(context.tr('Save')),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: <Widget>[
          Row(
            children: <Widget>[
              _thumb(_avatarUrl.isNotEmpty ? _avatarUrl : _imageUrl, size: 72),
              const SizedBox(width: 14),
              OutlinedButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.photo_library_rounded),
                label: Text(context.tr(_imageUrl.isEmpty ? 'Add a picture' : 'Change picture')),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(controller: _name, decoration: InputDecoration(labelText: context.tr('Recipient name'), border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: _title, decoration: InputDecoration(labelText: context.tr('Recognition title'), border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: faculties.contains(_faculty) ? _faculty : null,
            isExpanded: true,
            decoration: InputDecoration(labelText: context.tr('Faculty'), border: const OutlineInputBorder()),
            items: <DropdownMenuItem<String>>[
              for (final String f in faculties) DropdownMenuItem<String>(value: f, child: Text(f, overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (String? v) => setState(() => _faculty = v ?? ''),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 6,
            decoration: InputDecoration(labelText: context.tr('Description'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _date,
            decoration: InputDecoration(labelText: context.tr('Date (e.g. December 2026)'), border: const OutlineInputBorder()),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _published,
            onChanged: (bool v) => setState(() => _published = v),
            title: Text(context.tr('Published on the Wall of Honour')),
          ),
        ],
      ),
    );
  }
}

//===================================================
// OFFICIAL NUBIFY ACCOUNT
//===================================================

class AdminOfficialAccountPage extends StatelessWidget {
  const AdminOfficialAccountPage({super.key, required this.access, this.extra = const <Widget>[]});

  final AdminAccess access;

  /// More panels (pinned posts, numbers).
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    final FirebaseFirestore db = FirebaseFirestore.instance;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: db.collection('platformConfig').doc('official').snapshots(),
      builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> config) {
        final String uid = (config.data?.data()?['uid'] ?? nubifySuperAdminUid).toString();
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: <Widget>[
            AdminPanel(
              title: 'Official Nubify account',
              subtitle: 'Official posts and stories come from this account; its stories show first. Managers act on it here without its password.',
              child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
                stream: db.collection('users').doc(uid).snapshots(),
                builder: (BuildContext context, AsyncSnapshot<DocumentSnapshot<Map<String, dynamic>>> user) {
                  final Map<String, dynamic> data = user.data?.data() ?? <String, dynamic>{};
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: PersonCircle(uid: uid, radius: 24),
                        title: Text((data['fullName'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w800)),
                        subtitle: Text('@${data['username'] ?? ''}${uid == nubifySuperAdminUid ? ' · ${context.tr('Super Admin account')}' : ''}'),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          if (access.can('content.create') && access.can('content.publish'))
                            FilledButton.icon(
                              style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const _OfficialPostEditor())),
                              icon: const Icon(Icons.post_add_rounded),
                              label: Text(context.tr('Post as Nubify')),
                            ),
                          if (access.can('content.edit') && (uid != nubifySuperAdminUid || access.isSuperAdmin))
                            OutlinedButton.icon(
                              onPressed: () => _editProfile(context, data),
                              icon: const Icon(Icons.manage_accounts_rounded),
                              label: Text(context.tr('Edit official profile')),
                            ),
                          if (access.isSuperAdmin)
                            OutlinedButton.icon(
                              onPressed: () => _chooseAccount(context),
                              icon: const Icon(Icons.swap_horiz_rounded),
                              label: Text(context.tr('Choose the official account')),
                            ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
            AdminPanel(
              title: 'Official posts',
              child: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
                future: db.collection('posts').where('uid', isEqualTo: uid).orderBy('createdAt', descending: true).limit(10).get(),
                builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
                  if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
                  if (!snap.hasData) return const AdminSkeletonList(rows: 3, avatar: false);
                  if (snap.data!.docs.isEmpty) return const AdminMessage(icon: Icons.article_outlined, title: 'No official posts yet');
                  return Column(
                    children: <Widget>[
                      for (final QueryDocumentSnapshot<Map<String, dynamic>> d in snap.data!.docs)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            (d.data()['caption'] ?? '').toString().isEmpty ? context.tr('(picture)') : d.data()['caption'].toString(),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(adminDate((d.data()['createdAt'] as Timestamp?)?.toDate(), withTime: true)),
                          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => CommentsScreen(postId: d.id))),
                          trailing: access.can('content.delete')
                              ? IconButton(
                                  tooltip: context.tr('Remove'),
                                  icon: const Icon(Icons.delete_outline_rounded, color: AdminColors.red),
                                  onPressed: () async {
                                    final String? ok = await adminConfirm(
                                      context,
                                      title: 'Remove official post',
                                      message: 'It disappears from every feed. It is kept in Removed content and can be restored.',
                                      action: 'Remove',
                                      needsReason: false,
                                    );
                                    if (ok == null || !context.mounted) return;
                                    await _act(context, () => AdminService().run('officialPostRemove', <String, dynamic>{'postId': d.id}), 'Removed.');
                                  },
                                )
                              : null,
                        ),
                    ],
                  );
                },
              ),
            ),
            ...extra,
          ],
        );
      },
    );
  }

  Future<void> _editProfile(BuildContext context, Map<String, dynamic> data) async {
    final TextEditingController name = TextEditingController(text: (data['fullName'] ?? '').toString());
    final TextEditingController quote = TextEditingController(text: (data['favoriteQuote'] ?? '').toString());
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(context.tr('Edit official profile')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextField(controller: name, decoration: InputDecoration(labelText: context.tr('Full name'))),
            TextField(controller: quote, maxLines: 3, minLines: 1, decoration: InputDecoration(labelText: context.tr('Favourite quote'))),
          ],
        ),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: Text(context.tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(context.tr('Save'))),
        ],
      ),
    );
    final String newName = name.text.trim();
    final String newQuote = quote.text.trim();
    name.dispose();
    quote.dispose();
    if (ok != true || !context.mounted) return;
    await _act(
      context,
      () => AdminService().run('officialUpdateProfile', <String, dynamic>{'fullName': newName, 'favoriteQuote': newQuote}),
      'Official profile saved.',
    );
  }

  Future<void> _chooseAccount(BuildContext context) async {
    final TextEditingController username = TextEditingController();
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(context.tr('Choose the official account')),
        content: TextField(controller: username, decoration: InputDecoration(labelText: context.tr('Username (without @)'))),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: Text(context.tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, username.text.trim().toLowerCase().replaceAll('@', '')), child: Text(context.tr('Save'))),
        ],
      ),
    );
    username.dispose();
    if (value == null || value.isEmpty || !context.mounted) return;
    final QuerySnapshot<Map<String, dynamic>> found =
        await FirebaseFirestore.instance.collection('users').where('username', isEqualTo: value).limit(1).get();
    if (!context.mounted) return;
    if (found.docs.isEmpty) {
      adminSnack(context, 'No account with that username.');
      return;
    }
    await _act(context, () => AdminService().run('officialSetAccount', <String, dynamic>{'uid': found.docs.first.id}), 'Official account saved.');
  }
}

class _OfficialPostEditor extends StatefulWidget {
  const _OfficialPostEditor();

  @override
  State<_OfficialPostEditor> createState() => _OfficialPostEditorState();
}

class _OfficialPostEditorState extends State<_OfficialPostEditor> {
  final TextEditingController _caption = TextEditingController();
  String _imageUrl = '';
  bool _busy = false;

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Post as Nubify'))),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: AdminColors.sky),
          onPressed: _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    await AdminService().run('officialPost', <String, dynamic>{'caption': _caption.text.trim(), 'imageUrl': _imageUrl});
                    if (context.mounted) {
                      adminSnack(context, 'Posted as Nubify.');
                      Navigator.pop(context);
                    }
                  } catch (error) {
                    if (context.mounted) adminSnack(context, adminError(error));
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
          icon: const Icon(Icons.send_rounded),
          label: Text(context.tr('Publish')),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          TextField(
            controller: _caption,
            minLines: 4,
            maxLines: 12,
            decoration: InputDecoration(labelText: context.tr('What should Nubify say?'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              if (_imageUrl.isNotEmpty) ...<Widget>[_thumb(_imageUrl, size: 72), const SizedBox(width: 12)],
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        try {
                          final String? url = await adminPickAndUploadImage(context, 'official');
                          if (url != null && mounted) setState(() => _imageUrl = url);
                        } catch (error) {
                          if (context.mounted) adminSnack(context, adminError(error));
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                icon: const Icon(Icons.photo_library_rounded),
                label: Text(context.tr(_imageUrl.isEmpty ? 'Add a picture' : 'Change picture')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

//===================================================
// ANNOUNCEMENTS AND NOTIFICATIONS
//===================================================

class AdminAnnouncementsPage extends StatelessWidget {
  const AdminAnnouncementsPage({super.key, required this.access});

  final AdminAccess access;

  @override
  Widget build(BuildContext context) {
    if (!access.canAny(<String>['comms.create', 'comms.reports'])) {
      return const AdminMessage(icon: Icons.lock_rounded, title: AdminService.notAuthorized);
    }
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('announcements').orderBy('createdAt', descending: true).limit(50).snapshots(),
      builder: (BuildContext context, AsyncSnapshot<QuerySnapshot<Map<String, dynamic>>> snap) {
        if (snap.hasError) return AdminMessage(icon: Icons.error_outline_rounded, title: adminError(snap.error!));
        if (!snap.hasData) return const AdminSkeletonList(rows: 4);
        final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs = snap.data!.docs;
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: <Widget>[
            if (access.can('comms.create'))
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: AdminColors.sky),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => AdminAnnouncementEditor(access: access)),
                  ),
                  icon: const Icon(Icons.campaign_rounded),
                  label: Text(context.tr('New announcement')),
                ),
              ),
            const SizedBox(height: 12),
            if (docs.isEmpty) const AdminMessage(icon: Icons.campaign_outlined, title: 'No announcements yet'),
            for (final QueryDocumentSnapshot<Map<String, dynamic>> d in docs) _AnnouncementTile(access: access, id: d.id, data: d.data()),
          ],
        );
      },
    );
  }
}

class _AnnouncementTile extends StatelessWidget {
  const _AnnouncementTile({required this.access, required this.id, required this.data});

  final AdminAccess access;
  final String id;
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final String status = (data['status'] ?? 'draft').toString();
    final Map<String, dynamic> stats = (data['stats'] as Map<String, dynamic>?) ?? <String, dynamic>{};
    final bool editable = status == 'draft' || status == 'scheduled';
    final Color color = switch (status) {
      'published' => AdminColors.green,
      'scheduled' => AdminColors.amber,
      'ended' => Colors.grey,
      _ => AdminColors.sky,
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      color: AdminColors.card(context),
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: AdminColors.line(context))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(child: Text((data['title'] ?? '').toString(), style: const TextStyle(fontWeight: FontWeight.w800))),
                AdminChip(status[0].toUpperCase() + status.substring(1), color: color),
              ],
            ),
            const SizedBox(height: 4),
            Text((data['body'] ?? '').toString(), maxLines: 3, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Text(
              <String>[
                data['audience'] == 'faculties'
                    ? '${context.tr('Faculties')}: ${(data['faculties'] as List<dynamic>? ?? <dynamic>[]).join(', ')}'
                    : context.tr('Everyone'),
                if (data['publishAt'] is Timestamp) '${context.tr('Publish')}: ${adminDate((data['publishAt'] as Timestamp).toDate(), withTime: true)}',
                if (data['expiresAt'] is Timestamp) '${context.tr('Ends')}: ${adminDate((data['expiresAt'] as Timestamp).toDate(), withTime: true)}',
                if (data['notify'] == true) '${context.tr('Notifications sent')}: ${stats['delivered'] ?? 0}',
              ].join(' · '),
              style: TextStyle(color: AdminColors.muted(context), fontSize: 12),
            ),
            if (data['notify'] == true && status != 'draft' && access.can('comms.reports'))
              FutureBuilder<int?>(
                future: AdminService.count(
                  FirebaseFirestore.instance
                      .collection('notifications')
                      .where('announcementId', isEqualTo: id)
                      .where('isRead', isEqualTo: true),
                ),
                builder: (BuildContext context, AsyncSnapshot<int?> read) => Text(
                  '${context.tr('Opened')}: ${read.data ?? '–'}',
                  style: TextStyle(color: AdminColors.muted(context), fontSize: 12),
                ),
              ),
            Wrap(
              children: <Widget>[
                if (editable && access.can('comms.edit'))
                  TextButton.icon(
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(builder: (_) => AdminAnnouncementEditor(access: access, id: id, data: data)),
                    ),
                    icon: const Icon(Icons.edit_rounded, size: 18),
                    label: Text(context.tr('Edit')),
                  ),
                if (editable && access.can('comms.publish'))
                  TextButton.icon(
                    onPressed: () => _act(
                      context,
                      () => AdminService().run('announcementPublish', <String, dynamic>{'id': id, 'when': 'now'}),
                      'Published.',
                    ),
                    icon: const Icon(Icons.send_rounded, size: 18),
                    label: Text(context.tr('Publish now')),
                  ),
                if (status == 'draft' && access.can('comms.schedule') && data['publishAt'] is Timestamp)
                  TextButton.icon(
                    onPressed: () => _act(
                      context,
                      () => AdminService().run('announcementPublish', <String, dynamic>{'id': id, 'when': 'schedule'}),
                      'Scheduled.',
                    ),
                    icon: const Icon(Icons.schedule_send_rounded, size: 18),
                    label: Text(context.tr('Schedule')),
                  ),
                if (status == 'published' && access.can('comms.publish'))
                  TextButton.icon(
                    onPressed: () => _act(context, () => AdminService().run('announcementEnd', <String, dynamic>{'id': id}), 'Ended.'),
                    icon: const Icon(Icons.stop_circle_outlined, size: 18),
                    label: Text(context.tr('End')),
                  ),
                if (status != 'published' && access.can('comms.edit'))
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: AdminColors.red),
                    onPressed: () => _act(
                      context,
                      () => AdminService().run('announcementEnd', <String, dynamic>{'id': id, 'remove': true}),
                      'Deleted.',
                    ),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: Text(context.tr('Delete')),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AdminAnnouncementEditor extends StatefulWidget {
  const AdminAnnouncementEditor({super.key, required this.access, this.id, this.data});

  final AdminAccess access;
  final String? id;
  final Map<String, dynamic>? data;

  @override
  State<AdminAnnouncementEditor> createState() => _AdminAnnouncementEditorState();
}

class _AdminAnnouncementEditorState extends State<AdminAnnouncementEditor> {
  late final TextEditingController _title = TextEditingController(text: (widget.data?['title'] ?? '').toString());
  late final TextEditingController _body = TextEditingController(text: (widget.data?['body'] ?? '').toString());
  late String _imageUrl = (widget.data?['imageUrl'] ?? '').toString();
  late bool _everyone = widget.data?['audience'] != 'faculties';
  late final Set<String> _faculties = <String>{
    for (final Object? f in (widget.data?['faculties'] as List<dynamic>? ?? <dynamic>[])) '$f',
  };
  late DateTime? _publishAt = (widget.data?['publishAt'] as Timestamp?)?.toDate();
  late DateTime? _expiresAt = (widget.data?['expiresAt'] as Timestamp?)?.toDate();
  late bool _notify = widget.data?['notify'] == true;
  bool _busy = false;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<DateTime?> _pickDate(DateTime? current) async {
    final DateTime now = DateTime.now();
    final DateTime? day = await showDatePicker(
      context: context,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
      initialDate: current ?? now,
    );
    if (day == null || !mounted) return null;
    final TimeOfDay? time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current ?? now));
    if (time == null) return null;
    return DateTime(day.year, day.month, day.day, time.hour, time.minute);
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await AdminService().run('announcementSave', <String, dynamic>{
        if (widget.id != null) 'id': widget.id,
        'announcement': <String, dynamic>{
          'title': _title.text.trim(),
          'body': _body.text.trim(),
          'imageUrl': _imageUrl,
          'audience': _everyone ? 'all' : 'faculties',
          'faculties': _faculties.toList(),
          'publishAt': _publishAt?.millisecondsSinceEpoch,
          'expiresAt': _expiresAt?.millisecondsSinceEpoch,
          'notify': _notify,
        },
      });
      if (mounted) {
        adminSnack(context, 'Saved as a draft. Publish or schedule it from the list.');
        Navigator.pop(context);
      }
    } catch (error) {
      if (mounted) adminSnack(context, adminError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final List<String> faculties = NubifyFacultyCatalog.all.map((NubifyFaculty f) => f.name).toList();
    return Scaffold(
      appBar: AppBar(title: Text(context.tr(widget.id == null ? 'New announcement' : 'Edit announcement'))),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50), backgroundColor: AdminColors.sky),
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.save_rounded),
          label: Text(context.tr('Save draft')),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: <Widget>[
          TextField(controller: _title, maxLength: 140, decoration: InputDecoration(labelText: context.tr('Title'), border: const OutlineInputBorder())),
          const SizedBox(height: 8),
          TextField(
            controller: _body,
            minLines: 4,
            maxLines: 12,
            decoration: InputDecoration(labelText: context.tr('Message'), border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              if (_imageUrl.isNotEmpty) ...<Widget>[_thumb(_imageUrl, size: 64), const SizedBox(width: 12)],
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        try {
                          final String? url = await adminPickAndUploadImage(context, 'announcement');
                          if (url != null && mounted) setState(() => _imageUrl = url);
                        } catch (error) {
                          if (context.mounted) adminSnack(context, adminError(error));
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                icon: const Icon(Icons.image_rounded),
                label: Text(context.tr(_imageUrl.isEmpty ? 'Add a picture' : 'Change picture')),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _everyone,
            onChanged: (bool v) => setState(() => _everyone = v),
            title: Text(context.tr('Everyone')),
            subtitle: Text(context.tr('Turn off to choose faculties.')),
          ),
          if (!_everyone)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final String f in faculties)
                  FilterChip(
                    label: Text(f.replaceFirst('Faculty of ', '')),
                    selected: _faculties.contains(f),
                    onSelected: (bool on) => setState(() => on ? _faculties.add(f) : _faculties.remove(f)),
                  ),
              ],
            ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule_rounded),
            title: Text(context.tr('Publish date (for scheduling)')),
            subtitle: Text(_publishAt == null ? context.tr('Not set') : adminDate(_publishAt, withTime: true)),
            trailing: _publishAt == null ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _publishAt = null)),
            onTap: () async {
              final DateTime? d = await _pickDate(_publishAt);
              if (d != null) setState(() => _publishAt = d);
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_busy_rounded),
            title: Text(context.tr('Expiry date')),
            subtitle: Text(_expiresAt == null ? context.tr('Not set') : adminDate(_expiresAt, withTime: true)),
            trailing: _expiresAt == null ? null : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _expiresAt = null)),
            onTap: () async {
              final DateTime? d = await _pickDate(_expiresAt);
              if (d != null) setState(() => _expiresAt = d);
            },
          ),
          if (widget.access.can('comms.notify'))
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _notify,
              onChanged: (bool v) => setState(() => _notify = v),
              title: Text(context.tr('Send a notification when published')),
              subtitle: Text(context.tr('Everyone in the audience gets it once.')),
            ),
        ],
      ),
    );
  }
}
