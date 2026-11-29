import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../services/midtrans_service.dart';
import '../../widgets/midtrans_payment_sheet.dart';
import '../app.dart';
import 'quick_menu_shared.dart';

class JasaPembayaranScreen extends StatefulWidget {
  final Map<String, dynamic> service;
  final String categoryName;
  final IconData icon;
  final String location;
  final DateTime schedule;
  final String note;
  final Map<String, dynamic>? selectedVoucher;
  final double visitPriceRaw;
  final double discountAmount;
  final double finalVisitPrice;

  const JasaPembayaranScreen({
    super.key,
    required this.service,
    required this.categoryName,
    required this.icon,
    required this.location,
    required this.schedule,
    required this.note,
    this.selectedVoucher,
    required this.visitPriceRaw,
    required this.discountAmount,
    required this.finalVisitPrice,
  });

  @override
  State<JasaPembayaranScreen> createState() => _JasaPembayaranScreenState();
}

class _JasaPembayaranScreenState extends State<JasaPembayaranScreen> {
  bool _loading = false;

  Future<void> _openUrl(String urlString) async {
    final uri = Uri.parse(urlString);
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Could not launch $urlString: $e');
    }
  }

  String get _serviceName =>
      widget.service['nama_jasa'] as String? ?? 'Jasa Ketok';

  String _formatDate(DateTime dt, [bool isIndo = true]) {
    final months = isIndo
        ? const [
            'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
            'Juli', 'Agustus', 'September', 'Oktober', 'November', 'Desember'
          ]
        : const [
            'January', 'February', 'March', 'April', 'May', 'June',
            'July', 'August', 'September', 'October', 'November', 'December'
          ];
    final minuteStr = dt.minute.toString().padLeft(2, '0');
    final hourStr = dt.hour.toString().padLeft(2, '0');
    final tz = isIndo ? 'WIB' : 'UTC+7';

    return '${dt.day} ${months[dt.month - 1]} ${dt.year} • Pukul $hourStr:$minuteStr $tz (${isIndo ? "Layanan Harian Penuh" : "Full-Day Service"})';
  }

  Future<void> _processPaymentAndSubmitOrder() async {
    final client = Supabase.instance.client;
    final user = client.auth.currentUser;
    if (user == null) {
      _showMessage('Sesi login tidak ditemukan.', isError: true);
      return;
    }

    final categoryId = widget.service['katagori_id'];
    if (categoryId is! int) {
      _showMessage('Kategori jasa tidak valid.', isError: true);
      return;
    }

    setState(() => _loading = true);

    try {
      final profile = await client
          .from('users')
          .select('id_user, nama, email, nomor_telepon')
          .eq('auth_uid', user.id)
          .maybeSingle();

      final userId = profile?['id_user'];
      if (userId is! int) throw Exception('Profil pengguna belum terdaftar.');

      final voucherCode =
          widget.selectedVoucher?['voucher']?['kode_voucher'] as String?;
      final grossAmount = widget.finalVisitPrice.round();
      final isFree = grossAmount <= 0;

      final noteLines = [
        'Jasa: $_serviceName',
        'Biaya Kunjungan: ${formatFixedPrice(widget.finalVisitPrice)}',
        if (voucherCode != null)
          'Promo Digunakan: $voucherCode (Hemat ${formatFixedPrice(widget.discountAmount)})',
        'Metode Pembayaran: ${isFree ? "Gratis (Voucher)" : "Midtrans"}',
        if (widget.note.isNotEmpty) 'Catatan Pelanggan: ${widget.note}',
      ];

      // 1. Insert ke tabel pesanan
      Map<String, dynamic> orderRes;
      try {
        orderRes = await client
            .from('pesanan')
            .insert({
              'pengguna_id': userId,
              'katagori_id': categoryId,
              'mitra_id': widget.service['mitra_id'],
              'status': 'diproses',
              'lokasi': widget.location,
              'jadwal': widget.schedule.toIso8601String(),
              'catatan': noteLines.join('\n'),
              'biaya_kunjungan': widget.finalVisitPrice,
            })
            .select('id_pesanan')
            .single();
      } catch (err) {
        if (err.toString().contains('biaya_kunjungan')) {
          orderRes = await client
              .from('pesanan')
              .insert({
                'pengguna_id': userId,
                'katagori_id': categoryId,
                'mitra_id': widget.service['mitra_id'],
                'status': 'diproses',
                'lokasi': widget.location,
                'jadwal': widget.schedule.toIso8601String(),
                'catatan': noteLines.join('\n'),
              })
              .select('id_pesanan')
              .single();
        } else {
          rethrow;
        }
      }

      final orderId = orderRes['id_pesanan'] as int;

      // 2. Insert ke tabel invoice
      try {
        await client.from('invoice').insert({
          'pesanan_id': orderId,
          'jumlah_biaya': widget.finalVisitPrice,
          'biaya_kunjungan': widget.visitPriceRaw,
          'diskon_voucher': widget.discountAmount,
          'metode_bayar': 'midtrans',
          'status_bayar': isFree ? 'lunas' : 'menunggu',
          'dibayar_pada': isFree ? DateTime.now().toIso8601String() : null,
        });
      } catch (_) {
        try {
          await client.from('invoice').insert({
            'pesanan_id': orderId,
            'jumlah_biaya': widget.finalVisitPrice,
            'status_bayar': isFree ? 'lunas' : 'menunggu',
          });
        } catch (_) {}
      }

      // 3. Tandai voucher sebagai terpakai di database jika menggunakan voucher
      if (widget.selectedVoucher != null &&
          widget.selectedVoucher!['id_pengguna_voucher'] != null) {
        try {
          await client
              .from('pengguna_voucher')
              .update({
                'status': 'terpakai',
                'digunakan_pada': DateTime.now().toIso8601String(),
                'pesanan_id': orderId,
              })
              .eq('id_pengguna_voucher', widget.selectedVoucher!['id_pengguna_voucher']);
        } catch (_) {}
      }

      // 4. Catat notifikasi untuk pelanggan
      try {
        await client.from('notifikasi').insert({
          'user_id': userId,
          'judul': isFree
              ? 'Pembayaran Berhasil! Pesanan #KTK-$orderId sedang diproses'
              : 'Pesanan #KTK-$orderId Berhasil Dibuat, Menunggu Pembayaran',
          'status_baca': 'belum',
        });
      } catch (_) {}

      if (!mounted) return;

      // 5. Buat transaksi Midtrans Snap & buka halaman pemilihan pembayaran Midtrans
      if (!isFree) {
        final midtransOrderId = 'KTK-$orderId-${DateTime.now().millisecondsSinceEpoch % 100000}';

        final snap = await MidtransService.instance.createSnapTransaction(
          orderId: midtransOrderId,
          grossAmount: grossAmount,
          customerName: (profile?['nama'] as String?) ?? 'Pelanggan Ketok',
          customerEmail: (profile?['email'] as String?) ?? (user.email ?? 'pelanggan@ketok.app'),
          customerPhone: (profile?['nomor_telepon'] as String?) ?? '08123456789',
          itemName: 'Layanan $_serviceName',
          itemPrice: grossAmount,
        );

        // Simpan referensi transaksi Midtrans agar pembayaran bisa dilanjutkan nanti dari menu Pesanan
        try {
          await client
              .from('invoice')
              .update({
                'midtrans_order_id': midtransOrderId,
                'midtrans_redirect_url': snap.redirectUrl,
              })
              .eq('pesanan_id', orderId);
        } catch (_) {}

        if (!mounted) return;
        setState(() => _loading = false);

        // Buka otomatis halaman pembayaran Snap di browser
        await _openUrl(snap.redirectUrl);

        // Tampilkan lembar status pembayaran
        if (mounted) {
          await _showMidtransPendingSheet(
            orderId: orderId,
            midtransOrderId: midtransOrderId,
            redirectUrl: snap.redirectUrl,
            amount: widget.finalVisitPrice,
            userId: userId,
          );
        }
        return;
      }

      setState(() => _loading = false);
      _openPaymentReceipt(
        orderId: orderId,
        paymentMethodLabel: isFree ? 'Gratis (Voucher)' : 'Midtrans',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        _showMessage('Gagal memproses pesanan: $e', isError: true);
      }
    }
  }

  void _openPaymentReceipt({
    required int orderId,
    String? midtransOrderId,
    required String paymentMethodLabel,
    DateTime? paidAt,
  }) {
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(
        builder: (_) => _PaymentReceiptScreen(
          orderId: orderId,
          midtransOrderId: midtransOrderId,
          serviceName: _serviceName,
          categoryName: widget.categoryName,
          scheduleText: _formatDate(widget.schedule, context.l10n.isIndonesian),
          paymentMethodLabel: paymentMethodLabel,
          visitPriceRaw: widget.visitPriceRaw,
          discountAmount: widget.discountAmount,
          voucherCode:
              widget.selectedVoucher?['voucher']?['kode_voucher'] as String?,
          totalPaid: widget.finalVisitPrice,
          paidAt: paidAt ?? DateTime.now(),
        ),
      ),
      (route) => false,
    );
  }

  Future<void> _showMidtransPendingSheet({
    required int orderId,
    required String midtransOrderId,
    required String redirectUrl,
    required double amount,
    required int userId,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return MidtransPendingSheet(
          orderId: orderId,
          midtransOrderId: midtransOrderId,
          redirectUrl: redirectUrl,
          amount: amount,
          userId: userId,
          onOpenUrl: _openUrl,
          onShowMessage: _showMessage,
          onPaymentSuccess: (paymentMethodLabel) {
            if (sheetCtx.mounted) Navigator.pop(sheetCtx);
            _openPaymentReceipt(
              orderId: orderId,
              midtransOrderId: midtransOrderId,
              paymentMethodLabel: paymentMethodLabel,
              paidAt: DateTime.now(),
            );
          },
          onPayLater: () {
            if (sheetCtx.mounted) Navigator.pop(sheetCtx);
            _showSuccessDialog(orderId, false);
          },
          onCancelOrder: () async {
            if (sheetCtx.mounted) Navigator.pop(sheetCtx);
            if (!mounted) return;
            _showMessage(
              context.l10n.isIndonesian
                  ? 'Pesanan #KTK-$orderId berhasil dibatalkan.'
                  : 'Order #KTK-$orderId has been cancelled.',
              isError: false,
            );
            Navigator.pushAndRemoveUntil(
              context,
              MaterialPageRoute(
                builder: (_) => const KetokMainScreen(initialIndex: 1),
              ),
              (route) => false,
            );
          },
        );
      },
    );
  }

  void _showSuccessDialog(int orderId, bool isLunas) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final l10n = context.l10n;
        final isIndo = l10n.isIndonesian;
        return AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          contentPadding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(
                  color: isLunas
                      ? const Color(0xFFECFDF5)
                      : const Color(0xFFFFFBEB),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isLunas
                      ? Icons.check_circle_rounded
                      : Icons.payments_outlined,
                  size: 44,
                  color: isLunas
                      ? const Color(0xFF059669)
                      : const Color(0xFFD97706),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                isLunas
                    ? (isIndo ? 'Pembayaran Berhasil!' : 'Payment Successful!')
                    : (isIndo ? 'Menunggu Pembayaran' : 'Awaiting Payment'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${isIndo ? "Nomor Pesanan:" : "Order Number:"} #KTK-$orderId\n'
                '${isLunas ? (isIndo ? "Pembayaran Anda sebesar ${formatFixedPrice(widget.finalVisitPrice)} berhasil dikonfirmasi. Mitra teknisi akan meluncur sesuai jadwal yang Anda pilih." : "Your payment of ${formatFixedPrice(widget.finalVisitPrice)} is confirmed. Partner technician will arrive according to your chosen schedule.") : (isIndo ? "Pesanan disimpan dengan status Belum Bayar. Anda dapat melanjutkan pembayaran kapan saja dari menu Pesanan." : "Order saved as Unpaid. You can complete payment anytime from the Orders tab.")}',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, color: Color(0xFF475569), height: 1.4),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    Navigator.pushAndRemoveUntil(
                      context,
                      MaterialPageRoute(
                        builder: (_) => KetokMainScreen(initialIndex: isLunas ? 0 : 1),
                      ),
                      (route) => false,
                    );
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF0F172A),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    isLunas
                        ? (isIndo ? 'Kembali ke Beranda' : 'Back to Home')
                        : (isIndo ? 'Lihat Pesanan' : 'View Orders'),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? Colors.red.shade700 : const Color(0xFF10B981),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isIndo = l10n.isIndonesian;

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FB),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF8F9FB),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: isIndo ? 'Kembali' : 'Back',
        ),
        title: Text(
          isIndo ? 'Pembayaran' : 'Payment',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Stack(
          children: [
            RefreshIndicator(
              color: const Color(0xFF0F172A),
              onRefresh: () async {
                await Future.delayed(const Duration(milliseconds: 600));
              },
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
                children: [
                _buildOrderOverviewCard(isIndo),
                const SizedBox(height: 18),
                _sectionTitle(isIndo ? 'RINGKASAN PEMBAYARAN' : 'PAYMENT SUMMARY'),
                _buildPaymentSummaryCard(isIndo),
                const SizedBox(height: 14),
                _buildSafetyBadge(isIndo),
              ],
            ),
          ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: FilledButton.icon(
                onPressed: _loading ? null : _processPaymentAndSubmitOrder,
                icon: _loading
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.verified_user_rounded),
                label: Text(
                  _loading
                      ? (isIndo ? 'Memproses Pesanan...' : 'Processing Order...')
                      : (widget.finalVisitPrice <= 0
                          ? (isIndo ? 'Konfirmasi Pesanan (Gratis)' : 'Confirm Order (Free)')
                          : (isIndo
                              ? 'Bayar Sekarang (${formatFixedPrice(widget.finalVisitPrice)})'
                              : 'Pay Now (${formatFixedPrice(widget.finalVisitPrice)})')),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF171717),
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(bottom: 8, left: 4),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w800,
        color: Color(0xFF64748B),
        letterSpacing: 0.8,
      ),
    ),
  );

  Widget _buildOrderOverviewCard(bool isIndo) => QuickMenuCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(widget.icon, size: 24, color: const Color(0xFF0F172A)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.categoryName.toUpperCase(),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _serviceName,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const Divider(height: 20, color: Color(0xFFF1F5F9)),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.event_outlined, size: 16, color: Color(0xFF64748B)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _formatDate(widget.schedule, isIndo),
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF334155),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.location_on_outlined, size: 16, color: Color(0xFF64748B)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.location,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF475569),
                  height: 1.3,
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _buildPaymentSummaryCard(bool isIndo) {
    final hasDiscount = widget.discountAmount > 0;
    final voucherCode =
        widget.selectedVoucher?['voucher']?['kode_voucher'] as String?;

    return QuickMenuCard(
      child: Column(
        children: [
          _summaryRow(
            isIndo ? 'Biaya Kunjungan Dasar' : 'Base Visit Fee',
            formatFixedPrice(widget.visitPriceRaw),
          ),
          if (hasDiscount) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isIndo
                        ? 'Diskon Voucher (${voucherCode ?? "Promo"})'
                        : 'Voucher Discount (${voucherCode ?? "Promo"})',
                    style: const TextStyle(
                      color: Color(0xFF059669),
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
                Text(
                  '-${formatFixedPrice(widget.discountAmount)}',
                  style: const TextStyle(
                    color: Color(0xFF059669),
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          _summaryRow(
            isIndo ? 'Biaya Layanan Sistem' : 'Platform Service Fee',
            isIndo ? 'Gratis' : 'Free',
            valueColor: const Color(0xFF059669),
          ),
          const Divider(height: 22, color: Color(0xFFF1F5F9)),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isIndo ? 'Total Pembayaran' : 'Total Payment',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
              ),
              Text(
                formatFixedPrice(widget.finalVisitPrice),
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF0F172A),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(String label, String value, {Color? valueColor}) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
      ),
      Text(
        value,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: valueColor ?? const Color(0xFF1E293B),
        ),
      ),
    ],
  );

  Widget _buildSafetyBadge(bool isIndo) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFF1F5F9),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        const Icon(Icons.shield_outlined, size: 18, color: Color(0xFF64748B)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            isIndo
                ? 'Transaksi Anda dilindungi sistem garansi Ketok. Biaya teknisi aman sampai pengerjaan selesai.'
                : 'Your booking is secured by Ketok warranty. Technician fee is held safely until service is completed.',
            style: const TextStyle(fontSize: 11, color: Color(0xFF475569), height: 1.3),
          ),
        ),
      ],
    ),
  );
}

class _PaymentReceiptScreen extends StatelessWidget {
  final int orderId;
  final String? midtransOrderId;
  final String serviceName;
  final String categoryName;
  final String scheduleText;
  final String paymentMethodLabel;
  final double visitPriceRaw;
  final double discountAmount;
  final String? voucherCode;
  final double totalPaid;
  final DateTime paidAt;

  const _PaymentReceiptScreen({
    required this.orderId,
    this.midtransOrderId,
    required this.serviceName,
    required this.categoryName,
    required this.scheduleText,
    required this.paymentMethodLabel,
    required this.visitPriceRaw,
    required this.discountAmount,
    this.voucherCode,
    required this.totalPaid,
    required this.paidAt,
  });

  String _formatTimestamp(DateTime dt, bool isIndo) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
      'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
    ];
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '${dt.day} ${months[dt.month - 1]} ${dt.year}, $hh:$mm ${isIndo ? "WIB" : ""}';
  }

  @override
  Widget build(BuildContext context) {
    final isIndo = context.l10n.isIndonesian;

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFFF1F5F9),
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Kartu Struk Pembayaran
                    Container(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF0F172A).withValues(alpha: 0.08),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: Column(
                        children: [
                          // Header Struk
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
                            child: Column(
                              children: [
                                Container(
                                  width: 72,
                                  height: 72,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFECFDF5),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.check_circle_rounded,
                                    size: 48,
                                    color: Color(0xFF059669),
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  isIndo
                                      ? 'Pembayaran Berhasil'
                                      : 'Payment Successful',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 21,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _formatTimestamp(paidAt, isIndo),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFECFDF5),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: const Color(0xFFA7F3D0),
                                    ),
                                  ),
                                  child: Text(
                                    isIndo ? 'STATUS: LUNAS' : 'STATUS: PAID',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF059669),
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Pemisah Struk Bergaris Putus dengan Cutout Samping
                          _ReceiptDivider(),

                          // Rincian Struk
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
                            child: Column(
                              children: [
                                _receiptRow(
                                  isIndo ? 'No. Pesanan' : 'Order No.',
                                  '#KTK-$orderId',
                                  isBold: true,
                                ),
                                if (midtransOrderId != null) ...[
                                  const SizedBox(height: 10),
                                  _receiptRow(
                                    isIndo ? 'ID Transaksi' : 'Transaction ID',
                                    midtransOrderId!,
                                  ),
                                ],
                                const SizedBox(height: 10),
                                _receiptRow(
                                  isIndo ? 'Layanan' : 'Service',
                                  serviceName,
                                  isBold: true,
                                ),
                                const SizedBox(height: 10),
                                _receiptRow(
                                  isIndo ? 'Kategori' : 'Category',
                                  categoryName,
                                ),
                                const SizedBox(height: 10),
                                _receiptRow(
                                  isIndo ? 'Jadwal' : 'Schedule',
                                  scheduleText,
                                ),
                                const SizedBox(height: 10),
                                _receiptRow(
                                  isIndo ? 'Metode Bayar' : 'Payment Method',
                                  paymentMethodLabel,
                                ),
                              ],
                            ),
                          ),

                          _ReceiptDivider(),

                          // Rincian Biaya & Total
                          Padding(
                            padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
                            child: Column(
                              children: [
                                _receiptRow(
                                  isIndo
                                      ? 'Biaya Kunjungan'
                                      : 'Visit Fee',
                                  formatFixedPrice(visitPriceRaw),
                                ),
                                if (discountAmount > 0) ...[
                                  const SizedBox(height: 10),
                                  _receiptRow(
                                    isIndo
                                        ? 'Diskon (${voucherCode ?? "Promo"})'
                                        : 'Discount (${voucherCode ?? "Promo"})',
                                    '-${formatFixedPrice(discountAmount)}',
                                    valueColor: const Color(0xFF059669),
                                  ),
                                ],
                                const SizedBox(height: 14),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF8FAFC),
                                    borderRadius: BorderRadius.circular(12),
                                    border: Border.all(
                                      color: const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        isIndo
                                            ? 'Total Dibayar'
                                            : 'Total Paid',
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                      Text(
                                        formatFixedPrice(totalPaid),
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFF059669),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  isIndo
                                      ? 'Simpan bukti pembayaran ini. Mitra teknisi akan segera memproses pesanan Anda.'
                                      : 'Keep this receipt for your records. Your technician partner will process your order shortly.',
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF64748B),
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Tombol Aksi
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: FilledButton.icon(
                        onPressed: () {
                          Navigator.pushAndRemoveUntil(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  const KetokMainScreen(initialIndex: 1),
                            ),
                            (route) => false,
                          );
                        },
                        icon: const Icon(Icons.receipt_long_rounded, size: 18),
                        label: Text(
                          isIndo ? 'Lihat Pesanan Saya' : 'View My Orders',
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0F172A),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: double.infinity,
                      height: 46,
                      child: TextButton(
                        onPressed: () {
                          Navigator.pushAndRemoveUntil(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  const KetokMainScreen(initialIndex: 0),
                            ),
                            (route) => false,
                          );
                        },
                        child: Text(
                          isIndo ? 'Kembali ke Beranda' : 'Back to Home',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _receiptRow(
    String label,
    String value, {
    bool isBold = false,
    Color? valueColor,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 4,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF64748B),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          flex: 6,
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w600,
              color: valueColor ?? const Color(0xFF0F172A),
            ),
          ),
        ),
      ],
    );
  }
}

class _ReceiptDivider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 20,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                const dashWidth = 6.0;
                const dashSpace = 4.0;
                final count =
                    (constraints.maxWidth / (dashWidth + dashSpace)).floor();
                return Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(
                    count,
                    (_) => const SizedBox(
                      width: dashWidth,
                      height: 1.2,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Color(0xFFE2E8F0)),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Positioned(
            left: -10,
            child: Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(
                color: Color(0xFFF1F5F9),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Positioned(
            right: -10,
            child: Container(
              width: 20,
              height: 20,
              decoration: const BoxDecoration(
                color: Color(0xFFF1F5F9),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
