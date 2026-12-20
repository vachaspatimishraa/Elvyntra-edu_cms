import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../config/app_config.dart';

class ApiException implements Exception {
  final String message;
  final int? statusCode;

  ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ApiClient {
  final Dio _dio;
  String? _token;
  String? _organizationId;

  String? get token => _token;

  ApiClient({String? baseUrl})
      : _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl ?? AppConfig.apiBaseUrl,
            connectTimeout: const Duration(seconds: 20),
            receiveTimeout: const Duration(seconds: 30),
            headers: {'Content-Type': 'application/json'},
          ),
        );

  void setAuth({String? token, String? organizationId}) {
    _token = token;
    _organizationId = organizationId;
  }

  Options _authOptions() {
    final headers = <String, dynamic>{};
    if (_token != null && _token!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_token';
    }
    if (_organizationId != null && _organizationId!.isNotEmpty) {
      headers['X-Organization-Id'] = _organizationId;
    }
    return Options(headers: headers);
  }

  ApiException _mapError(DioException e) {
    final status = e.response?.statusCode;
    final data = e.response?.data;
    String msg = e.message ?? 'Network error';
    if (data is Map) {
      msg = data['error']?['message']?.toString() ??
          data['message']?.toString() ??
          msg;
    }
    return ApiException(msg, statusCode: status);
  }

  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) async {
    try {
      final res = await _dio.get<dynamic>(path, queryParameters: query, options: _authOptions());
      return (res.data as Map?)?.cast<String, dynamic>() ?? {};
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> post(String path, {Map<String, dynamic>? data}) async {
    try {
      final res = await _dio.post<dynamic>(path, data: data, options: _authOptions());
      return (res.data as Map?)?.cast<String, dynamic>() ?? {};
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Map<String, dynamic>> delete(String path) async {
    try {
      final res = await _dio.delete<dynamic>(path, options: _authOptions());
      return (res.data as Map?)?.cast<String, dynamic>() ?? {};
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }

  Future<Uint8List> downloadBytes(String path) async {
    try {
      final resolved = path.startsWith('/api/v1/') ? path.substring('/api/v1'.length) : path;
      final res = await _dio.get<List<int>>(
        resolved,
        options: _authOptions().copyWith(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(res.data ?? const []);
    } on DioException catch (e) {
      throw _mapError(e);
    }
  }
}
