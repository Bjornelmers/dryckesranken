import 'dart:typed_data';

/// Represents a single tasting/ranking occasion for a drink.
class TastingEntry {
  final String id;
  final double rating;
  final String comment;
  final DateTime createdAt;
  final String? location;
  final String? companion;
  final String? companionUid;

  const TastingEntry({
    required this.id,
    required this.rating,
    required this.comment,
    required this.createdAt,
    this.location,
    this.companion,
    this.companionUid,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'rating': rating,
      'comment': comment,
      'createdAt': createdAt.toIso8601String(),
      'location': location,
      'companion': companion,
      'companionUid': companionUid,
    };
  }

  factory TastingEntry.fromMap(Map<dynamic, dynamic> map) {
    return TastingEntry(
      id: map['id'] as String? ?? DateTime.now().microsecondsSinceEpoch.toString(),
      rating: (map['rating'] as num? ?? 5.0).toDouble(),
      comment: map['comment'] as String? ?? '',
      createdAt: map['createdAt'] != null
          ? DateTime.tryParse(map['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
      location: map['location'] as String?,
      companion: map['companion'] as String?,
      companionUid: map['companionUid'] as String?,
    );
  }

  TastingEntry copyWith({
    String? id,
    double? rating,
    String? comment,
    DateTime? createdAt,
    String? location,
    String? companion,
    String? companionUid,
  }) {
    return TastingEntry(
      id: id ?? this.id,
      rating: rating ?? this.rating,
      comment: comment ?? this.comment,
      createdAt: createdAt ?? this.createdAt,
      location: location ?? this.location,
      companion: companion ?? this.companion,
      companionUid: companionUid ?? this.companionUid,
    );
  }
}

class DrinkModel {
  final String id;
  final String name;
  final String brand;
  final String type;
  final double abv;
  final double rating;
  final String comment;
  final Uint8List? imageBytes;
  final Uint8List? thumbnailBytes;
  final bool hasFullImage;
  final String scannedDescription;
  final DateTime createdAt;
  final String? location;
  final String? companion;
  final String? companionUid;
  final String? country;
  final String? mainCategory;
  final List<TastingEntry> tastings;

  DrinkModel({
    required this.id,
    required this.name,
    required this.brand,
    required this.type,
    required this.abv,
    required this.rating,
    required this.comment,
    this.imageBytes,
    this.thumbnailBytes,
    this.hasFullImage = false,
    required this.scannedDescription,
    required this.createdAt,
    this.location,
    this.companion,
    this.companionUid,
    this.country,
    this.mainCategory,
    List<TastingEntry>? tastings,
  }) : tastings = _normalizeTastings(
          tastings,
          fallbackId: id,
          rating: rating,
          comment: comment,
          createdAt: createdAt,
          location: location,
          companion: companion,
          companionUid: companionUid,
        );

  static List<TastingEntry> _normalizeTastings(
    List<TastingEntry>? raw, {
    required String fallbackId,
    required double rating,
    required String comment,
    required DateTime createdAt,
    String? location,
    String? companion,
    String? companionUid,
  }) {
    final list = (raw != null && raw.isNotEmpty)
        ? List<TastingEntry>.from(raw)
        : [
            TastingEntry(
              id: fallbackId,
              rating: rating,
              comment: comment,
              createdAt: createdAt,
              location: location,
              companion: companion,
              companionUid: companionUid,
            ),
          ];
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return List.unmodifiable(list);
  }

  /// All tastings sorted newest first. Always contains at least 1 entry.
  List<TastingEntry> get effectiveTastings => tastings;

  /// Number of logged tasting occasions for this drink.
  int get tastingCount => tastings.length;

  /// Average rating across all logged tastings, rounded to 1 decimal.
  double get averageTastingRating {
    if (tastings.isEmpty) return rating;
    final total = tastings.fold<double>(0.0, (sum, t) => sum + t.rating);
    return double.parse((total / tastings.length).toStringAsFixed(1));
  }

  /// Best image bytes for list/grid cards (prefers lightweight thumbnail).
  Uint8List? get cardImageBytes => thumbnailBytes ?? imageBytes;

  /// Best image bytes available in memory for detail view (prefers full image).
  Uint8List? get fullImageBytes => imageBytes ?? thumbnailBytes;

  String get nameLower => name.trim().toLowerCase();

  /// Returns a copy with [tastings] synced so top-level fields reflect the latest tasting.
  DrinkModel withTastings(List<TastingEntry> newTastings) {
    final sorted = List<TastingEntry>.from(newTastings)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (sorted.isEmpty) {
      return copyWith(tastings: const []);
    }
    final latest = sorted.first;
    return copyWith(
      rating: latest.rating,
      comment: latest.comment,
      createdAt: latest.createdAt,
      location: latest.location,
      companion: latest.companion,
      companionUid: latest.companionUid,
      tastings: sorted,
    );
  }

  /// Appends a new tasting occasion and syncs top-level fields to the newest tasting.
  DrinkModel addTasting(TastingEntry entry) {
    return withTastings([entry, ...tastings]);
  }

  /// Replaces a specific tasting by [TastingEntry.id] and re-syncs top-level fields.
  DrinkModel updateTasting(TastingEntry updated) {
    final next = tastings.map((t) => t.id == updated.id ? updated : t).toList();
    if (!next.any((t) => t.id == updated.id)) {
      next.add(updated);
    }
    return withTastings(next);
  }

  /// Removes a tasting by id and re-syncs top-level fields.
  DrinkModel removeTasting(String tastingId) {
    final next = tastings.where((t) => t.id != tastingId).toList();
    if (next.isEmpty) return this;
    return withTastings(next);
  }

  // Convert DrinkModel to a Map for Hive/Firestore storage
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'nameLower': nameLower,
      'brand': brand,
      'type': type,
      'abv': abv,
      'rating': rating,
      'comment': comment,
      'imageBytes': imageBytes,
      'thumbnailBytes': thumbnailBytes,
      'hasFullImage': hasFullImage,
      'scannedDescription': scannedDescription,
      'createdAt': createdAt.toIso8601String(),
      'location': location,
      'companion': companion,
      'companionUid': companionUid,
      'country': country,
      'mainCategory': mainCategory ?? 'Övrigt',
      'tastings': tastings.map((t) => t.toMap()).toList(),
    };
  }

  // Create DrinkModel from a Map
  factory DrinkModel.fromMap(Map<dynamic, dynamic> map) {
    Uint8List? parseBytes(dynamic val) {
      if (val is Uint8List) return val;
      if (val is List<int>) return Uint8List.fromList(val);
      if (val is List) return Uint8List.fromList(val.cast<int>());
      return null;
    }

    final rawTastings = map['tastings'];
    List<TastingEntry>? parsedTastings;
    if (rawTastings is List && rawTastings.isNotEmpty) {
      parsedTastings = rawTastings
          .whereType<Map>()
          .map((e) => TastingEntry.fromMap(e))
          .toList();
      parsedTastings.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    }

    final latest = (parsedTastings != null && parsedTastings.isNotEmpty)
        ? parsedTastings.first
        : null;

    return DrinkModel(
      id: map['id'] as String,
      name: map['name'] as String? ?? '',
      brand: map['brand'] as String? ?? '',
      type: map['type'] as String? ?? '',
      abv: (map['abv'] as num? ?? 0.0).toDouble(),
      rating: latest?.rating ?? (map['rating'] as num? ?? 1.0).toDouble(),
      comment: latest?.comment ?? (map['comment'] as String? ?? ''),
      imageBytes: parseBytes(map['imageBytes']),
      thumbnailBytes: parseBytes(map['thumbnailBytes']),
      hasFullImage: map['hasFullImage'] as bool? ?? false,
      scannedDescription: map['scannedDescription'] as String? ?? '',
      createdAt: latest?.createdAt ??
          (map['createdAt'] != null
              ? DateTime.tryParse(map['createdAt'].toString()) ?? DateTime.now()
              : DateTime.now()),
      location: latest?.location ?? map['location'] as String?,
      companion: latest?.companion ?? map['companion'] as String?,
      companionUid: latest?.companionUid ?? map['companionUid'] as String?,
      country: map['country'] as String?,
      mainCategory: map['mainCategory'] as String? ?? 'Övrigt',
      tastings: parsedTastings,
    );
  }

  // Helper method to create a copy of the model with modified fields
  DrinkModel copyWith({
    String? id,
    String? name,
    String? brand,
    String? type,
    double? abv,
    double? rating,
    String? comment,
    Uint8List? imageBytes,
    Uint8List? thumbnailBytes,
    bool? hasFullImage,
    String? scannedDescription,
    DateTime? createdAt,
    String? location,
    String? companion,
    String? companionUid,
    String? country,
    String? mainCategory,
    List<TastingEntry>? tastings,
  }) {
    return DrinkModel(
      id: id ?? this.id,
      name: name ?? this.name,
      brand: brand ?? this.brand,
      type: type ?? this.type,
      abv: abv ?? this.abv,
      rating: rating ?? this.rating,
      comment: comment ?? this.comment,
      imageBytes: imageBytes ?? this.imageBytes,
      thumbnailBytes: thumbnailBytes ?? this.thumbnailBytes,
      hasFullImage: hasFullImage ?? this.hasFullImage,
      scannedDescription: scannedDescription ?? this.scannedDescription,
      createdAt: createdAt ?? this.createdAt,
      location: location ?? this.location,
      companion: companion ?? this.companion,
      companionUid: companionUid ?? this.companionUid,
      country: country ?? this.country,
      mainCategory: mainCategory ?? this.mainCategory,
      tastings: tastings ?? this.tastings,
    );
  }
}
