import 'dart:convert';
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../models/drink_model.dart';
import 'web_utils.dart';

class StorageService {
  static const String _drinksBoxName = 'drinks_box';
  static const String _settingsBoxName = 'settings_box';
  static const String _cloudCacheBoxName = 'cloud_drinks_cache_box';
  static const String _apiKeyField = 'gemini_api_key';
  static const String _dismissedDuplicatePairsField = 'dismissed_duplicate_pairs';

  late Box _drinksBox;
  late Box _settingsBox;
  late Box _cloudCacheBox;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;

  // Initialize Hive and open boxes
  Future<void> init() async {
    await Hive.initFlutter();
    _drinksBox = await Hive.openBox(_drinksBoxName);
    _settingsBox = await Hive.openBox(_settingsBoxName);
    _cloudCacheBox = await Hive.openBox(_cloudCacheBoxName);
  }

  // --- Local Cloud Cache Methods (for instant startup) ---

  List<DrinkModel> getCachedCloudDrinks(String userId) {
    try {
      final raw = _cloudCacheBox.get(userId);
      if (raw is! List) return [];
      final drinks = <DrinkModel>[];
      for (final item in raw) {
        if (item is Map) {
          drinks.add(DrinkModel.fromMap(item));
        }
      }
      drinks.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return drinks;
    } catch (e) {
      print('Error loading cached cloud drinks from Hive: $e');
      return [];
    }
  }

  Future<void> cacheCloudDrinks(String userId, List<DrinkModel> drinks) async {
    try {
      final serialized = drinks.map((d) {
        final map = d.toMap();
        // Keep Hive cache lightweight: omit full image if thumbnail exists
        if (d.thumbnailBytes != null) {
          map['imageBytes'] = null;
        }
        return map;
      }).toList();
      await _cloudCacheBox.put(userId, serialized);
    } catch (e) {
      print('Error caching cloud drinks in Hive: $e');
    }
  }

  Future<void> clearCloudCache(String userId) async {
    try {
      await _cloudCacheBox.delete(userId);
    } catch (_) {}
  }

  // --- Local Hive Methods ---

  // Get all saved drinks locally
  List<DrinkModel> getDrinks() {
    try {
      final List<DrinkModel> drinks = [];
      for (var key in _drinksBox.keys) {
        final data = _drinksBox.get(key);
        if (data is Map) {
          drinks.add(DrinkModel.fromMap(data));
        }
      }
      drinks.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return drinks;
    } catch (e) {
      print('Error loading drinks from Hive: $e');
      return [];
    }
  }

  // Save or update a drink locally
  Future<void> saveDrink(DrinkModel drink) async {
    await _drinksBox.put(drink.id, drink.toMap());
  }

  // Delete a drink locally
  Future<void> deleteDrink(String id) async {
    await _drinksBox.delete(id);
  }

  // --- Cloud Firestore Methods ---

  // Get all saved drinks from Firestore for a specific user
  Future<List<DrinkModel>> getDrinksFromCloud(String userId) async {
    try {
      final querySnapshot = await _firestore
          .collection('users')
          .doc(userId)
          .collection('drinks')
          .orderBy('createdAt', descending: true)
          .get();

      return querySnapshot.docs
          .where((doc) => doc.data()['mergedIntoDrinkId'] == null)
          .map((doc) {
        return _fromFirestoreMap(doc.data());
      }).toList();
    } catch (e) {
      print('Error loading drinks from Firestore: $e');
      rethrow;
    }
  }

  // Get a single drink from Firestore (following merge redirects if any)
  Future<DrinkModel?> getDrinkFromCloud(
    String userId,
    String drinkId, {
    int depth = 0,
  }) async {
    try {
      final doc = await _firestore
          .collection('users')
          .doc(userId)
          .collection('drinks')
          .doc(drinkId)
          .get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        final mergedIntoId = data['mergedIntoDrinkId'] as String?;
        if (mergedIntoId != null && mergedIntoId.isNotEmpty && depth < 3) {
          return getDrinkFromCloud(userId, mergedIntoId, depth: depth + 1);
        }
        return _fromFirestoreMap(data);
      }
      return null;
    } catch (e) {
      print('Error loading single drink from Firestore: $e');
      return null;
    }
  }

  // Lazy-load full-resolution image from the separate drinkImages subcollection
  Future<Uint8List?> getDrinkFullImageFromCloud(String userId, String drinkId) async {
    try {
      final doc = await _firestore
          .collection('users')
          .doc(userId)
          .collection('drinkImages')
          .doc(drinkId)
          .get();
      if (doc.exists && doc.data() != null) {
        return _decodeBytes(doc.data()!['imageBytes']);
      }
      return null;
    } catch (e) {
      print('Error loading full drink image from Firestore: $e');
      return null;
    }
  }

  // Save or update a drink in Firestore with thumbnail split + full image in drinkImages
  Future<DrinkModel> saveDrinkToCloud(String userId, DrinkModel drink) async {
    try {
      final fullBytes = drink.fullImageBytes;
      Uint8List? thumbBytes = drink.thumbnailBytes;
      bool hasFull = drink.hasFullImage;

      if (fullBytes != null) {
        thumbBytes ??= await WebUtils.createThumbnail(
          fullBytes,
          maxDimension: 480,
          quality: 0.74,
        );
        hasFull = true;

        // 1. Save full-resolution image separately so list queries stay lightweight
        await _firestore
            .collection('users')
            .doc(userId)
            .collection('drinkImages')
            .doc(drink.id)
            .set({'imageBytes': base64Encode(fullBytes)});
      }

      final updatedDrink = drink.copyWith(
        imageBytes: fullBytes,
        thumbnailBytes: thumbBytes,
        hasFullImage: hasFull,
      );

      // 2. Save drink metadata + compact thumbnail in main drinks collection
      await _firestore
          .collection('users')
          .doc(userId)
          .collection('drinks')
          .doc(drink.id)
          .set(_toFirestoreMap(updatedDrink));

      return updatedDrink;
    } catch (e) {
      print('Error saving drink to Firestore: $e');
      rethrow;
    }
  }

  // Silently migrates legacy drinks (full Base64 inside drinks/{id}) to split thumbnail + drinkImages/{id}
  Future<void> migrateLegacyDrinkImagesInCloud(String userId, List<DrinkModel> drinks) async {
    final legacyDrinks = drinks.where((d) => d.imageBytes != null && d.thumbnailBytes == null).toList();
    if (legacyDrinks.isEmpty) return;

    for (final drink in legacyDrinks) {
      try {
        final fullBytes = drink.imageBytes!;
        final thumbBytes = await WebUtils.createThumbnail(
          fullBytes,
          maxDimension: 480,
          quality: 0.74,
        );

        // Save full image first so nothing can be lost
        await _firestore
            .collection('users')
            .doc(userId)
            .collection('drinkImages')
            .doc(drink.id)
            .set({'imageBytes': base64Encode(fullBytes)});

        // Replace full image on drinks/{id} with compact thumbnail + nameLower
        await _firestore
            .collection('users')
            .doc(userId)
            .collection('drinks')
            .doc(drink.id)
            .update({
          'thumbnailBytes': base64Encode(thumbBytes),
          'hasFullImage': true,
          'nameLower': drink.nameLower,
          'imageBytes': FieldValue.delete(),
        });
      } catch (e) {
        print('Error migrating legacy drink image ${drink.id}: $e');
      }
    }
  }

  // Delete a drink (and its separated full image) from Firestore
  Future<void> deleteDrinkFromCloud(String userId, String drinkId) async {
    try {
      await Future.wait([
        _firestore
            .collection('users')
            .doc(userId)
            .collection('drinks')
            .doc(drinkId)
            .delete(),
        _firestore
            .collection('users')
            .doc(userId)
            .collection('drinkImages')
            .doc(drinkId)
            .delete(),
      ]);
    } catch (e) {
      print('Error deleting drink from Firestore: $e');
      rethrow;
    }
  }

  /// Replaces a merged duplicate doc with a lightweight redirect stub so
  /// existing friend notifications pointing to [duplicateDrinkId] still open
  /// [targetDrinkId], while excluding the stub from list and friend queries.
  Future<void> markDrinkMergedInCloud(
    String userId,
    String duplicateDrinkId,
    String targetDrinkId,
  ) async {
    try {
      await Future.wait([
        _firestore
            .collection('users')
            .doc(userId)
            .collection('drinks')
            .doc(duplicateDrinkId)
            .set({
          'id': duplicateDrinkId,
          'mergedIntoDrinkId': targetDrinkId,
          'mergedAt': DateTime.now().toIso8601String(),
        }),
        _firestore
            .collection('users')
            .doc(userId)
            .collection('drinkImages')
            .doc(duplicateDrinkId)
            .delete(),
      ]);
    } catch (e) {
      print('Error marking drink as merged in Firestore: $e');
      rethrow;
    }
  }

  // Save API Key to Firestore
  Future<void> saveApiKeyToCloud(String userId, String apiKey) async {
    try {
      await _firestore
          .collection('users')
          .doc(userId)
          .set({'gemini_api_key': apiKey}, SetOptions(merge: true));
    } catch (e) {
      print('Error saving API Key to Firestore: $e');
      rethrow;
    }
  }

  // Get API Key from Firestore
  Future<String?> getApiKeyFromCloud(String userId) async {
    try {
      final doc = await _firestore.collection('users').doc(userId).get();
      if (doc.exists) {
        final data = doc.data();
        if (data != null && data.containsKey('gemini_api_key')) {
          return data['gemini_api_key'] as String?;
        }
      }
      return null;
    } catch (e) {
      print('Error getting API Key from Firestore: $e');
      return null;
    }
  }

  // Helper: Convert DrinkModel to a Firestore-compatible Map
  Map<String, dynamic> _toFirestoreMap(DrinkModel drink) {
    final map = drink.toMap();
    // Never embed full imageBytes in drinks/{id} when thumbnailBytes is present
    map.remove('imageBytes');
    if (drink.thumbnailBytes != null) {
      map['thumbnailBytes'] = base64Encode(drink.thumbnailBytes!);
    } else {
      map.remove('thumbnailBytes');
    }
    return map;
  }

  Uint8List? _decodeBytes(dynamic val) {
    if (val is String && val.isNotEmpty) {
      return base64Decode(val);
    } else if (val is List<int>) {
      return Uint8List.fromList(val);
    }
    return null;
  }

  // Helper: Convert Firestore Map to DrinkModel
  DrinkModel _fromFirestoreMap(Map<String, dynamic> map) {
    final newMap = Map<String, dynamic>.from(map);
    newMap['imageBytes'] = _decodeBytes(map['imageBytes']);
    newMap['thumbnailBytes'] = _decodeBytes(map['thumbnailBytes']);
    return DrinkModel.fromMap(newMap);
  }

  // --- Settings ---

  // Save the Gemini API Key
  Future<void> saveApiKey(String apiKey) async {
    await _settingsBox.put(_apiKeyField, apiKey);
  }

  // Get the Gemini API Key
  String? getApiKey() {
    final key = _settingsBox.get(_apiKeyField);
    if (key is String && key.trim().isNotEmpty) {
      return key.trim();
    }
    return null;
  }

  Set<String> getDismissedDuplicatePairs() {
    final raw = _settingsBox.get(_dismissedDuplicatePairsField);
    if (raw is List) {
      return raw.whereType<String>().toSet();
    }
    return {};
  }

  Future<void> saveDismissedDuplicatePairs(Set<String> pairs) async {
    await _settingsBox.put(_dismissedDuplicatePairsField, pairs.toList());
  }

  // Clear all data locally
  Future<void> clearAll() async {
    await _drinksBox.clear();
    await _settingsBox.clear();
  }
}
