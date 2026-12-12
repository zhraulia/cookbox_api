/// Input item keranjang yang sudah lolos validasi.
class ValidatedCartItemInput {
  /// Membuat [ValidatedCartItemInput].
  const ValidatedCartItemInput({
    required this.menuId,
    required this.quantity,
  });

  /// ID menu numerik yang akan dikirim ke API Platform.
  final int menuId;

  /// Jumlah item yang akan ditambahkan.
  final int quantity;
}

/// Hasil validasi body untuk menambah item keranjang.
class CartItemValidationResult {
  /// Membuat hasil validasi berhasil.
  const CartItemValidationResult.success(this.data) : errorMessage = null;

  /// Membuat hasil validasi gagal.
  const CartItemValidationResult.failure(this.errorMessage) : data = null;

  /// Data valid jika berhasil, atau null jika gagal.
  final ValidatedCartItemInput? data;

  /// Pesan kesalahan jika body tidak valid.
  final String? errorMessage;

  /// Bernilai true jika body valid.
  bool get isValid => data != null;
}

/// Input quantity keranjang yang sudah lolos validasi.
class ValidatedCartQuantityInput {
  /// Membuat [ValidatedCartQuantityInput].
  const ValidatedCartQuantityInput(this.quantity);

  /// Jumlah item yang sudah divalidasi.
  final int quantity;
}

/// Hasil validasi body untuk mengubah quantity item keranjang.
class CartQuantityValidationResult {
  /// Membuat hasil validasi berhasil.
  const CartQuantityValidationResult.success(this.data)
    : errorMessage = null;

  /// Membuat hasil validasi gagal.
  const CartQuantityValidationResult.failure(this.errorMessage) : data = null;

  /// Data valid jika berhasil, atau null jika gagal.
  final ValidatedCartQuantityInput? data;

  /// Pesan kesalahan jika body tidak valid.
  final String? errorMessage;

  /// Bernilai true jika body valid.
  bool get isValid => data != null;
}

/// Memvalidasi body `{menuId, quantity}` untuk menambah item ke keranjang.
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
    return CartItemValidationResult.failure(quantityResult.errorMessage!);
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
  if (rawQuantity is! int ||
      rawQuantity < 1 ||
      rawQuantity > 4294967295) {
    return const CartQuantityValidationResult.failure(
      'quantity harus berupa bilangan bulat antara 1 sampai 4294967295.',
    );
  }

  return CartQuantityValidationResult.success(
    ValidatedCartQuantityInput(rawQuantity),
  );
}

/// Mengubah baris keranjang MySQL menjadi objek JSON kontrak API.
Map<String, dynamic> cartItemMapToJson(Map<String, String?> row) {
  return {
    'menuId': _requiredCartString(row, 'menu_id'),
    'umkmId': _requiredCartString(row, 'umkm_id'),
    'title': _requiredCartString(row, 'menu_title'),
    'subtitle': row['subtitle'],
    'merchantName': _requiredCartString(row, 'merchant_name'),
    'imageUrl': row['image_url'],
    'price': _requiredCartInt(row, 'unit_price'),
    'quantity': _requiredCartInt(row, 'quantity'),
  };
}

String _requiredCartString(Map<String, String?> row, String column) {
  final value = row[column];
  if (value == null) {
    throw FormatException('Kolom keranjang $column tidak tersedia.');
  }
  return value;
}

int _requiredCartInt(Map<String, String?> row, String column) {
  final value = int.tryParse(row[column] ?? '');
  if (value == null) {
    throw FormatException('Kolom keranjang $column bukan bilangan bulat.');
  }
  return value;
}
