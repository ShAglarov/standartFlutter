import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/auth_providers.dart';
import '../services/secure_storage_service.dart';
import '../utils/app_theme.dart';
import '../utils/login_input_formatter.dart';
import '../utils/qr_invite_link.dart';
import '../utils/web_safe_password_controller.dart';
import '../widgets/email_domain_chips.dart';
import '../widgets/ios_ui.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = WebSafePasswordController();
  final _usernameFocus = FocusNode();
  final _passwordFocus = FocusNode();
  final Object _usernameTapRegionGroup = Object();
  bool _rememberMe = true;

  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
      value: kIsWeb ? 0.5 : 0.0,
    );
    if (!kIsWeb) {
      _pulseController.repeat(reverse: true);
    }
    _pulseAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
    _loadSavedCredentials();
  }

  Future<void> _loadSavedCredentials() async {
    final storage = ref.read(secureStorageServiceProvider);
    final remember = await storage.getRememberMe();
    final savedUser = await storage.getSavedUsername();
    final savedPass = await storage.getSavedPassword();
    if (!mounted) return;
    setState(() {
      _rememberMe = remember;
      if (remember && savedUser != null && savedUser.isNotEmpty) {
        _usernameController.text = formatLoginInitialValue(savedUser);
      }
      if (remember && savedPass != null && savedPass.isNotEmpty) {
        _passwordController.text = savedPass;
      }
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    _usernameFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  void _showForgotCredentialsDialog() {
    final cs = Theme.of(context).colorScheme;
    final accent = AppTheme.accent(context);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('login_forgot_credentials_dialog'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            IosSquircleIcon(
              icon: Icons.lock_reset_rounded,
              color: accent,
              size: 36,
              iconSize: 20,
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Text(
                'Восстановление доступа',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: Text(
          'Если вы забыли логин или пароль от «Кабинета жильца», обратитесь в офис вашей управляющей компании.\n\n'
          'Специалист проверит данные по вашему лицевому счёту и поможет восстановить доступ. '
          'Для подтверждения личности при обращении возьмите с собой паспорт и квитанцию или номер лицевого счёта.',
          style: TextStyle(
            color: cs.onSurface.withAlpha(210),
            fontSize: 14,
            height: 1.45,
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text('Понятно'),
          ),
        ],
      ),
    );
  }

  Future<void> _handleLogin() async {
    if (_formKey.currentState!.validate()) {
      final normalizedLogin = normalizeLoginForSubmit(_usernameController.text);
      await ref.read(authProvider.notifier).login(
            normalizedLogin,
            _passwordController.text,
            rememberMe: _rememberMe,
          );
      if (!mounted) return;

      final state = ref.read(authProvider);
      if (state.status == AuthStatus.authenticated) {
        if (!kIsWeb) {
          TextInput.finishAutofillContext(shouldSave: _rememberMe);
        }
      } else if (state.errorMessage != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(state.errorMessage!),
            backgroundColor: AppTheme.red(context),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final loginNotice = ref.watch(loginNoticeProvider);

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppTheme.accent(context);
    final screenSize = MediaQuery.sizeOf(context);
    const accentCyan = Color(0xFF00BCD4);

    final passwordDecoration = InputDecoration(
      filled: false,
      labelText: 'Пароль',
      prefixIcon: Icon(
        Icons.lock_outline_rounded,
        color: cs.onSurface.withAlpha(140),
        size: 20,
      ),
      suffixIcon: ListenableBuilder(
        listenable: _passwordController,
        builder: (_, _) => IconButton(
          key: const Key('login_password_toggle_btn'),
          icon: Icon(
            _passwordController.obscured
                ? Icons.visibility_outlined
                : Icons.visibility_off_outlined,
            size: 20,
            color: cs.onSurface.withAlpha(120),
          ),
          onPressed: _passwordController.toggleObscured,
        ),
      ),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 14,
      ),
    );

    final passwordField = kIsWeb
        ? TextFormField(
            key: const Key('login_password_field'),
            controller: _passwordController,
            focusNode: _passwordFocus,
            obscureText: false,
            keyboardType: TextInputType.text,
            textCapitalization: TextCapitalization.none,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            smartDashesType: SmartDashesType.disabled,
            smartQuotesType: SmartQuotesType.disabled,
            spellCheckConfiguration: const SpellCheckConfiguration.disabled(),
            style: TextStyle(
              color: cs.onSurface,
              fontSize: 16,
            ),
            scrollPadding: const EdgeInsets.only(bottom: 120),
            textInputAction: TextInputAction.done,
            onTapOutside: (_) => _passwordFocus.unfocus(),
            onFieldSubmitted: (_) => _handleLogin(),
            decoration: passwordDecoration,
            validator: (v) =>
                v == null || v.isEmpty ? 'Введите пароль' : null,
          )
        : ListenableBuilder(
            listenable: _passwordController,
            builder: (_, _) => TextFormField(
              key: const Key('login_password_field'),
              controller: _passwordController,
              focusNode: _passwordFocus,
              obscureText: _passwordController.obscured,
              autocorrect: false,
              enableSuggestions: false,
              style: TextStyle(
                color: cs.onSurface,
                fontSize: 16,
              ),
              scrollPadding: const EdgeInsets.only(bottom: 120),
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => _handleLogin(),
              decoration: passwordDecoration,
              validator: (v) =>
                  v == null || v.isEmpty ? 'Введите пароль' : null,
            ),
          );

    final credentialsCard = IosGlassCard(
      child: Column(
        children: [
          TapRegion(
            groupId: _usernameTapRegionGroup,
            onTapOutside: kIsWeb ? (_) => _usernameFocus.unfocus() : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('login_username_field'),
                  controller: _usernameController,
                  focusNode: _usernameFocus,
                  groupId: _usernameTapRegionGroup,
                  style: TextStyle(
                    color: cs.onSurface,
                    fontSize: 16,
                  ),
                  scrollPadding: const EdgeInsets.only(bottom: 120),
                  autocorrect: false,
                  textCapitalization: TextCapitalization.none,
                  keyboardType: TextInputType.emailAddress,
                  inputFormatters: const [SmartLoginInputFormatter()],
                  autofillHints: kIsWeb
                      ? null
                      : const [
                          AutofillHints.username,
                          AutofillHints.email,
                          AutofillHints.telephoneNumber,
                        ],
                  textInputAction:
                      kIsWeb ? TextInputAction.done : TextInputAction.next,
                  onEditingComplete:
                      kIsWeb ? () => _usernameFocus.unfocus() : null,
                  decoration: InputDecoration(
                    filled: false,
                    labelText: 'Email или телефон',
                    hintText: 'ivanov@mail.ru или +7 (988) 453-35-56',
                    prefixIcon: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _usernameController,
                      builder: (_, value, _) {
                        final kind = detectLoginInputKind(value.text);
                        final IconData icon;
                        final Color color;
                        if (kind == LoginInputKind.phone) {
                          icon = Icons.phone_outlined;
                          color = accent;
                        } else if (value.text.contains('@')) {
                          icon = Icons.email_outlined;
                          color = accent;
                        } else {
                          icon = Icons.person_outline_rounded;
                          color = cs.onSurface.withAlpha(140);
                        }
                        return Icon(icon, color: color, size: 20);
                      },
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    errorBorder: InputBorder.none,
                    focusedErrorBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                  ),
                  validator: validateLoginIdentifier,
                ),
                EmailDomainChips(
                  controller: _usernameController,
                  allowPhoneMode: true,
                  containerKey: const Key('login_email_domain_chips'),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            indent: 46,
            endIndent: 14,
            color: cs.onSurface.withAlpha(18),
          ),
          passwordField,
        ],
      ),
    );

    return Scaffold(
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          // Фоновый градиент в стиле iOS 27.2.1 / Pulse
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

          // Мягкие световые орбы
          Positioned(
            top: screenSize.height * 0.10,
            right: -60,
            child: AnimatedBuilder(
              animation: _pulseAnimation,
              builder: (_, _) => Container(
                width: 220 + _pulseAnimation.value * 24,
                height: 220 + _pulseAnimation.value * 24,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      accentCyan.withAlpha(isDark ? 32 : 20),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            bottom: screenSize.height * 0.12,
            left: -80,
            child: AnimatedBuilder(
              animation: _pulseAnimation,
              builder: (_, _) => Container(
                width: 260 + (1 - _pulseAnimation.value) * 28,
                height: 260 + (1 - _pulseAnimation.value) * 28,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      accent.withAlpha(isDark ? 28 : 18),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Основной контент
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 24,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: constraints.maxHeight > 48
                        ? constraints.maxHeight - 48
                        : 0,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Логотип в iOS squircle
                        Center(
                          child: IosSquircleIcon(
                            icon: Icons.home_work_rounded,
                            color: accent,
                            secondaryColor: const Color(0xFF0077B6),
                            size: 76,
                            iconSize: 40,
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Кабинет жильца',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: cs.onSurface,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Начисления, чеки и заявки по дому',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: cs.onSurface.withAlpha(140),
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 24),

                        if (loginNotice != null && loginNotice.isNotEmpty) ...[
                          IosGlassCard(
                            key: const Key('login_notice_banner'),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline_rounded,
                                  color: accent,
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    loginNotice,
                                    style: TextStyle(
                                      color: cs.onSurface,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      height: 1.35,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                InkWell(
                                  onTap: () => ref
                                      .read(loginNoticeProvider.notifier)
                                      .clear(),
                                  borderRadius: BorderRadius.circular(12),
                                  child: Padding(
                                    padding: const EdgeInsets.all(2),
                                    child: Icon(
                                      Icons.close_rounded,
                                      size: 18,
                                      color: cs.onSurface.withAlpha(130),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                        ],

                        // Поля входа в единой iOS-карточке (на Web без AutofillGroup для стабильной клавиатуры)
                        if (kIsWeb)
                          credentialsCard
                        else
                          AutofillGroup(child: credentialsCard),
                        const SizedBox(height: 10),

                        // Переключатель «Запомнить вход»
                        IosGlassCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          child: SwitchListTile.adaptive(
                            key: const Key('login_remember_me_switch'),
                            contentPadding: EdgeInsets.zero,
                            dense: true,
                            value: _rememberMe,
                            onChanged: (v) async {
                              setState(() => _rememberMe = v);
                              if (!v) {
                                final storage =
                                    ref.read(secureStorageServiceProvider);
                                await storage.saveRememberedCredentials(
                                  username: '',
                                  password: '',
                                  rememberMe: false,
                                );
                              }
                            },
                            title: Text(
                              'Запомнить вход',
                              style: TextStyle(
                                color: cs.onSurface,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              'Сохранять пароль для быстрого входа',
                              style: TextStyle(
                                color: cs.onSurface.withAlpha(135),
                                fontSize: 11.5,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Кнопка входа
                        SizedBox(
                          height: 52,
                          child: FilledButton(
                            key: const Key('login_submit_btn'),
                            onPressed:
                                authState.isLoading ? null : _handleLogin,
                            style: FilledButton.styleFrom(
                              backgroundColor: accent,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: authState.isLoading
                                ? const SizedBox(
                                    height: 20,
                                    width: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Text(
                                    'Войти',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Подсказки: регистрация по QR с чека и восстановление доступа через офис УК
                        IosGlassCard(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Column(
                            children: [
                              Row(
                                key: const Key('login_qr_register_hint'),
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  IosSquircleIcon(
                                    icon: Icons.qr_code_scanner_rounded,
                                    color: accent,
                                    size: 36,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Нет аккаунта?',
                                          style: TextStyle(
                                            color: cs.onSurface,
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          'Для регистрации отсканируйте QR-код «Кабинет жильца» на вашей квитанции или чеке.',
                                          style: TextStyle(
                                            color: cs.onSurface.withAlpha(175),
                                            fontSize: 12.5,
                                            height: 1.35,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                ),
                                child: Divider(
                                  height: 1,
                                  color: cs.onSurface.withAlpha(18),
                                ),
                              ),
                              InkWell(
                                key: const Key('login_forgot_credentials_hint'),
                                onTap: _showForgotCredentialsDialog,
                                borderRadius: BorderRadius.circular(10),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const IosSquircleIcon(
                                      icon: Icons.lock_reset_rounded,
                                      color: Color(0xFF0077B6),
                                      size: 36,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Забыли логин или пароль?',
                                            style: TextStyle(
                                              color: cs.onSurface,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            'Для восстановления доступа обратитесь в офис вашей управляющей компании — специалисты помогут восстановить логин и пароль.',
                                            style: TextStyle(
                                              color:
                                                  cs.onSurface.withAlpha(175),
                                              fontSize: 12.5,
                                              height: 1.35,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        left: 6,
                                        top: 8,
                                      ),
                                      child: Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                        color: cs.onSurface.withAlpha(100),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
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
          ),
        ],
      ),
    );
  }
}
