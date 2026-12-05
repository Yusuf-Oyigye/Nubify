import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/utils/auth/student_email.dart';
import 'package:nubify/utils/common/email_check.dart';
import 'package:nubify/utils/profile/full_name_rules.dart';
import 'package:nubify/utils/profile/username_rules.dart';

void main() {
  group('UsernameRules.validate', () {
    test('accepts valid usernames', () {
      for (final String name in <String>[
        'muhammad',
        'abc',
        'yusuf_o',
        'a1b2c3',
        'nub_student_2026',
        'abcdefghijklmnopqrst', // 20
        'name_',
      ]) {
        expect(UsernameRules.validate(name), isNull, reason: name);
      }
    });

    test('gives the right message for each broken rule', () {
      expect(UsernameRules.validate(''), UsernameRules.tooShort);
      expect(UsernameRules.validate('ab'), UsernameRules.tooShort);
      expect(
        UsernameRules.validate('abcdefghijklmnopqrstu'),
        UsernameRules.tooLong,
      );
      expect(UsernameRules.validate('1abc'), UsernameRules.mustStartWithLetter);
      expect(UsernameRules.validate('_abc'), UsernameRules.mustStartWithLetter);
      expect(UsernameRules.validate('ab__c'), UsernameRules.doubleUnderscore);
    });

    test('blocks capitals, periods, spaces, symbols, emojis and Arabic', () {
      for (final String name in <String>[
        'Muhammad',
        'yusuf.o',
        '.abc',
        'abc.',
        'ab c',
        'ab-c',
        'ab!c',
        r'ab$c',
        'ab%c',
        'ab&c',
        'ab*c',
        'ab+c',
        'ab/c',
        'abc😀',
        'محمد',
        'ab@c',
      ]) {
        expect(
          UsernameRules.validate(name),
          UsernameRules.invalidCharacters,
          reason: name,
        );
      }
    });

    test('ignores a typed leading @', () {
      expect(UsernameRules.validate('@muhammad'), isNull);
      expect(UsernameRules.clean('@@muhammad'), 'muhammad');
    });
  });

  test('usernames are case-insensitive', () {
    expect(UsernameRules.normalize('MUHAMMAD'), 'muhammad');
    expect(UsernameRules.normalize(' Muhammad '), 'muhammad');
    expect(UsernameRules.normalize('@Muhammad'), 'muhammad');
  });

  test('display adds @ once', () {
    expect(UsernameRules.at('yusuf'), '@yusuf');
    expect(UsernameRules.at('@yusuf'), '@yusuf');
    expect(UsernameRules.at(''), '');
  });

  test('suggestions are always valid', () {
    for (final String seed in <String>[
      'John.Doe99',
      '123abc',
      'a..b__c.',
      'ح',
      'very.long.email.name.that.keeps.going',
    ]) {
      final String suggestion = UsernameRules.suggestFrom(seed);
      expect(
        suggestion.isEmpty || UsernameRules.isValid(suggestion),
        isTrue,
        reason: '$seed -> $suggestion',
      );
    }
  });

  group('EmailCheck.validateFormat', () {
    test('accepts normal emails', () {
      expect(EmailCheck.validateFormat('student@nub.edu.eg'), isNull);
      expect(EmailCheck.validateFormat('a.b+c@gmail.com'), isNull);
    });

    test('rejects broken emails', () {
      expect(EmailCheck.validateFormat(''), isNotNull);
      expect(EmailCheck.validateFormat('studentgmail.com'), contains('@'));
      expect(EmailCheck.validateFormat('a@b'), isNotNull);
      expect(EmailCheck.validateFormat('a@@gmail.com'), isNotNull);
      expect(EmailCheck.validateFormat('a b@gmail.com'), isNotNull);
      expect(EmailCheck.validateFormat('a..b@gmail.com'), isNotNull);
    });

    test('suggests a fix for common typos', () {
      expect(
        EmailCheck.validateFormat('yusuf@gmial.com'),
        'Did you mean yusuf@gmail.com?',
      );
    });
  });

  group('FullNameRules.validate', () {
    test('accepts English letters with name marks', () {
      for (final String name in <String>[
        'Yusuf Oyigye',
        'yusuf oyigye',
        'YUSUF MUHAMMAD',
        "Mary O'Neil",
        'Ya’u Musa',
        'Abdul-Aziz Jr.',
      ]) {
        expect(FullNameRules.validate(name), isNull, reason: name);
      }
    });

    test('blocks other alphabets, accents, numbers, emojis and symbols', () {
      for (final String name in <String>[
        'محمد عبد الرحمن',
        'प्रिया शर्मा',
        'Adéwálé Ọláolúwa',
        'Ƙabir Ɗanjuma',
        'Hélène Dubois',
        'Yusuf 2',
        'Yusuf ✨',
        'Yusuf@nub',
        'Yusuf_O',
        'Yusuf #1',
      ]) {
        expect(
          FullNameRules.validate(name),
          FullNameRules.invalidCharacters,
          reason: name,
        );
      }
      expect(FullNameRules.validate('   '), FullNameRules.empty);
      expect(FullNameRules.validate("- '"), FullNameRules.needsLetter);
      expect(FullNameRules.validate('a' * 61), FullNameRules.tooLong);
    });

    test('tidies spaces', () {
      expect(FullNameRules.clean('  Yusuf   Oyigye '), 'Yusuf Oyigye');
    });
  });

  group('StudentEmail.validate', () {
    test('accepts Nahda student mails', () {
      expect(StudentEmail.validate('yusuf@nub.edu.eg'), isNull);
      expect(StudentEmail.validate(' Yusuf.Oyigye2026@NUB.edu.eg '), isNull);
      expect(StudentEmail.clean(' Yusuf@NUB.edu.eg '), 'yusuf@nub.edu.eg');
    });

    test('blocks other mails', () {
      expect(StudentEmail.validate(''), StudentEmail.empty);
      expect(StudentEmail.validate('yusuf@gmail.com'), StudentEmail.wrongDomain);
      expect(StudentEmail.validate('yusuf'), StudentEmail.wrongDomain);
      expect(StudentEmail.validate('yusuf@nub.edu.eg.com'), StudentEmail.wrongDomain);
      expect(StudentEmail.validate('@nub.edu.eg'), StudentEmail.invalid);
      expect(StudentEmail.validate('a b@nub.edu.eg'), StudentEmail.invalid);
      expect(StudentEmail.validate('a..b@nub.edu.eg'), StudentEmail.invalid);
      expect(StudentEmail.validate('yusuf@sub.nub.edu.eg'), StudentEmail.wrongDomain);
    });
  });
}
