import 'package:flutter/material.dart';

class ProfileCodeLabel {
  final String code;
  final String label;
  const ProfileCodeLabel(this.code, this.label);

  factory ProfileCodeLabel.fromJson(Map<String, dynamic> j) => ProfileCodeLabel(
        '${j['code'] ?? ''}',
        '${j['label'] ?? j['code'] ?? ''}',
      );
}

const List<ProfileCodeLabel> kResidentDocTypes = [
  ProfileCodeLabel('passport_main', 'Паспорт (разворот с фото)'),
  ProfileCodeLabel('passport_reg', 'Паспорт (страница прописки)'),
  ProfileCodeLabel('egrn', 'Выписка ЕГРН / право собственности'),
  ProfileCodeLabel('snils', 'СНИЛС'),
  ProfileCodeLabel('inn', 'ИНН'),
  ProfileCodeLabel('meter_passport', 'Паспорт / поверка счётчиков'),
  ProfileCodeLabel('family_cert', 'Справка о составе семьи / льготы'),
  ProfileCodeLabel('power_of_attorney', 'Доверенность'),
  ProfileCodeLabel('other', 'Прочее'),
];

const List<ProfileCodeLabel> kResidentOwnershipTypes = [
  ProfileCodeLabel('sole', 'Собственность'),
  ProfileCodeLabel('shared', 'Долевая собственность'),
  ProfileCodeLabel('social_rent', 'Социальный найм'),
  ProfileCodeLabel('other', 'Иное'),
];

String residentProfileStatusLabel(String status) {
  switch (status) {
    case 'verified':
      return 'Принято';
    case 'pending_review':
      return 'На проверке';
    case 'needs_correction':
      return 'Требует уточнения';
    default:
      return 'Не заполнено';
  }
}

Color residentProfileStatusColor(String status) {
  switch (status) {
    case 'verified':
      return const Color(0xFF34C759);
    case 'pending_review':
      return const Color(0xFFFF9500);
    case 'needs_correction':
      return const Color(0xFFFF3B30);
    default:
      return const Color(0xFF8E8E93);
  }
}

String residentDocStatusLabel(String status) {
  switch (status) {
    case 'verified':
      return 'Принят';
    case 'rejected':
      return 'Требует уточнения';
    default:
      return 'На проверке';
  }
}

Color residentDocStatusColor(String status) {
  switch (status) {
    case 'verified':
      return const Color(0xFF34C759);
    case 'rejected':
      return const Color(0xFFFF3B30);
    default:
      return const Color(0xFFFF9500);
  }
}

class ResidentAccountOption {
  final int id;
  final String accountNumber;
  final String? address;

  const ResidentAccountOption({
    required this.id,
    required this.accountNumber,
    this.address,
  });

  factory ResidentAccountOption.fromJson(Map<String, dynamic> j) =>
      ResidentAccountOption(
        id: (j['id'] as num).toInt(),
        accountNumber: '${j['account_number'] ?? ''}',
        address: j['address'] as String?,
      );
}

class ResidentOwnerProfile {
  final int accountId;
  final bool exists;
  final String? lastName;
  final String? firstName;
  final String? middleName;
  final String? birthDate;
  final String? birthPlace;
  final String? registrationAddress;
  final String? actualAddress;
  final bool actualSameAsRegistration;
  final String? passportSeries;
  final String? passportNumber;
  final String? passportIssuedBy;
  final String? passportIssueDate;
  final String? passportDepartmentCode;
  final String? snils;
  final String? inn;
  final String? phone;
  final String? email;
  final String? ownershipType;
  final String? ownershipShareText;
  final String? ownershipStartDate;
  final String? egrnNumber;
  final String? cadastralNumber;
  final int? registeredCount;
  final int? residingCount;
  final bool pdConsentAccepted;
  final String? pdConsentAt;
  final String reviewStatus;
  final String? adminComment;

  const ResidentOwnerProfile({
    required this.accountId,
    required this.exists,
    this.lastName,
    this.firstName,
    this.middleName,
    this.birthDate,
    this.birthPlace,
    this.registrationAddress,
    this.actualAddress,
    this.actualSameAsRegistration = true,
    this.passportSeries,
    this.passportNumber,
    this.passportIssuedBy,
    this.passportIssueDate,
    this.passportDepartmentCode,
    this.snils,
    this.inn,
    this.phone,
    this.email,
    this.ownershipType,
    this.ownershipShareText,
    this.ownershipStartDate,
    this.egrnNumber,
    this.cadastralNumber,
    this.registeredCount,
    this.residingCount,
    this.pdConsentAccepted = false,
    this.pdConsentAt,
    this.reviewStatus = 'draft',
    this.adminComment,
  });

  factory ResidentOwnerProfile.fromJson(Map<String, dynamic> j) =>
      ResidentOwnerProfile(
        accountId: (j['account_id'] as num).toInt(),
        exists: j['exists'] == true,
        lastName: j['last_name'] as String?,
        firstName: j['first_name'] as String?,
        middleName: j['middle_name'] as String?,
        birthDate: j['birth_date'] as String?,
        birthPlace: j['birth_place'] as String?,
        registrationAddress: j['registration_address'] as String?,
        actualAddress: j['actual_address'] as String?,
        actualSameAsRegistration: j['actual_same_as_registration'] != false,
        passportSeries: j['passport_series'] as String?,
        passportNumber: j['passport_number'] as String?,
        passportIssuedBy: j['passport_issued_by'] as String?,
        passportIssueDate: j['passport_issue_date'] as String?,
        passportDepartmentCode: j['passport_department_code'] as String?,
        snils: j['snils'] as String?,
        inn: j['inn'] as String?,
        phone: j['phone'] as String?,
        email: j['email'] as String?,
        ownershipType: j['ownership_type'] as String?,
        ownershipShareText: j['ownership_share_text'] as String?,
        ownershipStartDate: j['ownership_start_date'] as String?,
        egrnNumber: j['egrn_number'] as String?,
        cadastralNumber: j['cadastral_number'] as String?,
        registeredCount: (j['registered_count'] as num?)?.toInt(),
        residingCount: (j['residing_count'] as num?)?.toInt(),
        pdConsentAccepted: j['pd_consent_accepted'] == true,
        pdConsentAt: j['pd_consent_at'] as String?,
        reviewStatus: '${j['review_status'] ?? 'draft'}',
        adminComment: j['admin_comment'] as String?,
      );
}

class ResidentPersonalDoc {
  final int id;
  final int accountId;
  final String docType;
  final String docTypeLabel;
  final String originalFilename;
  final String mimeType;
  final int fileSize;
  final String status;
  final String? adminComment;
  final String? createdAt;

  const ResidentPersonalDoc({
    required this.id,
    required this.accountId,
    required this.docType,
    required this.docTypeLabel,
    required this.originalFilename,
    required this.mimeType,
    required this.fileSize,
    required this.status,
    this.adminComment,
    this.createdAt,
  });

  bool get isPdf => mimeType == 'application/pdf';
  bool get canReplaceOrDelete => status != 'verified';

  String get humanSize {
    if (fileSize >= 1024 * 1024) {
      return '${(fileSize / (1024 * 1024)).toStringAsFixed(1)} МБ';
    }
    if (fileSize >= 1024) {
      return '${(fileSize / 1024).toStringAsFixed(0)} КБ';
    }
    return '$fileSize Б';
  }

  factory ResidentPersonalDoc.fromJson(Map<String, dynamic> j) =>
      ResidentPersonalDoc(
        id: (j['id'] as num).toInt(),
        accountId: (j['account_id'] as num).toInt(),
        docType: '${j['doc_type'] ?? 'other'}',
        docTypeLabel: '${j['doc_type_label'] ?? j['doc_type'] ?? ''}',
        originalFilename: '${j['original_filename'] ?? 'document'}',
        mimeType: '${j['mime_type'] ?? 'application/octet-stream'}',
        fileSize: (j['file_size'] as num?)?.toInt() ?? 0,
        status: '${j['status'] ?? 'pending'}',
        adminComment: j['admin_comment'] as String?,
        createdAt: j['created_at'] as String?,
      );
}

class ResidentAccountProfileBundle {
  final ResidentAccountOption account;
  final List<ResidentAccountOption> accounts;
  final ResidentOwnerProfile profile;
  final List<ResidentPersonalDoc> documents;
  final List<ProfileCodeLabel> docTypes;
  final List<ProfileCodeLabel> ownershipTypes;
  final int maxFileSizeBytes;
  final int maxDocsPerAccount;

  const ResidentAccountProfileBundle({
    required this.account,
    required this.accounts,
    required this.profile,
    required this.documents,
    required this.docTypes,
    required this.ownershipTypes,
    this.maxFileSizeBytes = 15 * 1024 * 1024,
    this.maxDocsPerAccount = 30,
  });

  factory ResidentAccountProfileBundle.fromJson(Map<String, dynamic> j) =>
      ResidentAccountProfileBundle(
        account: ResidentAccountOption.fromJson(
          (j['account'] as Map).cast<String, dynamic>(),
        ),
        accounts: (j['accounts'] as List? ?? const [])
            .map((e) => ResidentAccountOption.fromJson(
                  (e as Map).cast<String, dynamic>(),
                ))
            .toList(),
        profile: ResidentOwnerProfile.fromJson(
          (j['profile'] as Map).cast<String, dynamic>(),
        ),
        documents: (j['documents'] as List? ?? const [])
            .map((e) => ResidentPersonalDoc.fromJson(
                  (e as Map).cast<String, dynamic>(),
                ))
            .toList(),
        docTypes: (j['doc_types'] as List?)
                ?.map((e) => ProfileCodeLabel.fromJson(
                      (e as Map).cast<String, dynamic>(),
                    ))
                .toList() ??
            kResidentDocTypes,
        ownershipTypes: (j['ownership_types'] as List?)
                ?.map((e) => ProfileCodeLabel.fromJson(
                      (e as Map).cast<String, dynamic>(),
                    ))
                .toList() ??
            kResidentOwnershipTypes,
        maxFileSizeBytes:
            (j['max_file_size_bytes'] as num?)?.toInt() ?? 15 * 1024 * 1024,
        maxDocsPerAccount: (j['max_docs_per_account'] as num?)?.toInt() ?? 30,
      );
}

class ResidentAnnouncementItem {
  final int id;
  final String title;
  final String body;
  final String priority; // info | warning | urgent
  final String targetType; // all | location | account
  final bool isPersonal;
  final DateTime startsAt;
  final DateTime expiresAt;
  final bool showOnEveryLaunch;
  final bool forceFullscreen;
  final bool seen;
  final int viewsCount;
  final bool shouldShowFullscreen;
  final String organizationName;

  const ResidentAnnouncementItem({
    required this.id,
    required this.title,
    required this.body,
    required this.priority,
    required this.targetType,
    required this.isPersonal,
    required this.startsAt,
    required this.expiresAt,
    required this.showOnEveryLaunch,
    required this.forceFullscreen,
    required this.seen,
    required this.viewsCount,
    required this.shouldShowFullscreen,
    required this.organizationName,
  });

  factory ResidentAnnouncementItem.fromJson(Map<String, dynamic> j) =>
      ResidentAnnouncementItem(
        id: (j['id'] as num).toInt(),
        title: '${j['title'] ?? ''}',
        body: '${j['body'] ?? ''}',
        priority: '${j['priority'] ?? 'info'}',
        targetType: '${j['target_type'] ?? 'all'}',
        isPersonal: j['is_personal'] == true || j['target_type'] == 'account',
        startsAt: DateTime.tryParse('${j['starts_at'] ?? ''}')?.toLocal() ??
            DateTime.now(),
        expiresAt: DateTime.tryParse('${j['expires_at'] ?? ''}')?.toLocal() ??
            DateTime.now(),
        showOnEveryLaunch: j['show_on_every_launch'] != false,
        forceFullscreen: j['force_fullscreen'] != false,
        seen: j['seen'] == true,
        viewsCount: (j['views_count'] as num?)?.toInt() ?? 0,
        shouldShowFullscreen: j['should_show_fullscreen'] == true,
        organizationName: '${j['organization_name'] ?? 'Управляющая компания'}',
      );
}

class ResidentAnnouncementsFeed {
  final List<ResidentAnnouncementItem> items;
  final int totalActiveCount;
  final int fullscreenCount;
  final String organizationName;

  const ResidentAnnouncementsFeed({
    required this.items,
    required this.totalActiveCount,
    required this.fullscreenCount,
    required this.organizationName,
  });

  List<ResidentAnnouncementItem> get fullscreenQueue =>
      items.where((i) => i.shouldShowFullscreen).toList();

  factory ResidentAnnouncementsFeed.fromJson(Map<String, dynamic> j) =>
      ResidentAnnouncementsFeed(
        items: (j['items'] as List? ?? const [])
            .map((e) => ResidentAnnouncementItem.fromJson(
                  (e as Map).cast<String, dynamic>(),
                ))
            .toList(),
        totalActiveCount: (j['total_active_count'] as num?)?.toInt() ?? 0,
        fullscreenCount: (j['fullscreen_count'] as num?)?.toInt() ?? 0,
        organizationName: '${j['organization_name'] ?? 'Управляющая компания'}',
      );
}
