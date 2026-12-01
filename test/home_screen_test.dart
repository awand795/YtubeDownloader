import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yt_downloader/main.dart';

void main() {
  testWidgets('a pasted URL switches the action to analysing a link', (tester) async {
    await tester.pumpWidget(const YtubeDownloaderApp());
    await tester.pump();

    // The empty state is rendered on both the home and the downloads tab.
    expect(find.text('Belum ada unduhan'), findsWidgets);

    await tester.enterText(find.byType(TextField), 'https://youtu.be/0wemf5SZkW4');
    await tester.pump();

    expect(find.text('https://youtu.be/0wemf5SZkW4'), findsOneWidget);
    // The paste button is replaced by a clear button once there is text.
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(find.text('Tempel'), findsNothing);
    expect(find.text('Analisa tautan'), findsOneWidget);
  });

  testWidgets('an empty field asks for a title or a link', (tester) async {
    await tester.pumpWidget(const YtubeDownloaderApp());
    await tester.pump();

    expect(find.text('Cari video'), findsOneWidget);
    await tester.tap(find.text('Cari video'));
    await tester.pump();

    expect(find.text('Tulis judul video atau tempel tautan YouTube.'), findsOneWidget);
  });

  testWidgets('a keyword keeps the button in search mode', (tester) async {
    await tester.pumpWidget(const YtubeDownloaderApp());
    await tester.pump();

    await tester.enterText(find.byType(TextField), 'lofi hip hop');
    await tester.pump();

    expect(find.text('Cari video'), findsOneWidget);
    expect(find.text('Analisa tautan'), findsNothing);
  });
}
