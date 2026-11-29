import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_viewer/app_theme.dart';
import 'package:football_viewer/design/noellyne_shaders.dart';
import 'package:football_viewer/screens/splash_screen.dart';
import 'package:football_viewer/screens/welcome_page.dart';

void main() {
  testWidgets('NoellyneSplash renders cleanly in dark and light themes',
      (tester) async {
    for (final theme in [AppTheme.dark(), AppTheme.light()]) {
      await tester.pumpWidget(
        MaterialApp(theme: theme, home: const NoellyneSplash()),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(NoellyneGrainient), findsOneWidget);
      expect(find.byType(NoellyneGradientAscii), findsOneWidget);
      expect(find.byType(DecodeText), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('WelcomePage GradientASCII hero handles tap & drag cleanly',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: WelcomePage(onDone: () {}),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));

    final ascii = find.byType(NoellyneGradientAscii);
    expect(ascii, findsOneWidget);
    await tester.tapAt(const Offset(180, 140));
    await tester.dragFrom(const Offset(100, 140), const Offset(120, 20));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.text('Start watching'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
