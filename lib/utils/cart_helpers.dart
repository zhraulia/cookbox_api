/// Input tervalidasi untuk operasi item keranjang.
class CartItemInput {
  /// Membuat input cart yang sudah lolos validasi.
  const CartItemInput({required this.menuId, required this.quantity});

  /// ID menu dari API Platform.
  final int menuId;

  /// Jumlah item yang ditambahkan atau ditetapkan.
  final int quantity;
}

/// Input item keranjang yang sudah lolos validasi kontrak API.
class ValidatedCartItemInput {
  /// Membuat input item keranjang yang valid.
  const ValidatedCartItemInput({required this.menuId, required this.quantity});

  /// ID menu numerik.
  final int menuId;

  /// Jumlah item.
  final int quantity;
}

/// Hasil validasi body untuk menambah item keranjang.
class CartItemValidationResult {
  /// Membuat hasil validasi berhasil.
  const CartItemValidationResult.success(this.data) : errorMessage = null;

  /// Membuat hasil validasi gagal.
  const CartItemValidationResult.failure(this.errorMessage) : data = null;

  /// Data valid jika validasi berhasil.
  final ValidatedCartItemInput? data;

  /// Pesan kesalahan jika validasi gagal.
  final String? errorMessage;

  /// Menunjukkan apakah body valid.
  bool get isValid => data != null;
}

/// Input quantity keranjang yang sudah lolos validasi.
class ValidatedCartQuantityInput {
  /// Membuat input quantity yang valid.
  const ValidatedCartQuantityInput(this.quantity);

  /// Jumlah item.
  final int quantity;
}

/// Hasil validasi body untuk mengubah quantity item keranjang.
class CartQuantityValidationResult {
  /// Membuat hasil validasi berhasil.
  const CartQuantityValidationResult.success(this.data)
    : errorMessage = null;

  /// Membuat hasil validasi gagal.
  const CartQuantityValidationResult.failure(this.errorMessage) : data = null;

  /// Data valid jika validasi berhasil.
  final ValidatedCartQuantityInput? data;

  /// Pesan kesalahan jika validasi gagal.
  final String? errorMessage;

  /// Menunjukkan apakah body valid.
  bool get isValid => data != null;
}

/// Memvalidasi body `{menuId, quantity}` untuk menambah item keranjang.
CartItemValidationResult validateAddCartItemBody(Object? body) {
  if (body is! Map<String, dynamic>) {
    return const CartItemValidationResult.failure(
      'Body permintaan harus berupa objek JSON.',
    );
  }

  final rawMenuId = body['menuId'];
  if (rawMenuId is! String ||
      !RegExp(r'^[1-9]\d*$').hasMatch(rawMenuId)) {
    return const CartItemValidationResult.failure(
      'menuId harus berupa string angka positif.',
    );
  }

  final menuId = int.tryParse(rawMenuId);
  if (menuId == null) {
    return const CartItemValidationResult.failure(
      'menuId harus berupa string angka positif.',
    );
  }

  final quantityResult = _validateQuantity(body['quantity']);
  if (!quantityResult.isValid) {
    return CartItemValidationResult.failure(
      quantityResult.errorMessage ?? 'quantity tidak valid.',
    );
  }

  return CartItemValidationResult.success(
    ValidatedCartItemInput(
      menuId: menuId,
      quantity: quantityResult.data!.quantity,
    ),
  );
}

/// Memvalidasi body `{quantity}` untuk mengubah quantity item keranjang.
CartQuantityValidationResult validateUpdateCartItemBody(Object? body) {
  if (body is! Map<String, dynamic>) {
    return const CartQuantityValidationResult.failure(
      'Body permintaan harus berupa objek JSON.',
    );
  }

  return _validateQuantity(body['quantity']);
}

CartQuantityValidationResult _validateQuantity(Object? rawQuantity) {
  if (rawQuantity is! int || rawQuantity < 1 || rawQuantity > 4294967295) {
    return const CartQuantityValidationResult.failure(
      'quantity harus berupa bilangan bulat antara 1 sampai 4294967295.',
    );
  }

  return CartQuantityValidationResult.success(
    ValidatedCartQuantityInput(rawQuantity),
  );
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
