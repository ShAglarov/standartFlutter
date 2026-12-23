import 'dart:typed_data';

import '../services/request_trace.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../models/resident_account_profile_models.dart';
import '../services/resident_cabinet_service.dart';
import '../utils/app_theme.dart';
import '../utils/profile_validators.dart';
import '../widgets/ios_ui.dart';
import '../widgets/resident_doc_preview_screen.dart';

/// Раздел «Мои данные и документы» / «Профиль лицевого счёта» в кабинете жильца.
///
/// Формулировки строго нейтральные и сервисные. Анкету можно заполнять и
/// сохранять постепенно (проверка формата срабатывает только у заполненных полей).
class ResidentAccountProfileScreen extends ConsumerStatefulWidget {
  const ResidentAccountProfileScreen({super.key});

  @override
  ConsumerState<ResidentAccountProfileScreen> createState() =>
      _ResidentAccountProfileScreenState();
}

class _ResidentAccountProfileScreenState
    extends ConsumerState<ResidentAccountProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  ResidentAccountProfileBundle? _bundle;
  int? _selectedAccountId;
  bool _loading = true;
  bool _saving = false;
  bool _uploading = false;
  bool _showConsentText = false;
  String? _error;

  final _lastName = TextEditingController();
  final _firstName = TextEditingController();
  final _middleName = TextEditingController();
  final _birthDate = TextEditingController();
  final _birthPlace = TextEditingController();
  final _regAddress = TextEditingController();
  final _actualAddress = TextEditingController();
  bool _actualSameAsReg = true;

  final _passportSeries = TextEditingController();
  final _passportNumber = TextEditingController();
  final _passportIssuedBy = TextEditingController();
  final _passportIssueDate = TextEditingController();
  final _passportDeptCode = TextEditingController();

  final _snils = TextEditingController();
  final _inn = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();

  String? _ownershipType;
  final _ownershipShare = TextEditingController();
  final _ownershipStartDate = TextEditingController();
  final _egrnNumber = TextEditingController();
  final _cadastralNumber = TextEditingController();
  final _registeredCount = TextEditingController();
  final _residingCount = TextEditingController();

  bool _pdConsentAccepted = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _lastName,
      _firstName,
      _middleName,
      _birthDate,
      _birthPlace,
      _regAddress,
      _actualAddress,
      _passportSeries,
      _passportNumber,
      _passportIssuedBy,
      _passportIssueDate,
      _passportDeptCode,
      _snils,
      _inn,
      _phone,
      _email,
      _ownershipShare,
      _ownershipStartDate,
      _egrnNumber,
      _cadastralNumber,
      _registeredCount,
      _residingCount,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  String _errMsg(Object e) {
    final reference = serverErrorWithReference(e);
    if (reference != null) return reference;
    if (e is DioException) {
      final d = e.response?.data;
      if (d is Map && d['detail'] != null) return '${d['detail']}';
      return e.message ?? 'Ошибка сети';
    }
    return '$e';
  }

  void _toast(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? AppTheme.red(context) : AppTheme.green(context),
    ));
  }

  void _fillForm(ResidentOwnerProfile p) {
    _lastName.text = p.lastName ?? '';
    _firstName.text = p.firstName ?? '';
    _middleName.text = p.middleName ?? '';
    _birthDate.text = p.birthDate ?? '';
    _birthPlace.text = p.birthPlace ?? '';
    _regAddress.text = p.registrationAddress ?? '';
    _actualAddress.text = p.actualAddress ?? '';
    _actualSameAsReg = p.actualSameAsRegistration;
    _passportSeries.text = p.passportSeries ?? '';
    _passportNumber.text = p.passportNumber ?? '';
    _passportIssuedBy.text = p.passportIssuedBy ?? '';
    _passportIssueDate.text = p.passportIssueDate ?? '';
    _passportDeptCode.text = p.passportDepartmentCode ?? '';
    _snils.text = p.snils ?? '';
    _inn.text = p.inn ?? '';
    _phone.text = p.phone ?? '';
    _email.text = p.email ?? '';
    _ownershipType = p.ownershipType;
    _ownershipShare.text = p.ownershipShareText ?? '';
    _ownershipStartDate.text = p.ownershipStartDate ?? '';
    _egrnNumber.text = p.egrnNumber ?? '';
    _cadastralNumber.text = p.cadastralNumber ?? '';
    _registeredCount.text = p.registeredCount?.toString() ?? '';
    _residingCount.text = p.residingCount?.toString() ?? '';
    _pdConsentAccepted = p.pdConsentAccepted;
  }

  Future<void> _load({int? accountId}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final b = await ref
          .read(residentCabinetServiceProvider)
          .getProfileBundle(accountId: accountId ?? _selectedAccountId);
      if (!mounted) return;
      if (b != null) {
        _selectedAccountId = b.account.id;
        _fillForm(b.profile);
      }
      setState(() {
        _bundle = b;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _errMsg(e);
        _loading = false;
      });
    }
  }

  Future<void> _pickDate(TextEditingController ctrl) async {
    final initial = DateTime.tryParse(ctrl.text.trim()) ?? DateTime(1985, 1, 1);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isAfter(DateTime.now()) ? DateTime.now() : initial,
      firstDate: DateTime(1910),
      lastDate: DateTime.now(),
    );
    if (picked != null && mounted) {
      final m = picked.month.toString().padLeft(2, '0');
      final d = picked.day.toString().padLeft(2, '0');
      setState(() => ctrl.text = '${picked.year}-$m-$d');
    }
  }

  Future<void> _saveProfile() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (!_pdConsentAccepted) {
      _toast(
        'Пожалуйста, отметьте согласие на обработку персональных данных',
        error: true,
      );
      return;
    }

    setState(() => _saving = true);
    try {
      String? opt(TextEditingController c) {
        final s = c.text.trim();
        return s.isEmpty ? null : s;
      }

      final payload = <String, dynamic>{
        'last_name': opt(_lastName),
        'first_name': opt(_firstName),
        'middle_name': opt(_middleName),
        'birth_date': opt(_birthDate),
        'birth_place': opt(_birthPlace),
        'registration_address': opt(_regAddress),
        'actual_address':
            _actualSameAsReg ? opt(_regAddress) : opt(_actualAddress),
        'actual_same_as_registration': _actualSameAsReg,
        'passport_series': opt(_passportSeries),
        'passport_number': opt(_passportNumber),
        'passport_issued_by': opt(_passportIssuedBy),
        'passport_issue_date': opt(_passportIssueDate),
        'passport_department_code': opt(_passportDeptCode),
        'snils': opt(_snils),
        'inn': opt(_inn),
        'phone': opt(_phone),
        'email': opt(_email),
        'ownership_type': _ownershipType,
        'ownership_share_text': opt(_ownershipShare),
        'ownership_start_date': opt(_ownershipStartDate),
        'egrn_number': opt(_egrnNumber),
        'cadastral_number': opt(_cadastralNumber),
        'registered_count': int.tryParse(_registeredCount.text.trim()),
        'residing_count': int.tryParse(_residingCount.text.trim()),
        'pd_consent_accepted': _pdConsentAccepted,
      };

      await ref.read(residentCabinetServiceProvider).saveProfile(
            payload,
            accountId: _selectedAccountId,
          );
      _toast('Данные сохранены и отправлены на проверку в УК');
      await _load(accountId: _selectedAccountId);
    } catch (e) {
      _toast(_errMsg(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Нормализует имя фото с камеры/галереи iOS: при `imageQuality: 85`
  /// система уже перекодирует HEIC в JPEG, поэтому меняем расширение на `.jpg`.
  String _normalizeImageFilename(String originalName) {
    final lower = originalName.toLowerCase();
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg')) {
      return originalName;
    }
    final dot = originalName.lastIndexOf('.');
    final stem = dot > 0 ? originalName.substring(0, dot) : originalName;
    return '${stem.isEmpty ? 'photo' : stem}.jpg';
  }

  Future<void> _startUploadFlow({
    String? preselectedDocType,
    int? replaceDocumentId,
  }) async {
    final docTypes = _bundle?.docTypes ?? kResidentDocTypes;
    var selectedType = preselectedDocType ?? docTypes.first.code;

    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSt) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  replaceDocumentId != null
                      ? 'Заменить документ'
                      : 'Загрузить документ',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Поддерживаются PDF, PNG и JPEG до 15 МБ. Фото с камеры или галереи автоматически сжимается в JPEG.',
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(ctx).colorScheme.onSurface.withAlpha(155),
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: selectedType,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Категория документа',
                    border: OutlineInputBorder(),
                  ),
                  items: docTypes
                      .map((t) =>
                          DropdownMenuItem(value: t.code, child: Text(t.label)))
                      .toList(),
                  onChanged: replaceDocumentId != null
                      ? null
                      : (v) {
                          if (v != null) setSt(() => selectedType = v);
                        },
                ),
                const SizedBox(height: 14),
                if (!kIsWeb)
                  ListTile(
                    leading: const Icon(Icons.photo_camera_rounded),
                    title: const Text('Сфотографировать камерой'),
                    subtitle: const Text('Автоматическая конвертация в JPEG'),
                    onTap: () => Navigator.pop(ctx, 'camera'),
                  ),
                ListTile(
                  leading: const Icon(Icons.photo_library_rounded),
                  title: const Text('Выбрать фото из галереи'),
                  subtitle: const Text('Подходит для фото с iPhone (HEIC → JPEG)'),
                  onTap: () => Navigator.pop(ctx, 'gallery'),
                ),
                ListTile(
                  leading: const Icon(Icons.upload_file_rounded),
                  title: const Text('Выбрать файл (PDF, PNG, JPEG)'),
                  subtitle: const Text('Выписка ЕГРН, квитанция, скан документа'),
                  onTap: () => Navigator.pop(ctx, 'file'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (action == null) return;

    Uint8List? bytes;
    String? fileName;

    try {
      if (action == 'camera' || action == 'gallery') {
        final picker = ImagePicker();
        // imageQuality: 85 и maxWidth: 2400 автоматически перекодируют HEIC на iOS в JPEG
        // и уменьшают тяжёлые 12-мегапиксельные снимки до комфортного размера.
        final picked = await picker.pickImage(
          source: action == 'camera' ? ImageSource.camera : ImageSource.gallery,
          imageQuality: 85,
          maxWidth: 2400,
        );
        if (picked == null) return;
        bytes = await picked.readAsBytes();
        fileName = _normalizeImageFilename(picked.name);
      } else {
        final picked = await FilePicker.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg'],
          withData: true,
        );
        if (picked == null || picked.files.isEmpty) return;
        final pf = picked.files.first;
        final lower = pf.name.toLowerCase();
        if (lower.endsWith('.heic') || lower.endsWith('.heif')) {
          _toast(
            'Фото в формате HEIC загрузите через «Выбрать фото из галереи» — оно автоматически переведётся в JPEG',
            error: true,
          );
          return;
        }
        if (!(lower.endsWith('.pdf') ||
            lower.endsWith('.png') ||
            lower.endsWith('.jpg') ||
            lower.endsWith('.jpeg'))) {
          _toast('Разрешены только файлы PDF, PNG и JPEG', error: true);
          return;
        }
        bytes = pf.bytes;
        fileName = pf.name;
      }
    } catch (e) {
      _toast('Не удалось выбрать файл: $e', error: true);
      return;
    }

    if (bytes == null || bytes.isEmpty) {
      _toast('Файл пустой или не прочитан', error: true);
      return;
    }
    final maxBytes = _bundle?.maxFileSizeBytes ?? 15 * 1024 * 1024;
    if (bytes.length > maxBytes) {
      _toast('Размер файла превышает 15 МБ', error: true);
      return;
    }

    setState(() => _uploading = true);
    try {
      await ref.read(residentCabinetServiceProvider).uploadDocument(
            docType: selectedType,
            bytes: bytes,
            filename: fileName,
            accountId: _selectedAccountId,
            replaceDocumentId: replaceDocumentId,
          );
      _toast(replaceDocumentId != null
          ? 'Документ обновлён и отправлен на проверку'
          : 'Документ загружен и отправлен на проверку');
      await _load(accountId: _selectedAccountId);
    } catch (e) {
      _toast(_errMsg(e), error: true);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _deleteDoc(ResidentPersonalDoc doc) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить файл?'),
        content: Text('Удалить «${doc.originalFilename}»?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.red(ctx)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(residentCabinetServiceProvider).deleteDocument(doc.id);
      _toast('Документ удалён');
      await _load(accountId: _selectedAccountId);
    } catch (e) {
      _toast(_errMsg(e), error: true);
    }
  }

  void _previewDoc(ResidentPersonalDoc doc) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ResidentDocPreviewScreen(
          title: doc.docTypeLabel,
          filename: doc.originalFilename,
          mimeType: doc.mimeType,
          loadBytes: () => ref
              .read(residentCabinetServiceProvider)
              .downloadDocumentBytes(doc.id),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = _bundle;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мои данные и документы'),
        actions: [
          if (b != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                onPressed: _saving ? null : _saveProfile,
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Сохранить'),
              ),
            ),
        ],
      ),
      body: Center(
        child: IosAdaptiveBody(
          maxWidth: 780,
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null
                  ? IosEmptyState(
                      icon: Icons.error_outline_rounded,
                      iconColor: AppTheme.red(context),
                      title: 'Не удалось загрузить профиль',
                      subtitle: _error!,
                      action: FilledButton.icon(
                        onPressed: () => _load(),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Повторить'),
                      ),
                    )
                  : b == null
                      ? const IosEmptyState(
                          icon: Icons.account_box_outlined,
                          title: 'Лицевой счёт не привязан',
                          subtitle:
                              'Обратитесь в управляющую компанию, чтобы привязать ваш лицевой счёт к личному кабинету.',
                        )
                      : RefreshIndicator(
                          onRefresh: () => _load(accountId: _selectedAccountId),
                          child: Form(
                            key: _formKey,
                            child: ListView(
                              padding:
                                  const EdgeInsets.fromLTRB(16, 12, 16, 48),
                              children: [
                                _buildIntroCard(b),
                                if (b.accounts.length > 1) ...[
                                  const SizedBox(height: 12),
                                  _buildAccountSwitcher(b),
                                ],
                                const SizedBox(height: 16),
                                _buildDocumentsCard(b),
                                const SizedBox(height: 16),
                                _buildProfileForm(b),
                                const SizedBox(height: 16),
                                _buildConsentCard(),
                                const SizedBox(height: 16),
                                SizedBox(
                                  height: 50,
                                  child: FilledButton.icon(
                                    onPressed: _saving ? null : _saveProfile,
                                    icon: const Icon(Icons.check_rounded),
                                    label: const Text(
                                      'Сохранить профиль лицевого счёта',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15,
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
    );
  }

  Widget _buildIntroCard(ResidentAccountProfileBundle b) {
    final stColor = residentProfileStatusColor(b.profile.reviewStatus);
    final cs = Theme.of(context).colorScheme;
    return IosGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IosSquircleIcon(
                icon: Icons.verified_user_rounded,
                color: AppTheme.accent(context),
                size: 36,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Профиль ЛС ${b.account.accountNumber}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    if (b.account.address != null)
                      Text(
                        b.account.address!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurface.withAlpha(145),
                        ),
                      ),
                  ],
                ),
              ),
              IosStatusPill(
                label: residentProfileStatusLabel(b.profile.reviewStatus),
                color: stColor,
                showDot: true,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Актуальные данные собственника и документы нужны для корректных '
            'начислений, оформления перерасчётов, справок и синхронизации с ГИС ЖКХ.',
            style: TextStyle(
              fontSize: 13.5,
              height: 1.4,
              color: cs.onSurface.withAlpha(190),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Анкету можно заполнять постепенно — если какого-то номера сейчас нет под рукой, оставьте поле пустым и дополните позже.',
            style: TextStyle(
              fontSize: 12.5,
              color: cs.onSurface.withAlpha(145),
            ),
          ),
          if (b.profile.reviewStatus == 'needs_correction' &&
              b.profile.adminComment != null &&
              b.profile.adminComment!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.red(context).withAlpha(24),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.red(context).withAlpha(100)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline_rounded, color: AppTheme.red(context)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Комментарий УК: ${b.profile.adminComment}',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.red(context),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAccountSwitcher(ResidentAccountProfileBundle b) {
    return IosGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      child: DropdownButtonFormField<int>(
        initialValue: _selectedAccountId,
        decoration: const InputDecoration(
          labelText: 'Выберите лицевой счёт',
          border: InputBorder.none,
        ),
        items: [
          for (final a in b.accounts)
            DropdownMenuItem(
              value: a.id,
              child: Text(
                'ЛС ${a.accountNumber}${a.address != null ? ' · ${a.address}' : ''}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (v) {
          if (v != null && v != _selectedAccountId) {
            _load(accountId: v);
          }
        },
      ),
    );
  }

  Widget _buildDocumentsCard(ResidentAccountProfileBundle b) {
    final cs = Theme.of(context).colorScheme;
    return IosGlassCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IosSquircleIcon(
                icon: Icons.folder_copy_rounded,
                color: AppTheme.accent(context),
                size: 34,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Мои документы (${b.documents.length})',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      'PDF, PNG или JPEG до 15 МБ · защищённое хранение',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withAlpha(140),
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: _uploading ? null : () => _startUploadFlow(),
                icon: _uploading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.add_a_photo_rounded, size: 18),
                label: const Text('Загрузить'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (b.documents.isEmpty)
            Text(
              'Прикрепите фото или скан паспорта, выписки ЕГРН, СНИЛС или паспортов счётчиков — это ускорит оформление справок и перерасчётов.',
              style: TextStyle(
                fontSize: 13,
                color: cs.onSurface.withAlpha(150),
                height: 1.35,
              ),
            )
          else
            for (var i = 0; i < b.documents.length; i++) ...[
              if (i > 0) const Divider(height: 16),
              _buildDocTile(b.documents[i]),
            ],
        ],
      ),
    );
  }

  Widget _buildDocTile(ResidentPersonalDoc doc) {
    final cs = Theme.of(context).colorScheme;
    final stColor = residentDocStatusColor(doc.status);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IosSquircleIcon(
              icon: doc.isPdf
                  ? Icons.picture_as_pdf_rounded
                  : Icons.image_rounded,
              color: doc.isPdf ? AppTheme.red(context) : AppTheme.accent(context),
              size: 36,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    doc.docTypeLabel,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${doc.originalFilename} · ${doc.humanSize}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: cs.onSurface.withAlpha(145),
                    ),
                  ),
                ],
              ),
            ),
            IosStatusPill(
              label: residentDocStatusLabel(doc.status),
              color: stColor,
            ),
          ],
        ),
        if (doc.adminComment != null && doc.adminComment!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: AppTheme.orange(context).withAlpha(22),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Комментарий УК: ${doc.adminComment}',
              style: TextStyle(
                fontSize: 12.5,
                color: AppTheme.orange(context),
              ),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              onPressed: () => _previewDoc(doc),
              icon: const Icon(Icons.visibility_rounded, size: 16),
              label: const Text('Открыть'),
            ),
            if (doc.canReplaceOrDelete)
              FilledButton.tonalIcon(
                onPressed: _uploading
                    ? null
                    : () => _startUploadFlow(
                          preselectedDocType: doc.docType,
                          replaceDocumentId: doc.id,
                        ),
                icon: const Icon(Icons.sync_rounded, size: 16),
                label: Text(doc.status == 'rejected' ? 'Переснять / Заменить' : 'Заменить'),
              ),
            if (doc.canReplaceOrDelete)
              IconButton(
                tooltip: 'Удалить',
                icon: Icon(Icons.delete_outline_rounded,
                    color: AppTheme.red(context)),
                onPressed: () => _deleteDoc(doc),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildProfileForm(ResidentAccountProfileBundle b) {
    final ownershipOptions = b.ownershipTypes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const IosSectionHeader('Личные данные'),
        IosGlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              _tf(_lastName, 'Фамилия'),
              _tf(_firstName, 'Имя'),
              _tf(_middleName, 'Отчество'),
              _dateTf(_birthDate, 'Дата рождения'),
              _tf(_birthPlace, 'Место рождения'),
              _tf(_regAddress, 'Адрес регистрации (прописки)', maxLines: 2),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Проживаю по адресу регистрации'),
                value: _actualSameAsReg,
                onChanged: (v) => setState(() => _actualSameAsReg = v),
              ),
              if (!_actualSameAsReg)
                _tf(_actualAddress, 'Адрес фактического проживания',
                    maxLines: 2),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const IosSectionHeader('Паспорт и идентификаторы'),
        IosGlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: _tf(
                      _passportSeries,
                      'Серия (4 цифры)',
                      keyboardType: TextInputType.number,
                      validator: ProfileValidators.validatePassportSeries,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: _tf(
                      _passportNumber,
                      'Номер (6 цифр)',
                      keyboardType: TextInputType.number,
                      validator: ProfileValidators.validatePassportNumber,
                    ),
                  ),
                ],
              ),
              _tf(_passportIssuedBy, 'Кем выдан паспорт', maxLines: 2),
              Row(
                children: [
                  Expanded(child: _dateTf(_passportIssueDate, 'Дата выдачи')),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _tf(
                      _passportDeptCode,
                      'Код подр.',
                      hint: 'XXX-XXX',
                      validator: ProfileValidators.validateDeptCode,
                    ),
                  ),
                ],
              ),
              _tf(
                _snils,
                'СНИЛС',
                hint: 'XXX-XXX-XXX XX',
                validator: ProfileValidators.validateSnils,
              ),
              _tf(
                _inn,
                'ИНН (12 цифр)',
                keyboardType: TextInputType.number,
                validator: ProfileValidators.validateInn,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const IosSectionHeader('Сведения о собственности'),
        IosGlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              DropdownButtonFormField<String?>(
                initialValue:
                    ownershipOptions.any((o) => o.code == _ownershipType)
                        ? _ownershipType
                        : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Вид права',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('— Не указано —'),
                  ),
                  for (final o in ownershipOptions)
                    DropdownMenuItem<String?>(
                      value: o.code,
                      child: Text(o.label),
                    ),
                ],
                onChanged: (v) => setState(() => _ownershipType = v),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _tf(
                      _ownershipShare,
                      'Размер доли',
                      hint: '1/1 или 1/2',
                      validator: ProfileValidators.validateShare,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _dateTf(_ownershipStartDate, 'Дата права'),
                  ),
                ],
              ),
              _tf(_egrnNumber, 'Номер записи ЕГРН'),
              _tf(_cadastralNumber, 'Кадастровый номер помещения'),
              Row(
                children: [
                  Expanded(
                    child: _tf(
                      _registeredCount,
                      'Зарегистрировано',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _tf(
                      _residingCount,
                      'Проживает',
                      keyboardType: TextInputType.number,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const IosSectionHeader('Контакты'),
        IosGlassCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              _tf(_phone, 'Телефон', keyboardType: TextInputType.phone),
              _tf(
                _email,
                'Email',
                keyboardType: TextInputType.emailAddress,
                validator: ProfileValidators.validateEmail,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildConsentCard() {
    final cs = Theme.of(context).colorScheme;
    return IosGlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _pdConsentAccepted,
            onChanged: (v) => setState(() => _pdConsentAccepted = v == true),
            title: const Text(
              'Даю согласие на обработку персональных данных (152-ФЗ)',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            subtitle: const Text(
              'Обязательно для сохранения анкеты лицевого счёта',
              style: TextStyle(fontSize: 12),
            ),
          ),
          TextButton(
            onPressed: () =>
                setState(() => _showConsentText = !_showConsentText),
            child: Text(
              _showConsentText
                  ? 'Скрыть текст согласия'
                  : 'Показать полный текст согласия',
            ),
          ),
          if (_showConsentText)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Настоящим я свободно, своей волей и в своём интересе даю согласие '
                'управляющей организации на обработку указанных мной персональных '
                'данных и приложенных копий документов в соответствии с Федеральным '
                'законом от 27.07.2006 № 152-ФЗ «О персональных данных» исключительно '
                'в целях ведения лицевого счёта, расчёта платы за ЖКУ, оформления '
                'перерасчётов, справок и передачи сведений в ГИС ЖКХ. '
                'Документы хранятся в защищённом хранилище с ограниченным доступом.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: cs.onSurface.withAlpha(170),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _tf(
    TextEditingController ctrl,
    String label, {
    String? hint,
    int maxLines = 1,
    TextInputType? keyboardType,
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: ctrl,
        maxLines: maxLines,
        keyboardType: keyboardType,
        validator: validator,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
          isDense: true,
        ),
      ),
    );
  }

  Widget _dateTf(TextEditingController ctrl, String label) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: ctrl,
        readOnly: true,
        onTap: () => _pickDate(ctrl),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          isDense: true,
          suffixIcon: IconButton(
            icon: const Icon(Icons.calendar_today_rounded, size: 18),
            onPressed: () => _pickDate(ctrl),
          ),
        ),
      ),
    );
  }
}
