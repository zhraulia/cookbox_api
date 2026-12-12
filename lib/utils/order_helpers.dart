import 'dart:math';

/// Biaya pengiriman tetap untuk metode `diantar`.
const int kDeliveryFeeDiantar = 5000;

/// Daftar metode pengiriman yang diizinkan.
const Set<String> kValidDeliveryMethods = {'diantar', 'ambil_sendiri'};

/// Daftar metode pembayaran yang diizinkan.
const Set<String> kValidPaymentMethods = {'qris', 'transfer_va', 'cod'};

/// Daftar status pesanan yang diizinkan.
const Set<String> kValidOrderStatuses = {'dikemas', 'dikirim', 'selesai'};

/// Item permintaan yang sudah lolos validasi.
class ValidatedOrderItemInput {
  /// Membuat [ValidatedOrderItemInput].
  const ValidatedOrderItemInput({
    required this.menuId,
    required this.quantity,
  });

  /// ID menu (angka positif).
  final int menuId;

  /// Jumlah pesanan (bilangan bulat >= 1).
  final int quantity;
}

/// Payload `POST /orders` yang sudah lolos validasi.
class ValidatedCreateOrderInput {
  /// Membuat [ValidatedCreateOrderInput].
  const ValidatedCreateOrderInput({
    required this.deliveryMethod,
    required this.deliveryAddress,
    required this.deliveryLatitude,
    required this.deliveryLongitude,
    required this.paymentMethod,
    required this.items,
  });

  /// Metode pengiriman: `'diantar'` atau `'ambil_sendiri'`.
  final String deliveryMethod;

  /// Alamat pengiriman (null jika `ambil_sendiri`).
  final String? deliveryAddress;

  /// Latitude pengiriman (null jika `ambil_sendiri`).
  final double? deliveryLatitude;

  /// Longitude pengiriman (null jika `ambil_sendiri`).
  final double? deliveryLongitude;

  /// Metode pembayaran: `'qris'`, `'transfer_va'`, atau `'cod'`.
  final String paymentMethod;

  /// Daftar item pesanan yang valid dan unik.
  final List<ValidatedOrderItemInput> items;
}

/// Hasil validasi body `POST /orders`.
class OrderValidationResult {
  /// Membuat hasil validasi sukses.
  const OrderValidationResult.success(this.data) : errorMessage = null;

  /// Membuat hasil validasi gagal dengan [errorMessage].
  const OrderValidationResult.failure(this.errorMessage) : data = null;

  /// Data tervalidasi jika sukses, atau null jika gagal.
  final ValidatedCreateOrderInput? data;

  /// Pesan kesalahan bahasa Indonesia jika gagal.
  final String? errorMessage;

  /// Bernilai true jika validasi berhasil.
  bool get isValid => data != null;
}

/// Memvalidasi isi objek JSON untuk `POST /orders`.
OrderValidationResult validateCreateOrderBody(Map<String, dynamic> body) {
  final rawDeliveryMethod = body['deliveryMethod'];
  if (rawDeliveryMethod is! String ||
      !kValidDeliveryMethods.contains(rawDeliveryMethod)) {
    return const OrderValidationResult.failure(
      'Metode pengiriman harus diantar atau ambil_sendiri.',
    );
  }

  final rawPaymentMethod = body['paymentMethod'];
  if (rawPaymentMethod is! String ||
      !kValidPaymentMethods.contains(rawPaymentMethod)) {
    return const OrderValidationResult.failure(
      'Metode pembayaran harus qris, transfer_va, atau cod.',
    );
  }

  String? deliveryAddress;
  double? deliveryLatitude;
  double? deliveryLongitude;

  if (rawDeliveryMethod == 'diantar') {
    final rawAddress = body['deliveryAddress'];
    if (rawAddress is! String || rawAddress.trim().isEmpty) {
      return const OrderValidationResult.failure(
        'Alamat pengiriman wajib diisi untuk metode diantar.',
      );
    }
    final trimmedAddress = rawAddress.trim();
    if (trimmedAddress.length > 255) {
      return const OrderValidationResult.failure(
        'Alamat pengiriman maksimal 255 karakter.',
      );
    }
    deliveryAddress = trimmedAddress;

    final rawLat = body['deliveryLatitude'];
    if (rawLat is! num || rawLat.isNaN || rawLat.isInfinite) {
      return const OrderValidationResult.failure(
        'Latitude pengiriman harus berupa angka yang valid.',
      );
    }
    final lat = rawLat.toDouble();
    if (lat < -90 || lat > 90) {
      return const OrderValidationResult.failure(
        'Latitude pengiriman harus berada di antara -90 dan 90.',
      );
    }
    deliveryLatitude = lat;

    final rawLng = body['deliveryLongitude'];
    if (rawLng is! num || rawLng.isNaN || rawLng.isInfinite) {
      return const OrderValidationResult.failure(
        'Longitude pengiriman harus berupa angka yang valid.',
      );
    }
    final lng = rawLng.toDouble();
    if (lng < -180 || lng > 180) {
      return const OrderValidationResult.failure(
        'Longitude pengiriman harus berada di antara -180 dan 180.',
      );
    }
    deliveryLongitude = lng;
  }

  final rawItems = body['items'];
  if (rawItems is! List || rawItems.isEmpty) {
    return const OrderValidationResult.failure(
      'Daftar item pesanan wajib diisi dan tidak boleh kosong.',
    );
  }

  final seenMenuIds = <int>{};
  final validatedItems = <ValidatedOrderItemInput>[];

  for (final element in rawItems) {
    if (element is! Map<String, dynamic>) {
      return const OrderValidationResult.failure(
        'Setiap item pesanan harus berupa objek.',
      );
    }

    final rawMenuId = element['menuId'];
    if (rawMenuId is! String || !RegExp(r'^[1-9]\d*$').hasMatch(rawMenuId)) {
      return const OrderValidationResult.failure(
        'menuId harus berupa string berisi angka positif.',
      );
    }
    final menuId = int.parse(rawMenuId);

    if (!seenMenuIds.add(menuId)) {
      return const OrderValidationResult.failure(
        'menuId yang sama tidak boleh muncul lebih dari satu kali.',
      );
    }

    final rawQty = element['quantity'];
    if (rawQty is! int || rawQty < 1) {
      return const OrderValidationResult.failure(
        'quantity harus berupa bilangan bulat minimal 1.',
      );
    }

    validatedItems.add(
      ValidatedOrderItemInput(menuId: menuId, quantity: rawQty),
    );
  }

  return OrderValidationResult.success(
    ValidatedCreateOrderInput(
      deliveryMethod: rawDeliveryMethod,
      deliveryAddress: deliveryAddress,
      deliveryLatitude: deliveryLatitude,
      deliveryLongitude: deliveryLongitude,
      paymentMethod: rawPaymentMethod,
      items: validatedItems,
    ),
  );
}

/// Memeriksa apakah query parameter `status` valid.
bool isValidOrderStatus(String status) => kValidOrderStatuses.contains(status);

/// Menghitung ongkos kirim berdasarkan metode pengiriman.
int calculateDeliveryFee(String deliveryMethod) {
  return deliveryMethod == 'diantar' ? kDeliveryFeeDiantar : 0;
}

/// Menghitung subtotal dan total pesanan dari daftar subtotal item.
({int subtotal, int deliveryFee, int total}) calculateOrderTotals({
  required Iterable<int> itemSubtotals,
  required String deliveryMethod,
}) {
  final subtotal = itemSubtotals.fold<int>(0, (sum, value) => sum + value);
  final deliveryFee = calculateDeliveryFee(deliveryMethod);
  return (
    subtotal: subtotal,
    deliveryFee: deliveryFee,
    total: subtotal + deliveryFee,
  );
}

/// Membuat kode pesanan acak dengan format `CKB-10000` sampai `CKB-99999`.
String generateOrderCode([Random? random]) {
  final rng = random ?? Random.secure();
  final digits = 10000 + rng.nextInt(90000);
  return 'CKB-$digits';
}

/// Memformat nominal rupiah dengan pemisah ribuan titik, contoh `Rp23.000`.
String formatRupiah(int amount) {
  final isNegative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();

  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) {
      buffer.write('.');
    }
    buffer.write(digits[i]);
  }

  return '${isNegative ? '-' : ''}Rp$buffer';
}

/// Mengubah kode metode pembayaran ke label bahasa Indonesia untuk notifikasi.
String paymentMethodLabel(String paymentMethod) {
  switch (paymentMethod) {
    case 'qris':
      return 'QRIS';
    case 'transfer_va':
      return 'Transfer Bank (Virtual Account)';
    case 'cod':
      return 'COD';
    default:
      return paymentMethod;
  }
}

/// Mengubah baris `cookbox_app.order_items` (dari `row.assoc()`) menjadi JSON.
Map<String, dynamic> orderItemMapToJson(Map<String, String?> row) {
  return {
    'menuId': row['menu_id'] ?? '',
    'title': row['menu_title'] ?? '',
    'merchantName': row['merchant_name'] ?? '',
    'price': int.tryParse(row['unit_price'] ?? '') ?? 0,
    'quantity': int.tryParse(row['quantity'] ?? '') ?? 0,
    'subtotal': int.tryParse(row['subtotal'] ?? '') ?? 0,
  };
}

/// Mengubah baris `cookbox_app.reviews` (dari `row.assoc()`) menjadi JSON.
Map<String, dynamic> reviewMapToJson(
  Map<String, String?> row, {
  required String Function(String? rawTimestamp) formatTimestamp,
}) {
  final rawPhotoUrl = row['photo_url']?.trim();
  return {
    'id': row['id'] ?? '',
    'rating': int.tryParse(row['rating'] ?? '') ?? 0,
    'comment': row['comment'] ?? '',
    'photoUrl':
        (rawPhotoUrl == null || rawPhotoUrl.isEmpty) ? null : rawPhotoUrl,
    'createdAt': formatTimestamp(row['created_at']),
  };
}

/// Mengubah baris `cookbox_app.orders` (dari `row.assoc()`) beserta `items`
/// dan `review` menjadi objek JSON Order sesuai kontrak API.
Map<String, dynamic> orderMapToJson(
  Map<String, String?> row, {
  required List<Map<String, dynamic>> items,
  required Map<String, dynamic>? review,
  required String Function(String? rawTimestamp) formatTimestamp,
}) {
  final latStr = row['delivery_latitude'];
  final lngStr = row['delivery_longitude'];

  return {
    'id': row['order_code'] ?? '',
    'status': row['status'] ?? '',
    'deliveryMethod': row['delivery_method'] ?? '',
    'deliveryAddress': row['delivery_address'],
    'deliveryLatitude': latStr == null ? null : double.tryParse(latStr),
    'deliveryLongitude': lngStr == null ? null : double.tryParse(lngStr),
    'paymentMethod': row['payment_method'] ?? '',
    'paymentStatus': row['payment_status'] ?? '',
    'subtotal': int.tryParse(row['subtotal'] ?? '') ?? 0,
    'deliveryFee': int.tryParse(row['delivery_fee'] ?? '') ?? 0,
    'total': int.tryParse(row['total'] ?? '') ?? 0,
    'createdAt': formatTimestamp(row['created_at']),
    'items': items,
    'review': review,
  };
}
