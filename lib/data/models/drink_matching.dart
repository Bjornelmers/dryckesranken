import 'drink_model.dart';

/// Utilities for normalizing drink/brand names and detecting duplicates.
class DrinkMatching {
  static final RegExp _multiSpace = RegExp(r'\s+');
  static final RegExp _punct = RegExp(r"['’`" '"!?,()\\[\\]:;]');
  static final RegExp _nonDecimalDot = RegExp(r'(?<!\d)\.(?!\d)');
  static final RegExp _brandSuffixes = RegExp(
    r'\b(ab|as|oy|gmbh|inc|ltd|co|company|bryggeri|bryggerier|brewing|brewery|microbrewery|distillery|destilleri|winery|vingård)\b',
    caseSensitive: false,
  );

  /// Normalizes a drink name for comparison (keeps variant tokens like 0.0 / zero).
  static String normalizeName(String input) {
    var s = input.trim().toLowerCase();
    s = s.replaceAll(',', '.');
    s = s.replaceAll('-', ' ');
    s = s.replaceAll(_punct, ' ');
    s = s.replaceAll(_nonDecimalDot, ' ');
    s = s.replaceAll(_multiSpace, ' ').trim();
    return s;
  }

  /// Normalizes a brand/brewery name by also stripping common company suffixes.
  static String normalizeBrand(String input) {
    var s = normalizeName(input);
    s = s.replaceAll(_brandSuffixes, ' ');
    s = s.replaceAll(_multiSpace, ' ').trim();
    return s;
  }

  /// Canonical pair key used for dismissing non-duplicate suggestions.
  static String pairKey(String idA, String idB) {
    return idA.compareTo(idB) <= 0 ? '$idA|$idB' : '$idB|$idA';
  }

  /// Returns true if two drinks are strong duplicate candidates.
  static bool areDuplicates(DrinkModel a, DrinkModel b) {
    if (a.id == b.id) return false;
    return isMatch(
      nameA: a.name,
      brandA: a.brand,
      nameB: b.name,
      brandB: b.brand,
    );
  }

  /// Checks whether an incoming (nameA, brandA) matches an existing (nameB, brandB).
  static bool isMatch({
    required String nameA,
    required String brandA,
    required String nameB,
    required String brandB,
  }) {
    final na = normalizeName(nameA);
    final nb = normalizeName(nameB);
    if (na.isEmpty || nb.isEmpty) return false;
    if (_hasAlcoholFreeMarker(na) != _hasAlcoholFreeMarker(nb)) return false;

    final ba = normalizeBrand(brandA);
    final bb = normalizeBrand(brandB);

    final sameName = na == nb;
    final sameOrCompatibleBrand =
        ba == bb || ba.isEmpty || bb.isEmpty || ba.contains(bb) || bb.contains(ba);

    if (sameName && sameOrCompatibleBrand) {
      return true;
    }

    // Handle cases where one includes the brand in the name, e.g.
    // "Mariestads Export" (brand: "Mariestads") vs "Export" (brand: "Mariestads")
    if (ba.isNotEmpty && ba == bb) {
      final naWithoutBrand = na.replaceFirst(ba, '').trim();
      final nbWithoutBrand = nb.replaceFirst(bb, '').trim();
      if (naWithoutBrand.isNotEmpty && naWithoutBrand == nbWithoutBrand) {
        return true;
      }
    }

    return false;
  }

  /// Scores how closely [candidate] matches an entered [name] and [brand].
  /// Returns 0 for no match, higher for stronger matches.
  static int matchScore({
    required String name,
    required String brand,
    required DrinkModel candidate,
  }) {
    final na = normalizeName(name);
    final nb = normalizeName(candidate.name);
    if (na.length < 2 || nb.length < 2) return 0;

    final ba = normalizeBrand(brand);
    final bb = normalizeBrand(candidate.brand);

    if (isMatch(nameA: name, brandA: brand, nameB: candidate.name, brandB: candidate.brand)) {
      return (na == nb && ba == bb) ? 100 : 85;
    }

    // Fuzzy match for live suggestions while typing/scanning
    if (na == nb) return 65;

    if (ba.isNotEmpty && ba == bb && na.length >= 4 && nb.length >= 4) {
      if (na.contains(nb) || nb.contains(na)) {
        // Avoid matching e.g. "Heineken" with "Heineken 0.0"
        final hasZeroA = _hasAlcoholFreeMarker(na);
        final hasZeroB = _hasAlcoholFreeMarker(nb);
        if (hasZeroA == hasZeroB) {
          return 50;
        }
      }
    }

    return 0;
  }

  static bool _hasAlcoholFreeMarker(String normalized) {
    return normalized.contains('0.0') ||
        normalized.contains('alkoholfri') ||
        normalized.contains('non alcoholic') ||
        normalized.contains('zero');
  }

  /// Finds matching drinks in [allDrinks], sorted best match first.
  static List<DrinkModel> findMatches({
    required String name,
    required String brand,
    required List<DrinkModel> allDrinks,
    String? excludeDrinkId,
  }) {
    final scored = <(DrinkModel, int)>[];
    for (final drink in allDrinks) {
      if (excludeDrinkId != null && drink.id == excludeDrinkId) continue;
      final score = matchScore(name: name, brand: brand, candidate: drink);
      if (score > 0) {
        scored.add((drink, score));
      }
    }
    scored.sort((a, b) {
      final byScore = b.$2.compareTo(a.$2);
      if (byScore != 0) return byScore;
      return b.$1.createdAt.compareTo(a.$1.createdAt);
    });
    return scored.map((e) => e.$1).toList();
  }

  /// Groups existing drinks into clusters of probable duplicates,
  /// ignoring any pairs explicitly dismissed by the user.
  static List<List<DrinkModel>> findDuplicateGroups(
    List<DrinkModel> drinks, {
    Set<String> dismissedPairs = const {},
  }) {
    final visited = <String>{};
    final groups = <List<DrinkModel>>[];

    for (var i = 0; i < drinks.length; i++) {
      final seed = drinks[i];
      if (visited.contains(seed.id)) continue;

      final group = <DrinkModel>[seed];
      for (var j = i + 1; j < drinks.length; j++) {
        final other = drinks[j];
        if (visited.contains(other.id)) continue;

        final isDismissed = dismissedPairs.contains(pairKey(seed.id, other.id));
        if (!isDismissed && areDuplicates(seed, other)) {
          group.add(other);
        }
      }

      if (group.length > 1) {
        for (final d in group) {
          visited.add(d.id);
        }
        group.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        groups.add(group);
      }
    }

    return groups;
  }
}
