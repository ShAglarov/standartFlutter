import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/resident_models.dart';
import '../providers/auth_providers.dart';
import '../providers/theme_provider.dart';
import '../services/print_service.dart';
import '../services/resident_auth_service.dart';
import '../services/resident_chat_read_service.dart';
import '../utils/app_theme.dart';
import '../widgets/ios_ui.dart';
import 'resident_account_profile_screen.dart';
import 'resident_announcements_list_screen.dart';
import 'resident_home_screen.dart';

class ResidentProfileScreen extends ConsumerStatefulWidget {
  const ResidentProfileScreen({super.key});

  @override
  ConsumerState<ResidentProfileScreen> createState() =>
      _ResidentProfileScreenState();
}

class _ResidentProfileScreenState extends ConsumerState<ResidentProfileScreen> {
  ResidentResponse? _profile;
  Map<String, dynamic>? _managementCompany;
  List<Map<String, dynamic>>? _accounts;
  PrintPreferences _printPrefs = const PrintPreferences();
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadProfile();
    _loadPrintPrefs();
  }

  Future<void> _loadPrintPrefs() async {
    final prefs = await ref.read(printServiceProvider).loadPreferences();
    if (mounted) {
      setState(() => _printPrefs = prefs);
    }
  }

  Future<void> _loadProfile() async {
    try {
      final cached = ref.read(residentProfileProvider);
      if (cached != null) {
        setState(() {
          _profile = cached;
          _isLoading = false;
        });
      }

      final authService = ref.read(residentAuthServiceProvider);

      if (_profile == null) {
        final profile = await authService.getMyProfile();
        ref.read(residentProfileProvider.notifier).set(profile);
        if (mounted) {
          setState(() {
            _profile = profile;
            _isLoading = false;
          });
        }
      }

      final mc = await authService.getMyManagementCompany();
      if (mounted) {
        setState(() => _managementCompany = mc);
      }

      final accounts = await authService.getMyAccount();
      if (mounted) {
        setState(() => _accounts = accounts);
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final accent = AppTheme.accent(context);
    final currentThemePref = ref.watch(themeControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Мой профиль'),
      ),
      body: IosAdaptiveBody(
        maxWidth: 780,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _profile == null
                ? IosEmptyState(
                    icon: Icons.person_off_outlined,
                    iconColor: AppTheme.red(context),
                    title: 'Не удалось загрузить профиль',
                    action: FilledButton.icon(
                      onPressed: () {
                        setState(() => _isLoading = true);
                        _loadProfile();
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('Повторить'),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // ── Hero Avatar & Name ──
                        IosGlassCard(
                          padding: const EdgeInsets.fromLTRB(20, 22, 20, 18),
                          child: Column(
                            children: [
                              Center(
                                child: Container(
                                  width: 82,
                                  height: 82,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: LinearGradient(
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                      colors: [
                                        accent,
                                        AppTheme.systemIndigo,
                                      ],
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: accent.withAlpha(65),
                                        blurRadius: 16,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    _initials(_profile!.fullName),
                                    style: const TextStyle(
                                      fontSize: 30,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _profile!.fullName,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                  color: cs.onSurface,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '@${_profile!.username}',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: cs.onSurface.withAlpha(140),
                                ),
                              ),
                              const SizedBox(height: 10),
                              IosStatusPill(
                                label: 'Кабинет жильца',
                                color: accent,
                                icon: Icons.home_rounded,
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 18),

                        // ── Профиль лицевого счёта и объявления УК ──
                        IosGroupedSection(
                          header: 'Лицевой счёт и сообщения',
                          footer:
                              'Актуальные данные собственника и документы нужны для корректных начислений, перерасчётов, справок и ГИС ЖКХ.',
                          dividerIndent: 52,
                          children: [
                            IosNavTile(
                              icon: Icons.badge_rounded,
                              iconColor: accent,
                              title: 'Мои данные и документы',
                              subtitle: 'Анкета собственника, паспорт, ЕГРН, СНИЛС, счётчики',
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const ResidentAccountProfileScreen(),
                                ),
                              ),
                            ),
                            IosNavTile(
                              icon: Icons.notifications_active_rounded,
                              iconColor: AppTheme.orange(context),
                              title: 'Объявления от УК',
                              subtitle: 'Важные сообщения по дому и лицевому счёту',
                              onTap: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      const ResidentAnnouncementsListScreen(),
                                ),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 22),

                        // ── Личные данные ──
                        IosGroupedSection(
                          header: 'Личные данные',
                          footer: 'Нажмите на строку, чтобы скопировать значение.',
                          dividerIndent: 44,
                          children: [
                            if (_profile!.displayAddress.isNotEmpty)
                              IosDetailRow(
                                icon: Icons.home_outlined,
                                iconColor: accent,
                                label: 'Адрес',
                                value: _profile!.displayAddress,
                                onTap: () =>
                                    _copyToClipboard(_profile!.displayAddress),
                              ),
                            if (_profile!.email.isNotEmpty)
                              IosDetailRow(
                                icon: Icons.mail_outline_rounded,
                                iconColor: AppTheme.systemIndigo,
                                label: 'Email',
                                value: _profile!.email,
                                onTap: () => _copyToClipboard(_profile!.email),
                              ),
                            if (_profile!.phoneNumber != null &&
                                _profile!.phoneNumber!.isNotEmpty)
                              IosDetailRow(
                                icon: Icons.phone_outlined,
                                iconColor: AppTheme.green(context),
                                label: 'Телефон',
                                value: _profile!.phoneNumber!,
                                onTap: () =>
                                    _copyToClipboard(_profile!.phoneNumber!),
                              ),
                          ],
                        ),

                        const SizedBox(height: 22),

                        // ── Оформление и печать чеков (как в teploservice_flutter) ──
                        const IosSectionHeader('Оформление'),
                        IosGlassCard(
                          padding: const EdgeInsets.all(12),
                          child: IosSegmentedControl<ThemePreference>(
                            segments: const {
                              ThemePreference.system: 'Авто',
                              ThemePreference.light: 'Светлая',
                              ThemePreference.dark: 'Тёмная',
                            },
                            selected: currentThemePref,
                            onChanged: (pref) => ref
                                .read(themeControllerProvider.notifier)
                                .setTheme(pref),
                          ),
                        ),
                        const SizedBox(height: 12),
                        IosGroupedSection(
                          header: 'Печать чеков',
                          children: [
                            IosNavTile(
                              icon: Icons.style_rounded,
                              iconColor: AppTheme.green(context),
                              title: 'Вид чека и формат по умолчанию',
                              subtitle:
                                  '${_printPrefs.receiptStyle.label} · ${_printPrefs.receiptLayout.label}',
                              onTap: () =>
                                  _showDefaultReceiptStyleDialog(context),
                            ),
                          ],
                        ),

                        // ── Лицевые счета ──
                        if (_accounts != null && _accounts!.isNotEmpty) ...[
                          const SizedBox(height: 22),
                          const IosSectionHeader('Лицевой счёт'),
                          for (final acc in _accounts!) ...[
                            _buildAccountCard(acc),
                            const SizedBox(height: 10),
                          ],
                        ],

                        // ── Управляющая компания ──
                        if (_managementCompany != null) ...[
                          const SizedBox(height: 14),
                          _buildManagementCompanySection(),
                        ],

                        const SizedBox(height: 22),

                        // ── Аккаунт / Выход ──
                        IosGroupedSection(
                          header: 'Аккаунт',
                          children: [
                            IosNavTile(
                              icon: Icons.logout_rounded,
                              iconColor: AppTheme.red(context),
                              title: 'Выйти из аккаунта',
                              isDestructive: true,
                              showChevron: false,
                              onTap: _confirmLogout,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }

  Future<void> _showDefaultReceiptStyleDialog(BuildContext hostContext) async {
    final printSvc = ref.read(printServiceProvider);
    final loaded = await printSvc.loadPreferences();
    if (!hostContext.mounted) return;
    var selectedStyle = loaded.receiptStyle;
    var selectedLayout = loaded.receiptLayout;

    final saved = await showDialog<bool>(
      context: hostContext,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final accent = AppTheme.accent(ctx);
          return AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.style_rounded, size: 22),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Вид чека по умолчанию',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 460,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Выбранный стандарт будет автоматически открываться в окне печати каждого чека.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: Theme.of(ctx)
                            .colorScheme
                            .onSurface
                            .withAlpha(165),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Стандарт отображения чека',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    for (final st in ReceiptDisplayStyle.values)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: InkWell(
                          onTap: () =>
                              setDialogState(() => selectedStyle = st),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: selectedStyle == st
                                  ? accent.withAlpha(24)
                                  : AppTheme.subtleFill(ctx),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: selectedStyle == st
                                    ? accent
                                    : AppTheme.glassBorder(ctx),
                                width: selectedStyle == st ? 1.5 : 0.8,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  selectedStyle == st
                                      ? Icons.star_rounded
                                      : Icons.radio_button_unchecked_rounded,
                                  size: 18,
                                  color: selectedStyle == st
                                      ? accent
                                      : Theme.of(ctx)
                                          .colorScheme
                                          .onSurface
                                          .withAlpha(120),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            st.label,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            st.standardRef,
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: accent,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        st.subtitle,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: Theme.of(ctx)
                                              .colorScheme
                                              .onSurface
                                              .withAlpha(160),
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
                    const SizedBox(height: 10),
                    const Text(
                      'Формат бумаги по умолчанию',
                      style:
                          TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final lay in ReceiptPrintLayout.values)
                          ChoiceChip(
                            selected: selectedLayout == lay,
                            label: Text(
                              lay.label,
                              style: const TextStyle(fontSize: 12),
                            ),
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) =>
                                setDialogState(() => selectedLayout = lay),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Отмена'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Сохранить по умолчанию'),
              ),
            ],
          );
        },
      ),
    );

    if (saved == true) {
      final clampedSector =
          loaded.receiptSector.clamp(1, selectedLayout.maxSectors);
      final updated = loaded.copyWith(
        receiptStyle: selectedStyle,
        receiptLayout: selectedLayout,
        receiptSector: clampedSector,
      );
      await printSvc.savePreferences(updated);
      if (mounted) {
        setState(() => _printPrefs = updated);
      }
      if (hostContext.mounted) {
        ScaffoldMessenger.of(hostContext).showSnackBar(
          SnackBar(
            content: Text(
              'По умолчанию: ${selectedStyle.label} (${selectedLayout.label})',
            ),
            backgroundColor: AppTheme.green(hostContext),
          ),
        );
      }
    }
  }

  Future<void> _confirmLogout() async {
    final confirm = await showIosConfirmDialog(
      context,
      title: 'Выход из аккаунта',
      message: 'Вы уверены, что хотите выйти из кабинета жильца?',
      confirmLabel: 'Выйти',
      isDestructive: true,
      icon: Icons.logout_rounded,
    );
    if (confirm && mounted) {
      ref.read(residentUnreadCountsProvider.notifier).reset();
      await ref.read(authProvider.notifier).logout();
      if (mounted) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    }
  }

  Widget _buildAccountCard(Map<String, dynamic> acc) {
    final accountNumber = acc['account_number']?.toString() ?? '';
    final fio = acc['fio']?.toString() ?? '';
    final address = acc['address']?.toString() ?? '';
    final area = acc['area'] as num?;
    final serviceType = acc['service_type']?.toString() ?? '';
    final accStatus = acc['status']?.toString() ?? '';
    final jku = acc['jku_identifier']?.toString() ?? '';

    final rows = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        child: Row(
          children: [
            const IosSquircleIcon(
              icon: Icons.receipt_long_rounded,
              color: Colors.teal,
              size: 32,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: GestureDetector(
                onTap: accountNumber.isNotEmpty
                    ? () => _copyToClipboard(accountNumber)
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Лицевой счёт',
                      style: TextStyle(
                        fontSize: 12,
                        color:
                            Theme.of(context).colorScheme.onSurface.withAlpha(135),
                      ),
                    ),
                    Text(
                      accountNumber.isNotEmpty ? accountNumber : '—',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: Colors.teal,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (accountNumber.isNotEmpty)
              IosCircleIconButton(
                icon: Icons.copy_rounded,
                tooltip: 'Скопировать Л/С',
                size: 32,
                iconSize: 16,
                iconColor: Colors.teal,
                onPressed: () => _copyToClipboard(accountNumber),
              ),
          ],
        ),
      ),
      if (fio.isNotEmpty)
        IosDetailRow(
          label: 'ФИО',
          value: fio,
          onTap: () => _copyToClipboard(fio),
        ),
      if (address.isNotEmpty)
        IosDetailRow(
          label: 'Адрес',
          value: address,
          onTap: () => _copyToClipboard(address),
        ),
      if (area != null && area > 0)
        IosDetailRow(
          label: 'Площадь',
          value: '${area.toStringAsFixed(1)} м²',
        ),
      if (serviceType.isNotEmpty)
        IosDetailRow(label: 'Услуга', value: serviceType),
      if (accStatus.isNotEmpty) IosDetailRow(label: 'Статус', value: accStatus),
      if (jku.isNotEmpty)
        IosDetailRow(
          label: 'ЖКУ',
          value: jku,
          onTap: () => _copyToClipboard(jku),
        ),
    ];

    return IosGroupedSection(
      dividerIndent: 16,
      children: rows,
    );
  }

  Widget _buildManagementCompanySection() {
    final mc = _managementCompany!;
    final name = mc['name']?.toString() ?? '';
    final phone = mc['phone']?.toString() ?? '';
    final email = mc['email']?.toString() ?? '';
    final address = mc['address']?.toString() ?? '';
    final director = mc['director']?.toString() ?? '';
    final housesCount = (mc['houses_count'] as num?)?.toInt() ?? 0;
    final accent = AppTheme.accent(context);

    return IosGroupedSection(
      header: 'Управляющая компания',
      dividerIndent: 16,
      children: [
        IosNavTile(
          icon: Icons.business_rounded,
          iconColor: accent,
          title: name.isNotEmpty ? name : 'Не указано',
          subtitle: housesCount > 0
              ? 'В обслуживании: ${_housesCountText(housesCount)}'
              : null,
          showChevron: false,
        ),
        if (director.isNotEmpty)
          IosDetailRow(
            label: 'Руководитель',
            value: director,
            onTap: () => _copyToClipboard(director),
          ),
        if (phone.isNotEmpty)
          IosDetailRow(
            icon: Icons.call_rounded,
            iconColor: AppTheme.green(context),
            label: 'Телефон УК',
            value: phone,
            valueColor: accent,
            onTap: () => _showCallDialog(phone),
          ),
        if (email.isNotEmpty)
          IosDetailRow(
            label: 'Email УК',
            value: email,
            onTap: () => _copyToClipboard(email),
          ),
        if (address.isNotEmpty)
          IosDetailRow(
            label: 'Адрес УК',
            value: address,
            onTap: () => _copyToClipboard(address),
          ),
      ],
    );
  }

  Future<void> _showCallDialog(String phone) async {
    final ok = await showIosConfirmDialog(
      context,
      title: 'Позвонить в УК',
      message: 'Набрать номер $phone?',
      confirmLabel: 'Позвонить',
      icon: Icons.call_rounded,
    );
    if (ok) {
      await _makePhoneCall(phone);
    }
  }

  Future<void> _makePhoneCall(String phone) async {
    final cleaned = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final uri = Uri.parse('tel:$cleaned');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
    }
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Скопировано: $text'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _initials(String name) {
    final parts = name.split(' ').where((s) => s.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    final first = parts.first[0];
    final second = parts.length > 1 ? parts[1][0] : '';
    return '$first$second'.toUpperCase();
  }

  String _housesCountText(int count) {
    if (count % 100 >= 11 && count % 100 <= 19) return '$count домов';
    final lastDigit = count % 10;
    if (lastDigit == 1) return '$count дом';
    if (lastDigit >= 2 && lastDigit <= 4) return '$count дома';
    return '$count домов';
  }
}
