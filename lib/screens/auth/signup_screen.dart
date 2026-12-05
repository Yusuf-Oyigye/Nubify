import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../services/auth/auth_method.dart';
import '../../services/common/language_preference.dart';
import '../../services/profile/username_service.dart';
import '../../utils/auth/auth_text.dart';
import '../../utils/auth/student_email.dart';
import '../../utils/common/egyptian_phone.dart';
import '../../utils/common/email_check.dart';
import '../../utils/faculties/faculty_catalog.dart';
import '../../utils/common/utils.dart';
import '../../utils/profile/full_name_rules.dart';
import '../../utils/profile/username_rules.dart';
import '../../widgets/auth/nubify_auth_style.dart';
import '../../widgets/faculties/faculty_selector.dart';
import '../../widgets/profile/nubify_avatar.dart';
import '../../widgets/profile/username_field.dart';

import 'login_screen.dart';

//===================================================
// SIGNUP SCREEN
//
// Six short steps on the blue & black look:
// 1. Language (the next steps show in it)
// 2. Contact: email (to sign in), Nahda student mail
//    (@nub.edu.eg) + optional Egyptian mobile
// 3. About you: full name (English letters), username
//    (a-z, 0-9, _), male or female
// 4. Campus life: faculty, hobbies, favourite quote
// 5. Password + confirm password
// 6. Profile picture (photo, or the default picture)
//===================================================

class SignupScreen extends StatefulWidget {
  const SignupScreen({super.key});

  @override
  State<SignupScreen> createState() => _SignupScreenState();
}

//===================================================
// SIGNUP STATE
//===================================================

class _SignupScreenState extends State<SignupScreen> {
  static const int _stepCount = 6;

  static const int _languageStep = 0;
  static const int _contactStep = 1;
  static const int _aboutStep = 2;
  static const int _campusStep = 3;
  static const int _passwordStep = 4;
  static const int _pictureStep = 5;

  int _currentStep = 0;

  // True when moving back, so the card slides the other way.
  bool _goingBack = false;

  // True while an async check (email domain, username) runs.
  bool _checking = false;

  final TextEditingController _emailController = TextEditingController();

  final TextEditingController _studentEmailController =
      TextEditingController();

  final TextEditingController _fullNameController = TextEditingController();

  final TextEditingController _usernameController = TextEditingController();

  final TextEditingController _passwordController = TextEditingController();

  final TextEditingController _confirmPasswordController =
      TextEditingController();

  final TextEditingController _facultyController = TextEditingController();

  String? _selectedFacultyId;

  final TextEditingController _phoneController = TextEditingController();

  final TextEditingController _hobbiesController = TextEditingController();

  final TextEditingController _quoteController = TextEditingController();

  // "male" or "female". The hijab avatar is chosen later
  // in Edit Profile, so signup does not pull people away
  // from adding a real photo.
  String? _gender;

  String _language = 'en';

  String get _avatarStyle => _gender == NubifyGender.female
      ? NubifyAvatarStyle.female
      : NubifyAvatarStyle.male;

  // Signup follows the phone: light when the phone is
  // light, dark when it is dark.
  Brightness get _brightness => MediaQuery.platformBrightnessOf(context);

  NubifyAuthTone get _tone => NubifyAuthTone.forBrightness(_brightness);

  /// [english] in the language chosen on the first step.
  String _t(
    String english, [
    Map<String, Object> values = const <String, Object>{},
  ]) => AuthText.tr(_language, english, values);

  String? _emailError;

  String? _studentEmailError;

  UsernameCheck _usernameStatus = UsernameCheck.empty;

  Uint8List? _image;

  bool _isLoading = false;

  @override
  void initState() {
    super.initState();

    LanguagePreference.load().then((String code) {
      if (mounted) setState(() => _language = code);
    });
  }

  void _setLanguage(String code) {
    setState(() => _language = code);
    LanguagePreference.save(code);
  }

  //===================================================
  // STEP TEXT
  //===================================================

  // English here; shown through _t in the chosen language.
  final List<String> _stepTitles = const <String>[
    'Choose your language',
    'Email, student mail and phone',
    'Tell us about you',
    'Your campus life',
    'Secure your account',
    'Add your profile picture',
  ];

  final List<String> _stepSubtitles = const <String>[
    'Nubify will show the next steps in this language.',
    'Three quick details. Only the phone number is optional.',
    'Your name, your unique @username and who you are.',
    'Pick your faculty and share a little about you.',
    'Use at least 6 characters, then type it again.',
    'Add a clear photo of yourself.',
  ];

  final List<IconData> _stepIcons = const <IconData>[
    Icons.translate_rounded,
    Icons.mail_outline_rounded,
    Icons.badge_outlined,
    Icons.school_outlined,
    Icons.lock_outline_rounded,
    Icons.add_a_photo_outlined,
  ];

  String get _facultyForAvatar =>
      _selectedFacultyId ?? _facultyController.text.trim();

  //===================================================
  // PICK IMAGE
  //===================================================

  Future<void> _selectImage(ImageSource source) async {
    final Uint8List? image = await pickImage(source);

    if (image == null || !mounted) {
      return;
    }

    setState(() {
      _image = image;
    });
  }

  //===================================================
  // NEXT
  //===================================================

  Future<void> _nextStep() async {
    if (_checking) return;

    switch (_currentStep) {
      case _contactStep:
        if (!await _contactIsValid()) return;
      case _aboutStep:
        if (!await _aboutIsValid()) return;
      case _campusStep:
        if (_selectedFacultyId == null) {
          showSnackBar(_t('Please choose your faculty'), context);
          return;
        }
        if (_facultyController.text.trim().isEmpty) {
          showSnackBar(_t('Please type your faculty'), context);
          return;
        }
      case _passwordStep:
        final String password = _passwordController.text;
        if (password.isEmpty) {
          showSnackBar(_t('Please enter your password'), context);
          return;
        }
        if (password.length < 6) {
          showSnackBar(_t('Password must be at least 6 characters'), context);
          return;
        }
        if (_confirmPasswordController.text.isEmpty) {
          showSnackBar(_t('Please confirm your password'), context);
          return;
        }
        if (_confirmPasswordController.text != password) {
          showSnackBar(_t('Passwords do not match'), context);
          return;
        }
    }

    if (!mounted) return;

    if (_currentStep < _stepCount - 1) {
      FocusScope.of(context).unfocus();
      setState(() {
        _goingBack = false;
        _currentStep++;
      });
    }
  }

  Future<bool> _contactIsValid() async {
    final String email = _emailController.text.trim();
    final String? formatError = EmailCheck.validateFormat(email);

    if (formatError != null) {
      setState(() => _emailError = formatError);
      return false;
    }

    final String? studentError = StudentEmail.validate(
      _studentEmailController.text,
    );

    setState(() {
      _emailError = null;
      _studentEmailError = studentError;
    });

    if (studentError != null) {
      return false;
    }

    final String phone = _phoneController.text.trim();
    if (phone.isNotEmpty && !EgyptianPhone.isValid(phone)) {
      showSnackBar(
        _t(
          'Enter a valid Egyptian number starting with 010, 011, 012 or 015, or leave it empty',
        ),
        context,
      );
      return false;
    }

    setState(() {
      _emailError = null;
      _checking = true;
    });

    final String? domainError = await EmailCheck.validateDomain(email);

    if (!mounted) return false;

    setState(() {
      _checking = false;
      _emailError = domainError;
    });

    return domainError == null;
  }

  Future<bool> _aboutIsValid() async {
    final String? nameError = FullNameRules.validate(_fullNameController.text);

    if (nameError != null) {
      showSnackBar(_t(nameError), context);
      return false;
    }

    final String username = _usernameController.text;
    final String? usernameError = UsernameRules.validate(username);

    if (usernameError != null) {
      showSnackBar(_t(usernameError), context);
      return false;
    }

    if (_gender == null) {
      showSnackBar(_t('Please choose male or female'), context);
      return false;
    }

    // Make sure the result is for the latest text.
    setState(() => _checking = true);
    final UsernameCheck result = await UsernameService().check(username);
    if (!mounted) return false;
    setState(() {
      _checking = false;
      _usernameStatus = result;
    });

    if (result.isTaken) {
      showSnackBar(_t(UsernameRules.taken), context);
      return false;
    }

    return true;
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
  // PREVIOUS
  //===================================================

  void _previousStep() {
    if (_currentStep <= 0) {
      return;
    }

    setState(() {
      _goingBack = true;
      _currentStep--;
    });
  }

  void _goToStep(int step) {
    setState(() {
      _goingBack = step < _currentStep;
      _currentStep = step;
    });
  }

  //===================================================
  // SIGN UP
  //===================================================

  Future<void> _signUpUser() async {
    if (_isLoading) {
      return;
    }

    // The faculty is compulsory.
    if (_selectedFacultyId == null ||
        _facultyController.text.trim().isEmpty) {
      showSnackBar(_t('Please choose your faculty'), context);
      _goToStep(_campusStep);
      return;
    }

    setState(() {
      _isLoading = true;
    });

    final String res = await AuthMethods().signUpUser(
      email: _emailController.text.trim(),

      studentEmail: _studentEmailController.text,

      password: _passwordController.text,

      username: _usernameController.text,

      fullName: FullNameRules.clean(_fullNameController.text),

      faculty: _facultyController.text.trim(),

      phone: _phoneController.text.trim(),

      hobbies: _hobbiesController.text.trim(),

      favoriteQuote: _quoteController.text.trim(),

      gender: _gender ?? '',

      avatarStyle: _avatarStyle,

      languagePreference: _language,

      file: _image,
    );

    if (!mounted) {
      return;
    }

    setState(() {
      _isLoading = false;
    });

    if (res == 'success') {
      //=================================================
      // FIREBASE CREATES + SIGNS THE USER IN.
      //
      // Stay signed in: the app switches to the signed-in
      // side, where NubifyOnboardingGate shows the next
      // steps (Follow the developer, Find friends and
      // connect) before Home.
      //=================================================
      return;
    }

    showSnackBar(res, context);

    // Send people back to the step that needs fixing.
    final String lower = res.toLowerCase();
    if (lower.contains('username') || lower.contains('your name')) {
      _goToStep(_aboutStep);
    } else if (lower.contains('email') ||
        lower.contains('student mail') ||
        lower.contains('egyptian')) {
      _goToStep(_contactStep);
    }
  }

  //===================================================
  // GO TO LOGIN
  //
  // Back to the login screen we came from, or a fresh
  // one if signup was opened directly.
  //===================================================

  void _openLogin() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }

    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(builder: (_) => const LoginScreen()),
    );
  }

  //===================================================
  // SMALL PIECES
  //===================================================

  Widget _field({
    required TextEditingController controller,
    required String hintText,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    bool optional = false,
    bool multiline = false,
    Iterable<String>? autofillHints,
    TextCapitalization textCapitalization = TextCapitalization.none,
    TextInputAction? action,
    TextDirection? textDirection,
  }) {
    return NubifyAuthField(
      controller: controller,
      label: optional
          ? _t('{label} (optional)', <String, Object>{'label': _t(hintText)})
          : _t(hintText),
      icon: icon,
      textDirection: textDirection,
      keyboardType: multiline ? TextInputType.multiline : keyboardType,
      maxLines: multiline ? 3 : 1,
      autofillHints: autofillHints,
      textCapitalization: textCapitalization,
      textInputAction: multiline
          ? TextInputAction.newline
          : action ?? TextInputAction.next,
    );
  }

  Widget _helper(String text, {Color? color}) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
      child: Text(
        text,
        style: TextStyle(
          color: color ?? _tone.muted,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Text(
        text,
        style: TextStyle(
          color: _tone.text,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  // A short line above a box saying what goes in it.
  Widget _intro(String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      child: Text(
        text,
        style: TextStyle(
          color: _tone.text,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
      ),
    );
  }

  //===================================================
  // LANGUAGE CHOICE (FIRST STEP)
  //
  // Own name and Arabic in bold, English underneath.
  // Tapping one switches the whole signup to it.
  //===================================================

  Widget _languageOption(NubifyLanguage option) {
    final bool selected = _language == option.code;

    return Semantics(
      button: true,
      selected: selected,
      label: option.label,
      child: GestureDetector(
        onTap: () => _setLanguage(option.code),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: selected ? _tone.selected : _tone.glass,
            border: Border.all(
              color: selected ? _tone.accent : _tone.glassEdge,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      option.nativeAndArabic,
                      style: TextStyle(
                        color: _tone.text,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (option.englishUnder != null)
                      Text(
                        option.englishUnder!,
                        style: TextStyle(color: _tone.muted, fontSize: 12.5),
                      ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? _tone.accent : _tone.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  //===================================================
  // GENDER CHOICE
  //===================================================

  Widget _genderOption(String value, String label, IconData icon) {
    final bool selected = _gender == value;

    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          onTap: () => setState(() => _gender = value),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.symmetric(vertical: 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: selected ? NubifyAuthColors.button : null,
              color: selected ? null : _tone.glass,
              border: Border.all(
                color: selected
                    ? Colors.white.withValues(alpha: 0.2)
                    : _tone.glassEdge,
              ),
              boxShadow: selected
                  ? <BoxShadow>[
                      BoxShadow(
                        color: NubifyAuthColors.royal.withValues(alpha: 0.45),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  icon,
                  color: selected ? Colors.white : _tone.accent,
                  size: 22,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: selected ? Colors.white : _tone.text,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  //===================================================
  // PROFILE PICTURE STEP
  //
  // The default male or female picture until a photo is
  // added; just Gallery and Camera underneath.
  //===================================================

  Widget _pictureContent() {
    final bool hasPhoto = _image != null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Center(
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: NubifyAuthColors.button,
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: NubifyAuthColors.royal.withValues(alpha: 0.5),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipOval(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                child: hasPhoto
                    ? Image.memory(
                        _image!,
                        key: const ValueKey<String>('photo'),
                        width: 136,
                        height: 136,
                        fit: BoxFit.cover,
                      )
                    : NubifyAvatar(
                        key: const ValueKey<String>('avatar'),
                        style: _avatarStyle,
                        faculty: _facultyForAvatar,
                        size: 136,
                      ),
              ),
            ),
          ),
        ),

        const SizedBox(height: 22),

        Row(
          children: <Widget>[
            Expanded(
              child: NubifyAuthGhostButton(
                onPressed: () => _selectImage(ImageSource.gallery),
                icon: Icons.photo_library_outlined,
                label: _t('Gallery'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: NubifyAuthGhostButton(
                onPressed: () => _selectImage(ImageSource.camera),
                icon: Icons.photo_camera_outlined,
                label: _t('Camera'),
              ),
            ),
          ],
        ),

        if (hasPhoto)
          TextButton.icon(
            onPressed: () => setState(() => _image = null),
            icon: const Icon(Icons.close_rounded, size: 18),
            label: Text(_t('Remove photo')),
          ),
      ],
    );
  }

  //===================================================
  // STEP CONTENT
  //===================================================

  Widget _getStepContent() {
    switch (_currentStep) {
      case _languageStep:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final NubifyLanguage option in LanguagePreference.options)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _languageOption(option),
              ),
          ],
        );

      case _contactStep:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _intro(_t('Add your email to sign in to the app.')),
            NubifyAuthField(
              controller: _emailController,
              label: _t('Email'),
              hint: 'you@example.com',
              icon: Icons.email_outlined,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const <String>[AutofillHints.email],
              textInputAction: TextInputAction.next,
              textDirection: TextDirection.ltr,
            ),
            if (_emailError != null)
              _helper(_t(_emailError!), color: const Color(0xFFFF5C6C)),

            const SizedBox(height: 20),

            _intro(
              _t(
                "To verify that you're a student of Nahda University, enter your student mail. It ends with @nub.edu.eg.",
              ),
            ),
            NubifyAuthField(
              controller: _studentEmailController,
              label: _t('Student mail'),
              hint: 'username@nub.edu.eg',
              icon: Icons.school_outlined,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              textDirection: TextDirection.ltr,
            ),
            if (_studentEmailError != null)
              _helper(_t(_studentEmailError!), color: const Color(0xFFFF5C6C)),

            const SizedBox(height: 20),

            _intro(
              _t(
                "You can add your Egyptian phone number. It starts with 010, 011, 012 or 015. It's optional, so skip it if you don't have one.",
              ),
            ),
            _field(
              controller: _phoneController,
              hintText: 'Egyptian mobile number',
              icon: Icons.phone_android_rounded,
              keyboardType: TextInputType.phone,
              optional: true,
              autofillHints: const <String>[AutofillHints.telephoneNumber],
              action: TextInputAction.done,
              textDirection: TextDirection.ltr,
            ),
            _helper(_t('Your number stays private.')),
          ],
        );

      case _aboutStep:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _intro(_t(FullNameRules.note)),
            NubifyAuthField(
              controller: _fullNameController,
              label: _t('Full name'),
              // An example inside the box, like the student mail.
              hint: FullNameRules.example,
              icon: Icons.badge_outlined,
              keyboardType: TextInputType.name,
              autofillHints: const <String>[AutofillHints.name],
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              // English letters, so always left to right.
              textDirection: TextDirection.ltr,
            ),

            const SizedBox(height: 20),

            _intro(_t(UsernameRules.note)),
            UsernameField(
              controller: _usernameController,
              textInputAction: TextInputAction.done,
              translate: _t,
              onChanged: (UsernameCheck status) {
                if (status.isTaken != _usernameStatus.isTaken) {
                  setState(() => _usernameStatus = status);
                } else {
                  _usernameStatus = status;
                }
              },
            ),

            const SizedBox(height: 18),

            _label(_t('I am')),
            Row(
              children: <Widget>[
                _genderOption(
                  NubifyGender.male,
                  _t('Male'),
                  Icons.male_rounded,
                ),
                const SizedBox(width: 12),
                _genderOption(
                  NubifyGender.female,
                  _t('Female'),
                  Icons.female_rounded,
                ),
              ],
            ),
          ],
        );

      case _campusStep:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // The faculty is compulsory: Next stays on this
            // step until one is chosen.
            _intro(
              _t(
                'Choose your faculty. This is required: it also gives your Nubify avatar its colour.',
              ),
            ),

            FacultySelectionField(
              selectedId: _selectedFacultyId,
              otherController: _facultyController,
              onSelected: _selectFaculty,
              translate: _t,
            ),

            const SizedBox(height: 14),

            _field(
              controller: _hobbiesController,
              hintText: 'Hobby/Hobbies',
              icon: Icons.interests_outlined,
              optional: true,
              multiline: true,
            ),

            const SizedBox(height: 14),

            _field(
              controller: _quoteController,
              hintText: 'Favourite quote',
              icon: Icons.format_quote_rounded,
              optional: true,
              multiline: true,
            ),
          ],
        );

      case _passwordStep:
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            NubifyAuthField(
              controller: _passwordController,
              label: _t('Password'),
              icon: Icons.lock_outline_rounded,
              isPassword: true,
              textDirection: TextDirection.ltr,
              autofillHints: const <String>[AutofillHints.newPassword],
              textInputAction: TextInputAction.next,
            ),

            const SizedBox(height: 14),

            NubifyAuthField(
              controller: _confirmPasswordController,
              label: _t('Confirm password'),
              icon: Icons.lock_reset_rounded,
              isPassword: true,
              textDirection: TextDirection.ltr,
              autofillHints: const <String>[AutofillHints.newPassword],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _nextStep(),
            ),

            // Says straight away whether the two match.
            ListenableBuilder(
              listenable: Listenable.merge(<Listenable>[
                _passwordController,
                _confirmPasswordController,
              ]),
              builder: (BuildContext context, Widget? child) {
                final String confirm = _confirmPasswordController.text;
                if (confirm.isEmpty) {
                  return const SizedBox.shrink();
                }
                final bool match = confirm == _passwordController.text;
                return _helper(
                  _t(match ? 'Passwords match' : 'Passwords do not match'),
                  color: match
                      ? const Color(0xFF22C55E)
                      : const Color(0xFFFF5C6C),
                );
              },
            ),
          ],
        );

      case _pictureStep:
        return _pictureContent();

      default:
        return const SizedBox.shrink();
    }
  }

  //===================================================
  // SEGMENTED PROGRESS
  //===================================================

  String get _stepLabel => _t('Step {n} of {total}', <String, Object>{
    'n': _currentStep + 1,
    'total': _stepCount,
  });

  Widget _progress() {
    return Semantics(
      label: _stepLabel,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < _stepCount; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 350),
                curve: Curves.easeOutCubic,
                height: 5,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(5),
                  gradient: i <= _currentStep ? NubifyAuthColors.button : null,
                  color: i <= _currentStep ? null : _tone.glass,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  //===================================================
  // STEP CARD
  //===================================================

  Widget _stepCard() {
    final NubifyFaculty? selectedFaculty = NubifyFacultyCatalog.byId(
      _selectedFacultyId,
    );
    final bool facultyIcon =
        _currentStep == _campusStep && selectedFaculty != null;
    final IconData currentIcon = facultyIcon
        ? selectedFaculty.icon
        : _stepIcons[_currentStep];

    return NubifyAuthPanel(
      key: ValueKey<int>(_currentStep),
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: facultyIcon ? null : NubifyAuthColors.button,
                color: facultyIcon ? selectedFaculty.color : null,
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color:
                        (facultyIcon
                                ? selectedFaculty.color
                                : NubifyAuthColors.royal)
                            .withValues(alpha: 0.5),
                    blurRadius: 22,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: Icon(currentIcon, color: Colors.white, size: 28),
            ),
          ),

          const SizedBox(height: 14),

          Text(
            // The picture can be skipped, so say so.
            _currentStep == _pictureStep
                ? _t('{label} (optional)', <String, Object>{
                    'label': _t(_stepTitles[_currentStep]),
                  })
                : _t(_stepTitles[_currentStep]),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _tone.text,
              fontSize: 22,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.3,
            ),
          ),

          const SizedBox(height: 4),

          Text(
            _t(_stepSubtitles[_currentStep]),
            textAlign: TextAlign.center,
            style: TextStyle(color: _tone.muted, fontSize: 13),
          ),

          const SizedBox(height: 20),

          _getStepContent(),
        ],
      ),
    );
  }

  //===================================================
  // BUILD
  //===================================================

  @override
  Widget build(BuildContext context) {
    final bool lastStep = _currentStep == _stepCount - 1;
    final bool reduceMotion = MediaQuery.of(context).disableAnimations;
    final bool rtl = AuthText.isRtl(_language);

    return Directionality(
      // Arabic reads right to left.
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: NubifyAuthTheme(
        brightness: _brightness,
        child: Scaffold(
          body: NubifyAuthBackground(
            child: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
                    child: Column(
                      children: <Widget>[
                        //===================================================
                        // HEADER
                        //===================================================
                        NubifyAuthEntrance(
                          child: Row(
                            children: <Widget>[
                              ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.asset(
                                  NubifyAuthLogo.asset,
                                  width: 44,
                                  height: 58,
                                  fit: BoxFit.cover,
                                  semanticLabel: 'Nubify',
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      _t('Join Nubify'),
                                      style: TextStyle(
                                        color: _tone.text,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                    Text(
                                      _stepLabel,
                                      style: TextStyle(
                                        color: _tone.muted,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 16),

                        _progress(),

                        const SizedBox(height: 18),

                        //===================================================
                        // STEP CARD
                        //===================================================
                        Expanded(
                          // A little above centre looks more balanced.
                          child: Align(
                            alignment: const Alignment(0, -0.35),
                            child: SingleChildScrollView(
                              child: AnimatedSwitcher(
                                duration: Duration(
                                  milliseconds: reduceMotion ? 0 : 320,
                                ),
                                switchInCurve: Curves.easeOutCubic,
                                switchOutCurve: Curves.easeInCubic,
                                transitionBuilder:
                                    (
                                      Widget child,
                                      Animation<double> animation,
                                    ) {
                                      final bool incoming =
                                          child.key ==
                                          ValueKey<int>(_currentStep);
                                      final double from =
                                          (incoming ? 0.25 : -0.25) *
                                          (_goingBack ? -1 : 1) *
                                          (rtl ? -1 : 1);

                                      return FadeTransition(
                                        opacity: animation,
                                        child: SlideTransition(
                                          position: Tween<Offset>(
                                            begin: Offset(from, 0),
                                            end: Offset.zero,
                                          ).animate(animation),
                                          child: child,
                                        ),
                                      );
                                    },
                                child: _stepCard(),
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 14),

                        //===================================================
                        // BUTTONS
                        //===================================================
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: NubifyAuthGhostButton(
                                onPressed: _currentStep == 0
                                    ? null
                                    : _previousStep,
                                icon: Icons.arrow_back_rounded,
                                label: _t('Back'),
                              ),
                            ),

                            const SizedBox(width: 12),

                            Expanded(
                              flex: 2,
                              child: NubifyAuthButton(
                                label: lastStep
                                    ? _t('Create account')
                                    : _t('Next'),
                                icon: lastStep
                                    ? Icons.person_add_alt_1_rounded
                                    : Icons.arrow_forward_rounded,
                                loading: _isLoading || _checking,
                                onPressed:
                                    _currentStep == _aboutStep &&
                                        _usernameStatus.isTaken
                                    ? null
                                    : lastStep
                                    ? _signUpUser
                                    : _nextStep,
                              ),
                            ),
                          ],
                        ),

                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              _t('Already have an account?'),
                              style: TextStyle(color: _tone.muted),
                            ),
                            TextButton(
                              onPressed: _openLogin,
                              child: Text(_t('Log in')),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  //===================================================
  // DISPOSE
  //===================================================

  @override
  void dispose() {
    _emailController.dispose();

    _studentEmailController.dispose();

    _fullNameController.dispose();

    _usernameController.dispose();

    _passwordController.dispose();

    _confirmPasswordController.dispose();

    _facultyController.dispose();

    _phoneController.dispose();

    _hobbiesController.dispose();

    _quoteController.dispose();

    super.dispose();
  }
}
