import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/utils/profile/name_transliteration.dart';

void main() {
  test('Arabic names: Arabic readers see Arabic, everyone else English letters', () {
    expect(NubifyNames.display('يوسف محمد', 'ar'), 'يوسف محمد');
    for (final String viewer in <String>['en', 'fr', 'ha', 'yo', 'hi']) {
      expect(NubifyNames.display('يوسف محمد', viewer), 'Yusuf Muhammad', reason: viewer);
    }
    expect(NubifyNames.display('أحمد عبد الرحمن', 'en'), 'Ahmed Abdulrahman');
    expect(NubifyNames.display('عبدالله السيد', 'en'), 'Abdullah El-Sayed');
    expect(NubifyNames.display('فاطمة الزهراء', 'en'), 'Fatima El-Zahraa');
    expect(NubifyNames.display('علاء نور الدين', 'en'), 'Alaa Nour Eldin');
    expect(NubifyNames.display('مريم', 'fr'), 'Maryam');
    // A name not in the list is spelt letter by letter.
    expect(NubifyNames.display('كرار', 'en'), 'Karar');
  });

  test('Hindi names: Hindi readers see Hindi, everyone else English letters', () {
    expect(NubifyNames.display('प्रिया शर्मा', 'hi'), 'प्रिया शर्मा');
    expect(NubifyNames.display('प्रिया शर्मा', 'en'), 'Priya Sharma');
    expect(NubifyNames.display('राहुल', 'ar'), 'Rahul');
    expect(NubifyNames.display('संजय', 'en'), 'Sanjay');
  });

  test('Yoruba, Hausa and French marks show only to their readers', () {
    expect(NubifyNames.display('Adéwálé Ọláolúwa', 'yo'), 'Adéwálé Ọláolúwa');
    expect(NubifyNames.display('Adéwálé Ọláolúwa', 'en'), 'Adewale Olaoluwa');
    expect(NubifyNames.display('Ƙabir Ɗanjuma', 'ha'), 'Ƙabir Ɗanjuma');
    expect(NubifyNames.display('Ƙabir Ɗanjuma', 'ar'), 'Kabir Danjuma');
    expect(NubifyNames.display('Hélène Dubois', 'fr'), 'Hélène Dubois');
    expect(NubifyNames.display('Hélène Dubois', 'en'), 'Helene Dubois');
  });

  test('English names look the same to everyone', () {
    for (final String viewer in <String>['en', 'ar', 'fr', 'ha', 'yo', 'hi']) {
      expect(NubifyNames.display('Yusuf Oyigye', viewer), 'Yusuf Oyigye');
    }
    expect(NubifyNames.languageOf('Yusuf'), 'en');
    expect(NubifyNames.languageOf('يوسف'), 'ar');
  });
}
