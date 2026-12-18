import 'package:material_ui/material_ui.dart';

import '../rhm_theme.dart';

class RhmChatComposer extends StatelessWidget {
  const RhmChatComposer({
    super.key,
    required this.controller,
    required this.isBusy,
    required this.onTextChanged,
    required this.directionFor,
    required this.onSend,
    required this.onStop,
    this.isListening = false,
    this.onVoiceInput,
  });

  final TextEditingController controller;
  final bool isBusy;
  final ValueChanged<String> onTextChanged;
  final TextDirection Function(String) directionFor;
  final VoidCallback onSend;
  final VoidCallback onStop;
  final bool isListening;
  final VoidCallback? onVoiceInput;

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
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(RhmDesignTokens.radiusDialog + 8),
            border: Border.all(color: tokens.border),
            boxShadow: [
              BoxShadow(
                color: theme.colorScheme.shadow.withValues(alpha: 0.06),
                blurRadius: 16,
                offset: const Offset(0, 3),
              ),
            ],
          ),
          padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (context, value, _) => TextField(
                    controller: controller,
                    enabled: !isListening,
                    minLines: 1,
                    maxLines: 5,
                    maxLength: 48000,
                    textDirection: directionFor(value.text),
                    textInputAction: TextInputAction.newline,
                    onChanged: onTextChanged,
                    decoration: const InputDecoration(
                      hintText: 'اكتب رسالة إلى RHM…',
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
              ),
              const SizedBox(width: RhmDesignTokens.spacing4),
              IconButton(
                tooltip: isListening ? 'إيقاف الاستماع' : 'إملاء صوتي',
                onPressed: onVoiceInput,
                style: IconButton.styleFrom(
                  minimumSize: const Size(
                    RhmDesignTokens.minimumTouchTarget,
                    RhmDesignTokens.minimumTouchTarget,
                  ),
                  backgroundColor: isListening
                      ? theme.colorScheme.errorContainer
                      : theme.colorScheme.surfaceContainerHighest,
                  foregroundColor: isListening
                      ? theme.colorScheme.onErrorContainer
                      : theme.colorScheme.onSurfaceVariant,
                ),
                icon: Icon(
                  isListening
                      ? Icons.stop_circle_outlined
                      : Icons.mic_none_rounded,
                ),
              ),
              const SizedBox(width: RhmDesignTokens.spacing4),
              IconButton.filled(
                tooltip: isBusy ? 'إيقاف التوليد' : 'إرسال الرسالة',
                onPressed: isBusy ? onStop : onSend,
                style: IconButton.styleFrom(
                  minimumSize: const Size(
                    RhmDesignTokens.minimumTouchTarget,
                    RhmDesignTokens.minimumTouchTarget,
                  ),
                  backgroundColor: isBusy
                      ? theme.colorScheme.errorContainer
                      : theme.colorScheme.primary,
                  foregroundColor: isBusy
                      ? theme.colorScheme.onErrorContainer
                      : theme.colorScheme.onPrimary,
                ),
                icon: isBusy
                    ? const Icon(Icons.stop_rounded)
                    : const Icon(Icons.arrow_upward_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
