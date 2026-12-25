import 'package:flutter_test/flutter_test.dart';
import 'package:patrik_mobile/link.dart';
import 'package:patrik_mobile/main.dart';

void main() {
  test('trusted credentials are distinct from short-lived sessions', () {
    final l = Link.parse(
      'P10|192.168.1.7|AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=|${"z" * 43}',
    );
    expect(l.trusted, true);
    expect(l.fingerprint, '000000000000');
    l.key = 'transient';
    expect(l.stored.contains('transient'), false);
    expect(l.stored.startsWith('P10|'), true);
  });
  test('only private QR addresses', () {
    final pin = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=';
    final key = 'A' * 32;
    expect(Link.parse('P9|192.168.1.10|$pin|$key').host, '192.168.1.10');
    for (final value in [
      'P9|8.8.8.8|$pin|$key',
      'P9|192.168.1.10|invalid|$key',
      'P9|192.168.1.10|$pin|x',
    ]) {
      expect(() => Link.parse(value), throwsFormatException);
    }
  });
  testWidgets('login options and setup status', (tester) async {
    await tester.pumpWidget(const Patrik());
    await tester.pumpAndSettle();
    expect(find.text('Sign in with Google'), findsOneWidget);
    expect(find.text('Pair with laptop QR'), findsOneWidget);
    expect(find.text('Pair without QR'), findsOneWidget);
    expect(pages.toSet().length, 22);
  });
}
