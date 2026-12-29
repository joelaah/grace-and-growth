import 'dart:async';
import 'dart:ui';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/inshorts_feed_item.dart';
import '../models/tagged_verse.dart';
import '../services/bible_api_service.dart';
import '../services/journal_storage.dart';
import '../services/mood_matching_engine.dart';
import '../services/mystery_box_engine.dart';
import '../services/quote_api_service.dart';
import '../services/tts_service.dart';
import '../theme/mood_stage_theme.dart';
import '../utils/parallax_card_effect.dart';
import '../widgets/aesthetic_share_modal.dart';
import '../widgets/bible_research_modal.dart';
import '../widgets/inshorts_stage_card.dart';
import '../widgets/mystery_box_modal.dart';
import '../widgets/notification_time_picker.dart';
import 'today_screen.dart';
import 'journal_screen.dart';
import 'feelings_screen.dart';
import 'auth_screen.dart';
import 'community_screen.dart';

/// Content filter options for the Inshorts vertical swipe feed.
enum ContentFilter {
  all,
  verses,
  quotes,
}

/// The primary home screen embodying the "Grace & Growth" contemplative sanctuary.
///
/// Features an Inshorts-style vertical swipe feed blending Bible verses and inspirational
/// quotes, with ambient background color transitions matching each card's mood.
class HomeStageScreen extends StatefulWidget {
  final MoodMatchingEngine? moodMatchingEngine;
  final BibleApiService? bibleApiService;
  final QuoteApiService? quoteApiService;
  final MysteryBoxEngine? mysteryBoxEngine;
  final MoodStage initialStage;
  final String? targetVerseId;
  final String? initialLanguage;

  const HomeStageScreen({
    super.key,
    this.moodMatchingEngine,
    this.bibleApiService,
    this.quoteApiService,
    this.mysteryBoxEngine,
    this.initialStage = MoodStage.gloomy,
    this.targetVerseId,
    this.initialLanguage,
  });

  @override
  HomeStageScreenState createState() => HomeStageScreenState();
}

class HomeStageScreenState extends State<HomeStageScreen> {
  /// The active mood stage governing the current UI ambiance and palette.
  late MoodStage activeStage;
  String _selectedLanguage = 'eng';
  ContentFilter _currentFilter = ContentFilter.all;
  final Set<String> _bookmarkedIds = <String>{};
  int _currentNavIndex = 1; // Default to Reflect (feed) tab
  final Map<MoodStage, String> _lastViewedItemIdByStage = <MoodStage, String>{};
  MoodStage? _pendingStageSync;

  /// Single unified Spiritual Bible theme mode: 'dark' (Sanctuary Twilight) or 'light' (Sacred Scripture)
  late String _themeMode;

  late final BibleApiService _bibleApiService;
  late final bool _ownsBibleApiService;
  late final MoodMatchingEngine _moodMatchingEngine;
  late final QuoteApiService _quoteApiService;
  late final MysteryBoxEngine _mysteryBoxEngine;
  late final PageController _pageController;
  late final JournalStorage _journalStorage;

  List<TaggedVerse> _allVerses = [];
  List<InspirationalQuote> _allQuotes = [];
  List<InshortsFeedItem> _allFeedItems = [];
  List<InshortsFeedItem> _displayedItems = [];
  bool _isLoading = true;

  // State for debouncing mouse wheel / trackpad scroll & keyboard navigation
  bool _isPageAnimating = false;
  bool _isScrollDebounced = false;
  double _accumulatedScrollDelta = 0.0;
  Timer? _scrollResetTimer;
  Timer? _scrollDebounceTimer;
  final FocusNode _focusNode = FocusNode();

  bool get isLoading => _isLoading;
  PageController get pageController => _pageController;
  ContentFilter get currentFilter => _currentFilter;
  List<InshortsFeedItem> get displayedItems => _displayedItems;
  String get themeMode => _themeMode;
  bool get isDarkMode => _themeMode == 'dark';
  StagePalette get currentPalette =>
      (_themeMode == 'dark' ? StagePalette.bibleDark : StagePalette.bibleLight)
          .copyWith(accent: activeStage.palette.accent);

  static const List<String> _languages = ['eng', 'lus', 'hin', 'spa'];

  @override
  void initState() {
    super.initState();
    activeStage = widget.initialStage;
    _themeMode = activeStage.palette.isDarkPalette ? 'dark' : 'light';
    _ownsBibleApiService = widget.bibleApiService == null;
    _bibleApiService = widget.bibleApiService ?? BibleApiService();
    _moodMatchingEngine = widget.moodMatchingEngine ??
        MoodMatchingEngine(bibleApiService: _bibleApiService);
    _quoteApiService = widget.quoteApiService ?? QuoteApiService();
    _mysteryBoxEngine = widget.mysteryBoxEngine ??
        MysteryBoxEngine(
          moodMatchingEngine: _moodMatchingEngine,
          quoteApiService: _quoteApiService,
        );
    _journalStorage = JournalStorage();

    // Immediately seed with curated in-memory verses and quotes so the feed is instantly available
    if (widget.initialLanguage != null && _languages.contains(widget.initialLanguage)) {
      _selectedLanguage = widget.initialLanguage!;
    }
    _allVerses = MoodMatchingEngine.defaultSeedVerses;
    _allQuotes = QuoteApiService.seedQuotes;
    _rebuildFeedItems();

    // Initialize PageController directly to target verse or initialStage card
    int startPage = 0;
    if (widget.targetVerseId != null) {
      final cleanTarget = widget.targetVerseId!.trim().replaceFirst(RegExp(r'^verse_'), '');
      final targetIndex = _displayedItems.indexWhere((item) =>
          item.id == widget.targetVerseId ||
          item.taggedVerse?.id == widget.targetVerseId ||
          item.taggedVerse?.id == cleanTarget ||
          item.id == 'verse_$cleanTarget');
      if (targetIndex != -1) {
        startPage = targetIndex;
        activeStage = _displayedItems[targetIndex].stage;
      } else {
        final initialIndex =
            _displayedItems.indexWhere((item) => item.stage == activeStage);
        startPage = initialIndex != -1 ? initialIndex : 0;
      }
    } else {
      final initialIndex =
          _displayedItems.indexWhere((item) => item.stage == activeStage);
      startPage = initialIndex != -1 ? initialIndex : 0;
    }
    _pageController = PageController(
      viewportFraction: 0.88,
      initialPage: startPage,
    );
    if (startPage >= 0 && startPage < _displayedItems.length) {
      final startItem = _displayedItems[startPage];
      _lastViewedItemIdByStage[startItem.stage] = startItem.id;
    }
    _isLoading = false;

    // Asynchronously fetch fresh quotes from cache/API in background
    _initializeFeed();
    _loadThemePreference();
    _loadSavedBookmarks();
  }

  /// Loads persisted bookmarks from local storage.
  Future<void> _loadSavedBookmarks() async {
    try {
      final savedIds = await _journalStorage.getSavedCardIds();
      if (mounted && savedIds.isNotEmpty) {
        setState(() {
          _bookmarkedIds.addAll(savedIds);
        });
      }
    } catch (_) {}
  }

  /// Persistently toggles bookmark for [cardId].
  void _toggleBookmark(String cardId) {
    final wasSaved = _bookmarkedIds.contains(cardId);
    setState(() {
      if (wasSaved) {
        _bookmarkedIds.remove(cardId);
      } else {
        _bookmarkedIds.add(cardId);
      }
    });

    final message = !wasSaved
        ? 'Saved to your quiet sanctuary'
        : 'Removed from saved moments';
    _showGentleNotice(message, currentPalette);

    try {
      if (wasSaved) {
        _journalStorage.unsaveCardId(cardId);
      } else {
        _journalStorage.saveCardId(cardId);
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    TtsService().stop();
    _scrollResetTimer?.cancel();
    _scrollDebounceTimer?.cancel();
    _focusNode.dispose();
    _pageController.dispose();
    if (_ownsBibleApiService) {
      _bibleApiService.close();
    }
    super.dispose();
  }

  /// Loads the saved dark/light mode and language preferences.
  Future<void> _loadThemePreference() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final mode = prefs.getString('theme_mode');
      final savedLang = prefs.getString('selected_language');

      if (mounted) {
        if (widget.initialLanguage == null &&
            savedLang != null &&
            _languages.contains(savedLang) &&
            savedLang != _selectedLanguage) {
          _selectedLanguage = savedLang;
          _rebuildFeedItems();
        }

        if (widget.targetVerseId == null) {
          MoodStage? resolvedStage;
          if (mode == 'dark' || mode == 'light') {
            setState(() {
              _themeMode = mode!;
              activeStage = mode == 'light' ? MoodStage.bright : MoodStage.gloomy;
            });
            resolvedStage = activeStage;
          } else if (mode == 'auto') {
            final isDark = WidgetsBinding.instance.platformDispatcher.platformBrightness != Brightness.light;
            final resolvedMode = isDark ? 'dark' : 'light';
            setState(() {
              _themeMode = resolvedMode;
              activeStage = resolvedMode == 'light' ? MoodStage.bright : MoodStage.gloomy;
            });
            resolvedStage = activeStage;
            await prefs.setString('theme_mode', resolvedMode);
          }
          if (resolvedStage != null) {
            _syncFeedToStage(resolvedStage, animate: false);
          }
        }
      }
    } catch (_) {
      // Graceful fallback to initial
    }
  }

  /// Returns the preferred card index for [stage] (last-viewed card in that stage, or the first matching card).
  int _findTargetIndexForStage(MoodStage stage) {
    final lastId = _lastViewedItemIdByStage[stage];
    if (lastId != null) {
      final lastIndex = _displayedItems.indexWhere(
        (item) => item.id == lastId && item.stage == stage,
      );
      if (lastIndex != -1) return lastIndex;
    }
    return _displayedItems.indexWhere((item) => item.stage == stage);
  }

  /// Ensures the active feed card matches [stage] without overriding theme mode.
  Future<void> _syncFeedToStage(MoodStage stage, {bool animate = true}) async {
    if (_displayedItems.isEmpty) return;

    if (!_pageController.hasClients) {
      _pendingStageSync = stage;
      return;
    }

    _pendingStageSync = null;
    final currentPage = _pageController.page?.round() ?? _pageController.initialPage;
    if (currentPage >= 0 &&
        currentPage < _displayedItems.length &&
        _displayedItems[currentPage].stage == stage) {
      _lastViewedItemIdByStage[stage] = _displayedItems[currentPage].id;
      return;
    }

    final targetIndex = _findTargetIndexForStage(stage);
    if (targetIndex == -1 || targetIndex == currentPage) return;

    _lastViewedItemIdByStage[stage] = _displayedItems[targetIndex].id;
    if (animate) {
      await _pageController.animateToPage(
        targetIndex,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _pageController.jumpToPage(targetIndex);
    }
  }

  /// Toggles between single spiritual Light mode and Dark mode, keeping the displayed card synced with [activeStage].
  Future<void> _toggleThemeMode() async {
    final nextMode = _themeMode == 'dark' ? 'light' : 'dark';
    final nextStage = nextMode == 'light' ? MoodStage.bright : MoodStage.gloomy;
    setState(() {
      _themeMode = nextMode;
      activeStage = nextStage;
    });
    final syncFuture = _syncFeedToStage(nextStage, animate: true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('theme_mode', nextMode);
    } catch (_) {
      // Ignore
    }
    await syncFuture;
  }

  /// Public toggle helper for switching between Light and Dark mode.
  Future<void> toggleThemeMode() => _toggleThemeMode();

  /// Initializes Bible verses and inspirational quotes, interleaves them, and prepares the feed.
  Future<void> _initializeFeed() async {
    try {
      final results = await Future.wait([
        _moodMatchingEngine.loadVerses(),
        _quoteApiService.getQuotes(),
      ]);

      final loadedVerses = results[0] as List<TaggedVerse>;
      final loadedQuotes = results[1] as List<InspirationalQuote>;

      if (mounted) {
        setState(() {
          if (loadedVerses.isNotEmpty) _allVerses = loadedVerses;
          if (loadedQuotes.isNotEmpty) _allQuotes = loadedQuotes;
          _rebuildFeedItems();
        });

        if (widget.targetVerseId != null && _pageController.hasClients) {
          final cleanTarget = widget.targetVerseId!.trim().replaceFirst(RegExp(r'^verse_'), '');
          final targetIndex = _displayedItems.indexWhere((item) =>
              item.id == widget.targetVerseId ||
              item.taggedVerse?.id == widget.targetVerseId ||
              item.taggedVerse?.id == cleanTarget ||
              item.id == 'verse_$cleanTarget');
          if (targetIndex != -1) {
            _pageController.jumpToPage(targetIndex);
            final targetStage = _displayedItems[targetIndex].stage;
            if (activeStage != targetStage) {
              setState(() {
                activeStage = targetStage;
              });
            }
          }
        }
      }
    } catch (_) {
      // Graceful fallback to default in-memory seed verses and quotes
      if (_allVerses.isEmpty) _allVerses = MoodMatchingEngine.defaultSeedVerses;
      if (_allQuotes.isEmpty) _allQuotes = QuoteApiService.seedQuotes;
      if (mounted) {
        setState(() {
          _rebuildFeedItems();
        });

        if (widget.targetVerseId != null && _pageController.hasClients) {
          final cleanTarget = widget.targetVerseId!.trim().replaceFirst(RegExp(r'^verse_'), '');
          final targetIndex = _displayedItems.indexWhere((item) =>
              item.id == widget.targetVerseId ||
              item.taggedVerse?.id == widget.targetVerseId ||
              item.taggedVerse?.id == cleanTarget ||
              item.id == 'verse_$cleanTarget');
          if (targetIndex != -1) {
            _pageController.jumpToPage(targetIndex);
          }
        }
      }
    }
  }

  /// Rebuilds the interleaved feed and applies the current content filter ("All • Verses • Quotes").
  void _rebuildFeedItems() {
    final verseItems = _allVerses.map((v) {
      return InshortsFeedItem.fromVerse(v, langCode: _selectedLanguage);
    }).toList();

    final quoteItems = _allQuotes.map((q) {
      return InshortsFeedItem.fromQuote(q, langCode: _selectedLanguage);
    }).toList();

    // Interleave verses and quotes (alternating)
    final interleaved = <InshortsFeedItem>[];
    final maxLen = verseItems.length > quoteItems.length
        ? verseItems.length
        : quoteItems.length;

    for (var i = 0; i < maxLen; i++) {
      if (i < verseItems.length) interleaved.add(verseItems[i]);
      if (i < quoteItems.length) interleaved.add(quoteItems[i]);
    }

    _allFeedItems = interleaved;
    _applyFilter(_currentFilter, resetPage: false);
  }

  /// Applies content filter ("All • Verses • Quotes").
  void _applyFilter(ContentFilter filter, {bool resetPage = true}) {
    _currentFilter = filter;
    switch (filter) {
      case ContentFilter.all:
        _displayedItems = List.from(_allFeedItems);
        break;
      case ContentFilter.verses:
        _displayedItems = _allFeedItems.where((item) => item.isVerse).toList();
        break;
      case ContentFilter.quotes:
        _displayedItems = _allFeedItems.where((item) => item.isQuote).toList();
        break;
    }

    if (resetPage) {
      _resetFeedToFirstPage();
    }
  }

  /// Safely resets the vertical feed [PageController] to index 0 without
  /// throwing range errors when the filtered item count shrinks.
  void _resetFeedToFirstPage() {
    if (_displayedItems.isEmpty) return;

    _isPageAnimating = false;
    _isScrollDebounced = false;
    _accumulatedScrollDelta = 0.0;
    _scrollResetTimer?.cancel();
    _scrollDebounceTimer?.cancel();

    if (_pageController.hasClients) {
      _pageController.jumpToPage(0);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageController.hasClients || _displayedItems.isEmpty) {
        return;
      }
      final currentPage = _pageController.page;
      if (currentPage == null ||
          currentPage.round() != 0 ||
          currentPage >= _displayedItems.length) {
        _pageController.jumpToPage(0);
      }
    });
  }

  /// Jumps or smoothly scrolls the feed to the first card matching the selected [stage].
  ///
  /// Preserves the active global theme mode (Dark Sanctuary Twilight vs Light Sacred Scripture)
  /// so selecting moods never causes harsh or jarring theme shifts.
  Future<void> _jumpToStage(MoodStage stage) async {
    setState(() {
      activeStage = stage;
    });

    // Record mood for today
    _journalStorage.recordMoodForToday(stage);

    final targetIndex = _displayedItems.indexWhere((item) => item.stage == stage);
    if (targetIndex != -1 && _pageController.hasClients) {
      await _pageController.animateToPage(
        targetIndex,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  /// Loads/jumps to a random card across the feed, automatically updating [activeStage].
  Future<void> loadRandomDailyVerse() async {
    if (_displayedItems.isEmpty) return;

    final randomIndex = (List<int>.generate(_displayedItems.length, (i) => i)..shuffle()).first;
    if (_pageController.hasClients) {
      await _pageController.animateToPage(
        randomIndex,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOutCubic,
      );
    }
  }

  /// Called on every vertical swipe in the [PageView.builder].
  void _onPageChanged(int index) {
    TtsService().stop();
    if (index >= 0 && index < _displayedItems.length) {
      final item = _displayedItems[index];
      _lastViewedItemIdByStage[item.stage] = item.id;
    }
    // Maintain single unified theme mode during swipe to avoid flashing and eye strain
  }

  /// Intercepts mouse wheel / trackpad scroll events and resolves them before
  /// Flutter's default Scrollable applies erratic fractional offsets.
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      if (event.scrollDelta.dy.abs() > 0 && event.scrollDelta.dy.abs() >= event.scrollDelta.dx.abs()) {
        GestureBinding.instance.pointerSignalResolver.register(event, (resolvedEvent) {
          if (resolvedEvent is PointerScrollEvent) {
            _handleDebouncedPointerScroll(resolvedEvent.scrollDelta.dy);
          }
        });
      }
    }
  }

  /// Debounces rapid scroll wheel notches and trackpad momentum, smoothly
  /// animating to the target card once threshold is reached without stutter.
  void _handleDebouncedPointerScroll(double dy) {
    if (!_pageController.hasClients || _displayedItems.isEmpty || dy == 0) return;

    // Reset accumulated delta if user pauses scrolling
    _scrollResetTimer?.cancel();
    _scrollResetTimer = Timer(const Duration(milliseconds: 200), () {
      _accumulatedScrollDelta = 0.0;
    });

    // If scrolling direction reverses, reset accumulator so new direction responds immediately
    if ((_accumulatedScrollDelta > 0 && dy < 0) || (_accumulatedScrollDelta < 0 && dy > 0)) {
      _accumulatedScrollDelta = 0.0;
    }

    // Ignore events while animation is active or during debounce cooldown
    if (_isPageAnimating || _isScrollDebounced) {
      return;
    }

    _accumulatedScrollDelta += dy;

    // A threshold of 20dp triggers immediately for discrete wheel clicks (typically 20-50dp),
    // while aggregating continuous trackpad swipes before firing a clean transition.
    const double threshold = 20.0;
    if (_accumulatedScrollDelta.abs() >= threshold) {
      final direction = _accumulatedScrollDelta > 0 ? 1 : -1;
      _accumulatedScrollDelta = 0.0;

      final currentPage = _pageController.page?.round() ?? _pageController.initialPage;
      final targetPage = (currentPage + direction).clamp(0, _displayedItems.length - 1);

      // If already at boundary in this direction, do not lock out scrolls in the valid direction
      if (targetPage == currentPage) {
        return;
      }

      _isScrollDebounced = true;
      _scrollDebounceTimer?.cancel();
      _scrollDebounceTimer = Timer(const Duration(milliseconds: 500), () {
        if (mounted) {
          _isScrollDebounced = false;
        }
      });
      _animateToRelativePage(direction);
    }
  }

  /// Smoothly animates the feed by [offset] pages (e.g. +1 for next, -1 for previous).
  Future<void> _animateToRelativePage(int offset) async {
    if (_isPageAnimating || !_pageController.hasClients || _displayedItems.isEmpty) return;

    final currentPage = _pageController.page?.round() ?? _pageController.initialPage;
    final targetPage = (currentPage + offset).clamp(0, _displayedItems.length - 1);

    if (targetPage == currentPage) return;

    _isPageAnimating = true;
    try {
      await _pageController.animateToPage(
        targetPage,
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
      );
    } catch (_) {
      // Ignored
    } finally {
      if (mounted) {
        _isPageAnimating = false;
      }
    }
  }

  void _showGentleNotice(String message, StagePalette palette) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.spa_outlined, size: 16.0, color: palette.accent),
            const SizedBox(width: 8.0),
            Expanded(
              child: Text(
                message,
                style: TextStyle(
                  fontSize: 13.0,
                  fontWeight: FontWeight.w400,
                  color: palette.primaryText,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: palette.cardSurface,
        elevation: 6.0,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20.0),
          side: BorderSide(
            color: palette.cardBorder.withValues(alpha: 0.6),
            width: 1.0,
          ),
        ),
        margin: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 16.0),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = _themeMode == 'dark';
    final basePalette = isDark ? StagePalette.bibleDark : StagePalette.bibleLight;
    final palette = basePalette.copyWith(accent: activeStage.palette.accent);

    final mediaQuery = MediaQuery.of(context);
    final textScale = mediaQuery.textScaler.scale(1.0);
    final screenHeight = mediaQuery.size.height;
    final screenWidth = mediaQuery.size.width;
    final isShortScreen = screenHeight < 680 || textScale > 1.25;
    final isVeryShortScreen = screenHeight < 500;
    final isWideScreen = screenWidth >= 1024;
    final contentMaxWidth = isWideScreen ? 1240.0 : (screenWidth >= 720 ? 760.0 : 600.0);
    // Float the "For You" pill only when the outer margin cleanly holds it outside the card bounds.
    final sideGutter = (screenWidth - contentMaxWidth) / 2;
    final useFloatingForYou = _currentNavIndex == 1 && sideGutter >= 132.0;

    final themeData = ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: palette.bgTop,
      cardColor: palette.cardSurface,
      canvasColor: palette.cardSurface,
      colorScheme: isDark
          ? ColorScheme.dark(
              primary: palette.accent,
              surface: palette.cardSurface,
              onSurface: palette.primaryText,
              outline: palette.cardBorder,
            )
          : ColorScheme.light(
              primary: palette.accent,
              surface: palette.cardSurface,
              onSurface: palette.primaryText,
              outline: palette.cardBorder,
            ),
      dividerColor: palette.cardBorder,
      iconTheme: IconThemeData(
        color: palette.secondaryText,
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: Colors.transparent,
        selectedItemColor: palette.accent,
        unselectedItemColor: palette.secondaryText.withValues(alpha: 0.75),
      ),
      fontFamily: 'serif',
      fontFamilyFallback: const [
        'Cormorant Garamond',
        'Noto Sans Devanagari',
        'Georgia',
      ],
    );

    return AnimatedTheme(
      data: themeData,
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeInOutCubic,
      child: Scaffold(
        backgroundColor: palette.bgBottom,
        body: AnimatedContainer(
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeInOutCubic,
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [palette.bgTop, palette.bgBottom],
            ),
          ),
          child: Stack(
            children: [
              // Top-right luminous candlelight halo (warm amber / golden radiance)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(isWideScreen ? 0.30 : 0.70, -0.65),
                        radius: isWideScreen ? 0.75 : 0.95,
                        colors: [
                          palette.accent.withValues(alpha: isDark ? 0.20 : 0.12),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              // Bottom-left deep celestial glow (twilight sapphire / sacred radiance)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment(isWideScreen ? -0.30 : -0.70, 0.65),
                        radius: isWideScreen ? 0.85 : 1.05,
                        colors: [
                          (isDark ? const Color(0xFF1B2433) : const Color(0xFFE8DFC8))
                              .withValues(alpha: isDark ? 0.45 : 0.30),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isShort = constraints.maxHeight < 600 || textScale > 1.25;
                    final isVeryShort = constraints.maxHeight < 460;
                    final isNarrow = constraints.maxWidth < 340 || textScale > 1.25;
                    final isWide = constraints.maxWidth >= 720;
                    final horizontalPadding = isNarrow ? 10.0 : (isWide ? 24.0 : 20.0);

                    return Focus(
                      focusNode: _focusNode,
                      autofocus: true,
                      onKeyEvent: (node, event) {
                        // Only handle keyboard for Reflect tab (feed)
                        if (_currentNavIndex != 1) return KeyEventResult.ignored;
                        // Ignore key events when a modal dialog or sheet is open on top
                        if (ModalRoute.of(context)?.isCurrent != true) return KeyEventResult.ignored;

                        if (event is KeyDownEvent || event is KeyRepeatEvent) {
                          if (event.logicalKey == LogicalKeyboardKey.arrowDown ||
                              event.logicalKey == LogicalKeyboardKey.pageDown) {
                            _animateToRelativePage(1);
                            return KeyEventResult.handled;
                          } else if (event.logicalKey == LogicalKeyboardKey.arrowUp ||
                              event.logicalKey == LogicalKeyboardKey.pageUp) {
                            _animateToRelativePage(-1);
                            return KeyEventResult.handled;
                          }
                        }
                        if (event is KeyDownEvent) {
                          if (event.logicalKey == LogicalKeyboardKey.keyS && _displayedItems.isNotEmpty) {
                            final currentIdx = _pageController.page?.round() ?? _pageController.initialPage;
                            if (currentIdx >= 0 && currentIdx < _displayedItems.length) {
                              final item = _displayedItems[currentIdx];
                              _toggleBookmark(item.id);
                              return KeyEventResult.handled;
                            }
                          } else if (event.logicalKey == LogicalKeyboardKey.keyR && _displayedItems.isNotEmpty) {
                            final currentIdx = _pageController.page?.round() ?? _pageController.initialPage;
                            if (currentIdx >= 0 && currentIdx < _displayedItems.length) {
                              final item = _displayedItems[currentIdx];
                              if (item.isVerse) {
                                _showBibleResearchModal(item, palette);
                                return KeyEventResult.handled;
                              }
                            }
                          } else if (event.logicalKey == LogicalKeyboardKey.space && _displayedItems.isNotEmpty) {
                            final currentIdx = _pageController.page?.round() ?? _pageController.initialPage;
                            if (currentIdx >= 0 && currentIdx < _displayedItems.length) {
                              final item = _displayedItems[currentIdx];
                              _showGentleNotice('Copied to share gentle comfort', palette);
                              AestheticShareModal.show(context, item: item, palette: palette);
                              return KeyEventResult.handled;
                            }
                          }
                        }
                        return KeyEventResult.ignored;
                      },
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Sticky header surface: fully opaque so scrolled card tags never peek behind it
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 600),
                            curve: Curves.easeInOutCubic,
                            decoration: BoxDecoration(
                              color: palette.bgTop,
                              border: _currentNavIndex == 1
                                  ? Border(
                                      bottom: BorderSide(
                                        color: palette.cardBorder.withValues(
                                          alpha: isDark ? 0.35 : 0.45,
                                        ),
                                        width: 0.75,
                                      ),
                                    )
                                  : null,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                // Top Bar with App Title, Filter Toggle (on Reflect tab), and Language Selector
                                Center(
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(maxWidth: contentMaxWidth),
                                    child: Padding(
                                      padding: EdgeInsets.fromLTRB(
                                        horizontalPadding,
                                        isVeryShort ? 4.0 : (isShort ? 6.0 : 12.0),
                                        horizontalPadding,
                                        0.0,
                                      ),
                                      child: _buildHeaderBar(
                                        palette,
                                        isShort: isShort,
                                        isVeryShort: isVeryShort,
                                        isNarrow: isNarrow,
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(height: isVeryShort ? 3.0 : (isShort ? 6.0 : 12.0)),

                                // "How is your heart today?" mood chips (centered sanctuary column)
                                Center(
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(maxWidth: contentMaxWidth),
                                    child: Padding(
                                      padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                                      child: _buildMoodSection(
                                        palette,
                                        isShort: isShort,
                                        isVeryShort: isVeryShort,
                                        isNarrow: isNarrow,
                                        textScale: textScale,
                                        showDockedForYou: _currentNavIndex == 1 && !useFloatingForYou,
                                      ),
                                    ),
                                  ),
                                ),
                                SizedBox(height: isVeryShort ? 3.0 : (isShort ? 6.0 : 10.0)),
                              ],
                            ),
                          ),

                          // Tab content area (clipped so parallax card transforms cannot bleed behind header)
                          Expanded(
                            child: ClipRect(
                              child: _buildTabContent(
                                palette,
                                isWideScreen: isWideScreen,
                                contentMaxWidth: contentMaxWidth,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: _buildBottomNav(
          palette,
          isShort: isShortScreen,
          isVeryShort: isVeryShortScreen,
          contentMaxWidth: contentMaxWidth,
        ),
        floatingActionButton: useFloatingForYou
            ? _buildForYouFloatingButton(palette)
            : null,
        floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      ),
    );
  }

  /// Builds the content for the currently selected tab.
  Widget _buildTabContent(
    StagePalette palette, {
    required bool isWideScreen,
    required double contentMaxWidth,
  }) {
    switch (_currentNavIndex) {
      case 0:
        return TodayScreen(
          palette: palette,
          verses: _allVerses,
          quotes: _allQuotes,
          langCode: _selectedLanguage,
          bookmarkedIds: _bookmarkedIds,
          isWideScreen: isWideScreen,
          onBookmarkToggle: (id) => _toggleBookmark(id),
        );
      case 2:
        return JournalScreen(
          palette: palette,
          allFeedItems: _allFeedItems,
          bookmarkedIds: _bookmarkedIds,
          journalStorage: _journalStorage,
          isWideScreen: isWideScreen,
          onBookmarkToggle: (id) => _toggleBookmark(id),
          onExploreFeed: () {
            setState(() {
              _currentNavIndex = 1;
            });
          },
        );
      case 3:
        return FeelingsScreen(
          palette: palette,
          journalStorage: _journalStorage,
          isWideScreen: isWideScreen,
        );
      default:
        // Reflect tab (index 1) — the vertical swipe feed
        return _buildFeedContent(
          palette,
          isWideScreen: isWideScreen,
          contentMaxWidth: contentMaxWidth,
        );
    }
  }

  /// The vertical Inshorts-style PageView feed (Reflect tab).
  Widget _buildFeedContent(
    StagePalette palette, {
    required bool isWideScreen,
    required double contentMaxWidth,
  }) {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          valueColor: AlwaysStoppedAnimation<Color>(palette.accent),
        ),
      );
    }

    if (_displayedItems.isEmpty) {
      return Center(
        child: Text(
          'No moments found in this section.',
          style: TextStyle(
            fontSize: 14.0,
            color: palette.secondaryText,
          ),
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context).copyWith(
              dragDevices: {
                PointerDeviceKind.touch,
                PointerDeviceKind.mouse,
                PointerDeviceKind.trackpad,
                PointerDeviceKind.stylus,
              },
            ),
            child: PageView.builder(
              scrollDirection: Axis.vertical,
              pageSnapping: true,
              physics: const BouncingScrollPhysics(),
              controller: _pageController,
              onPageChanged: _onPageChanged,
              itemCount: _displayedItems.length,
              itemBuilder: (context, index) {
                final item = _displayedItems[index];
                final isBookmarked = _bookmarkedIds.contains(item.id);

                return AnimatedBuilder(
                  animation: _pageController,
                  builder: (context, child) {
                    final metrics = ParallaxCardEffect.calculate(
                      pageController: _pageController,
                      index: index,
                    );
                    return Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.001)
                        ..multiply(Matrix4.diagonal3Values(
                            metrics.scale, metrics.scale, 1.0))
                        ..multiply(Matrix4.translationValues(
                            0.0, metrics.translationY, 0.0)),
                      child: Opacity(
                        opacity: metrics.opacity,
                        child: child,
                      ),
                    );
                  },
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: contentMaxWidth),
                      child: InshortsStageCard(
                        key: ValueKey('${_currentFilter.name}_${item.id}_$_selectedLanguage'),
                        item: item,
                        palette: palette,
                        isBookmarked: isBookmarked,
                        langCode: _selectedLanguage,
                        onBookmarkToggle: () => _toggleBookmark(item.id),
                        onShare: () {
                          _showGentleNotice(
                            'Copied to share gentle comfort',
                            palette,
                          );
                        },
                        onResearch: item.isVerse
                            ? () => _showBibleResearchModal(item, palette)
                            : null,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerSignal: _onPointerSignal,
          ),
        ),
        if (isWideScreen) ...[
          // Floating Previous Navigation Button (Left margin)
          Positioned(
            left: 24,
            top: 0,
            bottom: 0,
            child: Center(
              child: _buildDesktopNavChevron(
                icon: Icons.keyboard_arrow_up_rounded,
                tooltip: 'Previous moment [Up / PageUp]',
                onTap: () => _animateToRelativePage(-1),
                palette: palette,
              ),
            ),
          ),

          // Floating Next Navigation Button (Right margin)
          Positioned(
            right: 24,
            top: 0,
            bottom: 0,
            child: Center(
              child: _buildDesktopNavChevron(
                icon: Icons.keyboard_arrow_down_rounded,
                tooltip: 'Next moment [Down / PageDown]',
                onTap: () => _animateToRelativePage(1),
                palette: palette,
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// Floating circular frosted glass navigation chevron for desktop widescreen viewports.
  Widget _buildDesktopNavChevron({
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
    required StagePalette palette,
  }) {
    final isDark = _themeMode == 'dark';
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(28.0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28.0),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12.0, sigmaY: 12.0),
              child: Container(
                width: 48.0,
                height: 48.0,
                decoration: BoxDecoration(
                  color: palette.cardSurface.withValues(alpha: isDark ? 0.78 : 0.90),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: palette.cardBorder.withValues(alpha: 0.65),
                    width: 1.0,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.10),
                      blurRadius: 16.0,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(
                  icon,
                  size: 26.0,
                  color: palette.primaryText.withValues(alpha: 0.85),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openMysteryBox(StagePalette palette) {
    MysteryBoxModal.show(
      context,
      activeMood: activeStage,
      palette: palette,
      langCode: _selectedLanguage,
      mysteryBoxEngine: _mysteryBoxEngine,
      isItemBookmarked: (item) => _bookmarkedIds.contains(item.id),
      onBookmarkToggle: (item) => _toggleBookmark(item.id),
      onShare: null,
    );
  }

  /// Floating "For You" mystery box button placed in the outer side gutter on very wide viewports.
  Widget _buildForYouFloatingButton(StagePalette palette) {
    return Container(
      margin: const EdgeInsets.only(bottom: 78.0),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _openMysteryBox(palette),
          borderRadius: BorderRadius.circular(28.0),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14.0, vertical: 9.0),
            decoration: BoxDecoration(
              color: palette.accent,
              borderRadius: BorderRadius.circular(28.0),
              boxShadow: [
                BoxShadow(
                  color: palette.accent.withValues(alpha: 0.35),
                  blurRadius: 10.0,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.inventory_2_outlined,
                  size: 16.0,
                  color: Colors.white,
                ),
                SizedBox(width: 5.0),
                Text(
                  'For You',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.3,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Compact docked "For You" mystery box button shown in the mood header row so it never overlaps cards.
  Widget _buildForYouDockedButton(
    StagePalette palette, {
    bool isShort = false,
    bool isVeryShort = false,
    bool isNarrow = false,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openMysteryBox(palette),
        borderRadius: BorderRadius.circular(20.0),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 600),
          curve: Curves.easeInOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: isVeryShort ? 8.0 : (isNarrow ? 9.0 : 11.0),
            vertical: isVeryShort ? 3.5 : (isShort ? 4.5 : 5.5),
          ),
          decoration: BoxDecoration(
            color: palette.accent,
            borderRadius: BorderRadius.circular(20.0),
            boxShadow: [
              BoxShadow(
                color: palette.accent.withValues(alpha: 0.28),
                blurRadius: 6.0,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.inventory_2_outlined,
                size: isVeryShort ? 12.0 : 13.5,
                color: Colors.white,
              ),
              SizedBox(width: isNarrow ? 3.5 : 4.5),
              Text(
                'For You',
                style: TextStyle(
                  fontSize: isVeryShort ? 10.0 : (isShort ? 10.5 : 11.5),
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Top header bar featuring the "Grace & Growth" title, theme toggle, compact filter toggle, and language selector pill.
  Widget _buildHeaderBar(
    StagePalette palette, {
    bool isShort = false,
    bool isVeryShort = false,
    bool isNarrow = false,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final narrowMode = isNarrow || constraints.maxWidth < 430 || textScale > 1.15;

        if (narrowMode) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Row 1: App title with icon full width (prevents truncation to "Gr...")
              Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 600),
                    curve: Curves.easeInOutCubic,
                    width: isVeryShort ? 26.0 : (isShort ? 28.0 : 32.0),
                    height: isVeryShort ? 26.0 : (isShort ? 28.0 : 32.0),
                    decoration: BoxDecoration(
                      color: palette.cardSurface,
                      borderRadius: BorderRadius.circular(isVeryShort ? 8.0 : 10.0),
                      border: Border.all(
                        color: palette.cardBorder.withValues(alpha: 0.5),
                        width: 1.0,
                      ),
                    ),
                    child: Icon(
                      Icons.spa_rounded,
                      size: isVeryShort ? 14.0 : (isShort ? 16.0 : 18.0),
                      color: palette.accent,
                    ),
                  ),
                  const SizedBox(width: 8.0),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 600),
                          curve: Curves.easeInOutCubic,
                          style: TextStyle(
                            fontFamily: 'serif',
                            fontSize: isVeryShort ? 15.0 : (isShort ? 16.5 : 18.0),
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                            color: palette.primaryText,
                          ),
                          child: const Text(
                            'Grace & Growth',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontFamily: 'serif'),
                          ),
                        ),
                        AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 600),
                          curve: Curves.easeInOutCubic,
                          style: TextStyle(
                            fontSize: isVeryShort ? 9.5 : (isShort ? 10.0 : 10.5),
                            fontWeight: FontWeight.w400,
                            color: palette.secondaryText,
                          ),
                          child: const Text(
                            'Daily Sanctuary • Spreading the Gospel',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _buildCommunityButton(palette),
                  _buildAccountButton(palette),
                  _buildNotificationButton(palette),
                  _buildThemeToggle(palette),
                ],
              ),
              SizedBox(height: isVeryShort ? 4.0 : 6.0),
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _buildLanguageSelectorPill(palette, isCompact: true),
                ),
              ),
              if (_currentNavIndex == 1) ...[
                SizedBox(height: isVeryShort ? 3.0 : 5.0),
                Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _buildFilterToggle(palette),
                  ),
                ),
              ],
            ],
          );
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Row 1: App Title & Theme Toggle & Language Selector
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 600),
                        curve: Curves.easeInOutCubic,
                        width: isShort ? 28.0 : 34.0,
                        height: isShort ? 28.0 : 34.0,
                        decoration: BoxDecoration(
                          color: palette.cardSurface,
                          borderRadius: BorderRadius.circular(10.0),
                          border: Border.all(
                            color: palette.cardBorder.withValues(alpha: 0.5),
                            width: 1.0,
                          ),
                        ),
                        child: Icon(
                          Icons.spa_rounded,
                          size: isShort ? 16.0 : 19.0,
                          color: palette.accent,
                        ),
                      ),
                      const SizedBox(width: 9.0),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 600),
                              curve: Curves.easeInOutCubic,
                              style: TextStyle(
                                fontFamily: 'serif',
                                fontSize: isShort ? 17.0 : 19.0,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.2,
                                color: palette.primaryText,
                              ),
                              child: const Text(
                                'Grace & Growth',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontFamily: 'serif'),
                              ),
                            ),
                            AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 600),
                              curve: Curves.easeInOutCubic,
                              style: TextStyle(
                                fontSize: isShort ? 10.0 : 11.0,
                                fontWeight: FontWeight.w400,
                                color: palette.secondaryText,
                              ),
                              child: const Text(
                                'Daily Sanctuary • Spreading the Gospel',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(width: 4.0),
                _buildCommunityButton(palette),
                const SizedBox(width: 2.0),
                _buildAccountButton(palette),
                const SizedBox(width: 2.0),
                _buildNotificationButton(palette),
                const SizedBox(width: 2.0),
                _buildThemeToggle(palette),
                const SizedBox(width: 4.0),

                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: _buildLanguageSelectorPill(palette),
                  ),
                ),
              ],
            ),

            if (_currentNavIndex == 1) ...[
              SizedBox(height: isShort ? 6.0 : 10.0),

              // Row 2: Compact Filter Toggle ("All • Verses • Quotes") — shown only on Reflect feed
              Center(
                child: _buildFilterToggle(palette),
              ),
            ],
          ],
        );
      },
    );
  }

  /// Single Light/Dark mode toggle button with clear spiritual mode indications.
  Widget _buildThemeToggle(StagePalette palette) {
    final isDark = _themeMode == 'dark';
    final icon = isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded;
    final tooltip = isDark
        ? 'Switch to Light mode (Sacred Scripture)'
        : 'Switch to Dark mode (Sanctuary Twilight)';

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _toggleThemeMode,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 400),
              child: Icon(
                icon,
                key: ValueKey(icon),
                size: 18,
                color: palette.secondaryText,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Displays the interactive Bible Research & Gospel Spreading modal bottom sheet.
  void _showBibleResearchModal(InshortsFeedItem item, StagePalette palette) {
    BibleResearchModal.show(
      context,
      item: item,
      palette: palette,
      langCode: _selectedLanguage,
      onNotice: (msg) => _showGentleNotice(msg, palette),
    );
  }

  /// Daily reminder notification modal trigger.
  Widget _buildNotificationButton(StagePalette palette) {
    return Tooltip(
      message: 'Daily Reminder',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => NotificationTimePickerModal.show(context, palette),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              Icons.notifications_none_rounded,
              size: 18,
              color: palette.secondaryText,
            ),
          ),
        ),
      ),
    );
  }

  /// Cloud sync and account modal trigger.
  Widget _buildAccountButton(StagePalette palette) {
    return Tooltip(
      message: 'Cloud Sync & Account',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => AuthModal.show(context, palette),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              Icons.cloud_outlined,
              size: 18,
              color: palette.secondaryText,
            ),
          ),
        ),
      ),
    );
  }

  /// Quiet Solidarity (Community Reflections) modal trigger.
  Widget _buildCommunityButton(StagePalette palette) {
    return Tooltip(
      message: 'Quiet Solidarity (Community)',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => CommunityScreen.show(context, palette),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: Icon(
              Icons.diversity_3_outlined,
              size: 18,
              color: palette.secondaryText,
            ),
          ),
        ),
      ),
    );
  }

  static const Map<String, String> _languageEndonyms = {
    'eng': 'English',
    'lus': 'Mizo',
    'hin': 'हिंदी',
    'spa': 'Español',
  };

  Future<void> _selectLanguage(String code) async {
    if (_selectedLanguage == code) return;
    setState(() {
      _selectedLanguage = code;
    });
    _rebuildFeedItems();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('selected_language', code);
    } catch (_) {}
  }

  /// Compact Language Selector pill (English, Mizo, हिंदी, Español)
  Widget _buildLanguageSelectorPill(StagePalette palette, {bool isCompact = false}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        color: palette.cardSurface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(24.0),
        border: Border.all(
          color: palette.cardBorder.withValues(alpha: 0.6),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10.0,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 3.0 : 4.0,
        vertical: isCompact ? 2.5 : 3.0,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: _languages.map((code) {
          final isSelected = _selectedLanguage == code;
          final label = _languageEndonyms[code] ?? code;
          return GestureDetector(
            key: ValueKey('lang_$code'),
            onTap: () => _selectLanguage(code),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOutCubic,
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 6.0 : 7.0,
                vertical: isCompact ? 3.5 : 4.0,
              ),
              decoration: BoxDecoration(
                color: isSelected ? palette.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(16.0),
              ),
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                style: TextStyle(
                  fontSize: 11.0,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? Colors.white : palette.secondaryText,
                  letterSpacing: 0.3,
                ),
                child: Text(label),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  /// Compact Filter Toggle ("All • Verses • Quotes")
  Widget _buildFilterToggle(StagePalette palette) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        color: palette.cardSurface.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(20.0),
        border: Border.all(
          color: palette.cardBorder.withValues(alpha: 0.55),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8.0,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4.0, vertical: 2.5),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildFilterItem('All', ContentFilter.all, palette),
            _buildFilterDot(palette),
            _buildFilterItem('Verses', ContentFilter.verses, palette),
            _buildFilterDot(palette),
            _buildFilterItem('Quotes', ContentFilter.quotes, palette),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterDot(StagePalette palette) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2.5),
      child: AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 600),
        curve: Curves.easeInOutCubic,
        style: TextStyle(
          fontSize: 11.0,
          color: palette.secondaryText.withValues(alpha: 0.45),
        ),
        child: const Text('•'),
      ),
    );
  }

  Widget _buildFilterItem(String label, ContentFilter filter, StagePalette palette) {
    final isSelected = _currentFilter == filter;
    return Semantics(
      button: true,
      selected: isSelected,
      label: 'Filter feed: $label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: ValueKey('filter_${filter.name}'),
          borderRadius: BorderRadius.circular(16.0),
          onTap: () {
            if (_currentFilter != filter) {
              setState(() {
                _applyFilter(filter, resetPage: true);
              });
            }
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 30.0),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 11.0, vertical: 5.0),
              decoration: BoxDecoration(
                color: isSelected ? palette.accent : Colors.transparent,
                borderRadius: BorderRadius.circular(16.0),
              ),
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 300),
                curve: Curves.easeOutCubic,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? Colors.white : palette.secondaryText,
                  letterSpacing: 0.2,
                ),
                child: Text(label),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Horizontal "How is your heart today?" chip selector for the 4 [MoodStage] values.
  Widget _buildMoodSection(
    StagePalette palette, {
    bool isShort = false,
    bool isVeryShort = false,
    bool isNarrow = false,
    double textScale = 1.0,
    bool showDockedForYou = false,
  }) {
    final hideSubtitle = isShort || isNarrow || textScale > 1.2;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: AnimatedDefaultTextStyle(
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeInOutCubic,
                  style: TextStyle(
                    fontFamily: 'serif',
                    fontSize: isVeryShort ? 14.0 : (isShort ? 16.0 : 18.5),
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: palette.primaryText,
                  ),
                  child: const Text(
                    'How is your heart today?',
                    maxLines: 1,
                    style: TextStyle(fontFamily: 'serif'),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8.0),
            Flexible(
              fit: FlexFit.loose,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showDockedForYou) ...[
                      _buildForYouDockedButton(
                        palette,
                        isShort: isShort,
                        isVeryShort: isVeryShort,
                        isNarrow: isNarrow,
                      ),
                      SizedBox(width: isNarrow ? 4.0 : 6.0),
                    ],
                    // Gentle random daily pause trigger
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: loadRandomDailyVerse,
                        borderRadius: BorderRadius.circular(20.0),
                        child: Padding(
                          padding: EdgeInsets.all(isVeryShort ? 3.0 : 5.0),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.auto_awesome_outlined,
                                size: isVeryShort ? 12.0 : 14.0,
                                color: palette.accent,
                              ),
                              const SizedBox(width: 4.0),
                              AnimatedDefaultTextStyle(
                                duration: const Duration(milliseconds: 600),
                                curve: Curves.easeInOutCubic,
                                style: TextStyle(
                                  fontSize: isVeryShort ? 9.5 : 11.0,
                                  fontWeight: FontWeight.w500,
                                  color: palette.secondaryText,
                                ),
                                child: const Text('Random'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (!hideSubtitle) ...[
          const SizedBox(height: 2.0),
          AnimatedDefaultTextStyle(
            duration: const Duration(milliseconds: 600),
            curve: Curves.easeInOutCubic,
            style: TextStyle(
              fontSize: 12.0,
              fontWeight: FontWeight.w400,
              color: palette.secondaryText,
            ),
            child: const Text(
              'Choose where you find yourself—no need to put on a brave face.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
        SizedBox(height: isVeryShort ? 3.0 : (isShort ? 5.0 : 10.0)),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          child: Row(
            children: MoodStage.values.map((stage) {
              final isSelected = activeStage == stage;
              final stagePalette = stage.palette;

              return Padding(
                padding: const EdgeInsets.only(right: 6.0),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () {
                      _jumpToStage(stage);
                    },
                    borderRadius: BorderRadius.circular(24.0),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.easeInOutCubic,
                      padding: EdgeInsets.symmetric(
                        horizontal: isVeryShort ? 7.0 : (isShort ? 8.5 : 10.5),
                        vertical: isVeryShort ? 3.5 : (isShort ? 4.5 : 6.5),
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? palette.cardSurface
                            : palette.cardSurface.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(24.0),
                        border: Border.all(
                          color: isSelected
                              ? stagePalette.accent
                              : palette.cardBorder.withValues(alpha: 0.5),
                          width: isSelected ? 1.5 : 1.0,
                        ),
                        boxShadow: isSelected
                            ? [
                                BoxShadow(
                                  color: Colors.black.withValues(alpha: 0.05),
                                  blurRadius: 8.0,
                                  offset: const Offset(0, 2),
                                ),
                              ]
                            : null,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 600),
                            curve: Curves.easeInOutCubic,
                            width: isVeryShort ? 5.0 : 7.0,
                            height: isVeryShort ? 5.0 : 7.0,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: isSelected
                                  ? stagePalette.accent
                                  : palette.secondaryText.withValues(alpha: 0.45),
                            ),
                          ),
                          const SizedBox(width: 5.0),
                          AnimatedDefaultTextStyle(
                            duration: const Duration(milliseconds: 600),
                            curve: Curves.easeInOutCubic,
                            style: TextStyle(
                              fontSize: isVeryShort ? 10.0 : (isShort ? 11.0 : 12.0),
                              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                              color: isSelected
                                  ? palette.primaryText
                                  : palette.secondaryText,
                            ),
                            child: Text(stagePalette.stageLabel),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  /// Contemplative floating glass bottom navigation dock with static BackdropFilter blur.
  Widget _buildBottomNav(
    StagePalette palette, {
    bool isShort = false,
    bool isVeryShort = false,
    double contentMaxWidth = 580.0,
  }) {
    final isDark = _themeMode == 'dark';

    return SafeArea(
      top: false,
      child: Center(
        heightFactor: 1.0,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: contentMaxWidth),
          child: Container(
            margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(28.0),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 8.0, sigmaY: 8.0),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 600),
                  curve: Curves.easeInOutCubic,
                  decoration: BoxDecoration(
                    color: palette.cardSurface.withValues(alpha: isDark ? 0.88 : 0.92),
                    borderRadius: BorderRadius.circular(28.0),
                    border: Border.all(
                      color: palette.cardBorder.withValues(alpha: 0.55),
                      width: 1.0,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 16.0,
                        offset: const Offset(0, 4),
                      ),
                      BoxShadow(
                        color: palette.accent.withValues(alpha: 0.06),
                        blurRadius: 24.0,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: BottomNavigationBar(
                    currentIndex: _currentNavIndex,
                    onTap: (index) {
                      setState(() {
                        _currentNavIndex = index;
                      });
                      if (index == 1 && _pendingStageSync != null) {
                        final pending = _pendingStageSync!;
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted && _currentNavIndex == 1) {
                            _syncFeedToStage(pending, animate: false);
                          }
                        });
                      }
                    },
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    iconSize: isVeryShort ? 18.0 : (isShort ? 20.0 : 24.0),
                    type: BottomNavigationBarType.fixed,
                    selectedItemColor: palette.accent,
                    unselectedItemColor: palette.secondaryText.withValues(alpha: 0.75),
                    selectedFontSize: isVeryShort ? 9.0 : (isShort ? 10.0 : 11.0),
                    unselectedFontSize: isVeryShort ? 9.0 : (isShort ? 10.0 : 11.0),
                    selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w600),
                    unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w400),
                    items: const [
                      BottomNavigationBarItem(
                        icon: Icon(Icons.spa_outlined),
                        activeIcon: Icon(Icons.spa),
                        label: 'Today',
                      ),
                      BottomNavigationBarItem(
                        icon: Icon(Icons.menu_book_outlined),
                        activeIcon: Icon(Icons.menu_book),
                        label: 'Reflect',
                      ),
                      BottomNavigationBarItem(
                        icon: Icon(Icons.edit_note_outlined),
                        activeIcon: Icon(Icons.edit_note),
                        label: 'Journal',
                      ),
                      BottomNavigationBarItem(
                        icon: Icon(Icons.psychology_alt_outlined),
                        activeIcon: Icon(Icons.psychology_alt),
                        label: 'Feelings',
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
