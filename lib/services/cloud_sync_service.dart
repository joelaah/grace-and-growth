import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/journal_storage.dart';
import '../theme/mood_stage_theme.dart';
import 'auth_service.dart';

/// Cloud synchronization service connecting local JournalStorage with Supabase.
class CloudSyncService {
  static final CloudSyncService _instance = CloudSyncService._internal();
  factory CloudSyncService() => _instance;
  CloudSyncService._internal();

  final AuthService _auth = AuthService();
  final JournalStorage _storage = JournalStorage();

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Serializes a mood history entry into a Supabase row using the enum `.name`
  /// so future enum reordering cannot corrupt synced data.
  @visibleForTesting
  static Map<String, dynamic> buildMoodRow({
    required String userId,
    required String date,
    required MoodStage stage,
    DateTime? updatedAt,
  }) {
    return {
      'user_id': userId,
      'date': date,
      'mood_stage': stage.name,
      'updated_at': (updatedAt ?? DateTime.now()).toIso8601String(),
    };
  }

  /// Parses a cloud `mood_stage` value into a [MoodStage].
  ///
  /// Supports enum string names (e.g. `"bright"`) as well as legacy integer
  /// indices (either as `int` or numeric `String`) for backward compatibility.
  /// Returns `null` if the value is unrecognized or out of range.
  @visibleForTesting
  static MoodStage? parseMoodStage(dynamic raw) {
    if (raw == null) return null;

    if (raw is int) {
      if (raw >= 0 && raw < MoodStage.values.length) {
        return MoodStage.values[raw];
      }
      return null;
    }

    if (raw is String) {
      final normalized = raw.trim().toLowerCase();
      if (normalized.isEmpty) return null;

      for (final stage in MoodStage.values) {
        if (stage.name == normalized) {
          return stage;
        }
      }

      final parsedIndex = int.tryParse(normalized);
      if (parsedIndex != null &&
          parsedIndex >= 0 &&
          parsedIndex < MoodStage.values.length) {
        return MoodStage.values[parsedIndex];
      }
    }

    return null;
  }

  /// Pushes local bookmarks, journal notes, and mood entries to Supabase.
  Future<void> pushToCloud() async {
    final client = _client;
    if (client == null) return;
    final userId = _auth.currentUserId;
    if (userId == null) return;

    try {
      // 1. Bookmarks
      final savedIds = await _storage.getSavedCardIds();
      if (savedIds.isNotEmpty) {
        final bookmarkRows = savedIds.map((id) => {
          'user_id': userId,
          'card_id': id,
          'updated_at': DateTime.now().toIso8601String(),
        }).toList();

        await client.from('user_bookmarks').upsert(
          bookmarkRows,
          onConflict: 'user_id,card_id',
        ).timeout(const Duration(seconds: 5));
      }

      // 2. Journal Entries
      final entries = await _storage.getAllEntries();
      if (entries.isNotEmpty) {
        final journalRows = entries.map((entry) => {
          'user_id': userId,
          'card_id': entry['cardId'],
          'note': entry['note'],
          'created_at': entry['createdAt'],
          'updated_at': entry['updatedAt'] ?? DateTime.now().toIso8601String(),
        }).toList();

        await client.from('user_journal').upsert(
          journalRows,
          onConflict: 'user_id,card_id',
        ).timeout(const Duration(seconds: 5));
      }

      // 3. Mood History
      final moodHistory = await _storage.getMoodHistory();
      if (moodHistory.isNotEmpty) {
        final now = DateTime.now();
        final moodRows = moodHistory.entries
            .map((e) => buildMoodRow(
                  userId: userId,
                  date: e.key,
                  stage: e.value,
                  updatedAt: now,
                ))
            .toList();

        await client.from('user_mood_history').upsert(
          moodRows,
          onConflict: 'user_id,date',
        ).timeout(const Duration(seconds: 5));
      }
    } catch (e) {
      debugPrint('Cloud sync push warning (tables may be pending setup): $e');
    }
  }

  /// Pulls remote data from Supabase and merges into local storage.
  Future<void> pullFromCloud() async {
    final client = _client;
    if (client == null) return;
    final userId = _auth.currentUserId;
    if (userId == null) return;

    try {
      // 1. Pull Bookmarks
      final List<dynamic> bookmarks = await client
          .from('user_bookmarks')
          .select('card_id')
          .eq('user_id', userId)
          .timeout(const Duration(seconds: 5));

      for (final row in bookmarks) {
        final cardId = row['card_id'] as String?;
        if (cardId != null) {
          await _storage.saveCardId(cardId);
        }
      }

      // 2. Pull Journal
      final List<dynamic> journals = await client
          .from('user_journal')
          .select('card_id, note')
          .eq('user_id', userId)
          .timeout(const Duration(seconds: 5));

      for (final row in journals) {
        final cardId = row['card_id'] as String?;
        final note = row['note'] as String?;
        if (cardId != null && note != null) {
          await _storage.saveNote(cardId, note);
        }
      }

      // 3. Pull Mood History
      final List<dynamic> moods = await client
          .from('user_mood_history')
          .select('date, mood_stage')
          .eq('user_id', userId)
          .timeout(const Duration(seconds: 5));

      for (final row in moods) {
        final stage = parseMoodStage(row['mood_stage']);
        if (stage != null) {
          await _storage.recordMoodForToday(stage);
        }
      }
    } catch (e) {
      debugPrint('Cloud sync pull warning (tables may be pending setup): $e');
    }
  }
}
