/// Local key-format hints for the provider onboarding UX.
///
/// These hints are not proof of provider identity. The key must still be
/// validated against the single provider selected by the user (or confidently
/// hinted here). Ambiguous formats must never be tried against multiple vendors.
enum ProviderKeyFormatHint {
  geminiLike,
  openAiProjectLike,
  ambiguous,
}

ProviderKeyFormatHint classifyProviderKeyFormat(String value) {
  final key = value.trim();
  if (key.startsWith('AIza')) return ProviderKeyFormatHint.geminiLike;
  if (key.startsWith('sk-proj-')) {
    return ProviderKeyFormatHint.openAiProjectLike;
  }
  return ProviderKeyFormatHint.ambiguous;
}

String? providerIdForKeyFormatHint(ProviderKeyFormatHint hint) {
  switch (hint) {
    case ProviderKeyFormatHint.geminiLike:
      return 'gemini';
    case ProviderKeyFormatHint.openAiProjectLike:
      return 'openai';
    case ProviderKeyFormatHint.ambiguous:
      return null;
  }
}
