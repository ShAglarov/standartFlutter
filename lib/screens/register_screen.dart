import '../services/request_trace.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/auth_providers.dart';
import '../services/resident_auth_service.dart';
import '../services/secure_storage_service.dart';
import '../utils/app_theme.dart';
import '../utils/qr_invite_link.dart';
import '../utils/russian_email_validator.dart';
import '../utils/russian_phone_formatter.dart';
import '../utils/web_safe_password_controller.dart';
import '../widgets/email_domain_chips.dart';
import '../widgets/ios_ui.dart';

/// Экран закрытой регистрации жильца строго по персональному QR-коду с чека/квитанции
/// (`https://standart.teploservis05.ru/jkh/?r={qr_invite_token}`).
///
/// - Подгружает привязанные УК, дом, квартиру и Л/С в режиме «только чтение» (152-ФЗ: без ПДн);
/// - Если квартира уже зарегистрирована (`alreadyRegistered == true`), немедленно блокирует
///   регистрацию и переводит пользователя на экран входа с понятным уведомлением;
/// - Жёстко валидирует российскую почту синхронно (зарубежные сервисы запрещены);
/// - Сохраняет учётные данные при включённом «Запомнить вход» для входа без повторного ввода.
class RegisterScreen extends ConsumerStatefulWidget {
  final String inviteToken;
  final VoidCallback? onReturnToLogin;

  const RegisterScreen({
    super.key,
    required this.inviteToken,
    this.onReturnToLogin,
  });

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();

  final _fullNameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = WebSafePasswordController();
  final _confirmPasswordCtrl = WebSafePasswordController();

  final _fullNameFocus = FocusNode();
  final _phoneFocus = FocusNode();
  final _emailFocus = FocusNode();
  final Object _emailTapRegionGroup = Object();
  final _passwordFocus = FocusNode();
  final _confirmFocus = FocusNode();

  ResidentInviteInfo? _invite;
  bool _loadingInvite = true;
  bool _inviteNotFound = false;
  String? _inviteError;

  bool _rememberCredentials = true;
  bool _attemptedSubmit = false;
  bool _submitting = false;
  String? _submitError;

  // Состояние после успешной отправки заявки
  bool _submitted = false;
  String _submittedMessage = '';
  String _submittedEmail = '';
  String _submittedPhone = '';
  bool _checkingApproval = false;
  String? _checkStatusNotice;

  @override
  void initState() {
    super.initState();
    _loadInvite();
  }

  @override
  void didUpdateWidget(covariant RegisterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.inviteToken != widget.inviteToken) {
      _submitted = false;
      _attemptedSubmit = false;
      _submittedPhone = '';
      _submitError = null;
      _checkStatusNotice = null;
      _loadInvite();
    }
  }

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    _fullNameFocus.dispose();
    _phoneFocus.dispose();
    _emailFocus.dispose();
    _passwordFocus.dispose();
    _confirmFocus.dispose();
    super.dispose();
  }

  void _returnToLogin({String? notice}) {
    if (notice != null && notice.trim().isNotEmpty) {
      ref.read(loginNoticeProvider.notifier).show(notice);
    }
    ref.read(qrInviteTokenProvider.notifier).clear();
    widget.onReturnToLogin?.call();
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _loadInvite() async {
    setState(() {
      _loadingInvite = true;
      _inviteError = null;
      _inviteNotFound = false;
    });

    try {
      final svc = ref.read(residentAuthServiceProvider);
      final info = await svc.lookupInvite(widget.inviteToken);
      if (!mounted) return;

      // Если квартира уже зарегистрирована — блокируем регистрацию и открываем экран входа
      if (info.alreadyRegistered) {
        final msg = (info.message != null && info.message!.isNotEmpty)
            ? info.message!
            : 'Эта квартира уже зарегистрирована в личном кабинете. '
                'Войдите по электронной почте или номеру телефона и паролю.';
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _returnToLogin(notice: msg);
        });
        setState(() {
          _invite = info;
          _loadingInvite = false;
        });
        return;
      }

      setState(() {
        _invite = info;
        _loadingInvite = false;
      });
    } on DioException catch (e) {
      if (!mounted) return;
      final code = e.response?.statusCode;
      setState(() {
        _loadingInvite = false;
        _inviteNotFound = code == 404;
        _inviteError = code == 404
            ? 'Ссылка приглашения недействительна или устарела. '
                'Отсканируйте QR-код «Кабинет жильца» на актуальной квитанции или чеке.'
            : _formatError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingInvite = false;
        _inviteError = _formatError(e);
      });
    }
  }

  String? _validatePassword(String? value) {
    final v = value ?? '';
    if (v.isEmpty) return 'Придумайте пароль';
    if (v.length < 8) return 'Минимум 8 символов';
    if (!RegExp(r'[a-zA-Zа-яА-ЯёЁ]').hasMatch(v)) {
      return 'Пароль должен содержать хотя бы одну букву';
    }
    if (!RegExp(r'\d').hasMatch(v)) {
      return 'Пароль должен содержать хотя бы одну цифру';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final invite = _invite;
    if (invite == null || !invite.canRegister) return;

    setState(() {
      _submitError = null;
      _attemptedSubmit = true;
    });

    if (!_formKey.currentState!.validate()) {
      return;
    }

    final emailErr = RussianEmailValidator.validate(_emailCtrl.text);
    if (emailErr != null) {
      setState(() => _submitError = emailErr);
      return;
    }

    setState(() => _submitting = true);
    try {
      final svc = ref.read(residentAuthServiceProvider);
      final storage = ref.read(secureStorageServiceProvider);
      final normalizedEmail = RussianEmailValidator.normalize(_emailCtrl.text);
      final formattedPhone = formatRussianPhone(_phoneCtrl.text);
      final password = _passwordCtrl.text;

      final resp = await svc.registerResident(
        qrInviteToken: widget.inviteToken,
        fullName: _fullNameCtrl.text.trim(),
        email: normalizedEmail,
        phoneNumber: formattedPhone,
        password: password,
      );

      final loginId =
          (resp['email'] ?? resp['username'] ?? normalizedEmail).toString().trim();
      final savedPhone =
          (resp['phone_number'] ?? formattedPhone).toString().trim();
      if (_rememberCredentials) {
        await storage.saveRememberedCredentials(
          username: loginId.isNotEmpty ? loginId : normalizedEmail,
          password: password,
          rememberMe: true,
        );
      }
      if (!kIsWeb) {
        TextInput.finishAutofillContext(shouldSave: _rememberCredentials);
      }

      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitted = true;
        _submittedEmail = loginId.isNotEmpty ? loginId : normalizedEmail;
        _submittedPhone = savedPhone;
        _submittedMessage = (resp['message'] ??
                'Заявка на регистрацию отправлена администратору управляющей компании. '
                    'После подтверждения вы сможете войти в кабинет.')
            .toString();
      });
    } on DioException catch (e) {
      if (!mounted) return;
      final detail = _formatError(e);
      if (e.response?.statusCode == 409 &&
          detail.toLowerCase().contains('уже зарегистрирован')) {
        _returnToLogin(notice: detail);
        return;
      }
      setState(() {
        _submitting = false;
        _submitError = detail;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _submitError = _formatError(e);
      });
    }
  }

  Future<void> _checkAndLoginNow() async {
    if (_checkingApproval) return;
    setState(() {
      _checkingApproval = true;
      _checkStatusNotice = null;
    });
    await ref.read(authProvider.notifier).login(
          _submittedEmail,
          _passwordCtrl.text,
          rememberMe: _rememberCredentials,
        );
    if (!mounted) return;
    final authState = ref.read(authProvider);
    if (authState.status == AuthStatus.authenticated) {
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      return;
    }
    setState(() {
      _checkingApproval = false;
      _checkStatusNotice = authState.errorMessage ??
          'Заявка ещё ожидает подтверждения администратором УК.';
    });
  }

  String _formatError(Object e) {
    final reference = serverErrorWithReference(e);
    if (reference != null) return reference;
    if (e is DioException) {
      if (e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout ||
          e.type == DioExceptionType.connectionError) {
        return 'Нет связи с сервером. Проверьте подключение к интернету.';
      }
      final data = e.response?.data;
      if (data is Map && data['detail'] != null) {
        final d = data['detail'];
        if (d is String) return d;
        if (d is List && d.isNotEmpty) {
          final first = d.first;
          if (first is Map && first['msg'] != null) {
            return first['msg'].toString();
          }
        }
        return d.toString();
      }
      if (e.response?.statusCode == 429) {
        return 'Слишком много попыток. Повторите через несколько минут.';
      }
      if (e.response?.statusCode != null) {
        return 'Ошибка сервера (код ${e.response!.statusCode})';
      }
    }
    return 'Не удалось выполнить запрос: $e';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppTheme.accent(context);

    final showFormTopAligned = !_loadingInvite &&
        _invite != null &&
        _invite!.valid &&
        _invite!.canRegister &&
        !_submitted;

    return Scaffold(
      resizeToAvoidBottomInset: true,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          key: const Key('register_back_to_login_btn'),
          tooltip: 'Ко входу',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          onPressed: _submitting ? null : () => _returnToLogin(),
        ),
        title: const Text('Регистрация по QR-коду'),
      ),
      body: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? const [
                        Color(0xFF0D2137),
                        Color(0xFF0E1424),
                        Color(0xFF091220),
                      ]
                    : const [
                        Color(0xFFEAF2FA),
                        Color(0xFFF3F6FC),
                        Color(0xFFE8EFF8),
                      ],
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight > 36
                        ? constraints.maxHeight - 36
                        : 0,
                  ),
                  child: Align(
                    alignment: showFormTopAligned
                        ? Alignment.topCenter
                        : Alignment.center,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: _buildBody(context, cs, accent),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, ColorScheme cs, Color accent) {
    if (_loadingInvite) {
      return IosGlassCard(
        key: const Key('register_invite_loading'),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              'Проверяем QR-код квитанции...',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
          ],
        ),
      );
    }

    if (_inviteError != null || _invite == null) {
      return _buildInviteErrorCard(context, cs, accent);
    }

    if (_invite!.alreadyRegistered) {
      // Переход на LoginScreen уже запланирован в postFrameCallback
      return IosGlassCard(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 14),
            Text(
              'Квартира уже зарегистрирована — открываем экран входа...',
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurface, fontSize: 14),
            ),
          ],
        ),
      );
    }

    if (_invite!.hasPendingRequest) {
      return _buildPendingExistsCard(context, cs, accent, _invite!);
    }

    if (!_invite!.valid || !_invite!.canRegister) {
      return _buildInviteErrorCard(context, cs, accent);
    }

    if (_submitted) {
      return _buildSubmittedCard(context, cs, accent, _invite!);
    }

    return _buildForm(context, cs, accent, _invite!);
  }

  Widget _buildInviteErrorCard(
    BuildContext context,
    ColorScheme cs,
    Color accent,
  ) {
    final red = AppTheme.red(context);
    return IosGlassCard(
      key: const Key('register_invite_error_card'),
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: IosSquircleIcon(
              icon: _inviteNotFound
                  ? Icons.qr_code_2_rounded
                  : Icons.wifi_off_rounded,
              color: red,
              size: 64,
              iconSize: 32,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            _inviteNotFound
                ? 'QR-код недействителен'
                : 'Не удалось проверить QR-код',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _inviteError ?? 'Ссылка приглашения недействительна или устарела.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: cs.onSurface.withAlpha(190),
            ),
          ),
          const SizedBox(height: 20),
          if (!_inviteNotFound) ...[
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                key: const Key('register_retry_invite_btn'),
                onPressed: _loadInvite,
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text(
                  'Повторить проверку',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          SizedBox(
            height: 48,
            child: OutlinedButton(
              key: const Key('register_go_to_login_btn'),
              onPressed: () => _returnToLogin(),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Перейти к экрану входа',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingExistsCard(
    BuildContext context,
    ColorScheme cs,
    Color accent,
    ResidentInviteInfo invite,
  ) {
    final orange = AppTheme.orange(context);
    return IosGlassCard(
      key: const Key('register_pending_exists_card'),
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: IosSquircleIcon(
              icon: Icons.hourglass_top_rounded,
              color: orange,
              size: 64,
              iconSize: 32,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Заявка уже отправлена',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w800,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            (invite.message != null && invite.message!.isNotEmpty)
                ? invite.message!
                : 'Заявка на регистрацию для этой квартиры уже отправлена '
                    'и ожидает подтверждения администратором УК.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.4,
              color: cs.onSurface.withAlpha(195),
            ),
          ),
          const SizedBox(height: 16),
          _buildReadOnlySummaryBox(context, cs, accent, invite),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: FilledButton(
              key: const Key('register_go_to_login_btn'),
              onPressed: () => _returnToLogin(),
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Перейти к экрану входа',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReadOnlySummaryBox(
    BuildContext context,
    ColorScheme cs,
    Color accent,
    ResidentInviteInfo invite,
  ) {
    final green = AppTheme.green(context);
    return Container(
      key: const Key('register_readonly_account_card'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withAlpha(14),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: accent.withAlpha(60)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.verified_rounded, size: 17, color: green),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Привязано по QR-коду чека (только чтение)',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: green,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _readonlyRow(
            cs,
            Icons.apartment_rounded,
            'Организация',
            invite.organizationCity != null && invite.organizationCity!.isNotEmpty
                ? '${invite.organizationName} (${invite.organizationCity})'
                : invite.organizationName,
          ),
          if (invite.address.isNotEmpty) ...[
            const SizedBox(height: 6),
            _readonlyRow(
              cs,
              Icons.location_on_outlined,
              'Адрес дома',
              invite.address,
            ),
          ],
          if (invite.apartment.isNotEmpty) ...[
            const SizedBox(height: 6),
            _readonlyRow(
              cs,
              Icons.door_front_door_outlined,
              'Квартира',
              invite.apartment,
            ),
          ],
          if (invite.accountNumber.isNotEmpty) ...[
            const SizedBox(height: 6),
            _readonlyRow(
              cs,
              Icons.receipt_long_outlined,
              'Лицевой счёт',
              invite.accountNumber,
              bold: true,
            ),
          ],
        ],
      ),
    );
  }

  Widget _readonlyRow(
    ColorScheme cs,
    IconData icon,
    String label,
    String value, {
    bool bold = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1.5),
          child: Icon(icon, size: 15, color: cs.onSurface.withAlpha(145)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: RichText(
            text: TextSpan(
              style: TextStyle(
                fontSize: 13.5,
                color: cs.onSurface,
                height: 1.3,
              ),
              children: [
                TextSpan(
                  text: '$label: ',
                  style: TextStyle(
                    color: cs.onSurface.withAlpha(155),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                TextSpan(
                  text: value,
                  style: TextStyle(
                    fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSubmittedCard(
    BuildContext context,
    ColorScheme cs,
    Color accent,
    ResidentInviteInfo invite,
  ) {
    final green = AppTheme.green(context);
    final orange = AppTheme.orange(context);
    return IosGlassCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: IosSquircleIcon(
              icon: Icons.mark_email_read_rounded,
              color: green,
              size: 68,
              iconSize: 34,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Заявка отправлена',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: cs.onSurface,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _submittedMessage,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: cs.onSurface.withAlpha(195),
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: accent.withAlpha(18),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent.withAlpha(65)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _submittedPhone.isNotEmpty
                      ? 'Логин для входа: $_submittedEmail или $_submittedPhone'
                      : 'Логин для входа: $_submittedEmail',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${invite.organizationName} · Л/С ${invite.accountNumber}',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: cs.onSurface.withAlpha(185),
                  ),
                ),
                if (_rememberCredentials) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(Icons.check_circle_rounded, size: 16, color: green),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Логин и пароль сохранены — после одобрения администратором вход откроется в одно нажатие.',
                          style: TextStyle(
                            fontSize: 12,
                            color: green,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (_checkStatusNotice != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: orange.withAlpha(22),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: orange.withAlpha(80)),
              ),
              child: Text(
                _checkStatusNotice!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: orange,
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              key: const Key('register_check_and_login_btn'),
              onPressed: _checkingApproval ? null : _checkAndLoginNow,
              style: FilledButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: _checkingApproval
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.login_rounded),
              label: Text(
                _checkingApproval ? 'Проверяем статус...' : 'Проверить и войти',
                style:
                    const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 46,
            child: OutlinedButton(
              key: const Key('register_done_return_login_btn'),
              onPressed: _checkingApproval ? null : () => _returnToLogin(),
              style: OutlinedButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              child: const Text(
                'Перейти к экрану входа',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildForm(
    BuildContext context,
    ColorScheme cs,
    Color accent,
    ResidentInviteInfo invite,
  ) {
    final red = AppTheme.red(context);
    final inputStyle = TextStyle(color: cs.onSurface, fontSize: 16);

    final formWidget = Form(
      key: _formKey,
      autovalidateMode: _attemptedSubmit
          ? AutovalidateMode.onUserInteraction
          : AutovalidateMode.disabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Закреплённые данные квартиры из QR-кода чека (только чтение)
          IosGlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildReadOnlySummaryBox(context, cs, accent, invite),
                const SizedBox(height: 10),
                Text(
                  'После отправки заявки администратор УК сверит ФИО и подтвердит доступ к вашему лицевому счёту. '
                  'Принимаются только российские почтовые сервисы (.ru, .рф, mail.ru, yandex.ru, rambler.ru, vk.ru и др.).',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.35,
                    color: cs.onSurface.withAlpha(170),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          if (_submitError != null) ...[
            IosGlassCard(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded, color: red, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _submitError!,
                      style: TextStyle(
                        color: red,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // 2. Личные данные, телефон, российская почта и пароль
          IosGlassCard(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ваши данные для входа',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Отдельный логин придумывать не нужно — для входа в «Кабинет жильца» используйте ваш номер телефона или Email и пароль ниже.',
                  key: const Key('register_login_credentials_note'),
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: cs.onSurface.withAlpha(170),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('register_fullname_field'),
                  controller: _fullNameCtrl,
                  focusNode: _fullNameFocus,
                  enabled: !_submitting,
                  style: inputStyle,
                  scrollPadding: const EdgeInsets.only(bottom: 120),
                  textCapitalization: TextCapitalization.words,
                  textInputAction:
                      kIsWeb ? TextInputAction.done : TextInputAction.next,
                  onEditingComplete:
                      kIsWeb ? () => _fullNameFocus.unfocus() : null,
                  onTapOutside:
                      kIsWeb ? (_) => _fullNameFocus.unfocus() : null,
                  autofillHints: kIsWeb ? null : const [AutofillHints.name],
                  decoration: _fieldDecoration(
                    cs,
                    label: 'ФИО собственника / жильца *',
                    hint: 'Иванов Иван Иванович',
                    icon: Icons.person_outline_rounded,
                  ),
                  validator: (v) {
                    final trimmed = (v ?? '').trim();
                    if (trimmed.isEmpty) return 'Укажите ФИО';
                    if (trimmed.length < 3) return 'Минимум 3 символа';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('register_phone_field'),
                  controller: _phoneCtrl,
                  focusNode: _phoneFocus,
                  enabled: !_submitting,
                  style: inputStyle,
                  scrollPadding: const EdgeInsets.only(bottom: 120),
                  keyboardType: TextInputType.phone,
                  textInputAction:
                      kIsWeb ? TextInputAction.done : TextInputAction.next,
                  onEditingComplete:
                      kIsWeb ? () => _phoneFocus.unfocus() : null,
                  onTapOutside: kIsWeb ? (_) => _phoneFocus.unfocus() : null,
                  autofillHints:
                      kIsWeb ? null : const [AutofillHints.telephoneNumber],
                  inputFormatters: const [RussianPhoneInputFormatter()],
                  decoration: _fieldDecoration(
                    cs,
                    label: 'Номер телефона *',
                    hint: '+7 (988) 453-35-56',
                    helperText:
                        'Введите с 8 (8988...) или 10 цифр (988...) — код +7 подставится автоматически. По телефону можно входить в кабинет.',
                    icon: Icons.phone_outlined,
                  ),
                  validator: validateRussianPhone,
                ),
                const SizedBox(height: 12),
                TapRegion(
                  groupId: _emailTapRegionGroup,
                  onTapOutside: kIsWeb ? (_) => _emailFocus.unfocus() : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        key: const Key('register_email_field'),
                        controller: _emailCtrl,
                        focusNode: _emailFocus,
                        groupId: _emailTapRegionGroup,
                        enabled: !_submitting,
                        style: inputStyle,
                        scrollPadding: const EdgeInsets.only(bottom: 120),
                        autocorrect: false,
                        textCapitalization: TextCapitalization.none,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction:
                            kIsWeb ? TextInputAction.done : TextInputAction.next,
                        onEditingComplete:
                            kIsWeb ? () => _emailFocus.unfocus() : null,
                        autofillHints: kIsWeb
                            ? null
                            : const [
                                AutofillHints.email,
                                AutofillHints.username,
                              ],
                        decoration: _fieldDecoration(
                          cs,
                          label: 'Российская почта (Email) *',
                          hint: 'ivanov@mail.ru или yandex.ru',
                          helperText:
                              'Только российские сервисы: mail.ru, yandex.ru, bk.ru, rambler.ru, vk.ru, .ru / .рф',
                          icon: Icons.email_outlined,
                        ),
                        validator: RussianEmailValidator.validate,
                      ),
                      EmailDomainChips(
                        controller: _emailCtrl,
                        allowPhoneMode: false,
                        padding: const EdgeInsets.only(top: 8),
                        containerKey: const Key('register_email_domain_chips'),
                      ),
                    ],
                  ),
                ),
                // Точечная подсветка зарубежной почты без setState всей формы
                // (не сбивает фокус и экранную клавиатуру на мобильном Web).
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _emailCtrl,
                  builder: (context, value, _) {
                    final trimmed = value.text.trim();
                    final err = trimmed.contains('@')
                        ? RussianEmailValidator.validate(trimmed)
                        : null;
                    if (err == null) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 6, left: 12, right: 8),
                      child: Text(
                        err,
                        key: const Key('register_email_inline_error'),
                        style: TextStyle(
                          color: red,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
                _buildPasswordField(
                  fieldKey: const Key('register_password_field'),
                  toggleKey: const Key('register_password_toggle_btn'),
                  controller: _passwordCtrl,
                  focusNode: _passwordFocus,
                  cs: cs,
                  inputStyle: inputStyle,
                  label: 'Пароль *',
                  hint: 'Минимум 8 символов (буквы и цифры)',
                  icon: Icons.lock_outline_rounded,
                  textInputAction:
                      kIsWeb ? TextInputAction.done : TextInputAction.next,
                  onEditingComplete:
                      kIsWeb ? () => _passwordFocus.unfocus() : null,
                  validator: _validatePassword,
                ),
                const SizedBox(height: 12),
                _buildPasswordField(
                  fieldKey: const Key('register_confirm_password_field'),
                  toggleKey: const Key('register_confirm_password_toggle_btn'),
                  controller: _confirmPasswordCtrl,
                  focusNode: _confirmFocus,
                  cs: cs,
                  inputStyle: inputStyle,
                  label: 'Повторите пароль *',
                  icon: Icons.lock_reset_rounded,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) {
                    final emailText = _emailCtrl.text.trim();
                    final emailErr = emailText.isNotEmpty
                        ? RussianEmailValidator.validate(emailText)
                        : null;
                    if (!_submitting && emailErr == null) _submit();
                  },
                  validator: (v) {
                    if ((v ?? '').isEmpty) return 'Повторите пароль';
                    if (v != _passwordCtrl.text) return 'Пароли не совпадают';
                    return null;
                  },
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  key: const Key('register_remember_switch'),
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: _rememberCredentials,
                  onChanged: _submitting
                      ? null
                      : (v) => setState(() => _rememberCredentials = v),
                  title: Text(
                    'Запомнить вход',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  subtitle: Text(
                    'Сохранить логин и пароль для быстрого входа после подтверждения',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cs.onSurface.withAlpha(140),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _emailCtrl,
            builder: (context, value, _) {
              final emailText = value.text.trim();
              final emailSyncError = emailText.isNotEmpty
                  ? RussianEmailValidator.validate(emailText)
                  : null;
              final canSubmit = !_submitting && emailSyncError == null;
              return SizedBox(
                height: 52,
                child: FilledButton(
                  key: const Key('register_submit_btn'),
                  onPressed: canSubmit ? _submit : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: _submitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          emailSyncError != null
                              ? 'Укажите российскую почту'
                              : 'Отправить заявку в УК',
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          TextButton(
            key: const Key('register_switch_to_login_btn'),
            onPressed: _submitting ? null : () => _returnToLogin(),
            child: const Text('Уже есть аккаунт? Войти'),
          ),
        ],
      ),
    );

    // На Web обходим AutofillGroup: скрытый DOM <form> ломает фокус и
    // открытие экранной клавиатуры в мобильных Safari и Chrome.
    return kIsWeb ? formWidget : AutofillGroup(child: formWidget);
  }

  Widget _buildPasswordField({
    required Key fieldKey,
    required Key toggleKey,
    required WebSafePasswordController controller,
    required FocusNode focusNode,
    required ColorScheme cs,
    required TextStyle inputStyle,
    required String label,
    String? hint,
    required IconData icon,
    required TextInputAction textInputAction,
    VoidCallback? onEditingComplete,
    ValueChanged<String>? onFieldSubmitted,
    required FormFieldValidator<String> validator,
  }) {
    Widget buildEyeToggle() => ListenableBuilder(
          listenable: controller,
          builder: (_, _) => IconButton(
            key: toggleKey,
            icon: Icon(
              controller.obscured
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 20,
            ),
            onPressed: controller.toggleObscured,
          ),
        );

    if (kIsWeb) {
      // На Web (особенно Chrome на iOS / iPhone 17) не используем `obscureText: true`:
      // скрытый DOM `<input type="password">` за пределами экрана блокирует вызов
      // клавиатуры. Пароль маскируется точками `•` через WebSafePasswordController.
      return TextFormField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        enabled: !_submitting,
        style: inputStyle,
        scrollPadding: const EdgeInsets.only(bottom: 120),
        obscureText: false,
        keyboardType: TextInputType.text,
        textCapitalization: TextCapitalization.none,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        smartDashesType: SmartDashesType.disabled,
        smartQuotesType: SmartQuotesType.disabled,
        spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
        textInputAction: textInputAction,
        onEditingComplete: onEditingComplete,
        onTapOutside: (_) => focusNode.unfocus(),
        onFieldSubmitted: onFieldSubmitted,
        decoration: _fieldDecoration(
          cs,
          label: label,
          hint: hint,
          icon: icon,
          suffixIcon: buildEyeToggle(),
        ),
        validator: validator,
      );
    }

    return ListenableBuilder(
      listenable: controller,
      builder: (_, _) => TextFormField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        enabled: !_submitting,
        style: inputStyle,
        scrollPadding: const EdgeInsets.only(bottom: 120),
        obscureText: controller.obscured,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: textInputAction,
        autofillHints: const [AutofillHints.newPassword],
        onFieldSubmitted: onFieldSubmitted,
        decoration: _fieldDecoration(
          cs,
          label: label,
          hint: hint,
          icon: icon,
          suffixIcon: IconButton(
            key: toggleKey,
            icon: Icon(
              controller.obscured
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 20,
            ),
            onPressed: controller.toggleObscured,
          ),
        ),
        validator: validator,
      ),
    );
  }

  InputDecoration _fieldDecoration(
    ColorScheme cs, {
    required String label,
    String? hint,
    String? helperText,
    String? errorText,
    required IconData icon,
    Widget? suffixIcon,
  }) {
    final radius = BorderRadius.circular(12);
    return InputDecoration(
      labelText: label,
      hintText: hint,
      helperText: helperText,
      helperMaxLines: 3,
      errorText: errorText,
      errorMaxLines: 3,
      isDense: true,
      prefixIcon: Icon(icon, size: 19, color: cs.onSurface.withAlpha(155)),
      suffixIcon: suffixIcon,
      border: OutlineInputBorder(borderRadius: radius),
      enabledBorder: OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: cs.onSurface.withAlpha(45)),
      ),
    );
  }
}
