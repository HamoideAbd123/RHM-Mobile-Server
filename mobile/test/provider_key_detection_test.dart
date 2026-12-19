import 'package:flutter_test/flutter_test.dart';
import 'package:rhm_mobile/provider_key_detection.dart';

void main() {
  group('classifyProviderKeyFormat', () {
    test('recognizes Gemini-like API key prefixes after trimming', () {
      expect(
        classifyProviderKeyFormat('  AIza-example-test-key  '),
        ProviderKeyFormatHint.geminiLike,
      );
      expect(
        providerIdForKeyFormatHint(
          classifyProviderKeyFormat('AIza-example-test-key'),
        ),
        'gemini',
      );
    });

    test('recognizes OpenAI project-key prefixes', () {
      expect(
        classifyProviderKeyFormat('sk-proj-example-test-key'),
        ProviderKeyFormatHint.openAiProjectLike,
      );
      expect(
        providerIdForKeyFormatHint(
          classifyProviderKeyFormat('sk-proj-example-test-key'),
        ),
        'openai',
      );
    });

    test('keeps generic sk keys ambiguous and does not guess a vendor', () {
      for (final key in [
        'sk-example-test-key',
        'sk-live-example-test-key',
        'deepseek-example-test-key',
        '',
      ]) {
        expect(
          classifyProviderKeyFormat(key),
          ProviderKeyFormatHint.ambiguous,
          reason: 'The app must request a provider choice for $key',
        );
        expect(
          providerIdForKeyFormatHint(classifyProviderKeyFormat(key)),
          isNull,
        );
      }
    });

    test('does not silently lowercase a case-sensitive key prefix', () {
      expect(
        classifyProviderKeyFormat('aiza-example-test-key'),
        ProviderKeyFormatHint.ambiguous,
      );
      expect(
        classifyProviderKeyFormat('SK-PROJ-example-test-key'),
        ProviderKeyFormatHint.ambiguous,
      );
    });
  });
}
