import 'package:flutter/material.dart';
import '../utils/app_theme.dart';
import '../utils/login_input_formatter.dart';

/// Компактная полоска быстрых чипов почтовых доменов (`@mail.ru`, `@yandex.ru`, ...).
///
/// Использует [ValueListenableBuilder] без `setState` на родителе, чтобы не
/// сбивать фокус и экранную клавиатуру на мобильном Web. При вводе собственной
/// доменной почты (например `user@company.ru`) чипы автоматически скрываются.
class EmailDomainChips extends StatelessWidget {
  final TextEditingController controller;
  final bool allowPhoneMode;
  final EdgeInsetsGeometry padding;
  final Key? containerKey;

  const EmailDomainChips({
    super.key,
    required this.controller,
    this.allowPhoneMode = true,
    this.padding = const EdgeInsets.fromLTRB(12, 0, 12, 10),
    this.containerKey,
  });

  void _applySuggestion(EmailDomainSuggestion suggestion) {
    final completed = suggestion.completedEmail;
    controller.value = TextEditingValue(
      text: completed,
      selection: TextSelection.collapsed(offset: completed.length),
      composing: TextRange.empty,
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.accent(context);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        final suggestions = suggestEmailCompletions(
          value.text,
          allowPhoneMode: allowPhoneMode,
        );
        if (suggestions.isEmpty) {
          return const SizedBox.shrink();
        }
        return Padding(
          key: containerKey,
          padding: padding,
          child: SizedBox(
            height: 30,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: suggestions.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final item = suggestions[index];
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    key: Key('email_domain_chip_${item.label}'),
                    borderRadius: BorderRadius.circular(999),
                    onTap: () => _applySuggestion(item),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withAlpha(20),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: accent.withAlpha(70),
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        item.label,
                        style: TextStyle(
                          color: accent,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
