import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/conversation/chat_composer.dart';
import 'package:rhm_mobile/rhm_theme.dart';

void main() {
  testWidgets('composer forwards text, recording, send and stop-reading actions', (tester) async {
    final controller = TextEditingController();
    var changedText = '';
    var recorded = false;
    var sent = false;
    var stopped = false;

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
            projects: const [],
            selectedProjectName: null,
            projectScopeInitialized: false,
            hasPendingRequest: false,
            isBusy: false,
            isListening: false,
            isSpeaking: true,
            onProjectChanged: (_) {},
            onTextChanged: (value) => changedText = value,
            directionFor: (value) =>
                RegExp(r'[\u0600-\u06ff]').hasMatch(value)
                    ? TextDirection.rtl
                    : TextDirection.ltr,
            onToggleRecording: () => recorded = true,
            onSend: () => sent = true,
            onStopSpeaking: () => stopped = true,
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

    await tester.enterText(find.byType(TextField), 'مرحبًا مجددًا');
    await tester.pump();
    expect(changedText, 'مرحبًا مجددًا');
    expect(
      tester.widget<TextField>(find.byType(TextField)).textDirection,
      TextDirection.rtl,
    );

    await tester.tap(find.byTooltip('مقاطعة الرد والاستماع'));
    await tester.tap(find.byTooltip('إرسال الرسالة'));
    await tester.tap(find.byTooltip('إيقاف القراءة الصوتية'));
    expect(recorded, isTrue);
    expect(sent, isTrue);
    expect(stopped, isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('composer disables send while a request is active', (tester) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        theme: RhmTheme.dark,
        home: Scaffold(
          body: RhmChatComposer(
            controller: controller,
            projects: const [],
            selectedProjectName: null,
            projectScopeInitialized: false,
            hasPendingRequest: true,
            isBusy: true,
            isListening: false,
            isSpeaking: false,
            onProjectChanged: (_) {},
            onTextChanged: (_) {},
            directionFor: (_) => TextDirection.rtl,
            onToggleRecording: () {},
            onSend: () {},
            onStopSpeaking: () {},
          ),
        ),
      ),
    );

    expect(find.byTooltip('جارٍ الإرسال'), findsOneWidget);
    final sendButton = tester.widget<IconButton>(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'جارٍ الإرسال',
      ),
    );
    expect(sendButton.onPressed, isNull);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('composer allows microphone interruption during spoken response', (tester) async {
    final controller = TextEditingController();
    var interrupted = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: RhmTheme.dark,
        home: Scaffold(
          body: RhmChatComposer(
            controller: controller,
            projects: const [],
            selectedProjectName: null,
            projectScopeInitialized: false,
            hasPendingRequest: true,
            isBusy: true,
            isListening: false,
            isSpeaking: true,
            onProjectChanged: (_) {},
            onTextChanged: (_) {},
            directionFor: (_) => TextDirection.rtl,
            onToggleRecording: () => interrupted = true,
            onSend: () {},
            onStopSpeaking: () {},
          ),
        ),
      ),
    );

    expect(find.byTooltip('مقاطعة الرد والاستماع'), findsOneWidget);
    await tester.tap(find.byTooltip('مقاطعة الرد والاستماع'));
    expect(interrupted, isTrue);

    interrupted = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: RhmTheme.dark,
        home: Scaffold(
          body: RhmChatComposer(
            controller: controller,
            projects: const [],
            selectedProjectName: null,
            projectScopeInitialized: false,
            hasPendingRequest: true,
            isBusy: true,
            isListening: true,
            isSpeaking: false,
            onProjectChanged: (_) {},
            onTextChanged: (_) {},
            directionFor: (_) => TextDirection.rtl,
            onToggleRecording: () => interrupted = true,
            onSend: () {},
            onStopSpeaking: () {},
          ),
        ),
      ),
    );
    expect(find.byTooltip('إيقاف التسجيل'), findsOneWidget);
    await tester.tap(find.byTooltip('إيقاف التسجيل'));
    expect(interrupted, isTrue);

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
                projects: const [],
                selectedProjectName: null,
                projectScopeInitialized: false,
                hasPendingRequest: false,
                isBusy: false,
                isListening: false,
                isSpeaking: false,
                onProjectChanged: (_) {},
                onTextChanged: (_) {},
                directionFor: (_) => TextDirection.rtl,
                onToggleRecording: () {},
                onSend: () {},
                onStopSpeaking: () {},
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
