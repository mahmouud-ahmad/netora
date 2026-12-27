import 'transfer_models.dart';

abstract interface class FileTransferClient {
  Future<UploadResult<T>> upload<T>(UploadRequest<T> request);
  Future<DownloadResult> download(DownloadRequest request);
  void close({bool force = false});
}
