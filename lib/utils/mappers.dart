import 'package:cookbox_api/utils/api_response.dart';
import 'package:mysql_client/mysql_client.dart';

int? _parseInt(String? value) => value == null ? null : int.tryParse(value);

double? _parseDouble(String? value) =>
    value == null ? null : double.tryParse(value);

/// Mengubah satu baris tabel `categories` menjadi JSON.
Map<String, dynamic> categoryRowToJson(ResultSetRow row) {
  return {
    'id': row.colByName('id') ?? '',
    'name': row.colByName('name') ?? '',
  };
}

/// Mengubah satu baris hasil query `umkms` (join `categories`) menjadi JSON.
Map<String, dynamic> umkmRowToJson(ResultSetRow row) {
  return {
    'id': row.colByName('id') ?? '',
    'name': row.colByName('name') ?? '',
    'description': row.colByName('description') ?? '',
    'category': row.colByName('category') ?? '',
    'rating': _parseDouble(row.colByName('rating')) ?? 0.0,
    'address': row.colByName('address'),
    'phoneNumber': row.colByName('phone_number'),
    'imageUrl': row.colByName('image_url'),
    'latitude': _parseDouble(row.colByName('latitude')),
    'longitude': _parseDouble(row.colByName('longitude')),
  };
}

/// Mengubah satu baris hasil query `menus` beserta bahan & langkah menjadi JSON.
Map<String, dynamic> menuRowToJson(
  ResultSetRow row, {
  required List<String> ingredients,
  required List<String> recipeSteps,
}) {
  return {
    'id': row.colByName('id') ?? '',
    'title': row.colByName('title') ?? '',
    'subtitle': row.colByName('subtitle') ?? '',
    'description': row.colByName('description') ?? '',
    'merchantName': row.colByName('merchant_name') ?? '',
    'umkmId': row.colByName('umkm_id') ?? '',
    'category': row.colByName('category') ?? '',
    'imageUrl': row.colByName('image_url'),
    'price': _parseInt(row.colByName('price')),
    'rating': _parseDouble(row.colByName('rating')) ?? 0.0,
    'cookingDuration': row.colByName('cooking_duration'),
    'ingredients': ingredients,
    'recipeSteps': recipeSteps,
  };
}

/// Mengubah satu baris tabel `umkm_updates` menjadi JSON.
Map<String, dynamic> umkmUpdateRowToJson(ResultSetRow row) {
  return {
    'id': row.colByName('id') ?? '',
    'umkmId': row.colByName('umkm_id') ?? '',
    'type': row.colByName('promo_type') ?? '',
    'title': row.colByName('title') ?? '',
    'body': row.colByName('body') ?? '',
    'discountPercent': _parseInt(row.colByName('discount_percent')),
    'createdAt': formatIso8601WithOffset(row.colByName('created_at')),
  };
}
