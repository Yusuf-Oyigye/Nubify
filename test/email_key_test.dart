import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/utils/common/email_check.dart';

void main() {
  test('one Gmail inbox gives one key, however it is written', () {
    const String key = 'yusufoyigye@gmail.com';
    expect(EmailKey.of('yusufoyigye@gmail.com'), key);
    expect(EmailKey.of('Yusuf.Oyigye@gmail.com'), key);
    expect(EmailKey.of('y.u.s.u.f.oyigye@gmail.com'), key);
    expect(EmailKey.of('yusufoyigye+nubify2@gmail.com'), key);
    expect(EmailKey.of(' yusuf.oyigye+x@googlemail.com '), key);
  });

  test('other inboxes keep their dots and plus signs', () {
    expect(EmailKey.of('yusuf.oyigye@yahoo.com'), 'yusuf.oyigye@yahoo.com');
    expect(EmailKey.of('a+b@outlook.com'), 'a+b@outlook.com');
    expect(EmailKey.of('Someone@NUB.edu.eg'), 'someone@nub.edu.eg');
  });

  test('different Gmail inboxes stay different', () {
    expect(EmailKey.of('yusufoyigye@gmail.com'), isNot(EmailKey.of('yusufoyigye1@gmail.com')));
  });
}
