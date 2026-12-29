import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../data/models/drink_model.dart';
import '../../../data/services/storage_service.dart';
import '../../../data/services/gemini_service.dart';

class AppViewModel extends ChangeNotifier {
  final StorageService _storageService;
  final GeminiService _geminiService;

  List<DrinkModel> _drinks = [];
  bool _isInitializing = true;
  bool _isDrinksLoading = false;
  bool _isLoading = false;
  String? _apiKey;
  String _searchQuery = '';
  String _selectedTypeFilter = 'Alla';
  String _selectedCountryFilter = 'Alla länder';
  DateTimeRange? _selectedDateRangeFilter;
  User? _currentUser;
  bool _useOfflineMode = false;
  bool _skippedApiKeySetup = false;

  StreamSubscription<User?>? _authSubscription;
  bool _hasHandledInitialAuth = false;
  String? _lastLoadedUserId;

  // Cached derived values to avoid recomputing on every widget build
  List<DrinkModel>? _cachedFilteredDrinks;
  double? _cachedAverageRating;
  String? _cachedFavoriteType;
  String? _cachedFavoriteCountry;
  List<String>? _cachedAvailableCountries;

  AppViewModel(
    this._storageService,
    this._geminiService,
  );

  // Getters
  bool get isInitializing => _isInitializing;
  bool get isDrinksLoading => _isDrinksLoading;
  bool get isLoading => _isLoading;
  String? get apiKey => _apiKey;
  bool get hasApiKey => _apiKey != null && _apiKey!.isNotEmpty;
  String get searchQuery => _searchQuery;
  String get selectedTypeFilter => _selectedTypeFilter;
  String get selectedCountryFilter => _selectedCountryFilter;
  DateTimeRange? get selectedDateRangeFilter => _selectedDateRangeFilter;
  User? get currentUser => _currentUser;
  bool get isLoggedIn => _currentUser != null;
  bool get hasLocalOfflineDrinks => _storageService.getDrinks().isNotEmpty;
  bool get useOfflineMode => _useOfflineMode;
  bool get skippedApiKeySetup => _skippedApiKeySetup;

  void _invalidateFilterCache() {
    _cachedFilteredDrinks = null;
    _cachedAverageRating = null;
    _cachedFavoriteType = null;
    _cachedFavoriteCountry = null;
  }

  void _invalidateDrinksCache() {
    _cachedAvailableCountries = null;
    _invalidateFilterCache();
  }

  void setOfflineMode(bool val) {
    _useOfflineMode = val;
    notifyListeners();
  }

  void skipApiKeySetup() {
    _skippedApiKeySetup = true;
    notifyListeners();
  }

  Future<void> init() async {
    _isInitializing = true;
    notifyListeners();

    await _storageService.init();
    _apiKey = _storageService.getApiKey();

    // Listen to Auth State changes reactively (single source of truth, avoids double loads)
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((User? user) async {
      if (_hasHandledInitialAuth && user?.uid == _lastLoadedUserId) {
        return;
      }
      _hasHandledInitialAuth = true;
      _lastLoadedUserId = user?.uid;
      _currentUser = user;

      if (user != null) {
        // Immediately show locally cached cloud drinks for this user while fetching fresh data
        _drinks = _storageService.getCachedCloudDrinks(user.uid);
        _invalidateDrinksCache();

        // Start fetching drinks in parallel while checking API key
        final drinksFuture = _loadDrinks();

        if (_apiKey == null || _apiKey!.isEmpty) {
          final cloudKey = await _storageService.getApiKeyFromCloud(user.uid);
          if (cloudKey != null && cloudKey.isNotEmpty) {
            await _storageService.saveApiKey(cloudKey);
            _apiKey = cloudKey;
          }
          _isInitializing = false;
          _isDrinksLoading = true;
          notifyListeners();
        } else {
          // Local key exists: unblock UI immediately and sync cloud key quietly
          _isInitializing = false;
          _isDrinksLoading = true;
          notifyListeners();
          _syncLocalApiKeyToCloudIfMissing(user.uid, _apiKey!);
        }

        await drinksFuture;
        _isDrinksLoading = false;
        notifyListeners();

        // Background migration of legacy full-size Base64 drinks
        _storageService.migrateLegacyDrinkImagesInCloud(user.uid, _drinks);
      } else {
        _isInitializing = false;
        _isDrinksLoading = true;
        notifyListeners();

        await _loadDrinks();
        _isDrinksLoading = false;
        notifyListeners();
      }
    });
  }

  Future<void> _syncLocalApiKeyToCloudIfMissing(String uid, String localKey) async {
    try {
      final cloudKey = await _storageService.getApiKeyFromCloud(uid);
      if (cloudKey == null || cloudKey.isEmpty) {
        await _storageService.saveApiKeyToCloud(uid, localKey);
      }
    } catch (e) {
      print('Error syncing local API key to cloud: $e');
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  // Load drinks either from Cloud (if logged in) or Local Hive (if logged out)
  Future<void> _loadDrinks() async {
    try {
      if (isLoggedIn) {
        _drinks = await _storageService.getDrinksFromCloud(_currentUser!.uid);
        await _storageService.cacheCloudDrinks(_currentUser!.uid, _drinks);
      } else {
        _drinks = _storageService.getDrinks();
      }
    } catch (e) {
      print('Error loading drinks in ViewModel: $e');
      if (!isLoggedIn || _drinks.isEmpty) {
        _drinks = [];
      }
    } finally {
      _invalidateDrinksCache();
    }
  }

  // Get list of drinks based on active search and filter (memoized)
  List<DrinkModel> get drinks {
    if (_cachedFilteredDrinks != null) {
      return _cachedFilteredDrinks!;
    }

    final query = _searchQuery.toLowerCase();
    final selectedType = _selectedTypeFilter.trim().toLowerCase();
    final selectedCountry = _selectedCountryFilter.trim().toLowerCase();
    final DateTime? rangeStart = _selectedDateRangeFilter != null
        ? DateTime(
            _selectedDateRangeFilter!.start.year,
            _selectedDateRangeFilter!.start.month,
            _selectedDateRangeFilter!.start.day,
          ).subtract(const Duration(seconds: 1))
        : null;
    final DateTime? rangeEnd = _selectedDateRangeFilter != null
        ? DateTime(
            _selectedDateRangeFilter!.end.year,
            _selectedDateRangeFilter!.end.month,
            _selectedDateRangeFilter!.end.day,
            23,
            59,
            59,
          ).add(const Duration(seconds: 1))
        : null;

    _cachedFilteredDrinks = _drinks.where((drink) {
      // 1. Apply Search Query
      final matchesSearch = query.isEmpty ||
          drink.name.toLowerCase().contains(query) ||
          drink.brand.toLowerCase().contains(query) ||
          drink.comment.toLowerCase().contains(query);

      // 2. Apply Type/Category Filter
      final matchesType = _selectedTypeFilter == 'Alla' ||
          (drink.mainCategory != null && drink.mainCategory!.trim().toLowerCase() == selectedType);

      // 3. Apply Date Range Filter
      bool matchesDate = true;
      if (rangeStart != null && rangeEnd != null) {
        matchesDate = drink.createdAt.isAfter(rangeStart) && drink.createdAt.isBefore(rangeEnd);
      }

      // 4. Apply Country Filter
      final matchesCountry = _selectedCountryFilter == 'Alla länder' ||
          (drink.country != null && drink.country!.trim().toLowerCase() == selectedCountry);

      return matchesSearch && matchesType && matchesDate && matchesCountry;
    }).toList();

    return _cachedFilteredDrinks!;
  }

  // Raw original drinks list
  List<DrinkModel> get allDrinks => _drinks;

  // Statistics calculation based on filtered list (memoized)
  int get totalDrinks => drinks.length;

  double get averageRating {
    if (_cachedAverageRating != null) return _cachedAverageRating!;
    final filtered = drinks;
    if (filtered.isEmpty) return _cachedAverageRating = 0.0;
    final total = filtered.fold<double>(0.0, (sum, drink) => sum + drink.rating);
    return _cachedAverageRating = double.parse((total / filtered.length).toStringAsFixed(1));
  }

  String get favoriteType {
    if (_cachedFavoriteType != null) return _cachedFavoriteType!;
    final filtered = drinks;
    if (filtered.isEmpty) return _cachedFavoriteType = 'Ingen';
    
    // Group drinks by tag and calculate average rating for each tag
    final Map<String, List<double>> tagRatings = {};
    for (var drink in filtered) {
      final tags = drink.type.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty);
      for (var tag in tags) {
        tagRatings.putIfAbsent(tag, () => []).add(drink.rating);
      }
    }

    String bestType = 'Ingen';
    double bestAverage = 0.0;

    tagRatings.forEach((type, ratings) {
      final avg = ratings.reduce((a, b) => a + b) / ratings.length;
      if (avg > bestAverage || (avg == bestAverage && ratings.length > (tagRatings[bestType]?.length ?? 0))) {
        bestAverage = avg;
        bestType = type;
      }
    });

    return _cachedFavoriteType = bestType;
  }

  String get favoriteCountry {
    if (_cachedFavoriteCountry != null) return _cachedFavoriteCountry!;
    final filtered = drinks;
    if (filtered.isEmpty) return _cachedFavoriteCountry = 'Ingen';

    final Map<String, List<double>> countryRatings = {};
    for (var drink in filtered) {
      if (drink.country != null && drink.country!.trim().isNotEmpty) {
        final country = drink.country!.trim();
        countryRatings.putIfAbsent(country, () => []).add(drink.rating);
      }
    }

    if (countryRatings.isEmpty) return _cachedFavoriteCountry = 'Ingen';

    String bestCountry = 'Ingen';
    double bestAverage = 0.0;

    countryRatings.forEach((country, ratings) {
      final avg = ratings.reduce((a, b) => a + b) / ratings.length;
      if (avg > bestAverage || (avg == bestAverage && ratings.length > (countryRatings[bestCountry]?.length ?? 0))) {
        bestAverage = avg;
        bestCountry = country;
      }
    });

    return _cachedFavoriteCountry = bestCountry;
  }

  List<String> get availableCategories {
    return ['Alla', 'Öl', 'Vin', 'Sprit', 'Cider', 'Likör', 'Alkoholfritt', 'Övrigt'];
  }

  List<String> get availableCountries {
    if (_cachedAvailableCountries != null) return _cachedAvailableCountries!;
    final countries = <String>{};
    for (var drink in _drinks) {
      if (drink.country != null && drink.country!.isNotEmpty) {
        countries.add(drink.country!.trim());
      }
    }
    final sortedCountries = countries.toList()..sort();
    return _cachedAvailableCountries = ['Alla länder', ...sortedCountries];
  }

  // Actions
  void setSearchQuery(String query) {
    if (_searchQuery == query) return;
    _searchQuery = query;
    _invalidateFilterCache();
    notifyListeners();
  }

  void setSelectedTypeFilter(String filter) {
    if (_selectedTypeFilter == filter) return;
    _selectedTypeFilter = filter;
    _invalidateFilterCache();
    notifyListeners();
  }

  void setSelectedDateRangeFilter(DateTimeRange? range) {
    if (_selectedDateRangeFilter == range) return;
    _selectedDateRangeFilter = range;
    _invalidateFilterCache();
    notifyListeners();
  }

  void setSelectedCountryFilter(String filter) {
    if (_selectedCountryFilter == filter) return;
    _selectedCountryFilter = filter;
    _invalidateFilterCache();
    notifyListeners();
  }

  // Google Sign-In Action
  Future<void> signInWithGoogle() async {
    _isLoading = true;
    notifyListeners();
    try {
      final googleProvider = GoogleAuthProvider();
      // Triggers native web popup login
      await FirebaseAuth.instance.signInWithPopup(googleProvider);
    } catch (e) {
      print('Google sign in error: $e');
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Sign Out Action
  Future<void> signOut() async {
    _isLoading = true;
    notifyListeners();
    try {
      _useOfflineMode = false;
      _skippedApiKeySetup = false;
      await FirebaseAuth.instance.signOut();
    } catch (e) {
      print('Sign out error: $e');
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Migrate offline local drinks to Cloud Firestore
  Future<int> migrateLocalDrinksToCloud() async {
    if (!isLoggedIn) return 0;
    _isLoading = true;
    notifyListeners();

    try {
      // 1. Load local Hive drinks
      final localDrinks = _storageService.getDrinks();
      int migratedCount = 0;

      // 2. Upload to Firestore
      for (var drink in localDrinks) {
        await _storageService.saveDrinkToCloud(_currentUser!.uid, drink);
        migratedCount++;
      }

      // 3. Clear local Hive box so they aren't migrated again
      await _storageService.clearAll();

      // 4. Reload from cloud
      await _loadDrinks();
      return migratedCount;
    } catch (e) {
      print('Migration error: $e');
      rethrow;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Save the Gemini API Key
  Future<void> saveApiKey(String apiKey) async {
    _isLoading = true;
    notifyListeners();

    await _storageService.saveApiKey(apiKey);
    _apiKey = _storageService.getApiKey();

    if (isLoggedIn) {
      await _storageService.saveApiKeyToCloud(_currentUser!.uid, apiKey);
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> deleteApiKey() async {
    _isLoading = true;
    notifyListeners();

    await _storageService.saveApiKey('');
    _apiKey = null;

    if (isLoggedIn) {
      await _storageService.saveApiKeyToCloud(_currentUser!.uid, '');
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> addDrink(DrinkModel drink) async {
    DrinkModel savedDrink = drink;
    if (isLoggedIn) {
      savedDrink = await _storageService.saveDrinkToCloud(_currentUser!.uid, drink);
    } else {
      await _storageService.saveDrink(drink);
    }

    final existingIndex = _drinks.indexWhere((d) => d.id == savedDrink.id);
    if (existingIndex != -1) {
      _drinks[existingIndex] = savedDrink;
    } else {
      _drinks.insert(0, savedDrink);
    }
    _drinks.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _invalidateDrinksCache();
    if (isLoggedIn) {
      await _storageService.cacheCloudDrinks(_currentUser!.uid, _drinks);
    }
    notifyListeners();
  }

  Future<void> deleteDrink(String id) async {
    if (isLoggedIn) {
      await _storageService.deleteDrinkFromCloud(_currentUser!.uid, id);
    } else {
      await _storageService.deleteDrink(id);
    }

    _drinks.removeWhere((d) => d.id == id);
    _invalidateDrinksCache();
    if (isLoggedIn) {
      await _storageService.cacheCloudDrinks(_currentUser!.uid, _drinks);
    }
    notifyListeners();
  }

  Future<void> clearDatabase() async {
    _isLoading = true;
    notifyListeners();

    if (isLoggedIn) {
      // Clear Firestore drinks
      for (var drink in _drinks) {
        await _storageService.deleteDrinkFromCloud(_currentUser!.uid, drink.id);
      }
      await _storageService.clearCloudCache(_currentUser!.uid);
    } else {
      // Clear local Hive
      await _storageService.clearAll();
      _apiKey = null;
    }
    
    _drinks = [];
    _invalidateDrinksCache();

    _isLoading = false;
    notifyListeners();
  }

  // Wrapper for AI Scanning
  Future<Map<String, dynamic>> scanDrink(
    Uint8List imageBytes, {
    void Function(String)? onStatusUpdate,
  }) async {
    return await _geminiService.scanDrinkLabel(
      imageBytes: imageBytes,
      apiKey: _apiKey,
      onStatusUpdate: onStatusUpdate,
    );
  }

  // Export all drinks as a JSON string
  String exportBackupJson() {
    final list = _drinks.map((drink) {
      final map = drink.toMap();
      final bytes = drink.fullImageBytes;
      if (bytes != null) {
        map['imageBytes'] = base64Encode(bytes);
      }
      map.remove('thumbnailBytes');
      return map;
    }).toList();

    return jsonEncode(list);
  }

  // Import drinks from a JSON string
  Future<int> importBackupJson(String jsonString) async {
    _isLoading = true;
    notifyListeners();

    try {
      final decoded = jsonDecode(jsonString);
      if (decoded is! List) {
        throw Exception('Backup-filen har felaktigt format.');
      }

      int importCount = 0;
      for (var item in decoded) {
        if (item is Map) {
          final String? base64Img = item['imageBytes'] as String?;
          Uint8List? imageBytes;
          if (base64Img != null && base64Img.isNotEmpty) {
            imageBytes = base64Decode(base64Img);
          }

          final mutableItem = Map<String, dynamic>.from(item);
          mutableItem['imageBytes'] = imageBytes;

          final drink = DrinkModel.fromMap(mutableItem);
          
          if (isLoggedIn) {
            await _storageService.saveDrinkToCloud(_currentUser!.uid, drink);
          } else {
            await _storageService.saveDrink(drink);
          }
          importCount++;
        }
      }

      await _loadDrinks();
      return importCount;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }
}
