import 'package:flutter/widgets.dart';

import '../../services/common/language_preference.dart';

//===================================================
// NAMES IN THE READER'S LETTERS
//
// A full name is shown as written to people who read
// that language, and in English letters (transliterated,
// not translated) to everyone else:
// - يوسف محمد → Arabic readers see يوسف محمد; everyone
//   else sees Yusuf Muhammad.
// - प्रिया शर्मा → Hindi readers see it in Hindi; everyone
//   else sees Priya Sharma.
// - Adéwálé, Ɗanjuma, Hélène → Yoruba, Hausa and French
//   readers see the marks; everyone else sees Adewale,
//   Danjuma, Helene.
// - Plain English names look the same to everyone.
// The saved name never changes; only what is shown.
//===================================================

abstract final class NubifyNames {
  static final Map<String, String> _cache = <String, String>{};

  /// [name] as a reader of [viewerLanguage] (app language
  /// code, e.g. 'ar') should see it.
  static String display(String name, [String? viewerLanguage]) {
    final String viewer = viewerLanguage ?? AppLanguage.code.value;
    if (name.isEmpty) return name;
    final String key = '$viewer\u0000$name';
    final String? cached = _cache[key];
    if (cached != null) return cached;

    final List<String> words = name.split(' ');
    final List<String> shown = <String>[];
    for (int i = 0; i < words.length; i++) {
      String word = words[i];

      // "عبد الرحمن" is one name: Abdulrahman.
      if (_isArabic(word) &&
          viewer != 'ar' &&
          _normalize(word) == 'عبد' &&
          i + 1 < words.length &&
          _normalize(words[i + 1]).startsWith('ال')) {
        word = '$word${words[i + 1]}';
        i++;
      }

      shown.add(_word(word, viewer));
    }

    final String result = shown.join(' ');
    if (_cache.length > 4000) _cache.clear();
    return _cache[key] = result;
  }

  /// The language a name is written in: 'ar', 'hi', 'ha',
  /// 'yo', 'fr', or 'en' for plain English letters.
  static String languageOf(String name) {
    if (_isArabic(name)) return 'ar';
    if (_isDevanagari(name)) return 'hi';
    return _latinLanguage(name);
  }

  static String _word(String word, String viewer) {
    if (word.isEmpty) return word;
    if (_isArabic(word)) {
      return viewer == 'ar' ? word : _arabicToLatin(word);
    }
    if (_isDevanagari(word)) {
      return viewer == 'hi' ? word : _devanagariToLatin(word);
    }
    final String language = _latinLanguage(word);
    if (language == 'en' || language == viewer) return word;
    return _foldLatin(word);
  }

  //=================================================
  // SCRIPTS
  //=================================================

  static final RegExp _arabic = RegExp(
    r'[؀-ۿݐ-ݿࢠ-ࣿﭐ-﷿ﹰ-﻿]',
  );
  static final RegExp _devanagari = RegExp(r'[ऀ-ॿ]');
  static final RegExp _hausa = RegExp(r'[ɓɗƙƴƁƊƘƳ]');
  static final RegExp _yoruba = RegExp(r'[ẹọṣẸỌṢáíóúńÁÍÓÚŃ̀-ͯ]');
  static final RegExp _french = RegExp(r'[éèêëàâçîïôûùüÿœæÉÈÊËÀÂÇÎÏÔÛÙÜŸŒÆ]');

  static bool _isArabic(String text) => _arabic.hasMatch(text);
  static bool _isDevanagari(String text) => _devanagari.hasMatch(text);

  static String _latinLanguage(String text) {
    if (_hausa.hasMatch(text)) return 'ha';
    if (_yoruba.hasMatch(text)) return 'yo';
    if (_french.hasMatch(text)) return 'fr';
    return 'en';
  }

  //=================================================
  // LATIN LETTERS WITH MARKS → PLAIN LETTERS
  //=================================================

  static const Map<String, String> _plain = <String, String>{
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ā': 'a',
    'À': 'A', 'Á': 'A', 'Â': 'A', 'Ã': 'A', 'Ä': 'A', 'Å': 'A', 'Ā': 'A',
    'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ē': 'e', 'ẹ': 'e',
    'È': 'E', 'É': 'E', 'Ê': 'E', 'Ë': 'E', 'Ē': 'E', 'Ẹ': 'E',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ī': 'i',
    'Ì': 'I', 'Í': 'I', 'Î': 'I', 'Ï': 'I', 'Ī': 'I',
    'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o', 'ō': 'o', 'ọ': 'o',
    'Ò': 'O', 'Ó': 'O', 'Ô': 'O', 'Õ': 'O', 'Ö': 'O', 'Ō': 'O', 'Ọ': 'O',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u',
    'Ù': 'U', 'Ú': 'U', 'Û': 'U', 'Ü': 'U', 'Ū': 'U',
    'ñ': 'n', 'ń': 'n', 'Ñ': 'N', 'Ń': 'N',
    'ç': 'c', 'Ç': 'C', 'ṣ': 's', 'Ṣ': 'S',
    'ÿ': 'y', 'Ÿ': 'Y', 'œ': 'oe', 'Œ': 'Oe', 'æ': 'ae', 'Æ': 'Ae',
    'ɓ': 'b', 'Ɓ': 'B', 'ɗ': 'd', 'Ɗ': 'D', 'ƙ': 'k', 'Ƙ': 'K',
    'ƴ': 'y', 'Ƴ': 'Y',
  };

  static final RegExp _combining = RegExp(r'[̀-ͯ]');

  static String _foldLatin(String word) {
    final StringBuffer out = StringBuffer();
    for (final int rune in word.replaceAll(_combining, '').runes) {
      final String char = String.fromCharCode(rune);
      out.write(_plain[char] ?? char);
    }
    return out.toString();
  }

  //=================================================
  // ARABIC → ENGLISH LETTERS
  //
  // Names are looked up first (Arabic leaves most
  // vowels unwritten, so letters alone cannot spell
  // Muhammad); unknown words are spelt letter by letter.
  //=================================================

  static final RegExp _harakat = RegExp(r'[ً-ٰٟـ]');

  /// Same letter whatever its hamza or ending form.
  static String _normalize(String word) => word
      .replaceAll(_harakat, '')
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll('ء', '');

  static String _arabicToLatin(String word) {
    final String bare = word.replaceAll(_harakat, '');
    final String key = _normalize(bare);

    // Exact spelling first (علاء Alaa vs علا Ola), then any form.
    final String? known = _arabicNames[bare] ?? _arabicNames[key];
    if (known != null) return known;

    // عبدالله, عبدالرحمن, عبدالعزيز …
    if (key.startsWith('عبدال') && key.length > 5) {
      final String rest = key.substring(5);
      if (rest == 'له' || rest == 'لاه') return 'Abdullah';
      return 'Abdul${_spell(rest).toLowerCase()}';
    }
    if (key.startsWith('ابو') && key.length > 3) {
      return 'Abu ${_capital(_arabicToLatin(bare.substring(3)))}';
    }
    // The article: السيد → El-Sayed, الشريف → El-Sharif.
    if (key.startsWith('ال') && key.length > 3) {
      final String rest = key.substring(2);
      return 'El-${_capital(_arabicNames[rest] ?? _spell(rest))}';
    }
    return _capital(_spell(key));
  }

  static const Map<String, String> _consonants = <String, String>{
    'ب': 'b', 'ت': 't', 'ث': 'th', 'ج': 'j', 'ح': 'h', 'خ': 'kh',
    'د': 'd', 'ذ': 'dh', 'ر': 'r', 'ز': 'z', 'س': 's', 'ش': 'sh',
    'ص': 's', 'ض': 'd', 'ط': 't', 'ظ': 'z', 'غ': 'gh', 'ف': 'f',
    'ق': 'q', 'ك': 'k', 'ل': 'l', 'م': 'm', 'ن': 'n', 'ه': 'h',
    'پ': 'p', 'چ': 'ch', 'ڤ': 'v', 'گ': 'g',
  };

  /// Letter by letter, with an "a" where Arabic leaves a
  /// vowel unwritten between two consonants.
  static String _spell(String key) {
    final List<String> parts = <String>[];
    final List<bool> vowel = <bool>[];
    final List<String> chars = key.split('');
    for (int i = 0; i < chars.length; i++) {
      final String c = chars[i];
      final bool first = parts.isEmpty;
      final bool afterVowel = vowel.isNotEmpty && vowel.last;
      final bool last = i == chars.length - 1;
      switch (c) {
        case 'ا':
          if (!(afterVowel && parts.last == 'a')) {
            parts.add('a');
            vowel.add(true);
          }
        case 'ع':
          if (first) {
            parts.add('a');
            vowel.add(true);
          } else if (!afterVowel) {
            parts.add('a');
            vowel.add(true);
          }
        case 'و':
          parts.add(first || afterVowel ? 'w' : 'u');
          vowel.add(!(first || afterVowel));
        case 'ي':
          parts.add(first || afterVowel ? 'y' : (last ? 'y' : 'i'));
          vowel.add(!(first || afterVowel) && !last);
        case 'ه':
          // A final ة/ه after a consonant sounds "a".
          if (last && !afterVowel && !first) {
            parts.add('a');
            vowel.add(true);
          } else {
            parts.add('h');
            vowel.add(false);
          }
        default:
          final String? sound = _consonants[c];
          if (sound == null) continue;
          // Unwritten vowel between two consonants.
          if (!first && !afterVowel) {
            parts.add('a');
            vowel.add(true);
          }
          parts.add(sound);
          vowel.add(false);
      }
    }
    return parts.join();
  }

  static String _capital(String word) =>
      word.isEmpty ? word : word[0].toUpperCase() + word.substring(1);

  // Normalised Arabic spelling → usual English spelling.
  static const Map<String, String> _arabicNames = <String, String>{
    // Men
    'محمد': 'Muhammad', 'احمد': 'Ahmed', 'محمود': 'Mahmoud', 'مصطفي': 'Mustafa',
    'يوسف': 'Yusuf', 'ابراهيم': 'Ibrahim', 'اسماعيل': 'Ismail', 'عمر': 'Omar',
    'علي': 'Ali', 'حسن': 'Hassan', 'حسين': 'Hussein', 'خالد': 'Khaled',
    'عمرو': 'Amr', 'طارق': 'Tarek', 'كريم': 'Karim', 'حمزه': 'Hamza',
    'زياد': 'Ziad', 'ياسين': 'Yassin', 'يحيي': 'Yahya', 'ادم': 'Adam',
    'ادهم': 'Adham', 'اسامه': 'Osama', 'ايمن': 'Ayman', 'باسم': 'Bassem',
    'بلال': 'Bilal', 'جمال': 'Jamal', 'حازم': 'Hazem', 'حسام': 'Hossam',
    'حمدي': 'Hamdy', 'خليل': 'Khalil', 'رامي': 'Rami', 'رضا': 'Reda',
    'سامي': 'Sami', 'سعيد': 'Saeed', 'سعد': 'Saad', 'سليمان': 'Suleiman',
    'سمير': 'Samir', 'شريف': 'Sherif', 'صالح': 'Saleh', 'صلاح': 'Salah',
    'طه': 'Taha', 'عادل': 'Adel', 'عاطف': 'Atef', 'عامر': 'Amer',
    'عبده': 'Abdo', 'عثمان': 'Othman', 'عصام': 'Essam', 'علا': 'Ola',
    'علاء': 'Alaa', 'عماد': 'Emad', 'عيسي': 'Issa',
    'فارس': 'Fares', 'فادي': 'Fady', 'فواد': 'Fouad', 'فتحي': 'Fathy',
    'فهد': 'Fahd', 'ماجد': 'Majed', 'مالك': 'Malik', 'مازن': 'Mazen',
    'مجدي': 'Magdy', 'محسن': 'Mohsen', 'مراد': 'Murad', 'مروان': 'Marwan',
    'معاذ': 'Moaz', 'منير': 'Mounir', 'موسي': 'Musa', 'مومن': 'Moamen',
    'نادر': 'Nader', 'ناصر': 'Nasser', 'نبيل': 'Nabil', 'نصر': 'Nasr',
    'هاني': 'Hany', 'هشام': 'Hisham', 'هيثم': 'Haitham', 'وايل': 'Wael',
    'وليد': 'Walid', 'ياسر': 'Yasser', 'يونس': 'Yunus', 'انس': 'Anas',
    'ايهاب': 'Ehab', 'بكر': 'Bakr', 'ثامر': 'Thamer', 'جابر': 'Jaber',
    'جلال': 'Jalal', 'حامد': 'Hamed', 'حمد': 'Hamad', 'رايد': 'Raed',
    'رشيد': 'Rashid', 'رياض': 'Riyad', 'زكريا': 'Zakaria', 'زين': 'Zein',
    'سلمان': 'Salman', 'سيف': 'Saif', 'شادي': 'Shady', 'صابر': 'Saber',
    'ضيا': 'Diaa', 'عزيز': 'Aziz', 'عمار': 'Ammar', 'غسان': 'Ghassan',
    'فيصل': 'Faisal', 'قاسم': 'Qasim', 'كمال': 'Kamal', 'لوي': 'Louay',
    'مهدي': 'Mahdi', 'مهند': 'Mohannad', 'ممدوح': 'Mamdouh', 'منصور': 'Mansour',
    'نور': 'Nour', 'نوح': 'Nuh', 'هادي': 'Hadi', 'هارون': 'Harun',
    'وسام': 'Wesam', 'يزيد': 'Yazid', 'يعقوب': 'Yaqub', 'ايوب': 'Ayyub',
    'ادريس': 'Idris', 'اسحاق': 'Ishaq', 'سليم': 'Selim', 'رمضان': 'Ramadan',
    'رجب': 'Rajab', 'شعبان': 'Shaaban', 'عيد': 'Eid', 'عرفه': 'Arafa',
    'سيد': 'Sayed', 'السيد': 'El-Sayed', 'امين': 'Amin', 'امير': 'Amir',
    'انور': 'Anwar', 'اشرف': 'Ashraf', 'اكرم': 'Akram', 'اسلام': 'Islam',
    'بها': 'Bahaa', 'تامر': 'Tamer', 'توفيق': 'Tawfiq', 'جمعه': 'Jumaa',
    'حماده': 'Hamada', 'خيري': 'Khairy', 'رافت': 'Raafat', 'رفعت': 'Refaat',
    'زكي': 'Zaki', 'سامح': 'Sameh', 'سراج': 'Siraj', 'شوقي': 'Shawky',
    'صبري': 'Sabry', 'عاصم': 'Asem', 'عزت': 'Ezzat', 'فاروق': 'Farouk',
    'كامل': 'Kamel', 'لطفي': 'Lotfy', 'ماهر': 'Maher', 'مدحت': 'Medhat',
    'مختار': 'Mokhtar', 'مسعود': 'Masoud', 'مهاب': 'Mohab', 'نبيه': 'Nabih',
    'نجيب': 'Najib', 'وجدي': 'Wagdy', 'عبد': 'Abd', 'عبدالله': 'Abdullah',
    'الدين': 'Eldin', 'ابن': 'Ibn', 'بن': 'Bin', 'بنت': 'Bint',
    'ابو': 'Abu', 'حجازي': 'Hegazy', 'ناجي': 'Nagy', 'مرسي': 'Morsy',
    'فرج': 'Farag', 'عطيه': 'Attia', 'سالم': 'Salem',
    'عوض': 'Awad',
    'شحاته': 'Shehata', 'منتصر': 'Montaser', 'معتز': 'Moataz', 'عبدالرحمن': 'Abdulrahman',
    'عبدالعزيز': 'Abdulaziz', 'عبدالملك': 'Abdulmalik', 'عبدالحميد': 'Abdulhamid',
    'عبدالفتاح': 'Abdelfattah', 'عبدالرحيم': 'Abdulrahim', 'عبدالكريم': 'Abdulkarim',
    'عبدالقادر': 'Abdulqadir', 'عبدالمنعم': 'Abdelmoneim', 'عبدالسلام': 'Abdulsalam',
    'عبدالحليم': 'Abdelhalim', 'عبدالباسط': 'Abdelbasset', 'عبدالناصر': 'Abdelnasser',
    'عبدالوهاب': 'Abdelwahab', 'عبداللطيف': 'Abdellatif', 'عبدالمجيد': 'Abdelmajid',
    'عبدالجليل': 'Abdeljalil', 'عبدالغني': 'Abdelghani', 'عبدالحكيم': 'Abdelhakim',
    // Women
    'فاطمه': 'Fatima', 'عايشه': 'Aisha', 'مريم': 'Maryam', 'خديجه': 'Khadija',
    'زينب': 'Zainab', 'سلمي': 'Salma', 'ساره': 'Sara', 'يسرا': 'Yousra',
    'ايه': 'Aya', 'اسرا': 'Esraa', 'اسما': 'Asmaa', 'اميره': 'Amira',
    'امل': 'Amal', 'اميمه': 'Omaima', 'ايمان': 'Iman', 'بسمه': 'Basma',
    'جني': 'Jana', 'جنه': 'Janna', 'جميله': 'Jamila', 'حبيبه': 'Habiba',
    'حنان': 'Hanan', 'حنين': 'Haneen', 'دعا': 'Doaa', 'دينا': 'Dina',
    'رانيا': 'Rania', 'رحمه': 'Rahma', 'رنا': 'Rana', 'روان': 'Rawan',
    'ريم': 'Reem', 'ريهام': 'Reham', 'زهرا': 'Zahraa', 'سمر': 'Samar',
    'سميه': 'Sumaya', 'سهي': 'Soha', 'شروق': 'Shorouk', 'شهد': 'Shahd',
    'شيما': 'Shaimaa', 'صفا': 'Safaa', 'ضحي': 'Doha', 'عبير': 'Abeer',
    'غاده': 'Ghada', 'فرح': 'Farah', 'لينا': 'Lina', 'ليلي': 'Laila',
    'مروه': 'Marwa', 'منه': 'Menna', 'مني': 'Mona', 'مها': 'Maha',
    'ملك': 'Malak', 'ميار': 'Mayar', 'ندي': 'Nada', 'نسمه': 'Nesma',
    'نهي': 'Noha', 'نوران': 'Nouran', 'نورهان': 'Nourhan', 'هاجر': 'Hajar',
    'هبه': 'Heba', 'هدي': 'Huda', 'هند': 'Hind', 'وفا': 'Wafaa',
    'ياسمين': 'Yasmin', 'يمني': 'Yomna', 'اسيل': 'Aseel', 'الا': 'Alaa',
    'بسنت': 'Basant', 'تسنيم': 'Tasneem', 'جودي': 'Judy', 'حلا': 'Hala',
    'رقيه': 'Ruqayya', 'رهف': 'Rahaf', 'سجي': 'Saja', 'سندس': 'Sondos',
    'شيرين': 'Shereen', 'عفاف': 'Afaf', 'فريده': 'Farida', 'لمي': 'Lama',
    'مي': 'Mai', 'نادين': 'Nadine', 'نجلا': 'Naglaa', 'نجوي': 'Nagwa',
    'نيره': 'Nayera', 'هاله': 'Hala', 'هنا': 'Hana', 'وعد': 'Waad',
    'ولا': 'Walaa', 'يارا': 'Yara', 'نسرين': 'Nesreen', 'عزه': 'Azza',
    'سعاد': 'Souad', 'سنا': 'Sanaa', 'صباح': 'Sabah', 'فاتن': 'Faten',
    'ماجده': 'Magda', 'نبيله': 'Nabila', 'نعمه': 'Neama', 'هيام': 'Hiyam',
    'امينه': 'Amina', 'حوا': 'Hawa', 'رحاب': 'Rehab', 'زينه': 'Zeina',
    'سهام': 'Siham', 'ابتسام': 'Ebtisam', 'امنه': 'Amna', 'بشري': 'Bushra',
    'خلود': 'Kholoud', 'دلال': 'Dalal', 'اروي': 'Arwa', 'لجين': 'Lujain',
    'جنا': 'Jana', 'ريتاج': 'Ritaj', 'رزان': 'Razan', 'سلسبيل': 'Salsabil',
  };

  //=================================================
  // HINDI (DEVANAGARI) → ENGLISH LETTERS
  //
  // Devanagari writes its vowels, so letter rules work
  // well: प्रिया शर्मा → Priya Sharma.
  //=================================================

  static const Map<String, String> _deva = <String, String>{
    'क': 'k', 'ख': 'kh', 'ग': 'g', 'घ': 'gh', 'ङ': 'n',
    'च': 'ch', 'छ': 'chh', 'ज': 'j', 'झ': 'jh', 'ञ': 'n',
    'ट': 't', 'ठ': 'th', 'ड': 'd', 'ढ': 'dh', 'ण': 'n',
    'त': 't', 'थ': 'th', 'द': 'd', 'ध': 'dh', 'न': 'n',
    'प': 'p', 'फ': 'ph', 'ब': 'b', 'भ': 'bh', 'म': 'm',
    'य': 'y', 'र': 'r', 'ल': 'l', 'व': 'v', 'श': 'sh',
    'ष': 'sh', 'स': 's', 'ह': 'h', 'ळ': 'l',
    'क़': 'q', 'ख़': 'kh', 'ग़': 'gh', 'ज़': 'z', 'ड़': 'r',
    'ढ़': 'rh', 'फ़': 'f', 'य़': 'y',
  };

  static const Map<String, String> _devaVowels = <String, String>{
    'अ': 'a', 'आ': 'a', 'इ': 'i', 'ई': 'i', 'उ': 'u', 'ऊ': 'u',
    'ऋ': 'ri', 'ए': 'e', 'ऐ': 'ai', 'ओ': 'o', 'औ': 'au', 'ऑ': 'o',
  };

  static const Map<String, String> _devaSigns = <String, String>{
    'ा': 'a', 'ि': 'i', 'ी': 'i', 'ु': 'u', 'ू': 'u', 'ृ': 'ri',
    'े': 'e', 'ै': 'ai', 'ो': 'o', 'ौ': 'au', 'ॉ': 'o',
  };

  static String _devanagariToLatin(String word) {
    final List<String> chars = word.split('');
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < chars.length; i++) {
      String c = chars[i];
      // A consonant with the nukta dot is one sound.
      if (i + 1 < chars.length && chars[i + 1] == '़') {
        c = '$c़';
        i++;
      }
      final String? consonant = _deva[c];
      if (consonant != null) {
        out.write(consonant);
        final String next = i + 1 < chars.length ? chars[i + 1] : '';
        if (_devaSigns.containsKey(next) || next == '्') {
          continue;
        }
        // The built-in "a", dropped at the end of a word.
        final bool wordEnd = i + 1 >= chars.length || !_isDevanagari(next) ||
            next == 'ं' || next == 'ँ' || next == 'ः';
        if (!wordEnd || i == 0) {
          out.write('a');
        } else if (next == 'ं' || next == 'ँ') {
          out.write('a');
        }
        continue;
      }
      final String? vowel = _devaVowels[c] ?? _devaSigns[c];
      if (vowel != null) {
        out.write(vowel);
        continue;
      }
      if (c == 'ं' || c == 'ँ') {
        out.write('n');
      } else if (c == 'ः') {
        out.write('h');
      } else if (c == '्') {
        // No vowel after this consonant.
      } else if (!_isDevanagari(c)) {
        out.write(c);
      }
    }
    return _capital(out.toString());
  }
}

extension NubifyNameContext on BuildContext {
  /// A person's full name as this reader should see it
  /// (see [NubifyNames]).
  String personName(String name) => NubifyNames.display(
    name,
    Localizations.maybeLocaleOf(this)?.languageCode ?? AppLanguage.code.value,
  );
}
