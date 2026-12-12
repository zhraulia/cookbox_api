import 'package:cookbox_api/utils/favorite_helpers.dart';
import 'package:test/test.dart';

void main() {
  group('findCategoryIdByName', () {
    final sampleCategories = [
      {'id': '1', 'name': 'Nusantara'},
      {'id': 2, 'name': 'Pasta & Western'},
      {'id': '3', 'name': 'Minuman'},
    ];

    test('mengembalikan id kategori saat nama cocok persis', () {
      expect(findCategoryIdByName(sampleCategories, 'Nusantara'), 1);
      expect(findCategoryIdByName(sampleCategories, 'Pasta & Western'), 2);
    });

    test('mengembalikan id kategori saat huruf berbeda (case-insensitive)', () {
      expect(findCategoryIdByName(sampleCategories, 'nusantara'), 1);
      expect(findCategoryIdByName(sampleCategories, '  MINUMAN '), 3);
    });

    test('mengembalikan null saat kategori tidak ditemukan', () {
      expect(findCategoryIdByName(sampleCategories, 'Dessert'), isNull);
    });

    test('mengembalikan null saat input kategori invalid', () {
      expect(findCategoryIdByName(sampleCategories, ''), isNull);
      expect(findCategoryIdByName(const <dynamic>[], 'Nusantara'), isNull);
      expect(findCategoryIdByName({'id': '1'}, 'Nusantara'), isNull);
    });
  });
}
