import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class KetokOrder {
  final int? id;
  final int? mitraId;
  final String title;
  final String mitraName;
  final String? mitraPhotoUrl;
  final String? servicePhotoUrl;
  final String location;
  final String status;
  final String invoice;
  final String price;
  final IconData icon;
  final String approvalStatus;
  final num totalCost;
  final num biayaKunjungan;
  final num biayaJasa;
  final num biayaSparepart;
  final String? jadwal;
  final String? catatan;
  final String? rincianEstimasi;
  final int? rating;
  final String? ulasanKomentar;
  final int? idUlasan;
  final bool chatDihapusPelanggan;
  final bool dibintangiPelanggan;
  final bool chatDibintangiPelanggan;
  final String paymentStatus;
  final String? paymentMethod;
  final String? midtransOrderId;
  final String? midtransRedirectUrl;
  final String estimationPaymentStatus;
  final String? estimationPaymentMethod;
  final String? estimasiMidtransOrderId;
  final String? estimasiMidtransRedirectUrl;

  const KetokOrder({
    this.id,
    this.mitraId,
    required this.title,
    required this.mitraName,
    this.mitraPhotoUrl,
    this.servicePhotoUrl,
    required this.location,
    required this.status,
    required this.invoice,
    required this.price,
    required this.icon,
    required this.approvalStatus,
    required this.totalCost,
    this.biayaKunjungan = 50000,
    this.biayaJasa = 0,
    this.biayaSparepart = 0,
    this.jadwal,
    this.catatan,
    this.rincianEstimasi,
    this.rating,
    this.ulasanKomentar,
    this.idUlasan,
    this.chatDihapusPelanggan = false,
    this.dibintangiPelanggan = false,
    this.chatDibintangiPelanggan = false,
    this.paymentStatus = 'lunas',
    this.paymentMethod,
    this.midtransOrderId,
    this.midtransRedirectUrl,
    this.estimationPaymentStatus = 'belum',
    this.estimationPaymentMethod,
    this.estimasiMidtransOrderId,
    this.estimasiMidtransRedirectUrl,
  });

  num get estimationPayableAmount => biayaJasa + biayaSparepart;
  bool get isEstimationPaid =>
      estimationPaymentStatus == 'lunas' || estimationPayableAmount <= 0;
  bool get isEstimationPendingPayment =>
      estimationPaymentStatus == 'menunggu' &&
      estimationPayableAmount > 0 &&
      status != 'dibatalkan' &&
      approvalStatus != 'ditolak';
  bool get isUnpaid => paymentStatus == 'menunggu' && status != 'dibatalkan';
  bool get isActive => !{'selesai', 'dibatalkan'}.contains(status);
  bool get hasReviewed => rating != null;
  String get statusLabel {
    if (isUnpaid) return 'Belum Bayar';
    return {
          'menuju_lokasi': 'Mitra menuju lokasi',
          'diproses': 'Sedang diproses',
          'dikerjakan': 'Dalam pengerjaan',
          'selesai': 'Selesai',
          'dibatalkan': 'Dibatalkan',
        }[status] ??
        'Menunggu konfirmasi';
  }

  String localizedStatusLabel(bool isIndonesian) {
    if (isIndonesian) return statusLabel;
    if (isUnpaid) return 'Unpaid';
    return {
      'menuju_lokasi': 'Partner on the way',
      'diproses': 'Processing',
      'dikerjakan': 'In progress',
      'selesai': 'Completed',
      'dibatalkan': 'Cancelled',
    }[status] ??
    'Awaiting confirmation';
  }

  factory KetokOrder.fromMap(
    Map<String, dynamic> row,
    Map<int, String> mitraNames, {
    Map<int, String?>? mitraPhotos,
    String? servicePhotoUrl,
    Map<String, dynamic>? invoice,
    Map<String, dynamic>? ulasan,
  }) {
    final rawMitraId = row['mitra_id'];
    final mitraId = rawMitraId is int ? rawMitraId : null;
    final note = row['catatan'] as String?;

    String visitPriceText = 'Rp 50.000';
    if (note != null && note.contains('Biaya Kunjungan:')) {
      final match = RegExp(
        r'Biaya Kunjungan:\s*(Rp\s*[\d\.]+)',
      ).firstMatch(note);
      if (match != null) {
        visitPriceText = match.group(1) ?? 'Rp 50.000';
      }
    }

    final title = note?.isNotEmpty == true
        ? note!.split('\n').first.replaceFirst('Jasa: ', '').trim()
        : 'Layanan Ketok';

    final approvalStatus =
        row['status_persetujuan_biaya'] as String? ?? 'menunggu_estimasi';

    final num visitCost =
        (invoice?['biaya_kunjungan'] ?? row['biaya_kunjungan'] ?? 50000)
            as num;
    final num jasaCost = (invoice?['biaya_jasa'] ?? 0) as num;
    final num sparepartCost = (invoice?['biaya_sparepart'] ?? 0) as num;
    final num total =
        (invoice?['jumlah_biaya'] ??
                (visitCost + jasaCost + sparepartCost))
            as num;

    String? rincian;
    if (note != null && note.contains('Estimasi Perbaikan:')) {
      final parts = note.split('Estimasi Perbaikan:');
      if (parts.length > 1) {
        rincian = parts[1].trim();
      }
    }

    String displayPrice = visitPriceText;
    if (approvalStatus == 'disetujui' || row['status'] == 'selesai') {
      final formattedTotal = total.round().toString().replaceAllMapped(
        RegExp(r'\B(?=(\d{3})+(?!\d))'),
        (_) => '.',
      );
      displayPrice = 'Rp $formattedTotal';
    }

    return KetokOrder(
      id: row['id_pesanan'] as int?,
      mitraId: mitraId,
      title: title.isNotEmpty ? title : 'Layanan Ketok',
      mitraName: mitraId != null
          ? mitraNames[mitraId] ?? 'Mitra Ketok'
          : 'Menunggu konfirmasi mitra',
      mitraPhotoUrl:
          (mitraId != null && mitraPhotos != null) ? mitraPhotos[mitraId] : null,
      servicePhotoUrl: servicePhotoUrl,
      location: row['lokasi'] as String? ?? 'Lokasi belum diatur',
      status: row['status'] as String? ?? 'mencari_mitra',
      invoice: '#KTK-${row['id_pesanan']}',
      price: displayPrice,
      icon: Icons.handyman_rounded,
      approvalStatus: approvalStatus,
      totalCost: total,
      biayaKunjungan: visitCost,
      biayaJasa: jasaCost,
      biayaSparepart: sparepartCost,
      jadwal: row['jadwal'] as String?,
      catatan: note,
      rincianEstimasi: rincian,
      rating: ulasan?['rating'] as int?,
      ulasanKomentar: ulasan?['komentar'] as String?,
      idUlasan: ulasan?['id_ulasan'] as int?,
      chatDihapusPelanggan: row['chat_dihapus_pelanggan'] == true,
      dibintangiPelanggan: row['riwayat_dibintangi_pelanggan'] == true,
      chatDibintangiPelanggan: row['chat_dibintangi_pelanggan'] == true,
      paymentStatus: (invoice?['status_bayar'] as String?) ?? 'lunas',
      paymentMethod: invoice?['metode_bayar'] as String?,
      midtransOrderId: invoice?['midtrans_order_id'] as String?,
      midtransRedirectUrl: invoice?['midtrans_redirect_url'] as String?,
      estimationPaymentStatus:
          (invoice?['status_bayar_estimasi'] as String?) ?? 'belum',
      estimationPaymentMethod: invoice?['estimasi_metode_bayar'] as String?,
      estimasiMidtransOrderId:
          invoice?['estimasi_midtrans_order_id'] as String?,
      estimasiMidtransRedirectUrl:
          invoice?['estimasi_midtrans_redirect_url'] as String?,
    );
  }

  KetokOrder copyWith({
    int? id,
    int? mitraId,
    String? title,
    String? mitraName,
    String? mitraPhotoUrl,
    String? servicePhotoUrl,
    String? location,
    String? status,
    String? invoice,
    String? price,
    IconData? icon,
    String? approvalStatus,
    num? totalCost,
    num? biayaKunjungan,
    num? biayaJasa,
    num? biayaSparepart,
    String? jadwal,
    String? catatan,
    String? rincianEstimasi,
    int? rating,
    String? ulasanKomentar,
    int? idUlasan,
    bool? chatDihapusPelanggan,
    bool? dibintangiPelanggan,
    bool? chatDibintangiPelanggan,
    String? paymentStatus,
    String? paymentMethod,
    String? midtransOrderId,
    String? midtransRedirectUrl,
    String? estimationPaymentStatus,
    String? estimationPaymentMethod,
    String? estimasiMidtransOrderId,
    String? estimasiMidtransRedirectUrl,
  }) {
    return KetokOrder(
      id: id ?? this.id,
      mitraId: mitraId ?? this.mitraId,
      title: title ?? this.title,
      mitraName: mitraName ?? this.mitraName,
      mitraPhotoUrl: mitraPhotoUrl ?? this.mitraPhotoUrl,
      servicePhotoUrl: servicePhotoUrl ?? this.servicePhotoUrl,
      location: location ?? this.location,
      status: status ?? this.status,
      invoice: invoice ?? this.invoice,
      price: price ?? this.price,
      icon: icon ?? this.icon,
      approvalStatus: approvalStatus ?? this.approvalStatus,
      totalCost: totalCost ?? this.totalCost,
      biayaKunjungan: biayaKunjungan ?? this.biayaKunjungan,
      biayaJasa: biayaJasa ?? this.biayaJasa,
      biayaSparepart: biayaSparepart ?? this.biayaSparepart,
      jadwal: jadwal ?? this.jadwal,
      catatan: catatan ?? this.catatan,
      rincianEstimasi: rincianEstimasi ?? this.rincianEstimasi,
      rating: rating ?? this.rating,
      ulasanKomentar: ulasanKomentar ?? this.ulasanKomentar,
      idUlasan: idUlasan ?? this.idUlasan,
      chatDihapusPelanggan:
          chatDihapusPelanggan ?? this.chatDihapusPelanggan,
      dibintangiPelanggan: dibintangiPelanggan ?? this.dibintangiPelanggan,
      chatDibintangiPelanggan:
          chatDibintangiPelanggan ?? this.chatDibintangiPelanggan,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      paymentMethod: paymentMethod ?? this.paymentMethod,
      midtransOrderId: midtransOrderId ?? this.midtransOrderId,
      midtransRedirectUrl: midtransRedirectUrl ?? this.midtransRedirectUrl,
      estimationPaymentStatus:
          estimationPaymentStatus ?? this.estimationPaymentStatus,
      estimationPaymentMethod:
          estimationPaymentMethod ?? this.estimationPaymentMethod,
      estimasiMidtransOrderId:
          estimasiMidtransOrderId ?? this.estimasiMidtransOrderId,
      estimasiMidtransRedirectUrl:
          estimasiMidtransRedirectUrl ?? this.estimasiMidtransRedirectUrl,
    );
  }
}

class KetokChat {
  final KetokOrder order;
  final int unread;
  const KetokChat({required this.order, required this.unread});

  String get initials => order.mitraName
      .split(' ')
      .where((word) => word.isNotEmpty)
      .take(2)
      .map((word) => word[0])
      .join()
      .toUpperCase();
}

class KetokOrderRepository {
  final SupabaseClient _client;
  KetokOrderRepository({SupabaseClient? client})
    : _client = client ?? Supabase.instance.client;

  Future<List<KetokOrder>> getOrders({bool includeDeletedHistory = false}) async {
    final user = _client.auth.currentUser;
    if (user == null) return [];
    final userRows = await _client
        .from('users')
        .select('id_user')
        .eq('auth_uid', user.id)
        .limit(1);
    if (userRows.isEmpty) return [];
    final rows = await _client
        .from('pesanan')
        .select()
        .eq('pengguna_id', userRows.first['id_user'])
        .order('id_pesanan', ascending: false);
    if (rows.isEmpty) return [];

    final orderIds =
        rows.map((r) => r['id_pesanan']).whereType<int>().toList();
    final invoiceMap = <int, Map<String, dynamic>>{};
    if (orderIds.isNotEmpty) {
      try {
        final invoiceRows = await _client
            .from('invoice')
            .select(
              'pesanan_id, jumlah_biaya, biaya_kunjungan, biaya_jasa, biaya_sparepart, status_bayar, metode_bayar, midtrans_order_id, midtrans_redirect_url, status_bayar_estimasi, estimasi_metode_bayar, estimasi_midtrans_order_id, estimasi_midtrans_redirect_url',
            )
            .inFilter('pesanan_id', orderIds);
        for (final inv in invoiceRows) {
          invoiceMap[inv['pesanan_id'] as int] =
              Map<String, dynamic>.from(inv);
        }
      } catch (_) {}
    }

    final ulasanMap = <int, Map<String, dynamic>>{};
    if (orderIds.isNotEmpty) {
      try {
        final ulasanRows = await _client
            .from('ulasan')
            .select('id_ulasan, pesanan_id, rating, komentar')
            .inFilter('pesanan_id', orderIds);
        for (final u in ulasanRows) {
          ulasanMap[u['pesanan_id'] as int] = Map<String, dynamic>.from(u);
        }
      } catch (_) {}
    }

    final mitraIds = rows
        .map((row) => row['mitra_id'])
        .whereType<int>()
        .toSet()
        .toList();
    final mitraNames = <int, String>{};
    final mitraPhotos = <int, String?>{};
    List<Map<String, dynamic>> layananRows = const [];
    if (mitraIds.isNotEmpty) {
      final mitraRows = await _client
          .from('users')
          .select('id_user,nama,foto_profil')
          .inFilter('id_user', mitraIds);
      for (final row in mitraRows) {
        final id = row['id_user'] as int;
        mitraNames[id] = row['nama'] as String? ?? 'Mitra Ketok';
        mitraPhotos[id] = row['foto_profil'] as String?;
      }
      try {
        final lRows = await _client
            .from('mitra_layanan')
            .select('mitra_id, katagori_id, nama_jasa, foto_url')
            .inFilter('mitra_id', mitraIds);
        layananRows = lRows
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      } catch (_) {}
    }
    final result = rows.map((row) {
      final orderId = row['id_pesanan'] as int? ?? 0;
      final inv = invoiceMap[orderId];
      final ulas = ulasanMap[orderId];
      final mId = row['mitra_id'];
      final kId = row['katagori_id'];
      final note = row['catatan'] as String?;
      final orderTitle = note?.isNotEmpty == true
          ? note!.split('\n').first.replaceFirst('Jasa: ', '').trim()
          : '';
      final servicePhoto = mId is int
          ? resolveServicePhotoUrl(
              layananRows,
              mitraId: mId,
              categoryId: kId is int ? kId : null,
              orderTitle: orderTitle,
            )
          : null;
      return KetokOrder.fromMap(
        row,
        mitraNames,
        mitraPhotos: mitraPhotos,
        servicePhotoUrl: servicePhoto,
        invoice: inv,
        ulasan: ulas,
      );
    }).toList();
    result.sort((a, b) {
      if (a.isActive != b.isActive) return a.isActive ? -1 : 1;
      if (a.dibintangiPelanggan != b.dibintangiPelanggan) {
        return a.dibintangiPelanggan ? -1 : 1;
      }
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });
    return result;
  }

  Future<void> toggleOrderStar(int orderId, bool starred) async {
    await _client
        .from('pesanan')
        .update({'riwayat_dibintangi_pelanggan': starred})
        .eq('id_pesanan', orderId);
  }

  /// Mencocokkan foto layanan milik mitra berdasarkan nama jasa atau kategori.
  static String? resolveServicePhotoUrl(
    List<Map<String, dynamic>> layananRows, {
    required int mitraId,
    required int? categoryId,
    required String orderTitle,
  }) {
    final titleLower = orderTitle.trim().toLowerCase();
    for (final s in layananRows) {
      if (s['mitra_id'] != mitraId) continue;
      final url = (s['foto_url'] as String?)?.trim();
      if (url == null || url.isEmpty) continue;
      final namaJasa = (s['nama_jasa'] as String? ?? '').trim().toLowerCase();
      if (titleLower.isNotEmpty && namaJasa == titleLower) {
        return url;
      }
    }
    if (categoryId != null) {
      for (final s in layananRows) {
        if (s['mitra_id'] != mitraId || s['katagori_id'] != categoryId) continue;
        final url = (s['foto_url'] as String?)?.trim();
        if (url != null && url.isNotEmpty) return url;
      }
    }
    return null;
  }

  Future<List<KetokChat>> getChats() async => (await getOrders())
      .map((order) => KetokChat(order: order, unread: order.isActive ? 1 : 0))
      .toList();
}

final ketokDemoOrders = [
  const KetokOrder(
    title: 'Perbaikan AC - Cuci & Tambah Freon',
    mitraName: 'Bambang Santoso',
    location: 'Jl. Tebet Barat Dalam No. 12',
    status: 'menuju_lokasi',
    invoice: 'INV/2026/001',
    price: 'Rp 50.000',
    icon: Icons.ac_unit_rounded,
    approvalStatus: 'menunggu_estimasi',
    totalCost: 50000,
  ),
  const KetokOrder(
    title: 'Servis Mesin Cuci & Pengering',
    mitraName: 'Agus Kurnia',
    location: 'Apartemen Kalibata City',
    status: 'selesai',
    invoice: 'INV/2026/002',
    price: 'Rp 250.000',
    icon: Icons.local_laundry_service_rounded,
    approvalStatus: 'disetujui',
    totalCost: 250000,
  ),
  const KetokOrder(
    title: 'Instalasi Titik Listrik Baru',
    mitraName: 'Dedi Kurniawan',
    location: 'Jl. Cilandak Barat',
    status: 'selesai',
    invoice: 'INV/2026/003',
    price: 'Rp 185.000',
    icon: Icons.electrical_services_rounded,
    approvalStatus: 'disetujui',
    totalCost: 185000,
  ),
];

final ketokDemoChats = ketokDemoOrders
    .map((order) => KetokChat(order: order, unread: 1))
    .toList();
