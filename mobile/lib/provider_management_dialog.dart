import 'package:material_ui/material_ui.dart';

import 'api_models.dart';

class RhmProviderManagementDialog extends StatelessWidget {
  const RhmProviderManagementDialog({
    super.key,
    required this.builtInProviders,
    required this.customProviders,
  });

  final List<RhmProviderInfo> builtInProviders;
  final List<Map<String, String>> customProviders;

  String _builtInTitle(String providerId) {
    switch (providerId) {
      case 'gemini':
        return 'Google Gemini';
      case 'openai':
        return 'OpenAI';
      case 'deepseek':
        return 'DeepSeek';
      default:
        return providerId;
    }
  }

  String _builtInStatus(RhmProviderInfo provider) {
    if (!provider.configured) return 'لا يوجد مفتاح محفوظ';
    if (provider.status == 'available') return 'مفتاح محفوظ • الاتصال متاح';
    return 'مفتاح محفوظ • الحالة: ${provider.status}';
  }

  @override
  Widget build(BuildContext context) {
    final hasConfiguredBuiltIn =
        builtInProviders.any((provider) => provider.configured);
    return AlertDialog(
      title: const Text('إدارة مزوّدي الذكاء الاصطناعي'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!hasConfiguredBuiltIn && customProviders.isEmpty)
                const ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('لم تحفظ مفاتيح لمزوّدات الذكاء الاصطناعي بعد.'),
                  subtitle: Text(
                    'أضف Gemini أو OpenAI أو DeepSeek، أو أضف مزوّداً مخصصاً.',
                  ),
                ),
              ...builtInProviders.map((provider) {
                final title = _builtInTitle(provider.provider);
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.cloud_outlined),
                  title: Text(title),
                  subtitle: Text(_builtInStatus(provider)),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'إدارة مفتاح $title',
                    onSelected: (value) {
                      Navigator.of(context).pop('$value:${provider.provider}');
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: 'rotate_builtin',
                        child: Text(
                          provider.configured
                              ? 'تغيير مفتاح API'
                              : 'إضافة مفتاح API',
                        ),
                      ),
                      if (provider.configured)
                        const PopupMenuItem(
                          value: 'remove_builtin',
                          child: Text('حذف المفتاح'),
                        ),
                    ],
                  ),
                );
              }),
              ...customProviders.map((profile) {
                final id = profile['provider_id'] ?? '';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.hub_outlined),
                  title: Text(profile['display_name'] ?? id),
                  subtitle: Text(
                    profile['base_url'] ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.ltr,
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: 'إجراءات المزوّد',
                    onSelected: (value) {
                      Navigator.of(context).pop('$value:$id');
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text('إعادة تسمية'),
                      ),
                      PopupMenuItem(
                        value: 'rotate',
                        child: Text('تغيير مفتاح API'),
                      ),
                      PopupMenuItem(
                        value: 'remove',
                        child: Text('حذف المزوّد'),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).pop('add'),
          icon: const Icon(Icons.add),
          label: const Text('إضافة مزوّد'),
        ),
      ],
    );
  }
}
