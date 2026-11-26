import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../utils/app_theme.dart';
import '../ios_ui.dart';

class IncidentDescriptionCard extends StatelessWidget {
  final String? description;

  const IncidentDescriptionCard({super.key, this.description});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text =
        description != null && description!.isNotEmpty ? description! : null;

    return IosGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IosSquircleIcon(
                icon: Icons.description_rounded,
                color: AppTheme.systemPurple,
                size: 30,
              ),
              const SizedBox(width: 10),
              Text(
                'Описание',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: cs.onSurface,
                ),
              ),
              if (text != null) ...[
                const Spacer(),
                IosCircleIconButton(
                  icon: Icons.copy_rounded,
                  tooltip: 'Скопировать',
                  size: 30,
                  iconSize: 15,
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: text));
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Описание скопировано'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            text ?? 'Нет описания',
            style: TextStyle(
              fontSize: 15,
              color: cs.onSurface,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
