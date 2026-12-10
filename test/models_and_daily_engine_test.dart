import 'package:flutter_test/flutter_test.dart';
import 'package:bible_glory/models/inshorts_feed_item.dart';
import 'package:bible_glory/models/tagged_verse.dart';
import 'package:bible_glory/services/quote_api_service.dart';
import 'package:bible_glory/theme/mood_stage_theme.dart';
import 'package:bible_glory/utils/daily_selection_engine.dart';
import 'package:bible_glory/utils/sanctuary_strings.dart';

void main() {
  group('TaggedVerse.fromJson & helpers', () {
    test('parses snake_case JSON and respects extraTexts / extraReflections precedence', () {
      final verse = TaggedVerse.fromJson(
        {
          'id': 'PSA.34.18',
          'book': 'PSA',
          'chapter': 34,
          'verse': 18,
          'primary_stage': 'gloomy',
          'mood_tags': ['brokenhearted', 'comfort'],
          'reflections_by_lang': {
            'eng': 'Old English reflection',
            'lus': 'Mizo reflection',
          },
          'texts_by_lang': {
            'eng': 'Old English text',
            'spa': 'Texto en español',
          },
          'category': 'Comfort in Heavy Seasons',
          'sub_tag': 'Night Watch',
        },
        extraTexts: {'eng': 'Updated English text', 'hin': 'Hindi text'},
        extraReflections: {'eng': 'Updated English reflection', 'hin': 'Hindi reflection'},
      );

      expect(verse.id, equals('PSA.34.18'));
      expect(verse.book, equals('PSA'));
      expect(verse.chapter, equals(34));
      expect(verse.verse, equals(18));
      expect(verse.primaryStage, equals(MoodStage.gloomy));
      expect(verse.moodTags, equals(['brokenhearted', 'comfort']));
      expect(verse.category, equals('Comfort in Heavy Seasons'));
      expect(verse.subTag, equals('Night Watch'));

      // Extra overrides existing 'eng' while preserving other parsed languages.
      expect(verse.textFor('eng'), equals('Updated English text'));
      expect(verse.textFor('spa'), equals('Texto en español'));
      expect(verse.textFor('hin'), equals('Hindi text'));
      expect(verse.reflectionFor('eng'), equals('Updated English reflection'));
      expect(verse.reflectionFor('lus'), equals('Mizo reflection'));
      expect(verse.reflectionFor('hin'), equals('Hindi reflection'));
    });

    test('parses camelCase and legacy alias keys with trimmed stage names', () {
      final verse = TaggedVerse.fromJson({
        'id': 'PHP.4.6',
        'primaryStage': '  BRIGHT  ',
        'moodTags': [123, 'gratitude'],
        'reflectionsByLang': {'spa': 'Paz y gratitud'},
        'textsByLang': {'eng': 'Do not be anxious about anything.'},
        'subTag': 'Sunlit Gratitude',
      });

      expect(verse.book, equals('PHP'));
      expect(verse.chapter, equals(4));
      expect(verse.verse, equals(6));
      expect(verse.primaryStage, equals(MoodStage.bright));
      expect(verse.moodTags, equals(['123', 'gratitude']));
      expect(verse.subTag, equals('Sunlit Gratitude'));
      expect(verse.reference, equals('Philippians 4:6'));
      // reflectionFor falls back to first available value when 'eng' is absent.
      expect(verse.reflectionFor('lus'), equals('Paz y gratitud'));
    });

    test('supports stage/reflections/scripture_text aliases and string chapter/verse', () {
      final verse = TaggedVerse.fromJson({
        'id': '2CO.12.9',
        'chapter': '12',
        'verse': '9',
        'stage': 'growing',
        'reflections': {'eng': 'Grace is sufficient.'},
        'scripture_text': {'spa': 'Bástate mi gracia.'},
      });

      expect(verse.book, equals('2CO'));
      expect(verse.chapter, equals(12));
      expect(verse.verse, equals(9));
      expect(verse.primaryStage, equals(MoodStage.growing));
      expect(verse.reference, equals('2 Corinthians 12:9'));
      expect(verse.reflectionFor('eng'), equals('Grace is sufficient.'));
      // textFor only falls back to 'eng', returning null if only 'spa' is cached.
      expect(verse.textFor('spa'), equals('Bástate mi gracia.'));
      expect(verse.textFor('lus'), isNull);
    });

    test('infers USFM fields from id and defaults safely on missing or malformed values', () {
      final inferred = TaggedVerse.fromJson({
        'id': 'MIC.6.8',
        'primary_stage': 'humble',
      });
      expect(inferred.book, equals('MIC'));
      expect(inferred.chapter, equals(6));
      expect(inferred.verse, equals(8));
      expect(inferred.reference, equals('Micah 6:8'));

      final empty = TaggedVerse.fromJson({
        'primary_stage': 'not_a_real_stage',
        'mood_tags': 'not-a-list',
      });
      expect(empty.book, equals('PSA'));
      expect(empty.chapter, equals(1));
      expect(empty.verse, equals(1));
      expect(empty.id, equals('PSA.1.1'));
      expect(empty.primaryStage, equals(MoodStage.gloomy));
      expect(empty.moodTags, isEmpty);
      expect(empty.reflectionFor('eng'), isEmpty);

      final malformedParts = TaggedVerse.fromJson({
        'id': 'ACT.abc.xyz',
      });
      expect(malformedParts.book, equals('ACT'));
      expect(malformedParts.chapter, equals(1));
      expect(malformedParts.verse, equals(1));
      // Unmapped book codes in _bookDisplayNames fall back to the raw code.
      expect(malformedParts.reference, equals('ACT 1:1'));
    });

    test('supports toJson roundtrip, copyWith, and value equality', () {
      final original = TaggedVerse.fromJson({
        'id': 'JHN.3.16',
        'primary_stage': MoodStage.bright,
        'mood_tags': ['love', 'hope'],
        'reflections_by_lang': {'eng': 'God so loved the world.'},
        'texts_by_lang': {'eng': 'For God so loved the world...'},
      });

      final roundtripped = TaggedVerse.fromJson(original.toJson());
      expect(roundtripped, equals(original));
      expect(original.toJson().containsKey('category'), isFalse);
      expect(original.toJson().containsKey('sub_tag'), isFalse);

      final modified = original.copyWith(primaryStage: MoodStage.humble, verse: 17);
      expect(modified.primaryStage, equals(MoodStage.humble));
      expect(modified.verse, equals(17));
      expect(modified, isNot(equals(original)));
    });
  });

  group('InspirationalQuote.fromJson & defaults', () {
    test('populates defaults, hash ID, and stage-derived metadata when fields are omitted', () {
      const quoteText = 'Walk gently with what you have today.';
      const author = 'Anonymous';
      final expectedHashId = 'quote_${(quoteText + author).hashCode & 0x7fffffff}';

      final quote = InspirationalQuote.fromJson({
        'quote': quoteText,
        'stage': 'unknown_stage',
      });

      expect(quote.id, equals(expectedHashId));
      expect(quote.quote, equals(quoteText));
      expect(quote.author, equals('Anonymous'));
      expect(quote.stage, equals(MoodStage.humble));
      expect(quote.category, equals('Simple Devotion & Wisdom'));
      expect(quote.subTag, equals('Walking Lightly'));
      expect(quote.reflections.keys, containsAll(['eng', 'lus', 'hin', 'spa']));
      expect(quote.prompts.keys, containsAll(['eng', 'lus', 'hin', 'spa']));
    });

    test('generates non-negative deterministic hash ID when id is empty string', () {
      final first = InspirationalQuote.fromJson({
        'id': '',
        'quote': 'Peace begins with a quiet breath.',
        'author': 'Thomas Merton',
        'stage': 'BRIGHT',
      });
      final second = InspirationalQuote.fromJson({
        'quote': 'Peace begins with a quiet breath.',
        'author': 'Thomas Merton',
        'stage': 'bright',
      });

      expect(first.id, startsWith('quote_'));
      expect(first.id, equals(second.id));
      expect(first.stage, equals(MoodStage.bright));
      expect(first.category, equals('Joy & Abundance'));
      expect(first.subTag, equals('Sunlit Gratitude'));
    });

    test('parses singular reflection/prompt strings, subTag camelCase, and fallback methods', () {
      final quote = InspirationalQuote.fromJson({
        'id': 'custom_1',
        'quote': 'Endure the quiet season.',
        'author': 'Julian of Norwich',
        'stage': 'growing',
        'category': 'Custom Category',
        'subTag': 'Custom SubTag',
        'reflection': 'English-only reflection',
        'prompt': 'English-only prompt',
      });

      expect(quote.id, equals('custom_1'));
      expect(quote.category, equals('Custom Category'));
      expect(quote.subTag, equals('Custom SubTag'));
      expect(quote.reflectionFor('eng'), equals('English-only reflection'));
      expect(quote.reflectionFor('hin'), equals('English-only reflection'));
      expect(quote.promptFor('eng'), equals('English-only prompt'));
      expect(quote.promptFor('spa'), equals('English-only prompt'));

      final roundtripped = InspirationalQuote.fromJson(quote.toJson());
      expect(roundtripped.id, equals(quote.id));
      expect(roundtripped.subTag, equals('Custom SubTag'));
      expect(roundtripped.stage, equals(MoodStage.growing));
    });

    test('promptFor returns built-in default when prompts map is empty', () {
      const emptyMapsQuote = InspirationalQuote(
        id: 'empty_1',
        quote: 'Be still.',
        author: 'Anon',
        stage: MoodStage.humble,
        category: 'Cat',
        subTag: 'Sub',
        reflections: {},
        prompts: {},
      );

      expect(emptyMapsQuote.reflectionFor('eng'), isEmpty);
      expect(
        emptyMapsQuote.promptFor('eng'),
        equals('Take a slow breath here before continuing your day.'),
      );
    });
  });

  group('InshortsFeedItem 4-language & 4-stage factory mappings', () {
    const expectedReflectionTitles = {
      'eng': 'A Gentle Thought',
      'lus': 'Ngaihtuah Zui Atan',
      'hin': 'एक शांत विचार',
      'spa': 'Un Pensamiento Suave',
    };

    test('fromVerse maps all 4 languages and all 4 MoodStages to distinct localized prompts', () {
      for (final stage in MoodStage.values) {
        final verse = TaggedVerse(
          id: 'PSA.23.1',
          book: 'PSA',
          chapter: 23,
          verse: 1,
          primaryStage: stage,
          moodTags: const ['trust'],
          reflectionsByLang: const {
            'eng': 'English reflection',
            'lus': 'Mizo reflection',
            'hin': 'Hindi reflection',
            'spa': 'Spanish reflection',
          },
          textsByLang: const {
            'eng': 'The Lord is my shepherd.',
            'lus': 'Lalpa chu mi vengtu a ni.',
            'hin': 'यहोवा मेरा चरवाहा है।',
            'spa': 'Jehová es mi pastor.',
          },
        );

        final promptsForStage = <String>{};
        for (final lang in SanctuaryStrings.supportedLanguages) {
          final item = InshortsFeedItem.fromVerse(verse, langCode: lang);
          expect(item.id, equals('verse_PSA.23.1'));
          expect(item.isVerse, isTrue);
          expect(item.isQuote, isFalse);
          expect(item.sourceBadge, equals('BIBLE VERSE'));
          expect(item.attribution, equals('Psalm 23:1'));
          expect(item.category, equals('Comfort in Heavy Seasons'));
          expect(item.subTag, equals('Morning Pause'));
          expect(item.reflectionTitle, equals(expectedReflectionTitles[lang]));
          expect(item.reflectionContent, equals(verse.reflectionFor(lang)));
          expect(item.mainText, equals(verse.textFor(lang)));
          expect(item.promptText.trim(), isNotEmpty);
          promptsForStage.add(item.promptText);
        }
        // Every language in a stage has its own localized prompt.
        expect(promptsForStage.length, equals(4));
      }
    });

    test('fromVerse uses resolvedText override and falls back to eng/empty cleanly', () {
      const verse = TaggedVerse(
        id: 'ROM.8.28',
        book: 'ROM',
        chapter: 8,
        verse: 28,
        primaryStage: MoodStage.growing,
        moodTags: ['purpose'],
        reflectionsByLang: {'eng': 'All things work together.'},
        textsByLang: {'eng': 'English Romans text'},
        category: 'Growth',
        subTag: 'Quiet Growth',
      );

      final overridden = InshortsFeedItem.fromVerse(
        verse,
        langCode: 'fr',
        resolvedText: 'Resolved override text',
      );
      expect(overridden.mainText, equals('Resolved override text'));
      expect(overridden.reflectionTitle, equals('A Gentle Thought'));
      expect(overridden.category, equals('Growth'));
      expect(overridden.subTag, equals('Quiet Growth'));

      final fallbackEng = InshortsFeedItem.fromVerse(verse, langCode: 'lus');
      expect(fallbackEng.mainText, equals('English Romans text'));
    });

    test('fromQuote builds unified quote card across languages', () {
      final quote = InspirationalQuote.fromJson({
        'id': 'q_42',
        'quote': 'Joy blooms in grateful hearts.',
        'author': 'C.S. Lewis',
        'stage': 'bright',
      });

      for (final lang in SanctuaryStrings.supportedLanguages) {
        final item = InshortsFeedItem.fromQuote(quote, langCode: lang);
        expect(item.id, equals('quote_q_42'));
        expect(item.isQuote, isTrue);
        expect(item.isVerse, isFalse);
        expect(item.sourceBadge, equals('INSPIRATIONAL QUOTE'));
        expect(item.mainText, equals('Joy blooms in grateful hearts.'));
        expect(item.attribution, equals('— C.S. Lewis'));
        expect(item.reflectionTitle, equals(expectedReflectionTitles[lang]));
        expect(item.reflectionContent, equals(quote.reflectionFor(lang)));
        expect(item.promptText, equals(quote.promptFor(lang)));
        expect(item.quote, same(quote));
      }
    });
  });

  group('DailySelectionEngine empty pools & Knuth determinism', () {
    List<TaggedVerse> buildVerses(int count) {
      return List.generate(
        count,
        (i) => TaggedVerse(
          id: 'PSA.${i + 1}.1',
          book: 'PSA',
          chapter: i + 1,
          verse: 1,
          primaryStage: MoodStage.values[i % MoodStage.values.length],
          moodTags: const ['test'],
          reflectionsByLang: {'eng': 'Reflection $i'},
          textsByLang: {'eng': 'Verse text $i'},
        ),
      );
    }

    List<InspirationalQuote> buildQuotes(int count) {
      return List.generate(
        count,
        (i) => InspirationalQuote(
          id: 'q_$i',
          quote: 'Quote $i',
          author: 'Author $i',
          stage: MoodStage.values[i % MoodStage.values.length],
          category: 'Category',
          subTag: 'SubTag',
          reflections: {'eng': 'Reflection $i'},
          prompts: {'eng': 'Prompt $i'},
        ),
      );
    }

    test('handles empty and non-positive pool sizes gracefully', () {
      expect(DailySelectionEngine.deterministicIndexForToday(0), equals(0));
      expect(DailySelectionEngine.deterministicIndexForToday(-10), equals(0));
      expect(DailySelectionEngine.todaysVerse(const []), isNull);
      expect(DailySelectionEngine.todaysQuote(const []), isNull);
      expect(DailySelectionEngine.todaysVerseItem(const []), isNull);
      expect(DailySelectionEngine.todaysQuoteItem(const []), isNull);
    });

    test('always selects index 0 for single-item pools', () {
      final oneVerse = buildVerses(1);
      final oneQuote = buildQuotes(1);

      expect(DailySelectionEngine.deterministicIndexForToday(1, salt: 42), equals(0));
      expect(DailySelectionEngine.deterministicIndexForToday(1, salt: 137), equals(0));
      expect(DailySelectionEngine.todaysVerse(oneVerse)?.id, equals('PSA.1.1'));
      expect(DailySelectionEngine.todaysQuote(oneQuote)?.id, equals('q_0'));
    });

    test('matches Knuth multiplicative hash deterministically within pool bounds', () {
      final now = DateTime.now();
      final dayNumber = DateTime(now.year, now.month, now.day)
          .difference(DateTime(2024, 1, 1))
          .inDays;
      const knuthConstant = 2654435761;
      const poolSize = 29;

      final expectedVerseIdx = ((dayNumber * knuthConstant + 42) & 0x7FFFFFFF) % poolSize;
      final expectedQuoteIdx = ((dayNumber * knuthConstant + 137) & 0x7FFFFFFF) % poolSize;

      final firstIdx = DailySelectionEngine.deterministicIndexForToday(poolSize, salt: 42);
      final secondIdx = DailySelectionEngine.deterministicIndexForToday(poolSize, salt: 42);
      expect(firstIdx, equals(secondIdx));
      expect(firstIdx, equals(expectedVerseIdx));
      expect(firstIdx, inInclusiveRange(0, poolSize - 1));

      final verses = buildVerses(poolSize);
      final quotes = buildQuotes(poolSize);

      final pickedVerse = DailySelectionEngine.todaysVerse(verses);
      final pickedQuote = DailySelectionEngine.todaysQuote(quotes);
      expect(pickedVerse, equals(verses[expectedVerseIdx]));
      expect(pickedQuote, equals(quotes[expectedQuoteIdx]));

      final verseItem = DailySelectionEngine.todaysVerseItem(verses, langCode: 'eng');
      final quoteItem = DailySelectionEngine.todaysQuoteItem(quotes, langCode: 'eng');
      expect(verseItem?.id, equals('verse_${verses[expectedVerseIdx].id}'));
      expect(quoteItem?.id, equals('quote_${quotes[expectedQuoteIdx].id}'));
    });
  });

  group('SanctuaryStrings canon divisions & localized strings', () {
    test('maps all 10 biblical canon divisions for USFM codes and full names', () {
      const cases = <String, String>{
        'GEN': 'Old Testament • Pentateuch (Law)',
        'Deuteronomy': 'Old Testament • Pentateuch (Law)',
        '1SA': 'Old Testament • Historical Books',
        'nehemiah': 'Old Testament • Historical Books',
        'PSA': 'Old Testament • Wisdom & Poetry',
        'Psalms': 'Old Testament • Wisdom & Poetry',
        'Song of Songs': 'Old Testament • Wisdom & Poetry',
        'Song of Solomon': 'Old Testament • Wisdom & Poetry',
        'ISA': 'Old Testament • Major Prophets',
        'daniel': 'Old Testament • Major Prophets',
        'MIC': 'Old Testament • Minor Prophets',
        'Malachi': 'Old Testament • Minor Prophets',
        'JHN': 'New Testament • The Gospels',
        'Matthew': 'New Testament • The Gospels',
        'ACT': 'New Testament • Apostolic History',
        'Acts': 'New Testament • Apostolic History',
        '2CO': 'New Testament • Pauline Epistles',
        'Philemon': 'New Testament • Pauline Epistles',
        'JAS': 'New Testament • General Epistles',
        '3 John': 'New Testament • General Epistles',
        'REV': 'New Testament • Apocalyptic Prophecy',
        'Revelation': 'New Testament • Apocalyptic Prophecy',
      };

      cases.forEach((input, expectedDivision) {
        expect(
          SanctuaryStrings.getCanonDivision('  $input  '),
          equals(expectedDivision),
          reason: 'Failed mapping for "$input"',
        );
      });
    });

    test('falls back safely on unknown or empty book codes', () {
      expect(SanctuaryStrings.getCanonDivision(''), equals('Holy Scripture • Living Word'));
      expect(SanctuaryStrings.getCanonDivision('UNKNOWN'), equals('Holy Scripture • Living Word'));
    });

    test('returns expected localized names, translations, and UI strings', () {
      expect(SanctuaryStrings.languageName('eng'), equals('English'));
      expect(SanctuaryStrings.languageName('lus'), equals('Mizo'));
      expect(SanctuaryStrings.languageName('hin'), equals('हिंदी'));
      expect(SanctuaryStrings.languageName('spa'), equals('Español'));
      expect(SanctuaryStrings.languageName('xyz'), equals('xyz'));

      expect(SanctuaryStrings.translationName('eng'), contains('Berean Standard Bible'));
      expect(SanctuaryStrings.translationName('lus'), contains('Lushai Holy Bible'));
      expect(SanctuaryStrings.translationName('hin'), contains('Indian Revised Version'));
      expect(SanctuaryStrings.translationName('spa'), contains('Reina Valera 1909'));

      for (final lang in SanctuaryStrings.supportedLanguages) {
        expect(SanctuaryStrings.sanctuarySubtitle(lang), isNotEmpty);
        expect(SanctuaryStrings.spreadingGospelSubtitle(lang), isNotEmpty);
        expect(SanctuaryStrings.reflectionTitle(lang), isNotEmpty);
        expect(SanctuaryStrings.heartQuery(lang), isNotEmpty);
      }
    });
  });
}
