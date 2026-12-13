import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/profile/profile_service.dart';
import '../../services/profile/private_profile_service.dart';
import '../../utils/common/egyptian_phone.dart';
import '../../utils/faculties/faculty_catalog.dart';
import '../../utils/common/utils.dart';
import '../../utils/profile/full_name_rules.dart';
import '../../utils/profile/username_rules.dart';
import '../../widgets/faculties/faculty_selector.dart';
import '../../widgets/common/dispose_when_closed.dart';
import '../../widgets/profile/nubify_avatar.dart';
import '../../widgets/profile/profile_cover.dart';
import '../../widgets/profile/username_field.dart';
import '../../l10n/nubify_text.dart';

//===================================================
// EDIT PROFILE SCREEN
//===================================================

class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key});

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

//===================================================
// EDIT PROFILE STATE
//===================================================

class _EditProfileScreenState extends State<EditProfileScreen> {
  //===================================================
  // FIREBASE
  //===================================================

  final FirebaseAuth _auth = FirebaseAuth.instance;

  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  //===================================================
  // PROFILE SERVICE
  //===================================================

  final ProfileService _profileService = ProfileService();

  final PrivateProfileService _privateProfileService = PrivateProfileService();

  //===================================================
  // CONTROLLERS
  //===================================================

  final TextEditingController _fullNameController = TextEditingController();

  final TextEditingController _usernameController = TextEditingController();

  // The username when the screen opened. Unchanged old names
  // are kept even if they break today's rules.
  String _originalUsername = '';

  String _originalFullName = '';

  final TextEditingController _facultyController = TextEditingController();

  String? _selectedFacultyId;

  final TextEditingController _hobbiesController = TextEditingController();

  final TextEditingController _quoteController = TextEditingController();

  final TextEditingController _phoneController = TextEditingController();

  //===================================================
  // PROFILE PHOTO
  //===================================================

  Uint8List? _newImage;

  String _currentPhotoUrl = '';

  // Avatar shown when there is no photo: male, female,
  // hijab, or neutral until the person picks one.
  String _avatarStyle = NubifyAvatarStyle.neutral;

  String _originalAvatarStyle = NubifyAvatarStyle.neutral;

  // "male", "female" or '' (older profiles). Decides which
  // default pictures are offered.
  String _gender = '';

  String _originalFaculty = '';

  // True when the current picture is the generated avatar.
  bool _photoIsAvatar = false;

  bool _removePhoto = false;

  //===================================================
  // COVER PHOTO (saved with the rest on Save)
  //===================================================

  String _currentCoverUrl = '';

  PickedCover? _newCover;

  bool _removeCover = false;

  // The part of the cover people see (dragged into place).
  Alignment _coverFocus = Alignment.center;

  bool _coverFocusChanged = false;

  //===================================================
  // STATE
  //===================================================

  bool _loading = true;

  bool _saving = false;

  //===================================================
  // COLOR
  //===================================================

  static const Color _blue = Color(0xFF29B6F6);

  //===================================================
  // INIT
  //===================================================

  @override
  void initState() {
    super.initState();

    _loadProfile();
  }

  //===================================================
  // LOAD PROFILE
  //===================================================

  Future<void> _loadProfile() async {
    final String? uid = _auth.currentUser?.uid;

    if (uid == null) {
      if (mounted) {
        Navigator.pop(context);
      }

      return;
    }

    try {
      final DocumentSnapshot<Map<String, dynamic>> snapshot = await _firestore
          .collection('users')
          .doc(uid)
          .get();

      final Map<String, dynamic> data = snapshot.data() ?? <String, dynamic>{};

      _fullNameController.text = (data['fullName'] ?? '').toString();

      _originalFullName = _fullNameController.text;

      _usernameController.text = (data['username'] ?? '').toString();

      _originalUsername = _usernameController.text;

      _facultyController.text = (data['faculty'] ?? '').toString().trim();
      _selectedFacultyId = NubifyFacultyCatalog.selectionIdFor(
        _facultyController.text,
      );

      _hobbiesController.text = (data['hobbies'] ?? '').toString();

      _quoteController.text = (data['favoriteQuote'] ?? '').toString();

      _currentPhotoUrl = (data['photoUrl'] ?? '').toString();

      _currentCoverUrl = (data['coverUrl'] ?? '').toString().trim();

      _coverFocus = coverFocusFrom(data);

      _avatarStyle = NubifyAvatarStyle.fromProfile(data);

      _originalAvatarStyle = _avatarStyle;

      final String gender = (data['gender'] ?? '').toString();
      _gender = NubifyGender.isValid(gender)
          ? gender
          : NubifyAvatarStyle.genderFor(_avatarStyle);

      _originalFaculty = _facultyController.text.trim();

      _photoIsAvatar = data['avatarPhoto'] == true;

      final privateProfile = await _privateProfileService.getMine();
      _phoneController.text = privateProfile.phoneE164;
    } catch (error) {
      if (mounted) {
        _showMessage(context.tr('Unable to load your profile.'));
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  void _selectFaculty(NubifyFaculty faculty) {
    final bool wasOther = _selectedFacultyId == NubifyFacultyCatalog.other.id;

    setState(() {
      _selectedFacultyId = faculty.id;
      if (faculty.isOther) {
        if (!wasOther) {
          _facultyController.clear();
        }
      } else {
        _facultyController.text = faculty.name;
      }
    });
  }

  //===================================================
  // PICK PROFILE PHOTO
  //===================================================

  Future<void> _pickProfilePhoto() async {
    final Uint8List? image = await pickImage(ImageSource.gallery);

    if (image == null || !mounted) {
      return;
    }

    setState(() {
      _newImage = image;

      _removePhoto = false;
    });
  }

  //===================================================
  // PROFILE PHOTO OPTIONS
  //===================================================

  Future<void> _showProfilePhotoOptions() async {
    // A real photo (not the default picture) to remove.
    final bool hasPhoto =
        _newImage != null ||
        (_currentPhotoUrl.trim().isNotEmpty && !_photoIsAvatar);

    await showModalBottomSheet<void>(
      context: context,

      showDragHandle: true,

      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,

            children: <Widget>[
              ListTile(
                leading: const Icon(Icons.photo_library_outlined, color: _blue),

                title: Text(context.tr('Change profile picture')),

                onTap: () async {
                  Navigator.pop(sheetContext);

                  await _pickProfilePhoto();
                },
              ),

              ListTile(
                enabled: hasPhoto,

                leading: Icon(
                  Icons.no_photography_outlined,

                  color: hasPhoto ? _blue : null,
                ),

                title: Text(context.tr('Remove photo')),

                subtitle: Text(context.tr('Then choose your default picture and tap Save'),
                ),

                onTap: !hasPhoto
                    ? null
                    : () {
                        Navigator.pop(sheetContext);

                        setState(() {
                          _newImage = null;

                          _currentPhotoUrl = '';

                          _removePhoto = true;
                        });
                      },
              ),

              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  //===================================================
  // SAVE PROFILE
  //===================================================

  Future<void> _saveProfile() async {
    if (_saving) {
      return;
    }

    final String fullName = FullNameRules.clean(_fullNameController.text);

    final String username = _usernameController.text.trim();

    final String faculty = _facultyController.text.trim();

    final String hobbies = _hobbiesController.text.trim();

    final String favoriteQuote = _quoteController.text.trim();

    final String phone = _phoneController.text.trim();

    //===================================================
    // VALIDATION
    //===================================================

    if (fullName.isEmpty) {
      _showMessage(context.tr('Please enter your full name.'));

      return;
    }

    // Names from before the rule stay as they are until changed.
    final String? fullNameError = FullNameRules.validate(fullName);

    if (fullName != FullNameRules.clean(_originalFullName) &&
        fullNameError != null) {
      _showMessage(context.tr(fullNameError));

      return;
    }

    if (username.isEmpty) {
      _showMessage(context.tr('Please enter your username.'));

      return;
    }

    final bool usernameChanged =
        UsernameRules.normalize(username) !=
        UsernameRules.normalize(_originalUsername);

    final String? usernameError = UsernameRules.validate(username);

    if (usernameChanged && usernameError != null) {
      _showMessage(context.tr(usernameError));

      return;
    }

    if (_selectedFacultyId == null) {
      _showMessage(context.tr('Please choose your faculty.'));

      return;
    }

    if (faculty.isEmpty) {
      _showMessage(context.tr('Please type your faculty.'));

      return;
    }

    if (phone.isNotEmpty && !EgyptianPhone.isValid(phone)) {
      _showMessage(
        context.tr('Enter a valid Egyptian number beginning 010, 011, 012, or 015.'),
      );
      return;
    }

    //===================================================
    // START SAVING
    //===================================================

    setState(() {
      _saving = true;
    });

    try {
      //===================================================
      // AVATAR AS THE PICTURE
      //
      // No photo, photo removed, or the picture is still the
      // avatar and the faculty or avatar style changed: draw
      // the avatar and save it as the picture.
      //===================================================

      final bool avatarChanged =
          _avatarStyle != _originalAvatarStyle || faculty != _originalFaculty;

      final bool useAvatar =
          _newImage == null &&
          (_removePhoto ||
              _currentPhotoUrl.trim().isEmpty ||
              (_photoIsAvatar && avatarChanged));

      final Uint8List? avatar = useAvatar
          ? await NubifyAvatarPainter.renderPng(
              style: _avatarStyle,
              color: NubifyAvatarColors.forFaculty(faculty),
            )
          : null;

      await _profileService.updateProfile(
        fullName: fullName,

        username: username,

        faculty: faculty,

        hobbies: hobbies,

        favoriteQuote: favoriteQuote,

        newPhoto: _newImage ?? avatar,

        newPhotoIsAvatar: avatar != null,

        avatarStyle: _avatarStyle == NubifyAvatarStyle.neutral
            ? null
            : _avatarStyle,
      );

      //===================================================
      // COVER PHOTO
      //===================================================
      final PickedCover? cover = _newCover;

      if (cover != null) {
        await _profileService.setCoverPhoto(
          cover.bytes,
          contentType: cover.contentType,
          focusX: _coverFocus.x,
          focusY: _coverFocus.y,
        );
      } else if (_removeCover && _currentCoverUrl.isNotEmpty) {
        await _profileService.setCoverPhoto(null);
      } else if (_coverFocusChanged && _currentCoverUrl.isNotEmpty) {
        await _profileService.setCoverFocus(_coverFocus.x, _coverFocus.y);
      }

      if (phone.isEmpty) {
        await _privateProfileService.clearPhone();
      } else {
        await _privateProfileService.savePhone(
          phone: phone,
          allowMarketplaceCalls: true,
        );
      }

      if (!mounted) {
        return;
      }

      _showMessage(context.tr('Profile updated.'));

      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) {
        return;
      }

      _showMessage(error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  //===================================================
  // CHANGE PASSWORD
  //===================================================

  Future<void> _showChangePasswordDialog() async {
    final TextEditingController currentController = TextEditingController();

    final TextEditingController newController = TextEditingController();

    final TextEditingController confirmController = TextEditingController();

    bool obscureCurrent = true;

    bool obscureNew = true;

    bool obscureConfirm = true;

    bool changing = false;

    bool dialogClosed = false;

    //===================================================
    // OPEN DIALOG
    //===================================================

    await showDialog<void>(
      context: context,

      barrierDismissible: false,

      // The dialog owns the three controllers and disposes them
      // once it has fully closed (not while it is still fading out).
      builder: (BuildContext dialogContext) {
        return DisposeWhenClosed(
          disposables: <ChangeNotifier>[
            currentController,
            newController,
            confirmController,
          ],
          child: StatefulBuilder(
          builder:
              (BuildContext dialogBuilderContext, StateSetter setDialogState) {
                //===================================================
                // SUBMIT PASSWORD CHANGE
                //===================================================

                Future<void> submit() async {
                  if (changing) {
                    return;
                  }

                  final String currentPassword = currentController.text;

                  final String newPassword = newController.text;

                  final String confirmPassword = confirmController.text;

                  //===================================================
                  // VALIDATION
                  //===================================================

                  if (currentPassword.isEmpty ||
                      newPassword.isEmpty ||
                      confirmPassword.isEmpty) {
                    _showMessage(context.tr('Fill all password fields.'));

                    return;
                  }

                  if (newPassword != confirmPassword) {
                    _showMessage(context.tr('New passwords do not match.'));

                    return;
                  }

                  if (newPassword.length < 6) {
                    _showMessage(context.tr('Password must be at least 6 characters.'));

                    return;
                  }

                  //===================================================
                  // START CHANGING
                  //===================================================

                  setDialogState(() {
                    changing = true;
                  });

                  try {
                    await _profileService.changePassword(
                      currentPassword: currentPassword,

                      newPassword: newPassword,
                    );

                    if (!mounted || !dialogContext.mounted) {
                      return;
                    }

                    //===================================================
                    // CLOSE DIALOG
                    //===================================================

                    dialogClosed = true;

                    Navigator.of(dialogContext).pop();

                    _showMessage(context.tr('Password changed successfully.'));
                  } on FirebaseAuthException catch (error) {
                    if (!mounted) {
                      return;
                    }

                    String message =
                        error.message ?? context.tr('Unable to change password.');

                    if (error.code == 'wrong-password' ||
                        error.code == 'invalid-credential') {
                      message = context.tr('Your current password is incorrect.');
                    }

                    _showMessage(message);
                  } catch (error) {
                    if (!mounted) {
                      return;
                    }

                    _showMessage(
                      error.toString().replaceFirst('Exception: ', ''),
                    );
                  } finally {
                    //===================================================
                    // IMPORTANT
                    //
                    // Do not call setDialogState after Navigator.pop().
                    // This prevents setState-after-dispose errors.
                    //===================================================

                    if (!dialogClosed) {
                      setDialogState(() {
                        changing = false;
                      });
                    }
                  }
                }

                //===================================================
                // PASSWORD DIALOG
                //===================================================

                return PopScope(
                  canPop: !changing,

                  child: AlertDialog(
                    title: Row(
                      children: <Widget>[
                        Icon(Icons.lock_reset_rounded, color: _blue),

                        SizedBox(width: 10),

                        Text(context.tr('Change Password')),
                      ],
                    ),

                    //===================================================
                    // PASSWORD FIELDS
                    //===================================================
                    content: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,

                        children: <Widget>[
                          //===================================================
                          // CURRENT PASSWORD
                          //===================================================

                          TextField(
                            controller: currentController,

                            obscureText: obscureCurrent,

                            enabled: !changing,

                            textInputAction: TextInputAction.next,

                            decoration: InputDecoration(
                              labelText: context.tr('Current password'),

                              prefixIcon: const Icon(
                                Icons.lock_outline_rounded,
                              ),

                              border: const OutlineInputBorder(),

                              suffixIcon: IconButton(
                                onPressed: changing
                                    ? null
                                    : () {
                                        setDialogState(() {
                                          obscureCurrent = !obscureCurrent;
                                        });
                                      },

                                icon: Icon(
                                  obscureCurrent
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 12),

                          //===================================================
                          // NEW PASSWORD
                          //===================================================
                          TextField(
                            controller: newController,

                            obscureText: obscureNew,

                            enabled: !changing,

                            textInputAction: TextInputAction.next,

                            decoration: InputDecoration(
                              labelText: context.tr('New password'),

                              prefixIcon: const Icon(Icons.password_rounded),

                              border: const OutlineInputBorder(),

                              suffixIcon: IconButton(
                                onPressed: changing
                                    ? null
                                    : () {
                                        setDialogState(() {
                                          obscureNew = !obscureNew;
                                        });
                                      },

                                icon: Icon(
                                  obscureNew
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                            ),
                          ),

                          const SizedBox(height: 12),

                          //===================================================
                          // CONFIRM PASSWORD
                          //===================================================
                          TextField(
                            controller: confirmController,

                            obscureText: obscureConfirm,

                            enabled: !changing,

                            textInputAction: TextInputAction.done,

                            onSubmitted: changing
                                ? null
                                : (_) {
                                    submit();
                                  },

                            decoration: InputDecoration(
                              labelText: context.tr('Confirm new password'),

                              prefixIcon: const Icon(
                                Icons.verified_user_outlined,
                              ),

                              border: const OutlineInputBorder(),

                              suffixIcon: IconButton(
                                onPressed: changing
                                    ? null
                                    : () {
                                        setDialogState(() {
                                          obscureConfirm = !obscureConfirm;
                                        });
                                      },

                                icon: Icon(
                                  obscureConfirm
                                      ? Icons.visibility_off_outlined
                                      : Icons.visibility_outlined,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    //===================================================
                    // ACTIONS
                    //===================================================
                    actions: <Widget>[
                      TextButton(
                        onPressed: changing
                            ? null
                            : () {
                                dialogClosed = true;

                                Navigator.of(dialogContext).pop();
                              },

                        child: Text(context.tr('Cancel')),
                      ),

                      FilledButton(
                        onPressed: changing ? null : submit,

                        child: changing
                            ? const SizedBox(
                                width: 18,

                                height: 18,

                                child: CircularProgressIndicator(
                                  strokeWidth: 2,

                                  color: Colors.white,
                                ),
                              )
                            : Text(context.tr('Change')),
                      ),
                    ],
                  ),
                );
              },
          ),
        );
      },
    );
  }

  //===================================================
  // PROFILE PHOTO
  //===================================================

  //===================================================
  // DEFAULT PICTURE CHOICE
  //
  // Only shown when there is no real photo (none yet, or
  // just removed). Women choose with hair or with hijab;
  // men have one default; older profiles without a gender
  // see all three. Changing it redraws the picture on Save.
  //===================================================

  Widget _buildAvatarChoice() {
    final bool noPhoto =
        _newImage == null &&
        (_currentPhotoUrl.trim().isEmpty || _photoIsAvatar);

    final List<(String, String)> options = switch (_gender) {
      NubifyGender.female => <(String, String)>[
        (NubifyAvatarStyle.female, context.tr('With hair')),
        (NubifyAvatarStyle.hijab, context.tr('With hijab')),
      ],
      NubifyGender.male => <(String, String)>[],
      _ => <(String, String)>[
        (NubifyAvatarStyle.male, context.tr('Male')),
        (NubifyAvatarStyle.female, context.tr('Female')),
        (NubifyAvatarStyle.hijab, context.tr('With hijab')),
      ],
    };

    if (!noPhoto || options.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: 18),
        Text(context.tr('Your default picture'),
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(context.tr('Shown in your faculty colour when you don\'t use a photo.'),
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12.5,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            for (final (String style, String label) in options) ...<Widget>[
              if (style != options.first.$1) const SizedBox(width: 10),
              Expanded(
                child: Semantics(
                  button: true,
                  selected: _avatarStyle == style,
                  label: '$label avatar',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: _saving
                        ? null
                        : () => setState(() => _avatarStyle = style),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        color: _avatarStyle == style
                            ? _blue.withValues(alpha: 0.14)
                            : Colors.transparent,
                        border: Border.all(
                          color: _avatarStyle == style
                              ? _blue
                              : Theme.of(context).colorScheme.outlineVariant,
                          width: _avatarStyle == style ? 1.6 : 1,
                        ),
                      ),
                      child: Column(
                        children: <Widget>[
                          ClipOval(
                            child: NubifyAvatar(
                              style: style,
                              faculty: _facultyController.text,
                              size: 44,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            label,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  //===================================================
  // COVER PHOTO
  //===================================================

  bool get _hasCover =>
      _newCover != null || (!_removeCover && _currentCoverUrl.isNotEmpty);

  Future<void> _showCoverOptions() async {
    final String? choice = await showProfileCoverOptions(
      context,
      hasCover: _hasCover,
    );

    if (choice == null || !mounted) {
      return;
    }

    if (choice == 'remove') {
      setState(() {
        _newCover = null;
        _removeCover = true;
        _coverFocus = Alignment.center;
      });
      return;
    }

    if (choice == 'adjust') {
      final PickedCover? pending = _newCover;
      final ImageProvider? image = pending != null
          ? MemoryImage(pending.bytes)
          : _currentCoverUrl.isNotEmpty
          ? CachedNetworkImageProvider(_currentCoverUrl)
          : null;

      if (image == null) {
        return;
      }

      final Alignment? focus = await showCoverPositionEditor(
        context,
        image: image,
        initial: _coverFocus,
      );

      if (focus != null && mounted) {
        setState(() {
          _coverFocus = focus;
          _coverFocusChanged = true;
        });
      }
      return;
    }

    final PickedCover? picked = await pickCoverImage();

    if (picked == null || !mounted) {
      return;
    }

    // Choose the part of the new photo people see.
    final Alignment? focus = await showCoverPositionEditor(
      context,
      image: MemoryImage(picked.bytes),
    );

    if (focus == null || !mounted) {
      return;
    }

    setState(() {
      _newCover = picked;
      _removeCover = false;
      _coverFocus = focus;
      _coverFocusChanged = true;
    });
  }

  static const double _coverPreviewHeight = 128;

  Widget _buildCover() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),

      child: SizedBox(
        height: _coverPreviewHeight,

        child: Stack(
          fit: StackFit.expand,

          children: <Widget>[
            GestureDetector(
              onTap: _saving ? null : _showCoverOptions,

              child: ProfileCover(
                coverUrl: _removeCover ? '' : _currentCoverUrl,
                pending: _newCover?.bytes,
                focus: _coverFocus,
                accent: NubifyFacultyCatalog.displayFor(
                  _facultyController.text,
                ).color,
                topShade: false,
              ),
            ),

            Positioned(
              right: 10,
              top: 10,

              child: ProfileCoverEditButton(
                hasCover: _hasCover,
                busy: _saving,
                onTap: _showCoverOptions,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhoto() {
    ImageProvider<Object>? imageProvider;

    if (_newImage != null) {
      imageProvider = MemoryImage(_newImage!);
    } else if (_currentPhotoUrl.trim().isNotEmpty) {
      imageProvider = CachedNetworkImageProvider(_currentPhotoUrl.trim());
    }

    return Center(
      child: Stack(
        clipBehavior: Clip.none,

        children: <Widget>[
          //===================================================
          // PROFILE IMAGE
          //===================================================
          // Rounded square, the same shape as on the profile.
          Container(
            padding: const EdgeInsets.all(4),

            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(36),
              color: Theme.of(context).scaffoldBackgroundColor,
            ),

            child: ClipRRect(
              borderRadius: BorderRadius.circular(32),

              child: Container(
                width: 116,
                height: 116,
                color: _blue.withValues(alpha: 0.20),
                child: imageProvider == null
                    ? NubifyAvatar(
                        style: _avatarStyle,
                        faculty: _facultyController.text,
                        size: 116,
                        square: true,
                      )
                    : Image(image: imageProvider, fit: BoxFit.cover),
              ),
            ),
          ),

          //===================================================
          // CHANGE PHOTO BUTTON
          //===================================================
          Positioned(
            right: -8,

            bottom: -6,

            child: Material(
              color: _blue,

              shape: const CircleBorder(),

              child: InkWell(
                customBorder: const CircleBorder(),

                onTap: _saving ? null : _showProfilePhotoOptions,

                child: const Padding(
                  padding: EdgeInsets.all(9),

                  child: Icon(
                    Icons.add_a_photo_outlined,

                    color: Colors.white,

                    size: 21,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  //===================================================
  // PROFILE FIELD
  //
  // IMPORTANT:
  //
  // Multiline fields use TextInputType.multiline.
  // No TextInputAction.newline is forced here.
  // This fixes the Favourite Quote/Hobbies crash.
  //===================================================

  Widget _field({
    required TextEditingController controller,

    required String label,

    required IconData icon,

    int maxLines = 1,

    TextInputType keyboardType = TextInputType.text,
  }) {
    final bool isMultiline = maxLines > 1;

    return TextField(
      controller: controller,

      maxLines: maxLines,

      keyboardType: isMultiline ? TextInputType.multiline : keyboardType,

      decoration: InputDecoration(
        labelText: label,

        alignLabelWithHint: isMultiline,

        prefixIcon: Icon(icon),

        border: const OutlineInputBorder(),

        focusedBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: _blue, width: 1.5),
        ),
      ),
    );
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      //===================================================
      // APP BAR
      //===================================================

      appBar: AppBar(
        title: Text(context.tr('Edit Profile'),

          style: TextStyle(fontWeight: FontWeight.bold),
        ),

        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : _saveProfile,

            child: Text(context.tr('Save'),

              style: TextStyle(color: _blue, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),

      //===================================================
      // BODY
      //===================================================
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _blue))
          : AbsorbPointer(
              absorbing: _saving,

              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,

                padding: const EdgeInsets.fromLTRB(18, 18, 18, 30),

                children: <Widget>[
                  //===================================================
                  // PHOTO
                  //===================================================

                  //===================================================
                  // COVER, WITH THE PHOTO ON ITS EDGE
                  //===================================================
                  SizedBox(
                    height: _coverPreviewHeight + 66,

                    child: Stack(
                      clipBehavior: Clip.none,

                      children: <Widget>[
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: _buildCover(),
                        ),

                        Positioned(
                          left: 0,
                          right: 0,
                          top: _coverPreviewHeight - 58,
                          child: _buildPhoto(),
                        ),
                      ],
                    ),
                  ),

                  // Default picture choice (adds its own space).
                  _buildAvatarChoice(),

                  const SizedBox(height: 24),

                  //===================================================
                  // FULL NAME
                  //===================================================
                  _field(
                    controller: _fullNameController,

                    label: context.tr('Full name'),

                    icon: Icons.badge_outlined,
                  ),

                  const SizedBox(height: 14),

                  //===================================================
                  // USERNAME
                  //===================================================
                  UsernameField(
                    controller: _usernameController,
                    currentUid: FirebaseAuth.instance.currentUser?.uid,
                    currentUsername: _originalUsername,
                    translate: (String english) => context.tr(english),
                  ),

                  const SizedBox(height: 14),

                  //===================================================
                  // FACULTY
                  //===================================================
                  FacultySelectionField(
                    selectedId: _selectedFacultyId,
                    otherController: _facultyController,
                    onSelected: _selectFaculty,
                  ),

                  const SizedBox(height: 14),

                  //===================================================
                  // PRIVATE MOBILE NUMBER
                  //===================================================
                  _field(
                    controller: _phoneController,
                    label: context.tr('Egyptian mobile number'),
                    icon: Icons.phone_android_rounded,
                    keyboardType: TextInputType.phone,
                  ),

                  const SizedBox(height: 14),

                  //===================================================
                  // HOBBIES
                  //===================================================
                  _field(
                    controller: _hobbiesController,

                    label: context.tr('Hobbies'),

                    icon: Icons.interests_outlined,

                    maxLines: 2,
                  ),

                  const SizedBox(height: 14),

                  //===================================================
                  // FAVOURITE QUOTE
                  //===================================================
                  _field(
                    controller: _quoteController,

                    label: context.tr('Favourite quote'),

                    icon: Icons.format_quote_rounded,

                    maxLines: 3,
                  ),

                  const SizedBox(height: 20),

                  //===================================================
                  // CHANGE PASSWORD
                  //
                  // CONTAINS:
                  // CURRENT PASSWORD
                  // NEW PASSWORD
                  // CONFIRM NEW PASSWORD
                  //===================================================
                  OutlinedButton.icon(
                    onPressed: _saving ? null : _showChangePasswordDialog,

                    icon: const Icon(Icons.lock_reset_rounded),

                    label: Text(context.tr('Change Password')),

                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(50),
                    ),
                  ),

                  const SizedBox(height: 18),

                  //===================================================
                  // SAVE BUTTON
                  //===================================================
                  FilledButton.icon(
                    onPressed: _saving ? null : _saveProfile,

                    icon: _saving
                        ? const SizedBox(
                            width: 18,

                            height: 18,

                            child: CircularProgressIndicator(
                              strokeWidth: 2,

                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_outlined),

                    label: Text(_saving ? context.tr('Saving...') : context.tr('Save Changes')),

                    style: FilledButton.styleFrom(
                      backgroundColor: _blue,

                      minimumSize: const Size.fromHeight(52),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  //===================================================
  // MESSAGE
  //===================================================

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).hideCurrentSnackBar();

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  //===================================================
  // DISPOSE
  //===================================================

  @override
  void dispose() {
    _fullNameController.dispose();

    _usernameController.dispose();

    _facultyController.dispose();

    _hobbiesController.dispose();

    _quoteController.dispose();

    _phoneController.dispose();

    super.dispose();
  }
}
