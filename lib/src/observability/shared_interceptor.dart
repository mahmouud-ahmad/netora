import 'package:dio/dio.dart';

/// Each client leases the interceptor attached to its shared Dio instance.
/// Releasing the same lease twice must not detach another client's observer.
mixin SharedInterceptor on Interceptor {
  int _clients = 0;
  void Function() retain(Dio dio) {
    _clients++;
    var released = false;
    return () {
      if (released) return;
      released = true;
      _clients--;
      if (_clients == 0) dio.interceptors.remove(this);
    };
  }
}
