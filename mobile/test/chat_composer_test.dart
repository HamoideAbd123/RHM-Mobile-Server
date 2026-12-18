import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/conversation/chat_composer.dart';
import 'package:rhm_mobile/rhm_theme.dart';

void main() {
  testWidgets('composer forwards text and send action with RTL/LTR direction', (tester) async {
    final controller = TextEditingController();
    var changedText = '';
    var sent = false;

    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: RhmTheme.light,
        home: Scaffold(
          body: RhmChatComposer(
            controller: controller,
            isBusy: false,
            onTextChanged: (value) => changedText = value,
            directionFor: (value) =>
                RegExp(r'[\u0600-\u06ff]').hasMatch(value)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
            onSend: () => sent = true,
            onStop: () {},
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), 'مرحبًا RHM');
    await tester.pump();
    expect(changedText, 'مرحبًا RHM');
    expect(
      tester.widget<TextField>(find.byType(TextField)).textDirection,
      TextDirection.rtl,
    );

    await tester.enterText(find.byType(TextField), 'Hello RHM');
    await tester.pump();
    expect(changedText, 'Hello RHM');
    expect(
      tester.widget<TextField>(find.byType(TextField)).textDirection,
      TextDirection.ltr,
    );

    await tester.tap(find.byTooltip('إرسال الرسالة'));
    expect(sent, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('composer exposes an explicit voice dictation control', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        theme: RhmTheme.dark,
        home: Scaffold(
          body: RhmChatComposer(
            controller: controller,
            isBusy: false,
            isListening: false,
            onTextChanged: (_) {},
            directionFor: (_) => TextDirection.rtl,
            onSend: () {},
            onStop: () {},
            onVoiceInput: () {},
          ),
        ),
      ),
    );

    expect(find.byType(TextField), findsOneWidget);
    expect(find.byType(DropdownButton<String>), findsNothing);
    expect(find.byTooltip('إملاء صوتي'), findsOneWidget);
    expect(find.byIcon(Icons.mic_none_rounded), findsOneWidget);
    expect(find.byIcon(Icons.volume_off_outlined), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('composer exposes a stop action while generation is active', (tester) async {
    final controller = TextEditingController();
    var stopped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: RhmTheme.dark,
        home: Scaffold(
          body: RhmChatComposer(
            controller: controller,
            isBusy: true,
            onTextChanged: (_) {},
            directionFor: (_) => TextDirection.rtl,
            onSend: () {},
            onStop: () => stopped = true,
          ),
        ),
      ),
    );

    expect(find.byTooltip('إيقاف التوليد'), findsOneWidget);
    final stopButton = tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip('إيقاف التوليد'),
        matching: find.byType(IconButton),
      ),
    );
    expect(stopButton.onPressed, isNotNull);
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.byTooltip('إيقاف التوليد'));
    expect(stopped, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('voice dictation stop remains available while generation is busy', (tester) async {
    final controller = TextEditingController();
    var stopped = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: RhmTheme.dark,
        home: Scaffold(
          body: RhmChatComposer(
            controller: controller,
            isBusy: true,
            isListening: true,
            onTextChanged: (_) {},
            directionFor: (_) => TextDirection.rtl,
            onSend: () {},
            onStop: () {},
            onVoiceInput: () => stopped = true,
          ),
        ),
      ),
    );

    expect(find.byTooltip('إيقاف الاستماع'), findsOneWidget);
    expect(find.byIcon(Icons.stop_circle_outlined), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    await tester.tap(find.byTooltip('إيقاف الاستماع'));
    expect(stopped, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('composer stays above the Android keyboard and keeps send reachable', (tester) async {
    final controller = TextEditingController();
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      MaterialApp(
        theme: RhmTheme.light,
        home: Scaffold(
          resizeToAvoidBottomInset: true,
          body: Column(
            children: [
              const Expanded(child: SizedBox.expand()),
              RhmChatComposer(
                controller: controller,
                isBusy: false,
                onTextChanged: (_) {},
                directionFor: (_) => TextDirection.rtl,
                onSend: () {},
                onStop: () {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sendRect = tester.getRect(find.byTooltip('إرسال الرسالة'));
    expect(sendRect.bottom, lessThanOrEqualTo(545));
    expect(sendRect.height, greaterThanOrEqualTo(48));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });
}
