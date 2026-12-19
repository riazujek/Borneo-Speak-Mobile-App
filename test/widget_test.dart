import 'package:flutter_test/flutter_test.dart';
import 'package:borneo_speak/main.dart';

void main() {
  testWidgets('App should boot up successfully', (WidgetTester tester) async {
    // Build our app and trigger a frame.
    // We replaced the default MyApp() with your custom BorneoSpeakApp()
    await tester.pumpWidget(const BorneoSpeakApp());

    // Verify that the engine status text appears on screen
    expect(find.textContaining('SYSTEM'), findsOneWidget);
  });
}
