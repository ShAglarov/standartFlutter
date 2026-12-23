/// HTTP-сервис приборов учёта для кабинета жильца (`/residents/me/meters*`).
library;

import '../services/request_trace.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/resident_meter_models.dart';
import '../utils/constants.dart';
import 'base_api_service.dart';

String extractResidentMeterError(Object error) {
  final reference = serverErrorWithReference(error);
  if (reference != null) return reference;
  if (error is DioException) {
    final data = error.response?.data;
    if (data is Map) {
      final detail = data['detail'];
      if (detail is Map && detail['message'] != null) {
        return detail['message'].toString();
      }
      if (detail is String && detail.isNotEmpty) {
        return detail;
      }
    }
    if (error.response?.statusCode == 429) {
      return 'Слишком много отправок. Подождите минуту и повторите.';
    }
    return error.message ?? 'Не удалось связаться с сервером';
  }
  return error.toString();
}

class ResidentMeterService {
  final Dio _dio;

  ResidentMeterService(this._dio);

  Future<ResidentMetersOverview> getMyMeters() async {
    final resp = await _dio.get<Map<String, dynamic>>(AppConstants.residentMeters);
    return ResidentMetersOverview.fromJson(resp.data ?? const {});
  }

  Future<List<ResidentMeterValue>> getMeterValues(
    int meterId, {
    int limit = 12,
  }) async {
    final resp = await _dio.get<Map<String, dynamic>>(
      '${AppConstants.residentMeters}/$meterId/values',
      queryParameters: {'limit': limit},
    );
    final items = resp.data?['items'] as List<dynamic>? ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map(ResidentMeterValue.fromJson)
        .toList();
  }

  Future<ResidentMeterValue> submitValue(
    int meterId, {
    int? meterResourceId,
    String? resource,
    required String valueT1,
    String? valueT2,
    String? valueT3,
    String? note,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '${AppConstants.residentMeters}/$meterId/values',
      data: {
        'meter_resource_id': ?meterResourceId,
        'resource': ?resource,
        'value_t1': valueT1,
        if (valueT2 != null && valueT2.trim().isNotEmpty) 'value_t2': valueT2,
        if (valueT3 != null && valueT3.trim().isNotEmpty) 'value_t3': valueT3,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
      },
    );
    return ResidentMeterValue.fromJson(resp.data ?? const {});
  }
}

final residentMeterServiceProvider = Provider<ResidentMeterService>((ref) {
  return ResidentMeterService(ref.watch(dioProvider));
});
