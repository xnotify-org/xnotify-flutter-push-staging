import 'package:flutter_test/flutter_test.dart';
import 'package:xnotify_push_example/main.dart';

void main() {
  testWidgets('without a key the app opens and says so', (tester) async {
    await tester.pumpWidget(const ExampleApp());
    expect(find.textContaining('No property ID'), findsOneWidget);
  });
}
