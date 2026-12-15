import 'package:material_ui/material_ui.dart';

import '../api_client.dart';
import '../rhm_theme.dart';

class RhmChatComposer extends StatelessWidget {
  const RhmChatComposer({
    super.key,
    required this.controller,
    required this.projects,
    required this.selectedProjectName,
    required this.projectScopeInitialized,
    required this.hasPendingRequest,
    required this.isBusy,
    required this.isListening,
    required this.isSpeaking,
    required this.onProjectChanged,
    required this.onTextChanged,
    required this.directionFor,
    required this.onToggleRecording,
    required this.onSend,
    required this.onStopSpeaking,
  });

  final TextEditingController controller;
  final List<RhmProject> projects;
  final String? selectedProjectName;
  final bool projectScopeInitialized;
  final bool hasPendingRequest;
  final bool isBusy;
  final bool isListening;
  final bool isSpeaking;
  final ValueChanged<String?> onProjectChanged;
  final ValueChanged<String> onTextChanged;
  final TextDirection Function(String) directionFor;
  final VoidCallback onToggleRecording;
  final VoidCallback onSend;
  final VoidCallback onStopSpeaking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = theme.extension<RhmUiTokens>()!;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          RhmDesignTokens.mobileGutter,
          RhmDesignTokens.spacing4,
          RhmDesignTokens.mobileGutter,
          RhmDesignTokens.spacing8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: selectedProjectName,
              isExpanded: true,
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: tokens.surfaceRaised,
                labelText: projectScopeInitialized
                    ? 'سياق المشروع (مثبّت للمحادثة)'
                    : 'ربط المحادثة بمشروع',
                prefixIcon: const Icon(Icons.folder_outlined),
              ),
              items: [
                const DropdownMenuItem<String>(
                  value: null,
                  child: Text('بدون مشروع محدد'),
                ),
                ...projects.map(
                  (project) => DropdownMenuItem<String>(
                    value: project.name,
                    child: Text(
                      project.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (projectScopeInitialized || hasPendingRequest)
                  ? null
                  : onProjectChanged,
            ),
            const SizedBox(height: RhmDesignTokens.spacing8),
            Container(
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(
                  RhmDesignTokens.radiusDialog + 8,
                ),
                border: Border.all(color: tokens.border),
                boxShadow: [
                  BoxShadow(
                    color: theme.colorScheme.shadow.withValues(alpha: 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: controller,
                    builder: (context, value, _) => TextField(
                      controller: controller,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 48000,
                      textDirection: directionFor(value.text),
                      textInputAction: TextInputAction.newline,
                      onChanged: onTextChanged,
                      decoration: const InputDecoration(
                        hintText: 'اكتب رسالتك إلى RHM…',
                        counterText: '',
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: RhmDesignTokens.spacing4),
                  Row(
                    children: [
                      Semantics(
                        button: true,
                        label: isListening
                            ? 'إيقاف التسجيل الصوتي'
                            : isSpeaking
                                ? 'مقاطعة الرد والاستماع'
                                : 'إملاء صوتي',
                        child: IconButton(
                          tooltip: isListening
                              ? 'إيقاف التسجيل'
                              : isSpeaking
                                  ? 'مقاطعة الرد والاستماع'
                                  : 'تسجيل صوتي',
                          onPressed: isBusy && !isSpeaking && !isListening ? null : onToggleRecording,
                          style: IconButton.styleFrom(
                            minimumSize: const Size(
                              RhmDesignTokens.minimumTouchTarget,
                              RhmDesignTokens.minimumTouchTarget,
                            ),
                            backgroundColor: isListening
                                ? theme.colorScheme.errorContainer
                                : theme.colorScheme.surfaceContainerHighest,
                            foregroundColor: isListening
                                ? theme.colorScheme.error
                                : theme.colorScheme.primary,
                          ),
                          icon: Icon(
                            isListening
                                ? Icons.stop_rounded
                                : Icons.mic_none_rounded,
                          ),
                        ),
                      ),
                      const SizedBox(width: RhmDesignTokens.spacing8),
                      Expanded(
                        child: Text(
                          isListening
                              ? 'جارٍ الاستماع…'
                              : isBusy
                                  ? 'جارٍ انتظار رد الخادم…'
                                  : 'اكتب رسالتك، ثم اضغط زر الإرسال.',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: isListening
                                ? theme.colorScheme.primary
                                : tokens.muted,
                          ),
                        ),
                      ),
                      if (isSpeaking)
                        IconButton(
                          tooltip: 'إيقاف القراءة الصوتية',
                          onPressed: onStopSpeaking,
                          icon: const Icon(Icons.volume_off_outlined),
                        ),
                      const SizedBox(width: RhmDesignTokens.spacing4),
                      IconButton.filled(
                        tooltip: isBusy ? 'جارٍ الإرسال' : 'إرسال الرسالة',
                        onPressed: isBusy || isListening ? null : onSend,
                        style: IconButton.styleFrom(
                          minimumSize: const Size(
                            RhmDesignTokens.minimumTouchTarget,
                            RhmDesignTokens.minimumTouchTarget,
                          ),
                          backgroundColor: theme.colorScheme.primary,
                          foregroundColor: theme.colorScheme.onPrimary,
                          disabledBackgroundColor:
                              theme.colorScheme.surfaceContainerHighest,
                          disabledForegroundColor:
                              theme.colorScheme.onSurfaceVariant,
                        ),
                        icon: isBusy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.arrow_upward_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: RhmDesignTokens.spacing4),
            Text(
              'قد تُرسل رسالتك إلى مزوّد الذكاء الاصطناعي المحدد عبر خادم RHM.',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
      ),
    );
  }
}
