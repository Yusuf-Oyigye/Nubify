import 'package:flutter_test/flutter_test.dart';
import 'package:nubify/models/trends/nub_trend.dart';

// NUB Trend's People tab matches a topic's words against
// the name words the server keeps on each profile.
void main() {
  test('a phrase gives its words', () {
    expect(nubTrendNameWords('Yusuf Oyigye'), <String>['yusuf', 'oyigye']);
  });

  test('a hashtag is split into words', () {
    expect(nubTrendNameWords('#YusufOyigye'), <String>['yusuf', 'oyigye']);
    expect(nubTrendNameWords('#Welbeck'), <String>['welbeck']);
  });

  test('one-letter pieces and repeats are dropped', () {
    expect(nubTrendNameWords('A Oyigye oyigye'), <String>['oyigye']);
  });
}
