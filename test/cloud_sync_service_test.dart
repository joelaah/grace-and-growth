import 'package:flutter_test/flutter_test.dart';
import 'package:bible_glory/services/cloud_sync_service.dart';
import 'package:bible_glory/theme/mood_stage_theme.dart';

void main() {
  group('CloudSyncService - MoodStage Serialization & Backward Compatibility', () {
    test('buildMoodRow serializes mood_stage using enum .name string', () {
      final timestamp = DateTime.utc(2026, 12, 25, 10, 0, 0);

      for (final stage in MoodStage.values) {
        final row = CloudSyncService.buildMoodRow(
          userId: 'user-123',
          date: '2026-12-25',
          stage: stage,
          updatedAt: timestamp,
        );

        expect(row['user_id'], equals('user-123'));
        expect(row['date'], equals('2026-12-25'));
        expect(row['mood_stage'], equals(stage.name));
        expect(row['mood_stage'], isA<String>());
        expect(row['updated_at'], equals(timestamp.toIso8601String()));
      }
    });

    test('parseMoodStage parses enum name strings case-insensitively', () {
      expect(CloudSyncService.parseMoodStage('gloomy'), equals(MoodStage.gloomy));
      expect(CloudSyncService.parseMoodStage('GROWING'), equals(MoodStage.growing));
      expect(CloudSyncService.parseMoodStage('  Bright '), equals(MoodStage.bright));
      expect(CloudSyncService.parseMoodStage('humble'), equals(MoodStage.humble));
    });

    test('parseMoodStage remains backward-compatible with legacy integer indices', () {
      for (var i = 0; i < MoodStage.values.length; i++) {
        expect(CloudSyncService.parseMoodStage(i), equals(MoodStage.values[i]));
        expect(CloudSyncService.parseMoodStage('$i'), equals(MoodStage.values[i]));
      }
    });

    test('parseMoodStage returns null safely for unrecognized or out-of-range values', () {
      expect(CloudSyncService.parseMoodStage(null), isNull);
      expect(CloudSyncService.parseMoodStage(''), isNull);
      expect(CloudSyncService.parseMoodStage('unknown_mood'), isNull);
      expect(CloudSyncService.parseMoodStage(-1), isNull);
      expect(CloudSyncService.parseMoodStage(MoodStage.values.length), isNull);
      expect(CloudSyncService.parseMoodStage('99'), isNull);
      expect(CloudSyncService.parseMoodStage(1.5), isNull);
      expect(CloudSyncService.parseMoodStage({'stage': 'bright'}), isNull);
    });
  });
}
