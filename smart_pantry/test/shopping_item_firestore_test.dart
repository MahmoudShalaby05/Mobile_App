import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/shopping/shopping_item_firestore.dart';
import 'package:smart_pantry/models/shopping_item.dart';

void main() {
  Map<String, dynamic> validFirestoreData() {
    return {
      'name': 'Apple',
      'quantity': 3,
      'unit': 'pcs',
      'isPurchased': false,
    };
  }

  group('toFirestore', () {
    test('converts a pending shopping item into a map', () {
      final item = ShoppingItem('item123', 'Apple', 3.0, 'pcs');

      final result = ShoppingItemFirestore.toFirestore(item);

      expect(result, {
        'name': 'Apple',
        'quantity': 3.0,
        'unit': 'pcs',
        'isPurchased': false,
      });
    });

    test('preserves the purchased state', () {
      final item = ShoppingItem('item456', 'Milk', 1.5, 'L', isPurchased: true);

      final result = ShoppingItemFirestore.toFirestore(item);

      expect(result['isPurchased'], isTrue);
      expect(result['quantity'], 1.5);
    });

    test('does not include id or uid in the map', () {
      final item = ShoppingItem('item123', 'Apple', 3.0, 'pcs');

      final result = ShoppingItemFirestore.toFirestore(item);

      expect(result.containsKey('id'), isFalse);
      expect(result.containsKey('uid'), isFalse);
      expect(result.length, 4);
    });

    for (final quantity in [
      0.0,
      -3.0,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      test('rejects invalid quantity: $quantity', () {
        final item = ShoppingItem('item123', 'Apple', quantity, 'pcs');

        expect(
          () => ShoppingItemFirestore.toFirestore(item),
          throwsFormatException,
        );
      });
    }

    for (final name in ['', '   ']) {
      test('rejects blank name: "$name"', () {
        final item = ShoppingItem('item123', name, 3.0, 'pcs');

        expect(
          () => ShoppingItemFirestore.toFirestore(item),
          throwsFormatException,
        );
      });
    }

    for (final unit in ['', '   ']) {
      test('rejects blank unit: "$unit"', () {
        final item = ShoppingItem('item123', 'Apple', 3.0, unit);

        expect(
          () => ShoppingItemFirestore.toFirestore(item),
          throwsFormatException,
        );
      });
    }
    test('preserves the original name and unit', () {
      final item = ShoppingItem('item123', '  Green  APPLE  ', 3.0, 'PCS');

      final result = ShoppingItemFirestore.toFirestore(item);

      expect(result['name'], '  Green  APPLE  ');
      expect(result['unit'], 'PCS');
    });
  });

  group('fromFirestore', () {
    test('converts valid Firestore data into a ShoppingItem', () {
      final data = validFirestoreData();

      final item = ShoppingItemFirestore.fromFirestore('item123', data);

      expect(item.id, 'item123');
      expect(item.name, 'Apple');
      expect(item.quantity, 3.0);
      expect(item.unit, 'pcs');
      expect(item.isPurchased, isFalse);
    });
    test('converts an integer quantity into a double', () {
      final data = validFirestoreData();

      final item = ShoppingItemFirestore.fromFirestore('item123', data);

      expect(item.quantity, 3.0);
      expect(item.quantity, isA<double>());
    });
    test('preserves fractional quantities', () {
      final data = validFirestoreData();
      data['quantity'] = 2.5;

      final item = ShoppingItemFirestore.fromFirestore('item123', data);

      expect(item.quantity, 2.5);
    });
    test('preserves the purchased state', () {
      final data = validFirestoreData();
      data['isPurchased'] = true;

      final item = ShoppingItemFirestore.fromFirestore('item123', data);

      expect(item.isPurchased, isTrue);
    });
    test('preserves the original name and unit', () {
      final data = validFirestoreData();
      data['name'] = '  Green  APPLE  ';
      data['unit'] = 'PCS';

      final item = ShoppingItemFirestore.fromFirestore('item123', data);

      expect(item.name, '  Green  APPLE  ');
      expect(item.unit, 'PCS');
    });
    test('ignores unknown additional fields', () {
      final data = validFirestoreData();
      data['extraField'] = 'extra value';

      final item = ShoppingItemFirestore.fromFirestore('item123', data);

      expect(item.name, 'Apple');
      expect(item.quantity, 3.0);
      expect(item.unit, 'pcs');
      expect(item.isPurchased, isFalse);
    });
    test('uses the document ID instead of an embedded id field', () {
      final data = validFirestoreData();
      data['id'] = 'incorrectId';

      final item = ShoppingItemFirestore.fromFirestore('correctId', data);

      expect(item.id, 'correctId');
    });
    for (final documentId in ['', '   ']) {
      test('rejects blank document ID: "$documentId"', () {
        expect(
          () => ShoppingItemFirestore.fromFirestore(
            documentId,
            validFirestoreData(),
          ),
          throwsFormatException,
        );
      });
    }

    for (final field in ['name', 'quantity', 'unit', 'isPurchased']) {
      test('rejects missing field: $field', () {
        final data = validFirestoreData();
        data.remove(field);

        expect(
          () => ShoppingItemFirestore.fromFirestore('item123', data),
          throwsFormatException,
        );
      });
    }
    for (final field in ['name', 'quantity', 'unit', 'isPurchased']) {
      test('rejects null field: $field', () {
        final data = validFirestoreData();
        data[field] = null;

        expect(
          () => ShoppingItemFirestore.fromFirestore('item123', data),
          throwsFormatException,
        );
      });
    }
    for (final field in ['name', 'unit']) {
      for (final value in ['', '   ', 123, true]) {
        test('rejects invalid $field: "$value"', () {
          final data = validFirestoreData();
          data[field] = value;

          expect(
            () => ShoppingItemFirestore.fromFirestore('item123', data),
            throwsFormatException,
          );
        });
      }
    }
    for (final quantity in [
      '3',
      true,
      0,
      -3,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      test('rejects invalid quantity: $quantity', () {
        final data = validFirestoreData();
        data['quantity'] = quantity;

        expect(
          () => ShoppingItemFirestore.fromFirestore('item123', data),
          throwsFormatException,
        );
      });
    }
    for (final value in ['true', 'false', 1, 0]) {
      test('rejects invalid purchase state: $value', () {
        final data = validFirestoreData();
        data['isPurchased'] = value;

        expect(
          () => ShoppingItemFirestore.fromFirestore('item123', data),
          throwsFormatException,
        );
      });
    }
  });

  group('Round-trip conversion', () {
    for (final isPurchased in [false, true]) {
      test('preserves all properties (isPurchased: $isPurchased)', () {
        final originalItem = ShoppingItem(
          'item123',
          'Green Apple',
          2.5,
          'pieces',
          isPurchased: isPurchased,
        );

        final data = ShoppingItemFirestore.toFirestore(originalItem);

        final restoredItem = ShoppingItemFirestore.fromFirestore(
          originalItem.id,
          data,
        );

        expect(restoredItem.id, originalItem.id);
        expect(restoredItem.name, originalItem.name);
        expect(restoredItem.quantity, originalItem.quantity);
        expect(restoredItem.unit, originalItem.unit);
        expect(restoredItem.isPurchased, originalItem.isPurchased);
      });
    }
  });

  group('purchaseId', () {
    test('is written for a purchased item', () {
      final item = ShoppingItem(
        'milk',
        'Milk',
        1,
        'L',
        isPurchased: true,
        purchaseId: 'evt-1',
      );

      expect(ShoppingItemFirestore.toFirestore(item)['purchaseId'], 'evt-1');
    });

    test('is not written for an item without one', () {
      final item = ShoppingItem('milk', 'Milk', 1, 'L', isPurchased: true);

      expect(
        ShoppingItemFirestore.toFirestore(item).containsKey('purchaseId'),
        isFalse,
      );
    });

    test('is read for a purchased item', () {
      final item = ShoppingItemFirestore.fromFirestore('milk', {
        ...validFirestoreData(),
        'isPurchased': true,
        'purchaseId': 'evt-1',
      });

      expect(item.purchaseId, 'evt-1');
    });

    test('is ignored on an unpurchased item', () {
      final item = ShoppingItemFirestore.fromFirestore('milk', {
        ...validFirestoreData(),
        'purchaseId': 'evt-1',
      });

      expect(item.purchaseId, isNull);
    });

    for (final value in [null, '', '  ', 'a/b', 42]) {
      test('reads unusable value $value as absent', () {
        final item = ShoppingItemFirestore.fromFirestore('milk', {
          ...validFirestoreData(),
          'isPurchased': true,
          'purchaseId': value,
        });

        expect(item.isPurchased, isTrue);
        expect(item.purchaseId, isNull);
      });
    }

    test('is cleared when the item is unchecked', () {
      const item = ShoppingItem(
        'milk',
        'Milk',
        1,
        'L',
        isPurchased: true,
        purchaseId: 'evt-1',
      );

      expect(item.toggle().purchaseId, isNull);
      expect(item.copyWith(isPurchased: false).purchaseId, isNull);
      expect(item.copyWith(name: 'Oat milk').purchaseId, 'evt-1');
    });
  });
}
