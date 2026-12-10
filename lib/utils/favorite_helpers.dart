/// Mencari ID kategori dari respons `GET /categories` berdasarkan nama
/// kategori secara case-insensitive. Mengembalikan `null` jika tidak cocok.
int? findCategoryIdByName(dynamic categoriesJson, String categoryName) {
  final target = categoryName.trim().toLowerCase();
  if (target.isEmpty || categoriesJson is! List) {
    return null;
  }

  for (final item in categoriesJson) {
    if (item is! Map) continue;
    final name = (item['name']?.toString() ?? '').trim().toLowerCase();
    if (name != target) continue;

    final rawId = item['id'];
    final parsedId =
        rawId is int ? rawId : int.tryParse(rawId?.toString() ?? '');
    if (parsedId != null && parsedId > 0) {
      return parsedId;
    }
  }

  return null;
}
