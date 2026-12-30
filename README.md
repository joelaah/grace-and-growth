# Grace & Growth — Contemplative Scripture & Reflection Engine

[![Live Web App](https://img.shields.io/badge/Live_Demo-Grace_%26_Growth-C47A3B?style=for-the-badge&logo=googlechrome&logoColor=white)](https://joelaah.github.io/grace-and-growth/)
[![Flutter CI & Pages](https://img.shields.io/github/actions/workflow/status/joelaah/grace-and-growth/deploy.yml?branch=main&style=for-the-badge&label=CI%20%26%20Deploy)](https://github.com/joelaah/grace-and-growth/actions/workflows/deploy.yml)
[![Tests](https://img.shields.io/badge/Flutter_Tests-353_Passed-brightgreen?style=for-the-badge&logo=flutter&logoColor=white)](#testing--verification)

**Grace & Growth** (`bible_glory`) is a cross-platform Flutter application (Web, Android, iOS, Desktop) combining a contemplative vertical swipe feed (`HomeStageScreen`), mood-aware Scripture and quote matching, multi-language verse caching, and optional Supabase cloud synchronization with complete offline fallback.

- 🌐 **Live Web Sanctuary:** [https://joelaah.github.io/grace-and-growth/](https://joelaah.github.io/grace-and-growth/)

---

## Key Capabilities & Architecture

- **Vertical Contemplative Feed & Parallax Cards (`HomeStageScreen`, `InshortsStageCard`)**:
  - Supports touch swipes, debounced mouse-wheel/trackpad scrolling, and desktop keyboard navigation (`Arrow` / `Space`).
  - Dual theme system (`StagePalette.bibleLight` *Sacred Scripture* and `StagePalette.bibleDark` *Sanctuary Twilight*) paired with four contemplative mood palettes (`gloomy`, `growing`, `bright`, `humble`).
- **Deterministic Daily Curation & Mood Matching (`DailySelectionEngine`, `MoodMatchingEngine`)**:
  - Uses Knuth's multiplicative hash (`(dayNumber * 2654435761 + salt) % poolSize`) for deterministic daily verse and quote selection across devices.
  - Tracks seen verses in `SharedPreferences` (`seen_verse_ids` with 7-day cycle reset) and surfaces unseen mood-matched Scripture or reflections in `MysteryBoxEngine`.
- **Offline-First Scripture Caching & Multi-Language Support (`BibleApiService`)**:
  - Fetches chapters from the static, no-API-key Free Use Bible API (`https://bible.helloao.org/api`) and caches chapter JSON locally in `SharedPreferences`.
  - Ships bundled seed verses (`assets/seed_verses.json`) and supports `eng` (`BSB`), `spa` (`spa_r09`), `hin` (`HINIRV`), and `lus` (Mizo/Lushai) reflections. Note: Mizo (`lus`) reflections and curated seed entries are bundled in `assets/seed_verses.json` and `lib/services/mood_matching_engine.dart`, while full-chapter Bible verse text fetched via `BibleApiService` (`defaultTranslations['lus'] = 'BSB'`) currently falls back to English (`BSB`) until a full Mizo translation is bundled.
- **Scripture Research, TTS & Sharing (`BibleResearchModal`, `TtsService`, `AestheticShareModal`)**:
  - Displays canonical context, reflections, and one-tap cross-platform sharing via `share_plus` and rendered card image capture (`CardImageCapture`).
  - Contemplative text-to-speech (`flutter_tts`) with selectable voice personas (`seraph`, `shepherd`, `system`), cadence scaling, and optional ambient pad audio.
- **Optional Supabase Cloud Sync (`SupabaseConfig`, `CloudSyncService`)**:
  - Injects `SUPABASE_URL` and `SUPABASE_ANON_KEY` (or `SUPABASE_PUBLISHABLE_KEY`) via `--dart-define-from-file=.env` or `--dart-define`.
  - When unconfigured, operates cleanly in offline sanctuary mode with zero hardcoded credentials; when configured, syncs `verses` / `verse_translations` and user tables (`user_bookmarks`, `user_journal`, `user_mood_history`).

---

## Repository Structure

```text
grace-and-growth/
├── assets/
│   └── seed_verses.json                # Bundled multi-language seed verses & reflections
├── lib/
│   ├── config/supabase_config.dart     # Compile-time env validation with offline fallback
│   ├── models/                         # InshortsFeedItem, TaggedVerse
│   ├── screens/                        # HomeStageScreen, TodayScreen, FeelingsScreen, JournalScreen, CommunityScreen, AuthScreen
│   ├── services/                       # BibleApiService, MoodMatchingEngine, MysteryBoxEngine, CloudSyncService, AuthService, TtsService, QuoteApiService, JournalStorage, NotificationService
│   ├── theme/mood_stage_theme.dart     # StagePalette light/dark & mood color systems
│   ├── utils/                          # DailySelectionEngine, ambient audio, card capture, web download helpers
│   └── widgets/                        # InshortsStageCard, BibleResearchModal, MysteryBoxModal, AestheticShareModal
├── scripts/
│   └── tag_whole_bible.py              # Offline Gemini-assisted chapter pre-filtering & tagging ETL pipeline
└── test/                               # 15 Flutter unit & widget test suites (353 executed tests; 170 static declarations)
```

---

## Offline Scripture Tagging Pipeline (`scripts/tag_whole_bible.py`)

An optional standalone Python ETL script (`scripts/tag_whole_bible.py`) fetches chapters from `bible.helloao.org`, skips pure genealogies, tags candidate verses using `gemini-2.5-flash` (via `google-genai` + Pydantic structured output, with heuristic fallback when `GEMINI_API_KEY` is unset), tracks atomic chapter-level checkpoints, and exports Supabase-ready CSVs (`supabase_verses.csv` and `supabase_verse_translations.csv`).

---

## Local Setup & Running

### Prerequisites
- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart `>=3.0.0 <4.0.0`, tested on Flutter `3.32.2` in CI)

### Run Locally (Offline Mode — Zero Credentials Required)
```bash
git clone https://github.com/joelaah/grace-and-growth.git
cd grace-and-growth
flutter pub get
flutter run -d chrome
```

### Run With Optional Supabase Cloud Sync
```bash
cp .env.example .env
# Set SUPABASE_URL and SUPABASE_ANON_KEY in .env
flutter run -d chrome --dart-define-from-file=.env
```

---

## Testing & Verification

Automated CI ([`.github/workflows/deploy.yml`](.github/workflows/deploy.yml), latest green run [`52493505381`](https://github.com/joelaah/grace-and-growth/actions/runs/52493505381), 2026-12-29) runs static analysis and the full test suite before deploying to GitHub Pages:

```bash
flutter analyze --no-fatal-infos
flutter test
```

Verified in CI run [`52493505381`](https://github.com/joelaah/grace-and-growth/actions/runs/52493505381) (2026-12-29):
- `flutter analyze --no-fatal-infos`: **0 errors**
- `flutter test`: **353 tests passed** across `15` test files (`170` static `test()`/`testWidgets()` declarations, with `23` `for` loops expanding parameterized cases such as responsive viewport sweeps across `280px`–`1080p` to `353` executed tests). Covers `DailySelectionEngine`, `MoodMatchingEngine`, `MysteryBoxEngine`, `BibleApiService` client lifecycle/timeouts, `CloudSyncService` mood serialization, `SupabaseConfig` offline/configured contracts, `TtsService`, responsive screen constraints, and spiritual theme invariants.
