import 'package:cookbox_api/utils/report_helpers.dart';
import 'package:test/test.dart';

void main() {
  group('validateCreateReportBody', () {
    test('menerima kategori dan batas panjang yang valid', () {
      final result = validateCreateReportBody({
        'category': 'Pesanan & Pengiriman Bahan',
        'title': 'Judul laporan',
        'description': 'Deskripsi laporan yang memenuhi batas minimum.',
      });

      expect(result.isValid, isTrue);
      expect(result.data?.category, 'Pesanan & Pengiriman Bahan');
    });

    test('menolak kategori yang tidak persis sesuai kontrak', () {
      final result = validateCreateReportBody({
        'category': '📦 Pesanan & Pengiriman Bahan',
        'title': 'Judul laporan',
        'description': 'Deskripsi laporan yang memenuhi batas minimum.',
      });

      expect(result.isValid, isFalse);
      expect(result.errorMessage, isNotNull);
    });

    test('menolak judul dan deskripsi di luar rentang panjang', () {
      final shortTitle = validateCreateReportBody({
        'category': 'Akun',
        'title': 'Pendek',
        'description': 'Deskripsi laporan yang memenuhi batas minimum.',
      });
      final shortDescription = validateCreateReportBody({
        'category': 'Akun',
        'title': 'Judul laporan',
        'description': 'Terlalu pendek',
      });
      final longDescription = validateCreateReportBody({
        'category': 'Akun',
        'title': 'Judul laporan',
        'description': List.filled(301, 'x').join(),
      });

      expect(shortTitle.isValid, isFalse);
      expect(shortDescription.isValid, isFalse);
      expect(longDescription.isValid, isFalse);
    });

    test('menerima batas maksimum judul dan deskripsi', () {
      final result = validateCreateReportBody({
        'category': 'Lainnya',
        'title': List.filled(50, 'x').join(),
        'description': List.filled(300, 'y').join(),
      });

      expect(result.isValid, isTrue);
    });

    test('menerima batas minimum judul dan deskripsi', () {
      final result = validateCreateReportBody({
        'category': 'Akun',
        'title': List.filled(10, 'x').join(),
        'description': List.filled(20, 'y').join(),
      });

      expect(result.isValid, isTrue);
    });

    test('menghapus spasi tepi sebelum menyimpan data tervalidasi', () {
      final result = validateCreateReportBody({
        'category': 'Akun',
        'title': '  Judul laporan  ',
        'description': '  Deskripsi laporan yang cukup panjang.  ',
      });

      expect(result.data?.title, 'Judul laporan');
      expect(result.data?.description, 'Deskripsi laporan yang cukup panjang.');
    });
  });

  group('reportMapToJson', () {
    test('memetakan kode laporan, null balasan, dan offset +07:00', () {
      final report = reportMapToJson({
        'report_code': '#LP-2041',
        'category': 'Pembayaran',
        'title': 'Pembayaran belum tercatat',
        'description': 'Pembayaran berhasil tetapi status belum berubah.',
        'status': 'diproses',
        'admin_reply': null,
        'replied_at': null,
        'created_at': '2026-12-12 10:20:30',
        'photo_url': null,
      });

      expect(report, {
        'id': '#LP-2041',
        'category': 'Pembayaran',
        'title': 'Pembayaran belum tercatat',
        'description': 'Pembayaran berhasil tetapi status belum berubah.',
        'status': 'diproses',
        'adminReply': null,
        'repliedAt': null,
        'createdAt': '2026-12-12T10:20:30+07:00',
        'photoUrl': null,
      });
    });

    test('memformat waktu balasan ke zona +07:00', () {
      final report = reportMapToJson({
        'report_code': '#LP-2042',
        'category': 'Akun',
        'title': 'Akun tidak bisa diakses',
        'description': 'Saya tidak dapat masuk ke akun sejak pagi ini.',
        'status': 'dibalas',
        'admin_reply': 'Silakan coba masuk kembali.',
        'replied_at': '2026-12-12 03:20:30',
        'created_at': '2026-12-12 02:20:30',
        'photo_url': '/uploads/reviews/report_2042_example.jpg',
      });

      expect(report['adminReply'], 'Silakan coba masuk kembali.');
      expect(report['repliedAt'], '2026-12-12T03:20:30+07:00');
      expect(report['photoUrl'], '/uploads/reviews/report_2042_example.jpg');
    });
  });
}
