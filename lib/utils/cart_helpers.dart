/// Input tervalidasi untuk operasi item keranjang.
class CartItemInput {
  /// Membuat input cart yang sudah lolos validasi.
  const CartItemInput({required this.menuId, required this.quantity});

  /// ID menu dari API Platform.
  final int menuId;

  /// Jumlah item yang ditambahkan atau ditetapkan.
  final int quantity;
}

/// Membaca input cart dari body JSON.
/// Mengembalikan pesan error jika bentuk atau nilainya tidak valid.
CartItemInput? parseCartItemInput(
  Map<String, dynamic> body, {
  required String Function(String message) onError,
}) {
  final rawMenuId = body['menuId'];
  final rawQuantity = body['quantity'];

  final menuId = rawMenuId is int
      ? rawMenuId
      : int.tryParse(rawMenuId?.toString() ?? '');
  final quantity = rawQuantity is int
      ? rawQuantity
      : int.tryParse(rawQuantity?.toString() ?? '');

  if (menuId == null || menuId <= 0) {
    onError('menuId harus berupa ID menu positif.');
    return null;
  }
  if (quantity == null || quantity <= 0) {
    onError('quantity harus berupa bilangan bulat positif.');
    return null;
  }

  return CartItemInput(menuId: menuId, quantity: quantity);
}
