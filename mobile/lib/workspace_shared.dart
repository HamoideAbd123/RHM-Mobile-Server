import 'package:material_ui/material_ui.dart';

import 'api_client.dart';
import 'rhm_theme.dart';

String workspaceErrorText(Object error) =>
    error is RhmApiException ? error.message : 'تعذر إكمال العملية.';

Widget workspaceLoadingWidget() =>
    const Center(child: CircularProgressIndicator());

class RhmSectionHeading extends StatelessWidget {
  const RhmSectionHeading({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Row(
        children: [
          Container(
            width: 3,
            height: 18,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              borderRadius: BorderRadius.circular(RhmDesignTokens.radiusPill),
            ),
          ),
          const SizedBox(width: RhmDesignTokens.spacing8),
          Expanded(
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
        ],
      ),
    );
  }
}

Widget workspaceEmpty(
  BuildContext context,
  String title,
  String subtitle,
  IconData icon,
) => Center(
  child: Padding(
    padding: const EdgeInsets.all(RhmDesignTokens.spacing24),
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 44, color: Theme.of(context).colorScheme.primary),
      const SizedBox(height: RhmDesignTokens.spacing12),
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: RhmDesignTokens.spacing8),
      Text(
        subtitle,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    ]),
  ),
);
