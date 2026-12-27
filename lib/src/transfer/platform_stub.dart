import 'write_session.dart';
import 'transfer_errors.dart';

Future<int?> sourceLength(String path) async =>
    throw const TransferException(TransferFailure.unsupportedSource);
Stream<List<int>> sourceRead(String path) =>
    Stream.error(const TransferException(TransferFailure.unsupportedSource));
OpenFileSession fileDestination(String path, String? partialPath) =>
    throw const TransferException(TransferFailure.unsupportedSource);
