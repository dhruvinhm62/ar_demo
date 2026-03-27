import 'package:flutter_test/flutter_test.dart';
import 'package:ar_demo/main.dart';

void main() {
  testWidgets('App renders without crashing', (WidgetTester tester) async {
    // Build the app
    await tester.pumpWidget(const ArDemoApp());

    // Allow frames to settle
    await tester.pump();

    // The home screen should show the "AR Demo" title
    expect(find.text('AR Demo'), findsOneWidget);
  });
}
