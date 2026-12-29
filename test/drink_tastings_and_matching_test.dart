import 'package:flutter_test/flutter_test.dart';
import 'package:ranking_app/data/models/drink_matching.dart';
import 'package:ranking_app/data/models/drink_model.dart';
import 'package:ranking_app/data/services/social_service.dart';

void main() {
  group('DrinkModel tastings', () {
    test('synthesizes single tasting for legacy map without tastings field', () {
      final legacyMap = {
        'id': 'd1',
        'name': 'Mariestads Export',
        'brand': 'Spendrups',
        'type': 'Lager',
        'abv': 5.3,
        'rating': 7.5,
        'comment': 'God sommaröl',
        'scannedDescription': 'Svensk ljus lager',
        'createdAt': '2025-07-01T18:00:00.000',
        'location': 'Stockholm',
      };

      final drink = DrinkModel.fromMap(legacyMap);
      expect(drink.tastingCount, 1);
      expect(drink.rating, 7.5);
      expect(drink.comment, 'God sommaröl');
      expect(drink.location, 'Stockholm');
      expect(drink.averageTastingRating, 7.5);
    });

    test('addTasting updates top-level rating and fields to latest tasting', () {
      final firstDate = DateTime(2025, 7, 1, 18, 0);
      final secondDate = DateTime(2025, 11, 15, 20, 0);

      final initial = DrinkModel(
        id: 'd1',
        name: 'Norrlands Guld',
        brand: 'Spendrups',
        type: 'Lager',
        abv: 5.3,
        rating: 8.0,
        comment: 'Första gången',
        scannedDescription: '',
        createdAt: firstDate,
        location: 'Uteservering',
      );

      final updated = initial.addTasting(
        TastingEntry(
          id: 't2',
          rating: 6.0,
          comment: 'Lite blaskig ikväll',
          createdAt: secondDate,
          location: 'Hemma',
        ),
      );

      expect(updated.tastingCount, 2);
      expect(updated.rating, 6.0);
      expect(updated.comment, 'Lite blaskig ikväll');
      expect(updated.createdAt, secondDate);
      expect(updated.location, 'Hemma');
      expect(updated.averageTastingRating, 7.0);
      expect(updated.effectiveTastings.first.id, 't2');
      expect(updated.effectiveTastings.last.id, 'd1');
    });

    test('adding an older tasting keeps newer tasting as latest', () {
      final newerDate = DateTime(2025, 10, 1);
      final olderDate = DateTime(2025, 5, 1);

      final drink = DrinkModel(
        id: 'd1',
        name: 'Guinness',
        brand: 'Diageo',
        type: 'Stout',
        abv: 4.2,
        rating: 8.5,
        comment: 'Senaste',
        scannedDescription: '',
        createdAt: newerDate,
      ).addTasting(
        TastingEntry(
          id: 't_old',
          rating: 7.0,
          comment: 'Äldre',
          createdAt: olderDate,
        ),
      );

      expect(drink.rating, 8.5);
      expect(drink.comment, 'Senaste');
      expect(drink.createdAt, newerDate);
      expect(drink.tastingCount, 2);
    });

    test('roundtrips tastings through toMap and fromMap', () {
      final drink = DrinkModel(
        id: 'd1',
        name: 'Punk IPA',
        brand: 'BrewDog',
        type: 'IPA',
        abv: 5.4,
        rating: 8.0,
        comment: 'Fräsch',
        scannedDescription: 'Humlig IPA',
        createdAt: DateTime(2025, 6, 1),
      ).addTasting(
        TastingEntry(
          id: 't2',
          rating: 9.0,
          comment: 'Ännu bättre på fat',
          createdAt: DateTime(2025, 8, 1),
          companion: 'Anna',
        ),
      );

      final restored = DrinkModel.fromMap(drink.toMap());
      expect(restored.tastingCount, 2);
      expect(restored.rating, 9.0);
      expect(restored.companion, 'Anna');
      expect(restored.effectiveTastings.last.rating, 8.0);
    });

    test('removeTasting recalculates latest tasting', () {
      final drink = DrinkModel(
        id: 'd1',
        name: 'Test',
        brand: 'Brand',
        type: 'IPA',
        abv: 5.0,
        rating: 7.0,
        comment: 'Old',
        scannedDescription: '',
        createdAt: DateTime(2025, 1, 1),
      ).addTasting(
        TastingEntry(
          id: 't2',
          rating: 9.5,
          comment: 'New',
          createdAt: DateTime(2025, 2, 1),
        ),
      );

      final afterDelete = drink.removeTasting('t2');
      expect(afterDelete.tastingCount, 1);
      expect(afterDelete.rating, 7.0);
      expect(afterDelete.comment, 'Old');
    });
  });

  group('DrinkMatching', () {
    DrinkModel makeDrink(String id, String name, String brand, DateTime date) {
      return DrinkModel(
        id: id,
        name: name,
        brand: brand,
        type: 'Lager',
        abv: 5.0,
        rating: 7.0,
        comment: '',
        scannedDescription: '',
        createdAt: date,
      );
    }

    test('matches exact and normalized brewery suffixes', () {
      final a = makeDrink('1', 'Mariestads Export', 'Spendrups', DateTime(2025, 1, 1));
      final b = makeDrink('2', 'Mariestads Export', 'Spendrups Bryggeri AB', DateTime(2025, 2, 1));

      expect(DrinkMatching.areDuplicates(a, b), isTrue);
      final groups = DrinkMatching.findDuplicateGroups([a, b]);
      expect(groups.length, 1);
      expect(groups.first.length, 2);
    });

    test('does not match alcohol-free variant with regular drink', () {
      final regular = makeDrink('1', 'Heineken', 'Heineken', DateTime(2025, 1, 1));
      final zero = makeDrink('2', 'Heineken 0.0', 'Heineken', DateTime(2025, 2, 1));

      expect(DrinkMatching.areDuplicates(regular, zero), isFalse);
      final matches = DrinkMatching.findMatches(
        name: 'Heineken 0.0',
        brand: 'Heineken',
        allDrinks: [regular],
      );
      expect(matches, isEmpty);
    });

    test('respects dismissed duplicate pairs', () {
      final a = makeDrink('1', 'Test Beer', 'Brewery', DateTime(2025, 1, 1));
      final b = makeDrink('2', 'Test Beer', 'Brewery', DateTime(2025, 2, 1));

      final dismissed = {DrinkMatching.pairKey('1', '2')};
      final groups = DrinkMatching.findDuplicateGroups([a, b], dismissedPairs: dismissed);
      expect(groups, isEmpty);
    });
  });

  group('Social friend rating comparison helpers', () {
    final drink = DrinkModel(
      id: 'd1',
      name: 'Norrlands Guld',
      brand: 'Spendrups',
      type: 'Lager',
      abv: 5.3,
      rating: 8.0,
      comment: 'God!',
      scannedDescription: '',
      createdAt: DateTime(2026, 1, 1),
    );

    test('personalizes notification when friend already rated the drink', () {
      final copy = SocialService.buildFriendRatingNotificationContent(
        raterName: 'Kalle',
        drink: drink,
        friendExistingRating: 6.5,
      );

      expect(copy.title, 'Kalle rankade också Norrlands Guld');
      expect(copy.message, 'Kalle gav Norrlands Guld 8.0/10 ⭐ (ditt betyg: 6.5)');
    });

    test('uses standard notification when friend has not rated the drink', () {
      final copy = SocialService.buildFriendRatingNotificationContent(
        raterName: 'Kalle',
        drink: drink,
      );

      expect(copy.title, 'Ny rankning från Kalle');
      expect(copy.message, 'Kalle gav Norrlands Guld betyget 8.0/10 ⭐');
    });

    test('formats SnackBar summary for 1, 2, and 3+ friends', () {
      expect(
        SocialService.buildFriendComparisonSnackText([
          {'friendName': 'Johan', 'rating': 8.5},
        ]),
        'Sparad! 🍻 Johan (8.5) har också rankat denna.',
      );

      expect(
        SocialService.buildFriendComparisonSnackText([
          {'friendName': 'Johan', 'rating': 8.5},
          {'friendName': 'Sara', 'rating': 6.0},
        ]),
        'Sparad! 🍻 Johan (8.5) och Sara (6.0) har också rankat denna.',
      );

      expect(
        SocialService.buildFriendComparisonSnackText([
          {'friendName': 'Johan', 'rating': 8.5},
          {'friendName': 'Sara', 'rating': 6.0},
          {'friendName': 'Erik', 'rating': 7.5},
        ]),
        'Sparad! 🍻 Johan (8.5) och 2 andra vänner har också rankat denna.',
      );
    });
  });
}
