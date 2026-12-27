import 'config.dart';
import 'cache/cache_config.dart';

// Response independent of any backend envelope. Empty data remains null.
final class NetworkResponse<T> {
  NetworkResponse({
    required this.data,
    required this.statusCode,
    required Map<String, List<String>> headers,
    required this.requestUrl,
    this.statusMessage,
    this.cache,
  }) : headers = Map.unmodifiable(
         headers.map(
           (key, value) => MapEntry(key, List<String>.unmodifiable(value)),
         ),
       );
  final T? data;
  final int? statusCode;
  final Map<String, List<String>> headers;
  final Uri requestUrl;
  final String? statusMessage;

  // Null when caching was bypassed or disabled. Cached results are explicit.
  final CacheResponseInfo? cache;
}

// Injectable HTTP contract. Implement [request] and [close] for another transport.
abstract class ApiClient {
  Future<NetworkResponse<T>> request<T>(
    HttpMethod method,
    String url, {
    RequestConfig<T>? config,
  });
  Future<NetworkResponse<T>> get<T>(String url, {RequestConfig<T>? config}) =>
      request(HttpMethod.get, url, config: config);
  Future<NetworkResponse<T>> post<T>(String url, {RequestConfig<T>? config}) =>
      request(HttpMethod.post, url, config: config);
  Future<NetworkResponse<T>> put<T>(String url, {RequestConfig<T>? config}) =>
      request(HttpMethod.put, url, config: config);
  Future<NetworkResponse<T>> patch<T>(String url, {RequestConfig<T>? config}) =>
      request(HttpMethod.patch, url, config: config);
  Future<NetworkResponse<T>> delete<T>(
    String url, {
    RequestConfig<T>? config,
  }) => request(HttpMethod.delete, url, config: config);
  Future<NetworkResponse<T>> head<T>(String url, {RequestConfig<T>? config}) =>
      request(HttpMethod.head, url, config: config);

  // Release owned transport resources. An injected transport remains caller-owned.
  void close({bool force = false});
}
