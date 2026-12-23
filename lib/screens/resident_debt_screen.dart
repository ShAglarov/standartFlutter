import '../services/request_trace.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/resident_auth_service.dart';
import '../utils/money_format.dart';
import '../widgets/ios_ui.dart';
import '../widgets/receipt_view.dart';

/// Экран задолженности — красный, на весь экран в стиле iOS 27.2.1.
///
/// Не блокирует приложение: снизу есть переход в «Мой дом», а главная кнопка
/// сразу открывает единый чек/квитанцию с QR-кодом и PDF.
class ResidentDebtScreen extends ConsumerStatefulWidget {
  final ResidentDebt debt;
  final VoidCallback onContinue;

  const ResidentDebtScreen({
    super.key,
    required this.debt,
    required this.onContinue,
  });

  @override
  ConsumerState<ResidentDebtScreen> createState() => _ResidentDebtScreenState();
}

class _ResidentDebtScreenState extends ConsumerState<ResidentDebtScreen> {
  bool _busy = false;

  Future<void> _openReceipt() async {
    final docId = widget.debt.lastDocId;
    if (docId == null) {
      _toast('Чек недоступен: по счёту нет платёжных документов');
      return;
    }
    setState(() => _busy = true);
    try {
      final data =
          await ref.read(residentAuthServiceProvider).getMyReceipt(docId);
      if (!mounted) return;
      setState(() => _busy = false);
      await ReceiptView.show(context, receiptData: data);
    } catch (e) {
      _toast(serverErrorWithReference(e) ?? 'Не удалось получить чек: $e');
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  void _toast(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), behavior: SnackBarBehavior.floating),
    );
  }

  @override
  Widget build(BuildContext context) {
    final debt = widget.debt;
    final address = [
      debt.address,
      if ((debt.apartment ?? '').isNotEmpty) 'кв. ${debt.apartment}',
    ].whereType<String>().where((s) => s.isNotEmpty).join(', ');

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFD32F2F),
              Color(0xFFB71C1C),
              Color(0xFF8E1414),
            ],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Hero стеклянная карточка долга
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(22, 28, 22, 24),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(24),
                        borderRadius: BorderRadius.circular(26),
                        border: Border.all(
                          color: Colors.white.withAlpha(55),
                          width: 0.9,
                        ),
                      ),
                      child: Column(
                        children: [
                          const IosSquircleIcon(
                            icon: Icons.warning_amber_rounded,
                            color: Color(0xFFFF6B57),
                            secondaryColor: Color(0xFFC62828),
                            size: 62,
                            iconSize: 34,
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'У ВАС ЗАДОЛЖЕННОСТЬ',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: Colors.white70,
                              letterSpacing: 1.0,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            formatRub(debt.debt),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              letterSpacing: -0.8,
                            ),
                          ),
                          if (debt.debtPeriodLabel.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withAlpha(35),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                'Долг за: ${debt.debtPeriodLabel}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                          if (address.isNotEmpty ||
                              (debt.accountNumber ?? '').isNotEmpty) ...[
                            const SizedBox(height: 18),
                            Divider(
                              height: 1,
                              color: Colors.white.withAlpha(40),
                            ),
                            const SizedBox(height: 14),
                            if (address.isNotEmpty)
                              Text(
                                address,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.white.withAlpha(235),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            if ((debt.accountNumber ?? '').isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Лицевой счёт ${debt.accountNumber}',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Colors.white.withAlpha(200),
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),

                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 14),
                        child: ClipRRect(
                          borderRadius: BorderRadius.all(Radius.circular(4)),
                          child: LinearProgressIndicator(
                            minHeight: 3,
                            backgroundColor: Colors.white24,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        ),
                      ),

                    // Главная белая кнопка — открыть единый чек с QR и PDF
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _openReceipt,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: const Color(0xFFB71C1C),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.receipt_long_rounded),
                        label: const Text(
                          'Получить чек и QR',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : widget.onContinue,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: Colors.white.withAlpha(18),
                          side: BorderSide(color: Colors.white.withAlpha(110)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.home_outlined, size: 20),
                        label: const Text(
                          'Перейти в «Мой дом»',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Чек содержит QR-код ГОСТ: отсканируйте его в приложении банка для оплаты без реквизитов.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withAlpha(195),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
