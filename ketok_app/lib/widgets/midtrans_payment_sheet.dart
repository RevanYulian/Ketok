import 'dart:async';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../services/ketok_order_repository.dart';
import '../services/midtrans_service.dart';

String _formatRupiah(num value) {
  final text = value.round().toString();
  final formatted = text.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return 'Rp $formatted';
}

Future<void> _launchMidtransUrl(
  BuildContext context,
  String url,
) async {
  final uri = Uri.tryParse(url);
  if (uri == null) return;
  try {
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      await launchUrl(uri, mode: LaunchMode.platformDefault);
    }
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Tidak dapat membuka browser pembayaran: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }
}

/// Membuka ulang / melanjutkan pembayaran Midtrans untuk pesanan berstatus Belum Bayar.
Future<void> resumeOrderPayment({
  required BuildContext context,
  required KetokOrder order,
  VoidCallback? onUpdated,
}) async {
  final orderId = order.id;
  if (orderId == null) return;
  final isIndo = context.l10n.isIndonesian;

  final client = Supabase.instance.client;
  final authUser = client.auth.currentUser;
  if (authUser == null) return;

  final profile = await client
      .from('users')
      .select('id_user, nama, email, nomor_telepon')
      .eq('auth_uid', authUser.id)
      .maybeSingle();

  final userId = profile?['id_user'] as int?;
  if (userId == null) return;

  final invRow = await client
      .from('invoice')
      .select('jumlah_biaya, status_bayar, midtrans_order_id, midtrans_redirect_url')
      .eq('pesanan_id', orderId)
      .maybeSingle();

  final amount =
      ((invRow?['jumlah_biaya'] as num?) ?? order.biayaKunjungan).toDouble();
  var midtransOrderId =
      (invRow?['midtrans_order_id'] as String?) ?? order.midtransOrderId;
  var redirectUrl =
      (invRow?['midtrans_redirect_url'] as String?) ?? order.midtransRedirectUrl;

  // Cek dulu ke Midtrans kalau user ternyata sudah sempat bayar di browser sebelumnya
  if (midtransOrderId != null && midtransOrderId.isNotEmpty) {
    try {
      final statusData =
          await MidtransService.instance.checkTransactionStatus(midtransOrderId);
      final txStatus =
          (statusData['transaction_status'] as String? ?? '').toLowerCase();
      if (MidtransService.instance.isSuccess(txStatus)) {
        final methodLabel =
            MidtransPendingSheet.formatPaymentType(statusData);
        await client
            .from('invoice')
            .update({
              'status_bayar': 'lunas',
              'metode_bayar': methodLabel,
              'dibayar_pada': DateTime.now().toIso8601String(),
            })
            .eq('pesanan_id', orderId);
        await client
            .from('pesanan')
            .update({'status': 'diproses'})
            .eq('id_pesanan', orderId);
        try {
          await client.from('notifikasi').insert({
            'user_id': userId,
            'judul':
                'Pembayaran Berhasil! Pesanan #KTK-$orderId sedang diproses',
            'status_baca': 'belum',
          });
        } catch (_) {}
        onUpdated?.call();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isIndo
                    ? 'Pembayaran pesanan #KTK-$orderId sudah berhasil dikonfirmasi!'
                    : 'Payment for #KTK-$orderId confirmed!',
              ),
              backgroundColor: const Color(0xFF059669),
            ),
          );
        }
        return;
      }
    } catch (_) {}
  }

  // Jika belum ada link Snap (misal pesanan lama sebelum kolom ditambahkan), buat baru
  if (midtransOrderId == null ||
      midtransOrderId.isEmpty ||
      redirectUrl == null ||
      redirectUrl.isEmpty) {
    try {
      midtransOrderId =
          'KTK-$orderId-${DateTime.now().millisecondsSinceEpoch % 100000}';
      final snap = await MidtransService.instance.createSnapTransaction(
        orderId: midtransOrderId,
        grossAmount: amount.round() > 0 ? amount.round() : 1000,
        customerName: (profile?['nama'] as String?) ?? 'Pelanggan Ketok',
        customerEmail:
            (profile?['email'] as String?) ?? (authUser.email ?? 'pelanggan@ketok.app'),
        customerPhone: (profile?['nomor_telepon'] as String?) ?? '08123456789',
        itemName: 'Layanan ${order.title}',
        itemPrice: amount.round() > 0 ? amount.round() : 1000,
      );
      redirectUrl = snap.redirectUrl;
      try {
        await client
            .from('invoice')
            .update({
              'midtrans_order_id': midtransOrderId,
              'midtrans_redirect_url': redirectUrl,
            })
            .eq('pesanan_id', orderId);
      } catch (_) {}
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyiapkan halaman pembayaran: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      return;
    }
  }

  if (!context.mounted) return;
  await _launchMidtransUrl(context, redirectUrl);
  if (!context.mounted) return;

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
        midtransOrderId: midtransOrderId!,
        redirectUrl: redirectUrl!,
        amount: amount,
        userId: userId,
        onOpenUrl: (url) => _launchMidtransUrl(context, url),
        onShowMessage: (msg, {bool isError = false}) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              backgroundColor: isError ? Colors.red : const Color(0xFF0F172A),
            ),
          );
        },
        onPaymentSuccess: (_) {
          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
          onUpdated?.call();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isIndo
                      ? 'Pembayaran pesanan #KTK-$orderId berhasil!'
                      : 'Payment for #KTK-$orderId succeeded!',
                ),
                backgroundColor: const Color(0xFF059669),
              ),
            );
          }
        },
        onPayLater: () {
          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
          onUpdated?.call();
        },
        onCancelOrder: () {
          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
          onUpdated?.call();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isIndo
                      ? 'Pesanan #KTK-$orderId berhasil dibatalkan.'
                      : 'Order #KTK-$orderId has been cancelled.',
                ),
                backgroundColor: const Color(0xFF0F172A),
              ),
            );
          }
        },
      );
    },
  );
}

/// Memulai atau melanjutkan pembayaran Midtrans untuk biaya estimasi (Jasa + Sparepart).
/// Mengembalikan `true` jika estimasi berhasil disetujui & lunas dibayar.
Future<bool> payEstimationWithMidtrans({
  required BuildContext context,
  required KetokOrder order,
  VoidCallback? onPaymentCompleted,
}) async {
  final orderId = order.id;
  if (orderId == null) return false;
  final isIndo = context.l10n.isIndonesian;

  final client = Supabase.instance.client;
  final authUser = client.auth.currentUser;
  if (authUser == null) return false;

  final profile = await client
      .from('users')
      .select('id_user, nama, email, nomor_telepon')
      .eq('auth_uid', authUser.id)
      .maybeSingle();

  final userId = profile?['id_user'] as int?;
  if (userId == null) return false;

  final invRow = await client
      .from('invoice')
      .select(
        'biaya_jasa, biaya_sparepart, status_bayar_estimasi, estimasi_midtrans_order_id, estimasi_midtrans_redirect_url',
      )
      .eq('pesanan_id', orderId)
      .maybeSingle();

  final jasaCost = (invRow?['biaya_jasa'] as num?) ?? order.biayaJasa;
  final sparepartCost =
      (invRow?['biaya_sparepart'] as num?) ?? order.biayaSparepart;
  final estimasiAmount = (jasaCost + sparepartCost).toDouble();

  Future<void> finalizeEstimationApproval(String methodLabel) async {
    await client
        .from('invoice')
        .update({
          'status_bayar_estimasi': 'lunas',
          'estimasi_metode_bayar': methodLabel,
          'estimasi_dibayar_pada': DateTime.now().toIso8601String(),
        })
        .eq('pesanan_id', orderId);

    await client
        .from('pesanan')
        .update({'status_persetujuan_biaya': 'disetujui'})
        .eq('id_pesanan', orderId);

    try {
      await client.from('notifikasi').insert({
        'user_id': userId,
        'judul':
            'Pembayaran estimasi biaya #KTK-$orderId (${_formatRupiah(estimasiAmount)}) berhasil dikonfirmasi via $methodLabel.',
        'status_baca': 'belum',
      });
    } catch (_) {}

    if (order.mitraId != null) {
      try {
        await client.from('notifikasi').insert({
          'user_id': order.mitraId,
          'judul':
              'Pelanggan telah MENYETUJUI & MEMBAYAR estimasi biaya pesanan #KTK-$orderId (${_formatRupiah(estimasiAmount)}) via $methodLabel. Silakan lanjutkan pengerjaan.',
          'status_baca': 'belum',
        });
      } catch (_) {}
    }
  }

  if (estimasiAmount <= 0) {
    await finalizeEstimationApproval('Tanpa Biaya Tambahan');
    onPaymentCompleted?.call();
    return true;
  }

  var midtransOrderId = (invRow?['estimasi_midtrans_order_id'] as String?) ??
      order.estimasiMidtransOrderId;
  var redirectUrl = (invRow?['estimasi_midtrans_redirect_url'] as String?) ??
      order.estimasiMidtransRedirectUrl;

  if (midtransOrderId != null && midtransOrderId.isNotEmpty) {
    try {
      final statusData =
          await MidtransService.instance.checkTransactionStatus(midtransOrderId);
      final txStatus =
          (statusData['transaction_status'] as String? ?? '').toLowerCase();
      if (MidtransService.instance.isSuccess(txStatus)) {
        final methodLabel =
            MidtransPendingSheet.formatPaymentType(statusData);
        await finalizeEstimationApproval(methodLabel);
        onPaymentCompleted?.call();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isIndo
                    ? 'Pembayaran estimasi pesanan #KTK-$orderId berhasil dikonfirmasi!'
                    : 'Estimation payment for #KTK-$orderId confirmed!',
              ),
              backgroundColor: const Color(0xFF059669),
            ),
          );
        }
        return true;
      }
    } catch (_) {}
  }

  if (midtransOrderId == null ||
      midtransOrderId.isEmpty ||
      redirectUrl == null ||
      redirectUrl.isEmpty) {
    try {
      midtransOrderId =
          'KTK-EST-$orderId-${DateTime.now().millisecondsSinceEpoch % 100000}';
      final snap = await MidtransService.instance.createSnapTransaction(
        orderId: midtransOrderId,
        grossAmount: estimasiAmount.round(),
        customerName: (profile?['nama'] as String?) ?? 'Pelanggan Ketok',
        customerEmail:
            (profile?['email'] as String?) ?? (authUser.email ?? 'pelanggan@ketok.app'),
        customerPhone: (profile?['nomor_telepon'] as String?) ?? '08123456789',
        itemName: 'Estimasi ${order.title}',
        itemPrice: estimasiAmount.round(),
      );
      redirectUrl = snap.redirectUrl;
      await client
          .from('invoice')
          .update({
            'status_bayar_estimasi': 'menunggu',
            'estimasi_midtrans_order_id': midtransOrderId,
            'estimasi_midtrans_redirect_url': redirectUrl,
          })
          .eq('pesanan_id', orderId);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isIndo
                  ? 'Gagal menyiapkan pembayaran estimasi Midtrans: $e'
                  : 'Failed to prepare Midtrans estimation payment: $e',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    }
  } else {
    try {
      await client
          .from('invoice')
          .update({'status_bayar_estimasi': 'menunggu'})
          .eq('pesanan_id', orderId);
    } catch (_) {}
  }

  if (!context.mounted) return false;
  await _launchMidtransUrl(context, redirectUrl);
  if (!context.mounted) return false;

  var settled = false;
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
        midtransOrderId: midtransOrderId!,
        redirectUrl: redirectUrl!,
        amount: estimasiAmount,
        userId: userId,
        isEstimationPayment: true,
        onPaymentSettledOverride: finalizeEstimationApproval,
        onOpenUrl: (url) => _launchMidtransUrl(context, url),
        onShowMessage: (msg, {bool isError = false}) {
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              backgroundColor: isError ? Colors.red : const Color(0xFF0F172A),
            ),
          );
        },
        onPaymentSuccess: (_) {
          settled = true;
          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
          onPaymentCompleted?.call();
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isIndo
                      ? 'Estimasi disetujui & dibayar via Midtrans! Mitra segera melanjutkan pekerjaan.'
                      : 'Estimate approved & paid via Midtrans! Partner will proceed with work.',
                ),
                backgroundColor: const Color(0xFF059669),
              ),
            );
          }
        },
        onPayLater: () {
          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
          onPaymentCompleted?.call();
        },
        onCancelOrder: () {
          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
        },
      );
    },
  );
  return settled;
}

class MidtransPendingSheet extends StatefulWidget {
  final int orderId;
  final String midtransOrderId;
  final String redirectUrl;
  final double amount;
  final int userId;
  final bool isEstimationPayment;
  final Future<void> Function(String methodLabel)? onPaymentSettledOverride;
  final Future<void> Function(String) onOpenUrl;
  final void Function(String, {bool isError}) onShowMessage;
  final void Function(String paymentMethodLabel) onPaymentSuccess;
  final VoidCallback onPayLater;
  final VoidCallback onCancelOrder;

  const MidtransPendingSheet({
    super.key,
    required this.orderId,
    required this.midtransOrderId,
    required this.redirectUrl,
    required this.amount,
    required this.userId,
    this.isEstimationPayment = false,
    this.onPaymentSettledOverride,
    required this.onOpenUrl,
    required this.onShowMessage,
    required this.onPaymentSuccess,
    required this.onPayLater,
    required this.onCancelOrder,
  });

  static String formatPaymentType(Map<String, dynamic> statusData) {
    final paymentType =
        (statusData['payment_type'] as String? ?? '').toLowerCase();
    final vaNumbers = statusData['va_numbers'];
    if (paymentType == 'bank_transfer' &&
        vaNumbers is List &&
        vaNumbers.isNotEmpty) {
      final bank =
          (vaNumbers.first['bank'] as String? ?? '').toUpperCase();
      if (bank.isNotEmpty) return '$bank Virtual Account (Midtrans)';
    }
    switch (paymentType) {
      case 'qris':
        return 'QRIS (Midtrans)';
      case 'gopay':
        return 'GoPay (Midtrans)';
      case 'shopeepay':
        return 'ShopeePay (Midtrans)';
      case 'credit_card':
        return 'Kartu Kredit / Debit (Midtrans)';
      case 'echannel':
        return 'Mandiri Bill / VA (Midtrans)';
      case 'permata':
        return 'Permata Virtual Account (Midtrans)';
      case 'cstore':
        final store = (statusData['store'] as String? ?? '').toUpperCase();
        return store.isNotEmpty
            ? '$store (Midtrans)'
            : 'Convenience Store (Midtrans)';
      case 'bank_transfer':
        return 'Virtual Account (Midtrans)';
      default:
        return paymentType.isNotEmpty
            ? '${paymentType.toUpperCase()} (Midtrans)'
            : 'Midtrans';
    }
  }

  @override
  State<MidtransPendingSheet> createState() => _MidtransPendingSheetState();
}

class _MidtransPendingSheetState extends State<MidtransPendingSheet>
    with WidgetsBindingObserver {
  bool _checking = false;
  bool _completed = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      _checkPaymentStatus(silent: true);
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_completed) {
      _checkPaymentStatus(silent: true);
    }
  }

  Future<void> _checkPaymentStatus({bool silent = false}) async {
    if (_checking || _completed || !mounted) return;
    setState(() => _checking = true);
    final isIndo = context.l10n.isIndonesian;

    try {
      final statusData = await MidtransService.instance
          .checkTransactionStatus(widget.midtransOrderId);
      final statusCode = statusData['status_code']?.toString() ?? '';
      final txStatus =
          (statusData['transaction_status'] as String? ?? '').toLowerCase();

      if (MidtransService.instance.isSuccess(txStatus)) {
        _completed = true;
        _pollTimer?.cancel();

        final methodLabel = MidtransPendingSheet.formatPaymentType(statusData);
        if (widget.onPaymentSettledOverride != null) {
          try {
            await widget.onPaymentSettledOverride!(methodLabel);
          } catch (e) {
            debugPrint('Error updating DB after custom midtrans success: $e');
          }
        } else {
          final client = Supabase.instance.client;
          try {
            await client
                .from('invoice')
                .update({
                  'status_bayar': 'lunas',
                  'metode_bayar': methodLabel,
                  'dibayar_pada': DateTime.now().toIso8601String(),
                })
                .eq('pesanan_id', widget.orderId);
            await client
                .from('pesanan')
                .update({'status': 'diproses'})
                .eq('id_pesanan', widget.orderId);
            await client.from('notifikasi').insert({
              'user_id': widget.userId,
              'judul':
                  'Pembayaran Berhasil! Pesanan #KTK-${widget.orderId} sedang diproses',
              'status_baca': 'belum',
            });
          } catch (e) {
            debugPrint('Error updating DB after midtrans success: $e');
          }
        }

        if (mounted) {
          widget.onPaymentSuccess(methodLabel);
        }
        return;
      }

      if (!silent && mounted) {
        if (statusCode == '404' ||
            txStatus.isEmpty ||
            MidtransService.instance.isPending(txStatus)) {
          widget.onShowMessage(
            isIndo
                ? 'Pembayaran masih menunggu konfirmasi. Silakan selesaikan pembayaran di halaman Midtrans.'
                : 'Payment is still awaiting confirmation. Please complete payment on Midtrans.',
            isError: false,
          );
        } else {
          widget.onShowMessage(
            isIndo
                ? 'Status transaksi: $txStatus'
                : 'Transaction status: $txStatus',
            isError: true,
          );
        }
      }
    } catch (e) {
      if (!silent && mounted) {
        widget.onShowMessage(
          isIndo
              ? 'Belum ada pembayaran yang terdeteksi: $e'
              : 'Payment check error: $e',
          isError: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _handleCancelOrder() async {
    if (_checking || _completed || !mounted) return;
    final isIndo = context.l10n.isIndonesian;

    final reasons = isIndo
        ? [
            'Ubah jadwal / salah pesan',
            'Kendala metode pembayaran',
            'Ingin mengganti layanan',
            'Lainnya',
          ]
        : [
            'Reschedule / booked by mistake',
            'Payment method issue',
            'Want to change service',
            'Other',
          ];

    String selectedReason = reasons.first;
    final noteController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: Text(
            isIndo ? 'Batalkan Pesanan?' : 'Cancel Order?',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isIndo
                      ? 'Apakah Anda yakin ingin membatalkan Pesanan #KTK-${widget.orderId}?'
                      : 'Are you sure you want to cancel Order #KTK-${widget.orderId}?',
                  style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
                ),
                const SizedBox(height: 12),
                Text(
                  isIndo ? 'Alasan pembatalan:' : 'Cancellation reason:',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: reasons.map((r) {
                    final selected = selectedReason == r;
                    return ChoiceChip(
                      label: Text(
                        r,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? Colors.white : const Color(0xFF334155),
                        ),
                      ),
                      selected: selected,
                      selectedColor: const Color(0xFFDC2626),
                      backgroundColor: const Color(0xFFF1F5F9),
                      showCheckmark: false,
                      side: BorderSide.none,
                      onSelected: (_) => setDialogState(() => selectedReason = r),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: isIndo
                        ? 'Catatan tambahan (opsional)...'
                        : 'Additional notes (optional)...',
                    hintStyle: const TextStyle(fontSize: 12),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.all(10),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(isIndo ? 'Kembali' : 'Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
              ),
              child: Text(
                isIndo ? 'Ya, Batalkan' : 'Yes, Cancel',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );

    final extraNote = noteController.text.trim();
    noteController.dispose();

    if (confirmed != true || !mounted) return;

    _completed = true;
    _pollTimer?.cancel();
    setState(() => _checking = true);

    try {
      final client = Supabase.instance.client;
      final fullReason =
          extraNote.isNotEmpty ? '$selectedReason ($extraNote)' : selectedReason;
      final existingRow = await client
          .from('pesanan')
          .select('catatan')
          .eq('id_pesanan', widget.orderId)
          .maybeSingle();
      final existingNote = (existingRow?['catatan'] as String?) ?? '';
      final updatedNote = existingNote.isNotEmpty
          ? '$existingNote\n[Dibatalkan Pelanggan: $fullReason]'
          : '[Dibatalkan Pelanggan: $fullReason]';

      await client
          .from('pesanan')
          .update({
            'status': 'dibatalkan',
            'catatan': updatedNote,
          })
          .eq('id_pesanan', widget.orderId);
      try {
        await client
            .from('pengguna_voucher')
            .update({
              'status': 'aktif',
              'digunakan_pada': null,
              'pesanan_id': null,
            })
            .eq('pesanan_id', widget.orderId)
            .eq('status', 'terpakai');
      } catch (_) {}
      if (mounted) widget.onCancelOrder();
    } catch (e) {
      _completed = false;
      if (mounted) {
        setState(() => _checking = false);
        widget.onShowMessage(
          isIndo
              ? 'Gagal membatalkan pesanan: $e'
              : 'Failed to cancel order: $e',
          isError: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isIndo = context.l10n.isIndonesian;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 5,
            decoration: BoxDecoration(
              color: Colors.grey.shade300,
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: const BoxDecoration(
              color: Color(0xFFEFF6FF),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.payment_rounded,
              color: Color(0xFF2563EB),
              size: 36,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            widget.isEstimationPayment
                ? (isIndo
                    ? 'Pembayaran Estimasi Biaya'
                    : 'Estimation Payment')
                : (isIndo ? 'Menunggu Pembayaran' : 'Awaiting Payment'),
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.isEstimationPayment
                ? (isIndo
                    ? 'Selesaikan pembayaran estimasi biaya via Midtrans. Setelah lunas, mitra langsung melanjutkan perbaikan.'
                    : 'Complete the estimation payment via Midtrans. Once settled, the partner will immediately proceed with repairs.')
                : (isIndo
                    ? 'Setelah selesai membayar, kembali ke aplikasi ini dan struk pembayaran akan muncul otomatis.'
                    : 'Once paid, return to this app and your payment receipt will appear automatically.'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isIndo ? 'Total Tagihan' : 'Total Amount',
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    Text(
                      _formatRupiah(widget.amount),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 16, color: Color(0xFFE2E8F0)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      isIndo ? 'ID Transaksi' : 'Transaction ID',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    Text(
                      widget.midtransOrderId,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: () => widget.onOpenUrl(widget.redirectUrl),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: Text(
                isIndo
                    ? 'Buka Halaman Pembayaran'
                    : 'Open Payment Page',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: _checking
                  ? null
                  : () => _checkPaymentStatus(silent: false),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F172A),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _checking
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.sync_rounded, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          isIndo
                              ? 'Saya Sudah Bayar'
                              : 'I Have Paid',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                onPressed: _checking ? null : widget.onPayLater,
                child: Text(
                  isIndo ? 'Selesaikan Nanti' : 'Pay Later',
                  style: const TextStyle(
                    color: Color(0xFF64748B),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!widget.isEstimationPayment) ...[
                const SizedBox(width: 12),
                TextButton(
                  onPressed: _checking ? null : _handleCancelOrder,
                  child: Text(
                    isIndo ? 'Batalkan Pesanan' : 'Cancel Order',
                    style: const TextStyle(
                      color: Color(0xFFDC2626),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
