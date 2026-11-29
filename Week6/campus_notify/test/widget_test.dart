import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:campus_notify/features/announcements/presentation/pages/home_page.dart';
import 'package:campus_notify/features/auth/presentation/pages/login_page.dart';

void main() {
  testWidgets('menampilkan halaman login', (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: LoginPage())),
    );

    await tester.pump();

    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('Campus Notification App'), findsOneWidget);
  });

  testWidgets('daftar pengumuman dapat di-scroll hingga panel debug', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: HomePage())),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pengumuman #1'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Pengumuman #3'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Pengumuman #3'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Status FCM: Firebase belum dikonfigurasi'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      find.text('Status FCM: Firebase belum dikonfigurasi'),
      findsOneWidget,
    );
  });
}
