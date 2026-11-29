import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pantry/features/shopping/shopping_repository.dart';
import 'package:smart_pantry/models/shopping_item.dart';

void main() {
  group('Document ID validation', () {
    // Valid document IDs.
    for (final documentId in [
      'item123',
      'manual-123',
      'recipe-456',
      'abc_123',
      'تفاح',
      '🍎',
    ]) {
      test('accepts valid document ID: $documentId', () {
        expect(
          () => ShoppingRepository.validateDocumentId(documentId),
          returnsNormally,
        );
      });
    }

    // Invalid document IDs.
    for (final documentId in [
      '',
      '   ',
      'apple/milk',
      '.',
      '..',
      '__example__',
    ]) {
      test('rejects invalid document ID: "$documentId"', () {
        expect(
          () => ShoppingRepository.validateDocumentId(documentId),
          throwsFormatException,
        );
      });
    }

    // ASCII byte-length boundary tests.
    test('accepts a 1500-byte ASCII document ID', () {
      final documentId = 'a' * 1500;

      expect(
        () => ShoppingRepository.validateDocumentId(documentId),
        returnsNormally,
      );
    });

    test('rejects a 1501-byte ASCII document ID', () {
      final documentId = 'a' * 1501;

      expect(
        () => ShoppingRepository.validateDocumentId(documentId),
        throwsFormatException,
      );
    });

    // Unicode byte-length boundary tests.
    test('accepts a 1500-byte Unicode document ID', () {
      final documentId = '🍎' * 375;

      expect(
        () => ShoppingRepository.validateDocumentId(documentId),
        returnsNormally,
      );
    });

    test('rejects a 1504-byte Unicode document ID', () {
      final documentId = '🍎' * 376;

      expect(
        () => ShoppingRepository.validateDocumentId(documentId),
        throwsFormatException,
      );
    });
    test('accepts two underscores as a document ID', () {
      expect(
        () => ShoppingRepository.validateDocumentId('__'),
        returnsNormally,
      );
    });

    test('accepts three underscores as a document ID', () {
      expect(
        () => ShoppingRepository.validateDocumentId('___'),
        returnsNormally,
      );
    });

    test('rejects four underscores as a reserved document ID', () {
      expect(
        () => ShoppingRepository.validateDocumentId('____'),
        throwsFormatException,
      );
    });

    test('rejects a reserved ID containing a newline', () {
      expect(
        () => ShoppingRepository.validateDocumentId('__a\nb__'),
        throwsFormatException,
      );
    });

    test('rejects malformed Unicode in a document ID', () {
      final documentId = String.fromCharCode(0xD800);

      expect(
        () => ShoppingRepository.validateDocumentId(documentId),
        throwsFormatException,
      );
    });

    test('accepts a valid ID containing a leading BOM', () {
      expect(
        () => ShoppingRepository.validateDocumentId('\uFEFFapple'),
        returnsNormally,
      );
    });

    test('rejects an unpaired low surrogate', () {
      final invalidId = String.fromCharCode(0xDC00);

      expect(
        () => ShoppingRepository.validateDocumentId(invalidId),
        throwsFormatException,
      );
    });

    test('rejects a high surrogate followed by an ASCII character', () {
      final invalidId = String.fromCharCodes([0xD800, 0x0061]);

      expect(
        () => ShoppingRepository.validateDocumentId(invalidId),
        throwsFormatException,
      );
    });

    test('accepts a nonblank ID with surrounding whitespace', () {
      expect(
        () => ShoppingRepository.validateDocumentId('  apple  '),
        returnsNormally,
      );
    });

    test('accepts a mixed Unicode ID of exactly 1500 UTF-8 bytes', () {
      final documentId = '${'a' * 1496}🍎';

      expect(
        () => ShoppingRepository.validateDocumentId(documentId),
        returnsNormally,
      );
    });

    test('rejects a mixed Unicode ID of 1501 UTF-8 bytes', () {
      final documentId = '${'a' * 1497}🍎';

      expect(
        () => ShoppingRepository.validateDocumentId(documentId),
        throwsFormatException,
      );
    });
  });

  group('ShoppingListSnapshot', () {
    test('preserves cached data without pending writes', () {
      final snapshot = ShoppingListSnapshot(
        items: [],
        isFromCache: true,
        hasPendingWrites: false,
      );

      expect(snapshot.isFromCache, isTrue);
      expect(snapshot.hasPendingWrites, isFalse);
    });

    test('preserves pending writes without cached data', () {
      final snapshot = ShoppingListSnapshot(
        items: [],
        isFromCache: false,
        hasPendingWrites: true,
      );

      expect(snapshot.isFromCache, isFalse);
      expect(snapshot.hasPendingWrites, isTrue);
    });

    test('preserves shopping items', () {
      final item = ShoppingItem('item123', 'Apple', 3.0, 'pcs');

      final snapshot = ShoppingListSnapshot(
        items: [item],
        isFromCache: false,
        hasPendingWrites: false,
      );

      expect(snapshot.items, hasLength(1));
      expect(snapshot.items.first, same(item));
    });

    test('represents a server-confirmed empty list', () {
      final snapshot = ShoppingListSnapshot(
        items: [],
        isFromCache: false,
        hasPendingWrites: false,
      );

      expect(snapshot.items, isEmpty);
      expect(snapshot.isFromCache, isFalse);
      expect(snapshot.hasPendingWrites, isFalse);
    });

    test('preserves cached-data and pending-write metadata', () {
      final snapshot = ShoppingListSnapshot(
        items: [],
        isFromCache: true,
        hasPendingWrites: true,
      );

      expect(snapshot.isFromCache, isTrue);
      expect(snapshot.hasPendingWrites, isTrue);
    });

    test('prevents modification of the returned list', () {
      final snapshot = ShoppingListSnapshot(
        items: [ShoppingItem('item123', 'Apple', 3.0, 'pcs')],
        isFromCache: false,
        hasPendingWrites: false,
      );

      expect(() => snapshot.items.clear(), throwsUnsupportedError);
    });

    test('is unaffected by changes to the original list', () {
      final originalItems = [ShoppingItem('item123', 'Apple', 3.0, 'pcs')];

      final snapshot = ShoppingListSnapshot(
        items: originalItems,
        isFromCache: false,
        hasPendingWrites: false,
      );

      originalItems.clear();

      expect(originalItems, isEmpty);
      expect(snapshot.items, hasLength(1));
      expect(snapshot.items.first.name, 'Apple');
    });
  });

  group('ShoppingItemAlreadyExistsException', () {
    test('preserves the conflicting document ID', () {
      const exception = ShoppingItemAlreadyExistsException('item123');

      expect(exception.itemId, 'item123');
    });

    test('provides a descriptive error message', () {
      const exception = ShoppingItemAlreadyExistsException('item123');

      expect(
        exception.toString(),
        'A shopping item with ID "item123" already exists.',
      );
    });
  });
  group('ShoppingItemNotFoundException', () {
    test('preserves the missing document ID', () {
      const exception = ShoppingItemNotFoundException('item123');

      expect(exception.itemId, 'item123');
    });

    test('provides a descriptive error message', () {
      const exception = ShoppingItemNotFoundException('item123');

      expect(
        exception.toString(),
        'Shopping item with ID "item123" was not found.',
      );
    });
  });

  group('Duplicate shopping item detection', () {
    final apple = ShoppingItem('item123', 'Apple', 3.0, 'pcs');

    test('returns null for an empty shopping list', () {
      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [],
        name: 'Apple',
        unit: 'pcs',
      );

      expect(duplicate, isNull);
    });

    test('detects an exact duplicate', () {
      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [apple],
        name: 'Apple',
        unit: 'pcs',
      );

      expect(duplicate, same(apple));
    });

    test('ignores differences in name capitalization', () {
      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [apple],
        name: 'APPLE',
        unit: 'pcs',
      );

      expect(duplicate, same(apple));
    });

    test('ignores surrounding whitespace in names', () {
      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [apple],
        name: '  Apple  ',
        unit: 'pcs',
      );

      expect(duplicate, same(apple));
    });

    test('normalizes repeated internal whitespace', () {
      final greenApple = ShoppingItem('item456', 'Green Apple', 2.0, 'pcs');

      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [greenApple],
        name: '  Green   Apple  ',
        unit: 'pcs',
      );

      expect(duplicate, same(greenApple));
    });

    test('treats pcs and pieces as equivalent', () {
      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [apple],
        name: 'Apple',
        unit: 'pieces',
      );

      expect(duplicate, same(apple));
    });

    test('normalizes unit capitalization and whitespace', () {
      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [apple],
        name: 'Apple',
        unit: '  PCS  ',
      );

      expect(duplicate, same(apple));
    });

    test('allows matching names with different units', () {
      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [apple],
        name: 'Apple',
        unit: 'kg',
      );

      expect(duplicate, isNull);
    });

    test('allows different names with matching units', () {
      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [apple],
        name: 'Orange',
        unit: 'pcs',
      );

      expect(duplicate, isNull);
    });

    test('does not convert between kilograms and grams', () {
      final rice = ShoppingItem('item456', 'Rice', 1.0, 'kg');

      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [rice],
        name: 'Rice',
        unit: 'g',
      );

      expect(duplicate, isNull);
    });

    test('ignores purchased items', () {
      final purchasedApple = apple.copyWith(isPurchased: true);

      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [purchasedApple],
        name: 'Apple',
        unit: 'pcs',
      );

      expect(duplicate, isNull);
    });

    test('excludes the item being edited', () {
      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [apple],
        name: 'Apple',
        unit: 'pcs',
        excludeId: apple.id,
      );

      expect(duplicate, isNull);
    });

    test('detects another duplicate after excluding the edited item', () {
      final anotherApple = ShoppingItem('item456', 'Apple', 5.0, 'pieces');

      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [apple, anotherApple],
        name: 'Apple',
        unit: 'pcs',
        excludeId: apple.id,
      );

      expect(duplicate, same(anotherApple));
    });

    test('finds an unpurchased match after a purchased match', () {
      final purchasedApple = ShoppingItem(
        'item456',
        'Apple',
        2.0,
        'pcs',
        isPurchased: true,
      );

      final duplicate = ShoppingRepository.findDuplicateItem(
        items: [purchasedApple, apple],
        name: 'Apple',
        unit: 'pcs',
      );

      expect(duplicate, same(apple));
    });
  });

  group('DuplicateShoppingItemException', () {
    test('preserves the matching shopping item', () {
      final item = ShoppingItem('item123', 'Apple', 3.0, 'pcs');

      final exception = DuplicateShoppingItemException(item);

      expect(exception.duplicateItem, same(item));
    });

    test('provides a descriptive error message', () {
      final item = ShoppingItem('item123', 'Apple', 3.0, 'pcs');

      final exception = DuplicateShoppingItemException(item);

      expect(exception.toString(), 'Apple is already in the shopping list.');
    });
  });

  group('MalformedShoppingItemException', () {
    test('preserves the malformed document ID', () {
      final exception = MalformedShoppingItemException(
        'item003',
        const FormatException('Invalid quantity'),
      );

      expect(exception.itemId, 'item003');
    });

    test('preserves the original validation exception', () {
      const cause = FormatException('Invalid quantity');

      final exception = MalformedShoppingItemException('item003', cause);

      expect(exception.cause, same(cause));
    });

    test('includes the document ID and validation message', () {
      final exception = MalformedShoppingItemException(
        'item003',
        const FormatException('Shopping item quantity must be a number.'),
      );

      expect(
        exception.toString(),
        'Invalid shopping item document "item003": '
        'Shopping item quantity must be a number.',
      );
    });
  });

  group('Shopping item stale-edit detection', () {
    final originalItem = ShoppingItem('item123', 'Apple', 3.0, 'pcs');

    test('accepts identical editable fields', () {
      final currentItem = ShoppingItem('item123', 'Apple', 3.0, 'pcs');

      expect(
        ShoppingRepository.hasSameEditableFields(originalItem, currentItem),
        isTrue,
      );
    });

    test('detects a changed document ID', () {
      final currentItem = ShoppingItem('item456', 'Apple', 3.0, 'pcs');

      expect(
        ShoppingRepository.hasSameEditableFields(originalItem, currentItem),
        isFalse,
      );
    });

    test('detects a changed name', () {
      final currentItem = originalItem.copyWith(name: 'Green Apple');

      expect(
        ShoppingRepository.hasSameEditableFields(originalItem, currentItem),
        isFalse,
      );
    });

    test('detects a changed quantity', () {
      final currentItem = originalItem.copyWith(quantity: 8.0);

      expect(
        ShoppingRepository.hasSameEditableFields(originalItem, currentItem),
        isFalse,
      );
    });

    test('detects a changed unit', () {
      final currentItem = originalItem.copyWith(unit: 'kg');

      expect(
        ShoppingRepository.hasSameEditableFields(originalItem, currentItem),
        isFalse,
      );
    });

    test('ignores changes to purchase state', () {
      final currentItem = originalItem.copyWith(isPurchased: true);

      expect(
        ShoppingRepository.hasSameEditableFields(originalItem, currentItem),
        isTrue,
      );
    });

    test('detects changes in name capitalization', () {
      final currentItem = originalItem.copyWith(name: 'APPLE');

      expect(
        ShoppingRepository.hasSameEditableFields(originalItem, currentItem),
        isFalse,
      );
    });

    test('detects changes between equivalent display units', () {
      final currentItem = originalItem.copyWith(unit: 'pieces');

      expect(
        ShoppingRepository.hasSameEditableFields(originalItem, currentItem),
        isFalse,
      );
    });
  });

  group('StaleShoppingItemException', () {
    test('preserves the latest shopping item', () {
      final currentItem = ShoppingItem('item123', 'Apple', 8.0, 'pcs');

      final exception = StaleShoppingItemException(currentItem);

      expect(exception.currentItem, same(currentItem));
    });

    test('provides a readable stale-edit message', () {
      final currentItem = ShoppingItem('item123', 'Apple', 8.0, 'pcs');

      final exception = StaleShoppingItemException(currentItem);

      expect(
        exception.toString(),
        'Shopping item "Apple" has changed '
        'since editing began.',
      );
    });
  });
}
