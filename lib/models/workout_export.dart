import 'dart:convert';

import 'workout_history.dart';

enum WorkoutExportFormat {
  csv(
    extension: 'csv',
    mimeType: 'text/csv',
    label: 'CSV Spreadsheet',
    description: 'Open in Excel, Google Sheets, or Numbers',
  ),
  json(
    extension: 'json',
    mimeType: 'application/json',
    label: 'JSON Backup',
    description: 'Full local backup for restoring or transferring history',
  ),
  tcx(
    extension: 'tcx',
    mimeType: 'application/vnd.garmin.tcx+xml',
    label: 'TCX Workout File',
    description: 'Import into Strava, Garmin Connect, or fitness apps',
  );

  const WorkoutExportFormat({
    required this.extension,
    required this.mimeType,
    required this.label,
    required this.description,
  });

  final String extension;
  final String mimeType;
  final String label;
  final String description;
}

class WorkoutExport {
  const WorkoutExport._();

  static const int schemaVersion = 1;

  static String filenameFor(
    WorkoutExportFormat format, {
    DateTime? now,
    bool singleWalk = false,
  }) {
    final dt = now ?? DateTime.now();
    final yyyy = dt.year.toString().padLeft(4, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    if (singleWalk) {
      final hh = dt.hour.toString().padLeft(2, '0');
      final min = dt.minute.toString().padLeft(2, '0');
      return 'treadmill-walk-$yyyy-$mm-$dd-$hh$min.${format.extension}';
    }
    return 'treadmill-history-$yyyy-$mm-$dd.${format.extension}';
  }

  static String formatRecords(
    List<WorkoutSessionRecord> records,
    WorkoutExportFormat format, {
    DateTime? exportedAt,
  }) {
    return switch (format) {
      WorkoutExportFormat.csv => WorkoutSessionRecord.toCsv(records),
      WorkoutExportFormat.json => toPrettyJson(records, exportedAt: exportedAt),
      WorkoutExportFormat.tcx => toTcx(records),
    };
  }

  static String toPrettyJson(
    List<WorkoutSessionRecord> records, {
    DateTime? exportedAt,
  }) {
    final payload = <String, dynamic>{
      'app': 'Treadmill Control',
      'schemaVersion': schemaVersion,
      'exportedAt': (exportedAt ?? DateTime.now()).toUtc().toIso8601String(),
      'workouts': records.map((r) => r.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static String toTcx(List<WorkoutSessionRecord> records) {
    final buf = StringBuffer();
    buf.writeln('<?xml version="1.0" encoding="UTF-8"?>');
    buf.writeln(
      '<TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">',
    );
    buf.writeln('  <Activities>');

    for (final r in records) {
      final startUtc = r.startedAt.toUtc().toIso8601String();
      final endUtc = r.endedAt.toUtc().toIso8601String();
      final maxSpeedMs = (r.maxSpeedKmh / 3.6).toStringAsFixed(3);
      final notes = _xmlEscape(r.workoutName);

      buf.writeln('    <Activity Sport="Running">');
      buf.writeln('      <Id>$startUtc</Id>');
      buf.writeln('      <Lap StartTime="$startUtc">');
      buf.writeln('        <TotalTimeSeconds>${r.durationSeconds}</TotalTimeSeconds>');
      buf.writeln(
        '        <DistanceMeters>${r.distanceMeters.toStringAsFixed(1)}</DistanceMeters>',
      );
      buf.writeln('        <MaximumSpeed>$maxSpeedMs</MaximumSpeed>');
      buf.writeln('        <Calories>${r.calories}</Calories>');
      if (r.avgHeartRateBpm != null) {
        buf.writeln(
          '        <AverageHeartRateBpm><Value>${r.avgHeartRateBpm}</Value></AverageHeartRateBpm>',
        );
      }
      if (r.maxHeartRateBpm != null) {
        buf.writeln(
          '        <MaximumHeartRateBpm><Value>${r.maxHeartRateBpm}</Value></MaximumHeartRateBpm>',
        );
      }
      buf.writeln('        <Intensity>Active</Intensity>');
      buf.writeln('        <TriggerMethod>Manual</TriggerMethod>');
      buf.writeln('        <Track>');
      buf.writeln('          <Trackpoint>');
      buf.writeln('            <Time>$startUtc</Time>');
      buf.writeln('            <DistanceMeters>0.0</DistanceMeters>');
      if (r.elevationGainMeters > 0) {
        buf.writeln('            <AltitudeMeters>0.0</AltitudeMeters>');
      }
      buf.writeln('          </Trackpoint>');
      buf.writeln('          <Trackpoint>');
      buf.writeln('            <Time>$endUtc</Time>');
      buf.writeln(
        '            <DistanceMeters>${r.distanceMeters.toStringAsFixed(1)}</DistanceMeters>',
      );
      if (r.elevationGainMeters > 0) {
        buf.writeln(
          '            <AltitudeMeters>${r.elevationGainMeters.toStringAsFixed(1)}</AltitudeMeters>',
        );
      }
      buf.writeln('          </Trackpoint>');
      buf.writeln('        </Track>');
      buf.writeln('      </Lap>');
      buf.writeln('      <Notes>$notes</Notes>');
      buf.writeln('    </Activity>');
    }

    buf.writeln('  </Activities>');
    buf.writeln('</TrainingCenterDatabase>');
    return buf.toString();
  }

  static List<WorkoutSessionRecord>? parseBackupJson(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      final List<dynamic> list;
      if (decoded is Map<String, dynamic>) {
        final workouts = decoded['workouts'];
        if (workouts is! List) return null;
        list = workouts;
      } else if (decoded is List) {
        list = decoded;
      } else {
        return null;
      }

      final records = <WorkoutSessionRecord>[];
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          records.add(WorkoutSessionRecord.fromJson(item));
        }
      }
      return records;
    } catch (_) {
      return null;
    }
  }

  static ({List<WorkoutSessionRecord> merged, int added, int skipped})
      mergeRecords({
    required List<WorkoutSessionRecord> existing,
    required List<WorkoutSessionRecord> incoming,
    int maxEntries = 200,
  }) {
    final merged = List<WorkoutSessionRecord>.from(existing);
    final ids = existing.map((r) => r.id).toSet();
    final fingerprints = existing
        .map((r) => '${r.startedAt.millisecondsSinceEpoch}_${r.durationSeconds}')
        .toSet();

    var added = 0;
    var skipped = 0;
    for (final rec in incoming) {
      final fp = '${rec.startedAt.millisecondsSinceEpoch}_${rec.durationSeconds}';
      if (ids.contains(rec.id) || fingerprints.contains(fp)) {
        skipped++;
        continue;
      }
      ids.add(rec.id);
      fingerprints.add(fp);
      merged.add(rec);
      added++;
    }

    merged.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    final trimmed = merged.length > maxEntries
        ? merged.sublist(0, maxEntries)
        : merged;

    return (merged: trimmed, added: added, skipped: skipped);
  }

  static String _xmlEscape(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}
