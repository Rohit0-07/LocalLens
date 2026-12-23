import 'package:dio/dio.dart';

import 'api_exceptions.dart';

class ApiClient {
  ApiClient({
    required String baseUrl,
    required String? Function() accessTokenProvider,
    void Function()? onUnauthorized,
  }) : _accessTokenProvider = accessTokenProvider,
       _dio = Dio(
         BaseOptions(
           baseUrl: baseUrl,
           connectTimeout: const Duration(seconds: 10),
           receiveTimeout: const Duration(seconds: 10),
           headers: {'Accept': 'application/json'},
         ),
       ) {
    _dio.interceptors.add(
      _AuthInterceptor(accessTokenProvider, onUnauthorized),
    );
  }

  final Dio _dio;
  final String? Function() _accessTokenProvider;

  Options _requestOptions({ResponseType? responseType}) {
    // Dio invokes interceptors asynchronously. Capture the credential at the
    // call site so requests retain the caller's session during an account switch.
    final token = _accessTokenProvider();
    return Options(
      responseType: responseType,
      headers: {
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
      extra: {_AuthInterceptor._requestTokenKey: token},
    );
  }

  Future<dynamic> getJson(String path, {Map<String, dynamic>? query}) async {
    try {
      final response = await _dio.get<dynamic>(
        path,
        queryParameters: query,
        options: _requestOptions(),
      );
      return response.data;
    } on DioException catch (error) {
      throw mapDioException(error);
    }
  }

  Future<dynamic> postJson(
    String path, {
    Object? body,
    bool expectNoContent = false,
  }) async {
    try {
      final response = await _dio.post<dynamic>(
        path,
        data: body,
        options: _requestOptions(
          responseType: expectNoContent
              ? ResponseType.plain
              : ResponseType.json,
        ),
      );
      return response.data;
    } on DioException catch (error) {
      throw mapDioException(error);
    }
  }

  Future<dynamic> patchJson(String path, {Object? body}) async {
    try {
      final response = await _dio.patch<dynamic>(
        path,
        data: body,
        options: _requestOptions(),
      );
      return response.data;
    } on DioException catch (error) {
      throw mapDioException(error);
    }
  }

  Future<dynamic> deleteJson(String path, {Object? body}) async {
    try {
      final response = await _dio.delete<dynamic>(
        path,
        data: body,
        options: _requestOptions(),
      );
      return response.data;
    } on DioException catch (error) {
      throw mapDioException(error);
    }
  }
}

class _AuthInterceptor extends Interceptor {
  _AuthInterceptor(this._accessTokenProvider, this._onUnauthorized);

  static const _requestTokenKey = 'requestToken';
  final String? Function() _accessTokenProvider;
  final void Function()? _onUnauthorized;

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (err.response?.statusCode == 401 &&
        err.requestOptions.extra[_requestTokenKey] == _accessTokenProvider()) {
      _onUnauthorized?.call();
    }
    handler.next(err);
  }
}
