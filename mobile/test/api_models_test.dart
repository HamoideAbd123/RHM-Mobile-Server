import 'package:flutter_test/flutter_test.dart';

import 'package:rhm_mobile/api_models.dart';

void main() {
  group('RhmProviderInfo model registry parsing', () {
    test('remains compatible with provider responses from older runtimes', () {
      final info = RhmProviderInfo.fromJson({
        'provider': 'gemini',
        'status': 'available',
        'configured': true,
        'models': ['model-a'],
      });

      expect(info.provider, 'gemini');
      expect(info.models, ['model-a']);
      expect(info.adapter, isNull);
      expect(info.adapterProtocol, isNull);
      expect(info.adapterFeatures, isEmpty);
      expect(info.modelCatalog, isEmpty);
    });

    test('parses adapter capabilities and identifier-only model metadata', () {
      final info = RhmProviderInfo.fromJson({
        'provider': 'gemini',
        'status': 'available',
        'configured': true,
        'models': ['candidate-chat-model'],
        'adapter': {
          'adapter_id': 'openai_compatible_chat_completions_v1',
          'protocol': 'openai_compatible_chat_completions',
          'input_modalities': ['text'],
          'output_modalities': ['text'],
          'features': {
            'chat_completions': 'implemented',
            'streaming_sse': 'implemented',
            'tool_call_dispatch': 'not_implemented',
          },
          'capability_scope': 'android_adapter_contract_not_vendor_model_claim',
        },
        'model_catalog': [
          {
            'provider_id': 'gemini',
            'model_id': 'candidate-chat-model',
            'metadata_source': 'provider_models_catalog',
            'metadata_state': 'identifier_only',
            'display_name': 'Candidate Chat',
            'model_capabilities': null,
            'context_window': null,
            'max_output_tokens': null,
          },
        ],
      });

      expect(info.adapter?.adapterId, 'openai_compatible_chat_completions_v1');
      expect(
        info.adapterProtocol,
        'openai_compatible_chat_completions',
      );
      expect(info.adapter?.capabilityScope,
          'android_adapter_contract_not_vendor_model_claim');
      expect(info.adapter?.inputModalities, ['text']);
      expect(info.adapter?.outputModalities, ['text']);
      expect(info.adapterFeatures['streaming_sse'], 'implemented');
      expect(info.adapterFeatures['tool_call_dispatch'], 'not_implemented');
      expect(info.modelCatalog, hasLength(1));
      expect(info.modelCatalog.single.modelId, 'candidate-chat-model');
      expect(info.modelCatalog.single.metadataState, 'identifier_only');
      expect(info.modelCatalog.single.displayName, 'Candidate Chat');
      expect(info.modelCatalog.single.modelCapabilities, isNull);
      expect(info.modelCatalog.single.contextWindow, isNull);
    });

    test('parses provider-declared model limits and modalities', () {
      final info = RhmProviderInfo.fromJson({
        'provider': 'deepseek',
        'status': 'available',
        'configured': true,
        'models': ['deepseek-flash'],
        'model_catalog': [
          {
            'provider_id': 'deepseek',
            'model_id': 'deepseek-flash',
            'display_name': 'DeepSeek Flash',
            'metadata_source': 'provider_models_catalog',
            'metadata_state': 'provider_declared',
            'model_capabilities': {
              'input_modalities': ['text', 'image'],
              'output_modalities': ['text'],
              'capability_scope':
                  'provider_declared_model_metadata_not_adapter_authorization',
            },
            'context_window': 1048576,
            'max_output_tokens': 393216,
          },
        ],
      });

      final model = info.modelCatalog.single;
      expect(model.displayName, 'DeepSeek Flash');
      expect(model.metadataState, 'provider_declared');
      expect(model.contextWindow, 1048576);
      expect(model.maxOutputTokens, 393216);
      expect(model.modelCapabilities?['input_modalities'], ['text', 'image']);
      expect(
        model.modelCapabilities?['capability_scope'],
        'provider_declared_model_metadata_not_adapter_authorization',
      );
    });

    test('rejects malformed adapter capability descriptors', () {
      expect(
        () => RhmProviderInfo.fromJson({
          'provider': 'gemini',
          'status': 'available',
          'configured': true,
          'models': ['candidate-chat-model'],
          'adapter': {
            'adapter_id': 'chat-v1',
            'protocol': 'openai-compatible',
            'input_modalities': ['text'],
            'output_modalities': ['text'],
            'features': {'streaming_sse': true},
            'capability_scope': 'adapter_only',
          },
        }),
        throwsA(isA<RhmApiException>()),
      );
    });

    test('rejects malformed model catalog entries', () {
      expect(
        () => RhmProviderInfo.fromJson({
          'provider': 'gemini',
          'status': 'available',
          'configured': true,
          'models': ['candidate-chat-model'],
          'model_catalog': [
            {'provider_id': 'gemini', 'model_id': 42},
          ],
        }),
        throwsA(isA<RhmApiException>()),
      );
    });
  });
}
