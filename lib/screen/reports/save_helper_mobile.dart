import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
Future<void> saveAndShareCsv({
  required String csvContent,
  required String filename,
  required String shareText,
}) async {
  final tempDir = await getTemporaryDirectory();
  final file = File('${tempDir.path}/$filename');
  await file.writeAsString(csvContent);
  await SharePlus.instance.share(
    ShareParams(files: [XFile(file.path)], text: shareText),
  );
}

Future<void> saveAndShareBytes({
  required List<int> bytes,
  required String filename,
  required String mimeType,
  required String shareText,
}) async {
  final tempDir = await getTemporaryDirectory();
  final file = File('${tempDir.path}/$filename');
  await file.writeAsBytes(bytes, flush: true);
  final result = await SharePlus.instance.share(
    ShareParams(
      files: [XFile(file.path, mimeType: mimeType)],
      text: shareText,
    ),
  );
  if (result.status == ShareResultStatus.dismissed) {
    throw Exception('Archive sharing cancelled');
  }
}
