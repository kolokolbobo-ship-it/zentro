import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' hide Page;
import 'package:zentro/data/youtube/models.dart';
import 'package:zentro/design/components.dart';
import 'package:zentro/design/theme.dart';

const Video _longVideo = Video(
  id: 'abc123',
  title: 'Очень длинное название видео которое точно займёт две строки в карточке ленты',
  channelId: 'chan',
  channelTitle: 'Канал с очень длинным названием который не помещается в одну строку',
  viewCount: 1234567,
  duration: Duration(minutes: 12, seconds: 34),
);

Widget _gridApp({required double textScale}) {
  return MaterialApp(
    theme: buildZTheme(Brightness.dark),
    builder: (BuildContext context, Widget? child) {
      return MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child ?? const SizedBox.shrink(),
      );
    },
    home: const Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          SliverVideoGrid(
            videos: <Video>[_longVideo],
            onTap: _noop,
          ),
        ],
      ),
    ),
  );
}

void _noop(Video _) {}

void main() {
  testWidgets('video grid does not overflow at phone width with large text', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_gridApp(textScale: 1.6));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('video grid does not overflow at narrow width', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_gridApp(textScale: 1.3));
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}
