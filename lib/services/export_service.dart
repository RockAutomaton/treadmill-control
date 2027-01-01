import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/painting.dart';
import 'package:share_plus/share_plus.dart';

class ExportResult {
  const ExportResult({required this.saved, this.message});

  final bool saved;
  final String? message;
}

class ExportService {
  const ExportService._();

  static Future<ExportResult> exportFile({
    required String filename,
    required String content,
    required String mimeType,
    String? subject,
    Rect? shareOrigin,
  }) async {
    final bytes = Uint8List.fromList(utf8.encode(content));
    final ext = filename.contains('.') ? filename.split('.').last : 'txt';
    final xfile = XFile.fromData(bytes, mimeType: mimeType, name: filename);

    if (Platform.isMacOS || Platform.isWindows || Platform.isLinux) {
      final location = await getSaveLocation(
        suggestedName: filename,
        acceptedTypeGroups: [
          XTypeGroup(
            label: ext.toUpperCase(),
            extensions: [ext],
          ),
        ],
      );
      if (location == null) {
        return const ExportResult(saved: false);
      }
      await xfile.saveTo(location.path);
      return ExportResult(saved: true, message: 'Saved $filename');
    }

    final result = await SharePlus.instance.share(
      ShareParams(
        files: [xfile],
        fileNameOverrides: [filename],
        subject: subject ?? filename,
        sharePositionOrigin: shareOrigin ?? const Rect.fromLTWH(0, 0, 1, 1),
      ),
    );
    if (result.status == ShareResultStatus.dismissed) {
      return const ExportResult(saved: false);
    }
    return ExportResult(saved: true, message: 'Shared $filename');
  }

  static Future<String?> pickBackupJsonFile() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'JSON Backup',
          extensions: ['json'],
        ),
      ],
    );
    if (file == null) return null;
    return file.readAsString();
  }
}
