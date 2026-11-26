import 'package:flutter/material.dart';

import '../models/resident_account_profile_models.dart';

/// Полноэкранное срочное объявление от управляющей компании.
///
/// Нельзя случайно смахнуть или закрыть кнопкой «Назад» (`PopScope(canPop: false)`).
/// Закрывается только явным нажатием «Ознакомлен / Понятно» с фиксацией `/ack`.
class FullscreenAnnouncementScreen extends StatefulWidget {
  final List<ResidentAnnouncementItem> items;
  final Future<void> Function(ResidentAnnouncementItem item) onAck;

  const FullscreenAnnouncementScreen({
    super.key,
    required this.items,
    required this.onAck,
  });

  @override
  State<FullscreenAnnouncementScreen> createState() =>
      _FullscreenAnnouncementScreenState();
}

class _FullscreenAnnouncementScreenState
    extends State<FullscreenAnnouncementScreen> {
  int _index = 0;
  bool _submitting = false;

  ResidentAnnouncementItem get _current => widget.items[_index];

  Color _accentFor(String priority) {
    switch (priority) {
      case 'urgent':
        return const Color(0xFFFF3B30);
      case 'warning':
        return const Color(0xFFFF9500);
      default:
        return const Color(0xFF0A84FF);
    }
  }

  IconData _iconFor(String priority) {
    switch (priority) {
      case 'urgent':
        return Icons.campaign_rounded;
      case 'warning':
        return Icons.warning_amber_rounded;
      default:
        return Icons.notifications_active_rounded;
    }
  }

  String _badgeFor(ResidentAnnouncementItem item) {
    if (item.priority == 'urgent') return 'СРОЧНОЕ ОБЪЯВЛЕНИЕ';
    if (item.priority == 'warning') return 'ВАЖНОЕ ОБЪЯВЛЕНИЕ';
    if (item.isPersonal) return 'ЛИЧНОЕ СООБЩЕНИЕ';
    return 'ОБЪЯВЛЕНИЕ';
  }

  Future<void> _handleAck() async {
    if (_submitting) return;
    setState(() => _submitting = true);
    try {
      await widget.onAck(_current);
    } catch (_) {
      // Не блокируем жильца навечно при кратковременном обрыве связи.
    }
    if (!mounted) return;
    if (_index + 1 < widget.items.length) {
      setState(() {
        _index++;
        _submitting = false;
      });
    } else {
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _current;
    final accent = _accentFor(item.priority);
    final isUrgent = item.priority == 'urgent';
    final total = widget.items.length;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: isUrgent ? const Color(0xFF1A090A) : const Color(0xFF0E121A),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF161B26),
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: accent,
                      width: isUrgent ? 3 : 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: accent.withAlpha(85),
                        blurRadius: 28,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Верхняя строка: срочность + 1 из N
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withAlpha(45),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: accent.withAlpha(140)),
                            ),
                            child: Text(
                              _badgeFor(item),
                              style: TextStyle(
                                color: accent,
                                fontWeight: FontWeight.w800,
                                fontSize: 12,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (total > 1)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withAlpha(20),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${_index + 1} из $total',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      // Крупная иконка и пометка от УК
                      Center(
                        child: Container(
                          width: 78,
                          height: 78,
                          decoration: BoxDecoration(
                            color: accent.withAlpha(40),
                            shape: BoxShape.circle,
                            border: Border.all(color: accent.withAlpha(140), width: 2),
                          ),
                          child: Icon(_iconFor(item.priority), color: accent, size: 42),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        item.organizationName.toUpperCase(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                        ),
                      ),
                      if (item.isPersonal) ...[
                        const SizedBox(height: 6),
                        const Text(
                          'ПЕРСОНАЛЬНОЕ УВЕДОМЛЕНИЕ ДЛЯ ВАШЕГО ЛИЦЕВОГО СЧЁТА',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xFFFFD60A),
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      // Крупный жирный заголовок
                      Text(
                        item.title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 16),
                      // Прокручиваемый крупный легко читаемый текст
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: Colors.white.withAlpha(15),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: SingleChildScrollView(
                            child: Text(
                              item.body,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 19,
                                fontWeight: FontWeight.w500,
                                height: 1.45,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Явная кнопка подтверждения ознакомления
                      SizedBox(
                        height: 56,
                        child: FilledButton(
                          key: const Key('fullscreen_announcement_ack_btn'),
                          onPressed: _submitting ? null : _handleAck,
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: _submitting
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  _index + 1 < total
                                      ? 'Ознакомлен · Далее (${_index + 2} из $total)'
                                      : 'Ознакомлен / Понятно',
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
