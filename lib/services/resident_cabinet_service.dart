import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/resident_account_profile_models.dart';
import 'base_api_service.dart';

/// Сервис кабинета жильца: профиль лицевого счёта, документы и объявления УК.
class ResidentCabinetService {
  final Dio _dio;
  ResidentCabinetService(this._dio);

  Future<ResidentAccountProfileBundle?> getProfileBundle({
    int? accountId,
  }) async {
    try {
      final resp = await _dio.get(
        '/resident/dossier',
        queryParameters: {
          'account_id': ?accountId,
        },
      );
      return ResidentAccountProfileBundle.fromJson(
        (resp.data as Map).cast<String, dynamic>(),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) return null;
      rethrow;
    }
  }

  Future<void> saveProfile(
    Map<String, dynamic> payload, {
    int? accountId,
  }) async {
    await _dio.put(
      '/resident/dossier',
      queryParameters: {'account_id': ?accountId},
      data: payload,
    );
  }

  Future<ResidentPersonalDoc> uploadDocument({
    required String docType,
    required Uint8List bytes,
    required String filename,
    int? accountId,
    int? replaceDocumentId,
  }) async {
    final form = FormData.fromMap({
      'doc_type': docType,
      'account_id': ?accountId?.toString(),
      'replace_document_id': ?replaceDocumentId?.toString(),
      'file': MultipartFile.fromBytes(bytes, filename: filename),
    });
    final resp = await _dio.post(
      '/resident/documents',
      data: form,
      options: Options(
        sendTimeout: const Duration(minutes: 2),
        receiveTimeout: const Duration(minutes: 2),
      ),
    );
    return ResidentPersonalDoc.fromJson(
      (resp.data as Map).cast<String, dynamic>(),
    );
  }

  Future<Uint8List> downloadDocumentBytes(int docId) async {
    final resp = await _dio.get<List<int>>(
      '/resident/documents/$docId/file',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(resp.data ?? const <int>[]);
  }

  Future<void> deleteDocument(int docId) async {
    await _dio.delete('/resident/documents/$docId');
  }

  Future<ResidentAnnouncementsFeed> getActiveAnnouncements() async {
    final resp = await _dio.get('/resident/announcements/active');
    return ResidentAnnouncementsFeed.fromJson(
      (resp.data as Map).cast<String, dynamic>(),
    );
  }

  Future<void> ackAnnouncement(int announcementId) async {
    await _dio.post('/resident/announcements/$announcementId/ack');
  }
}

final residentCabinetServiceProvider = Provider<ResidentCabinetService>((ref) {
  return ResidentCabinetService(ref.watch(dioProvider));
});
