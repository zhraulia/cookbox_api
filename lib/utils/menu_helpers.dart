import 'package:cookbox_api/db/database.dart';
import 'package:cookbox_api/utils/mappers.dart';
import 'package:mysql_client/mysql_client.dart';

/// Query dasar SELECT menu aktif beserta nama UMKM dan nama kategorinya.
const String baseMenuSelectSql = '''
SELECT
  m.id,
  m.umkm_id,
  m.title,
  m.subtitle,
  m.description,
  m.price,
  m.rating,
  m.image_url,
  m.cooking_duration,
  u.name AS merchant_name,
  c.name AS category
FROM menus m
INNER JOIN umkms u ON m.umkm_id = u.id
INNER JOIN categories c ON m.category_id = c.id
''';

/// Mengisi daftar `ingredients` dan `recipeSteps` untuk kumpulan baris menu
/// dalam 2 query tambahan (menghindari N+1 query).
Future<List<Map<String, dynamic>>> hydrateMenus(
  Database db,
  Iterable<ResultSetRow> rows,
) async {
  final rowList = rows.toList();
  if (rowList.isEmpty) return [];

  final menuIds = <String>[];
  final params = <String, dynamic>{};
  final placeholders = <String>[];

  for (var i = 0; i < rowList.length; i++) {
    final id = rowList[i].colByName('id') ?? '';
    menuIds.add(id);
    final key = 'id$i';
    placeholders.add(':$key');
    params[key] = int.tryParse(id) ?? 0;
  }

  final inClause = placeholders.join(', ');

  // Ambil semua bahan untuk menu-menu yang ditemukan, urut sesuai sort_order.
  final ingResult = await db.execute(
    'SELECT menu_id, name FROM menu_ingredients '
    'WHERE menu_id IN ($inClause) ORDER BY sort_order ASC, id ASC',
    params,
  );

  final ingredientsByMenu = <String, List<String>>{};
  for (final row in ingResult.rows) {
    final menuId = row.colByName('menu_id') ?? '';
    final name = row.colByName('name') ?? '';
    ingredientsByMenu.putIfAbsent(menuId, () => []).add(name);
  }

  // Ambil semua langkah resep, urut sesuai step_no.
  final stepResult = await db.execute(
    'SELECT menu_id, instruction FROM menu_recipe_steps '
    'WHERE menu_id IN ($inClause) ORDER BY step_no ASC, id ASC',
    params,
  );

  final stepsByMenu = <String, List<String>>{};
  for (final row in stepResult.rows) {
    final menuId = row.colByName('menu_id') ?? '';
    final instruction = row.colByName('instruction') ?? '';
    stepsByMenu.putIfAbsent(menuId, () => []).add(instruction);
  }

  return rowList.map((row) {
    final id = row.colByName('id') ?? '';
    return menuRowToJson(
      row,
      ingredients: ingredientsByMenu[id] ?? <String>[],
      recipeSteps: stepsByMenu[id] ?? <String>[],
    );
  }).toList();
}
