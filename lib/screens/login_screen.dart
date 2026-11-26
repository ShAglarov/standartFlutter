import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/auth_providers.dart';
import '../services/server_manager.dart';
import '../utils/app_theme.dart';
import '../widgets/ios_ui.dart';
import 'server_list_screen.dart';
import 'add_server_screen.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen>
    with SingleTickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _firstBuild = true;
  bool _obscurePassword = true;

  late final AnimationController _pulseController;
  late final Animation<double> _pulseAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (_formKey.currentState!.validate()) {
      await ref.read(authProvider.notifier).login(
            _usernameController.text.trim(),
            _passwordController.text,
          );

      final state = ref.read(authProvider);
      if (state.errorMessage != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(state.errorMessage!),
            backgroundColor: AppTheme.red(context),
          ),
        );
      }
    }
  }

  void _openServerList() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.55,
        minChildSize: 0.35,
        maxChildSize: 0.85,
        builder: (_, controller) => ClipRRect(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppTheme.sheetCornerRadius),
          ),
          child: const ServerListScreen(),
        ),
      ),
    );
  }

  void _openAddServerScreen() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AddServerScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final authState = ref.watch(authProvider);
    final serverState = ref.watch(serverStateProvider).value ??
        ref.read(serverManagerProvider).state;
    final activeServer = serverState.activeServer;

    if (_firstBuild && serverState.servers.isEmpty) {
      _firstBuild = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _openAddServerScreen();
      });
    } else {
      _firstBuild = false;
    }

    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final accent = AppTheme.accent(context);
    final screenSize = MediaQuery.sizeOf(context);
    const accentCyan = Color(0xFF00BCD4);

    return Scaffold(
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
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 24,
                ),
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
                        const SizedBox(height: 30),

                        // Выбор сервера — iOS Glass Card
                        IosGlassCard(
                          onTap: _openServerList,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Row(
                            children: [
                              IosSquircleIcon(
                                icon: Icons.dns_rounded,
                                color: accent,
                                size: 34,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      activeServer?.name ?? 'Сервер не выбран',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: cs.onSurface,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      activeServer?.displayURL ??
                                          'Нажмите для настройки',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: cs.onSurface.withAlpha(135),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                color: cs.onSurface.withAlpha(90),
                                size: 20,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Поля входа в единой iOS-карточке
                        IosGlassCard(
                          child: Column(
                            children: [
                              TextFormField(
                                controller: _usernameController,
                                style: TextStyle(
                                  color: cs.onSurface,
                                  fontSize: 15.5,
                                ),
                                autocorrect: false,
                                textInputAction: TextInputAction.next,
                                decoration: InputDecoration(
                                  filled: false,
                                  labelText: 'Логин',
                                  prefixIcon: Icon(
                                    Icons.person_outline_rounded,
                                    color: cs.onSurface.withAlpha(140),
                                    size: 20,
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
                                validator: (v) =>
                                    v == null || v.trim().isEmpty
                                        ? 'Введите логин'
                                        : null,
                              ),
                              Divider(
                                height: 1,
                                indent: 46,
                                endIndent: 14,
                                color: cs.onSurface.withAlpha(18),
                              ),
                              TextFormField(
                                controller: _passwordController,
                                obscureText: _obscurePassword,
                                style: TextStyle(
                                  color: cs.onSurface,
                                  fontSize: 15.5,
                                ),
                                textInputAction: TextInputAction.done,
                                onFieldSubmitted: (_) => _handleLogin(),
                                decoration: InputDecoration(
                                  filled: false,
                                  labelText: 'Пароль',
                                  prefixIcon: Icon(
                                    Icons.lock_outline_rounded,
                                    color: cs.onSurface.withAlpha(140),
                                    size: 20,
                                  ),
                                  suffixIcon: IconButton(
                                    icon: Icon(
                                      _obscurePassword
                                          ? Icons.visibility_outlined
                                          : Icons.visibility_off_outlined,
                                      size: 20,
                                      color: cs.onSurface.withAlpha(120),
                                    ),
                                    onPressed: () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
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
                                ),
                                validator: (v) =>
                                    v == null || v.isEmpty
                                        ? 'Введите пароль'
                                        : null,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),

                        // Кнопка входа
                        SizedBox(
                          height: 52,
                          child: FilledButton(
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
                      ],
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
