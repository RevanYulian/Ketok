import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_localizations.dart';
import '../widgets/ketok_colors.dart';
import 'chat_screen.dart';
import 'quick_menu/quick_menu_shared.dart';

class PesananDetailScreen extends StatefulWidget {
  final Map<String, dynamic> order;
  final Future<void> Function()? onComplete;
  final bool openEstimasiOnStart;

  const PesananDetailScreen({
    super.key,
    required this.order,
    this.onComplete,
    this.openEstimasiOnStart = false,
  });

  @override
  State<PesananDetailScreen> createState() => _PesananDetailScreenState();
}

class _PesananDetailScreenState extends State<PesananDetailScreen> {
  late Map<String, dynamic> _order;
  bool _loading = false;
  RealtimeChannel? _detailRealtimeChannel;

  @override
  void initState() {
    super.initState();
    _order = Map<String, dynamic>.from(widget.order);
    _refreshDetailFromSupabase();
    _subscribeRealtime();

    if (widget.openEstimasiOnStart &&
        _isActive &&
        _order['status_persetujuan_biaya'] != 'disetujui') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _showFormEstimasiModal();
        }
      });
    }
  }

  void _subscribeRealtime() {
    final orderId = _order['id_pesanan'];
    if (orderId == null) return;
    _detailRealtimeChannel?.unsubscribe();
    _detailRealtimeChannel = Supabase.instance.client
        .channel('mitra_order_detail_$orderId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'pesanan',
          callback: (payload) {
            if (!mounted) return;
            if (payload.newRecord['id_pesanan'] == orderId ||
                payload.oldRecord['id_pesanan'] == orderId) {
              _refreshDetailFromSupabase();
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'invoice',
          callback: (payload) {
            if (!mounted) return;
            if (payload.newRecord['pesanan_id'] == orderId ||
                payload.oldRecord['pesanan_id'] == orderId) {
              _refreshDetailFromSupabase();
            }
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    _detailRealtimeChannel?.unsubscribe();
    super.dispose();
  }

  Future<void> _refreshDetailFromSupabase() async {
    final orderId = _order['id_pesanan'];
    if (orderId == null) return;
    try {
      final client = Supabase.instance.client;
      final orderRes = await client
          .from('pesanan')
          .select(
            'id_pesanan, status, status_persetujuan_biaya, biaya_kunjungan, catatan',
          )
          .eq('id_pesanan', orderId)
          .maybeSingle();

      final invoiceRes = await client
          .from('invoice')
          .select(
            'jumlah_biaya, biaya_kunjungan, biaya_jasa, biaya_sparepart, status_bayar, status_bayar_estimasi',
          )
          .eq('pesanan_id', orderId)
          .maybeSingle();

      if (mounted && orderRes != null) {
        setState(() {
          _order['status'] = orderRes['status'] ?? _order['status'];
          _order['status_persetujuan_biaya'] =
              orderRes['status_persetujuan_biaya'] ??
              _order['status_persetujuan_biaya'];
          _order['biaya_kunjungan'] =
              orderRes['biaya_kunjungan'] ??
              invoiceRes?['biaya_kunjungan'] ??
              _order['biaya_kunjungan'];
          _order['biaya_jasa'] =
              invoiceRes?['biaya_jasa'] ?? _order['biaya_jasa'];
          _order['biaya_sparepart'] =
              invoiceRes?['biaya_sparepart'] ?? _order['biaya_sparepart'];
          if (invoiceRes?['status_bayar'] != null) {
            _order['status_bayar'] = invoiceRes!['status_bayar'];
          }
          if (invoiceRes?['status_bayar_estimasi'] != null) {
            _order['status_bayar_estimasi'] =
                invoiceRes!['status_bayar_estimasi'];
          }
          if (invoiceRes?['jumlah_biaya'] != null) {
            _order['price'] = invoiceRes!['jumlah_biaya'];
          }
          if (orderRes['catatan'] != null) {
            _order['catatan'] = orderRes['catatan'];
          }
        });
      }
    } catch (_) {}
  }

  void _openChat() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          initialOrderId: _order['id_pesanan'],
          initialCustomerId: _order['pengguna_id'],
          initialCustomerName: _order['customer_name'] as String? ?? 'Pelanggan',
          initialCustomerPhotoUrl: _order['customer_photo'] as String?,
          initialServiceName: _order['category_name'] as String? ?? 'Layanan Ketok',
        ),
      ),
    );
  }

  String _formatPrice(dynamic value) {
    if (value == null) return 'Rp 0';
    final rawValue = value is num ? value : num.tryParse(value.toString());
    if (rawValue == null) return value.toString();
    final text = rawValue.round().toString();
    final formatted = text.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return 'Rp $formatted';
  }

  String _formatDate(dynamic value, {bool isIndo = true}) {
    if (value == null) return '-';
    final date = DateTime.tryParse(value.toString())?.toLocal();
    if (date == null) return value.toString();
    final months = isIndo
        ? [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'Mei',
            'Jun',
            'Jul',
            'Agu',
            'Sep',
            'Okt',
            'Nov',
            'Des',
          ]
        : [
            'Jan',
            'Feb',
            'Mar',
            'Apr',
            'May',
            'Jun',
            'Jul',
            'Aug',
            'Sep',
            'Oct',
            'Nov',
            'Dec',
          ];
    final day = date.day.toString().padLeft(2, '0');
    final month = months[date.month - 1];
    final year = date.year;
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '$day $month $year, $hour:$minute WIB (${isIndo ? "Layanan Harian Penuh" : "Full-Day Service"})';
  }

  String _statusLabel(String status, {bool isIndo = true}) {
    switch (status) {
      case 'diproses':
        return isIndo ? 'Diproses' : 'In Progress';
      case 'menuju_lokasi':
        return isIndo ? 'Menuju Lokasi' : 'En Route';
      case 'dikerjakan':
        return isIndo ? 'Dalam Pengerjaan' : 'Working';
      case 'selesai':
        return isIndo ? 'Selesai' : 'Completed';
      case 'dibatalkan':
        return isIndo ? 'Dibatalkan' : 'Cancelled';
      default:
        return isIndo ? 'Menunggu Konfirmasi' : 'Awaiting Confirmation';
    }
  }

  Color _statusColor(String status) {
    if (status == 'selesai') return const Color(0xFF059669);
    if (status == 'dibatalkan') return const Color(0xFF64748B);
    return KetokColors.darkPrimary;
  }

  bool get _isActive =>
      !{'selesai', 'dibatalkan'}.contains((_order['status'] as String? ?? ''));

  bool get _canCancel =>
      ['mencari_mitra', 'diproses', 'menuju_lokasi'].contains(
        (_order['status'] as String? ?? ''),
      );

  Future<void> _completeOrder() async {
    final orderId = _order['id_pesanan'];
    if (orderId == null || _loading) return;
    final isIndo = context.l10n.isIndonesian;

    setState(() => _loading = true);
    try {
      final client = Supabase.instance.client;
      final authUser = client.auth.currentUser;
      if (authUser == null) {
        throw Exception(
          isIndo ? 'Sesi login tidak ditemukan.' : 'Login session not found.',
        );
      }

      final profile = await client
          .from('users')
          .select('id_user')
          .eq('auth_uid', authUser.id)
          .maybeSingle();
      final mitraId = profile?['id_user'];
      if (mitraId == null) {
        throw Exception(
          isIndo
              ? 'Profil Mitra tidak ditemukan.'
              : 'Partner profile not found.',
        );
      }

      final updated = await client
          .from('pesanan')
          .update({'status': 'selesai'})
          .eq('id_pesanan', orderId)
          .eq('mitra_id', mitraId)
          .neq('status', 'selesai')
          .neq('status', 'dibatalkan')
          .select('id_pesanan');
      if (updated.isEmpty) {
        throw Exception(
          isIndo
              ? 'Pesanan tidak dapat diselesaikan.'
              : 'Order could not be completed.',
        );
      }

      await client
          .from('invoice')
          .update({'status_bayar': 'lunas'})
          .eq('pesanan_id', orderId);

      final customerId = _order['pengguna_id'];
      if (customerId != null) {
        try {
          await client.from('notifikasi').insert({
            'user_id': customerId,
            'judul': 'Pesanan #KTK-$orderId telah diselesaikan oleh Mitra.',
            'status_baca': 'belum',
          });
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _order['status'] = 'selesai';
        _order['status_bayar'] = 'lunas';
        _loading = false;
      });
      if (widget.onComplete != null) {
        await widget.onComplete!();
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isIndo
                ? 'Pesanan berhasil diselesaikan.'
                : 'Order completed successfully.',
          ),
        ),
      );
      Navigator.pop(context);
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isIndo
                ? 'Pesanan gagal diselesaikan: $error'
                : 'Failed to complete order: $error',
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _cancelOrder() async {
    final orderId = _order['id_pesanan'];
    if (orderId == null || _loading) return;

    final isIndo = context.l10n.isIndonesian;
    final reasons = isIndo
        ? [
            'Jadwal bentrok / berhalangan',
            'Lokasi di luar jangkauan',
            'Kendala peralatan / teknis',
            'Lainnya',
          ]
        : [
            'Schedule conflict / unavailable',
            'Location out of coverage area',
            'Equipment / technical issue',
            'Other',
          ];

    String selectedReason = reasons.first;
    final noteController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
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
                      ? 'Pesanan #$orderId akan dibatalkan dan pelanggan akan diberi notifikasi.'
                      : 'Order #$orderId will be cancelled and the customer will be notified.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF475569),
                    height: 1.4,
                  ),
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
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected
                              ? Colors.white
                              : const Color(0xFF334155),
                        ),
                      ),
                      selected: selected,
                      selectedColor: const Color(0xFFDC2626),
                      backgroundColor: const Color(0xFFF1F5F9),
                      showCheckmark: false,
                      side: BorderSide.none,
                      onSelected: (_) =>
                          setDialogState(() => selectedReason = r),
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
              child: Text(isIndo ? 'Kembali' : 'Keep Order'),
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

    if (confirmed != true) return;

    setState(() => _loading = true);
    try {
      final client = Supabase.instance.client;
      final fullReason =
          extraNote.isNotEmpty ? '$selectedReason ($extraNote)' : selectedReason;
      final existingNote = _order['catatan'] as String? ?? '';
      final updatedNote = existingNote.isNotEmpty
          ? '$existingNote\n[Dibatalkan Mitra: $fullReason]'
          : '[Dibatalkan Mitra: $fullReason]';

      await client
          .from('pesanan')
          .update({
            'status': 'dibatalkan',
            'catatan': updatedNote,
          })
          .eq('id_pesanan', orderId);

      // Kembalikan voucher promo pelanggan jika ada yang terpakai
      try {
        await client
            .from('pengguna_voucher')
            .update({
              'status': 'aktif',
              'digunakan_pada': null,
              'pesanan_id': null,
            })
            .eq('pesanan_id', orderId)
            .eq('status', 'terpakai');
      } catch (_) {}

      final customerId = _order['pengguna_id'];
      if (customerId != null) {
        try {
          await client.from('notifikasi').insert({
            'user_id': customerId,
            'judul':
                'Pesanan #KTK-$orderId dibatalkan oleh mitra: $fullReason',
            'status_baca': 'belum',
          });
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _order['status'] = 'dibatalkan';
        _order['catatan'] = updatedNote;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isIndo
                ? 'Pesanan #$orderId berhasil dibatalkan.'
                : 'Order #$orderId cancelled successfully.',
          ),
          backgroundColor: const Color(0xFF0F172A),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isIndo
                ? 'Gagal membatalkan pesanan: $e'
                : 'Failed to cancel order: $e',
          ),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  num _getVisitCost() {
    final v = _order['biaya_kunjungan'];
    if (v is num) return v;
    if (v != null) {
      final parsed = num.tryParse(v.toString());
      if (parsed != null) return parsed;
    }
    final p = _order['price'];
    if (p is num) return p;
    return 50000;
  }

  num _getJasaCost() {
    final v = _order['biaya_jasa'];
    if (v is num) return v;
    if (v != null) return num.tryParse(v.toString()) ?? 0;
    return 0;
  }

  num _getSparepartCost() {
    final v = _order['biaya_sparepart'];
    if (v is num) return v;
    if (v != null) return num.tryParse(v.toString()) ?? 0;
    return 0;
  }

  void _showFormEstimasiModal() {
    final isIndo = context.l10n.isIndonesian;
    final visitCost = _getVisitCost();
    final initialJasa = _getJasaCost();
    final initialSparepart = _getSparepartCost();

    final jasaController = TextEditingController(
      text: initialJasa > 0 ? initialJasa.round().toString() : '',
    );
    final sparepartController = TextEditingController(
      text: initialSparepart > 0 ? initialSparepart.round().toString() : '',
    );
    final rincianController = TextEditingController();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        num curJasa = initialJasa;
        num curSparepart = initialSparepart;

        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            final totalBiaya = visitCost + curJasa + curSparepart;

            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: MediaQuery.of(modalContext).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 5,
                        decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: KetokColors.surfaceLow,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Icon(
                            Icons.request_quote_rounded,
                            color: KetokColors.darkPrimary,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isIndo ? 'Form Estimasi Biaya' : 'Cost Estimation Form',
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: KetokColors.darkPrimary,
                                ),
                              ),
                              Text(
                                isIndo
                                    ? 'Kirim rincian biaya setelah pemeriksaan di lokasi'
                                    : 'Send cost details after on-site inspection',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.directions_car_filled_outlined,
                            size: 20,
                            color: Color(0xFF64748B),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              isIndo
                                  ? 'Biaya Kunjungan (Sudah Disepakati)'
                                  : 'Call-out Fee (Agreed)',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF334155),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            _formatPrice(visitCost),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: KetokColors.darkPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      isIndo ? 'Biaya Jasa / Pengerjaan *' : 'Service / Labor Fee *',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: KetokColors.darkPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: jasaController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        prefixText: 'Rp ',
                        prefixStyle: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: KetokColors.darkPrimary,
                        ),
                        hintText: isIndo ? 'Contoh: 150000' : 'e.g.: 150000',
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                      onChanged: (val) {
                        setModalState(() {
                          curJasa = num.tryParse(val) ?? 0;
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isIndo
                          ? 'Biaya Sparepart / Material (Opsional)'
                          : 'Spare Parts / Materials Fee (Optional)',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: KetokColors.darkPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: sparepartController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        prefixText: 'Rp ',
                        prefixStyle: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: KetokColors.darkPrimary,
                        ),
                        hintText: isIndo
                            ? '0 jika tidak ada pergantian komponen'
                            : '0 if no component replacement',
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                      onChanged: (val) {
                        setModalState(() {
                          curSparepart = num.tryParse(val) ?? 0;
                        });
                      },
                    ),
                    const SizedBox(height: 14),
                    Text(
                      isIndo
                          ? 'Rincian Kerusakan & Komponen'
                          : 'Damage & Component Details',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: KetokColors.darkPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextFormField(
                      controller: rincianController,
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: isIndo
                            ? 'Contoh: Penggantian kapasitor 25uF & tambah freon AC'
                            : 'e.g.: Replace capacitor 25uF & add AC refrigerant',
                        filled: true,
                        fillColor: const Color(0xFFF8FAFC),
                        contentPadding: const EdgeInsets.all(14),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFCBD5E1),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: const BorderSide(
                            color: Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: KetokColors.surfaceLow,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: KetokColors.borderColor),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isIndo ? 'Kunjungan' : 'Visit',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF475569),
                                ),
                              ),
                              Text(
                                _formatPrice(visitCost),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isIndo ? 'Jasa Perbaikan' : 'Service Labor',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF475569),
                                ),
                              ),
                              Text(
                                _formatPrice(curJasa),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isIndo ? 'Sparepart/Bahan' : 'Spare Parts/Materials',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF475569),
                                ),
                              ),
                              Text(
                                _formatPrice(curSparepart),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const Divider(height: 16, color: Color(0xFFCBD5E1)),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                isIndo ? 'Total Estimasi Biaya' : 'Total Estimated Cost',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w800,
                                  color: KetokColors.darkPrimary,
                                ),
                              ),
                              Text(
                                _formatPrice(totalBiaya),
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                  color: KetokColors.darkPrimary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _loading
                            ? null
                            : () async {
                                if (curJasa <= 0) {
                                  ScaffoldMessenger.of(
                                    modalContext,
                                  ).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        isIndo
                                            ? 'Biaya jasa harus diisi lebih dari Rp 0.'
                                            : 'Labor fee must be greater than Rp 0.',
                                      ),
                                    ),
                                  );
                                  return;
                                }

                                Navigator.pop(modalContext);
                                await _submitEstimasi(
                                  visitCost: visitCost,
                                  jasaCost: curJasa,
                                  sparepartCost: curSparepart,
                                  totalBiaya: totalBiaya,
                                  rincian: rincianController.text.trim(),
                                );
                              },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: KetokColors.darkPrimary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        icon: const Icon(Icons.send_rounded),
                        label: Text(
                          isIndo ? 'Kirim Estimasi ke Pelanggan' : 'Send Estimation to Customer',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _submitEstimasi({
    required num visitCost,
    required num jasaCost,
    required num sparepartCost,
    required num totalBiaya,
    required String rincian,
  }) async {
    final isIndo = context.l10n.isIndonesian;
    setState(() => _loading = true);

    try {
      final client = Supabase.instance.client;
      final orderId = _order['id_pesanan'];
      final customerId = _order['pengguna_id'];

      String existingCatatan = _order['catatan'] as String? ?? '';
      if (rincian.isNotEmpty) {
        existingCatatan += '\nEstimasi Perbaikan: $rincian';
      }

      // 1. Update tabel pesanan
      await client.from('pesanan').update({
        'status_persetujuan_biaya': 'menunggu_persetujuan',
        'catatan': existingCatatan,
      }).eq('id_pesanan', orderId);

      // 2. Update tabel invoice & reset status pembayaran estimasi bila tarif berubah
      final estPayStatus = (jasaCost + sparepartCost) > 0 ? 'belum' : 'lunas';
      await client.from('invoice').update({
        'biaya_kunjungan': visitCost,
        'biaya_jasa': jasaCost,
        'biaya_sparepart': sparepartCost,
        'jumlah_biaya': totalBiaya,
        'status_bayar_estimasi': estPayStatus,
        'estimasi_midtrans_order_id': null,
        'estimasi_midtrans_redirect_url': null,
      }).eq('pesanan_id', orderId);

      // 3. Kirim notifikasi ke pelanggan
      if (customerId != null) {
        try {
          await client.from('notifikasi').insert({
            'user_id': customerId,
            'judul':
                'Mitra mengirim estimasi biaya perbaikan: ${_formatPrice(totalBiaya)}. Silakan periksa, setujui, dan bayar via Midtrans.',
            'status_baca': 'belum',
          });
        } catch (_) {}
      }

      if (!mounted) return;
      setState(() {
        _order['status_persetujuan_biaya'] = 'menunggu_persetujuan';
        _order['status_bayar_estimasi'] = estPayStatus;
        _order['biaya_kunjungan'] = visitCost;
        _order['biaya_jasa'] = jasaCost;
        _order['biaya_sparepart'] = sparepartCost;
        _order['price'] = totalBiaya;
        if (rincian.isNotEmpty) {
          _order['catatan'] = existingCatatan;
        }
        _loading = false;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: const Color(0xFF059669),
          content: Text(isIndo ? 'Estimasi biaya berhasil dikirim ke pelanggan!' : 'Cost estimate sent successfully to customer!'),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: Colors.red,
          content: Text(isIndo ? 'Gagal mengirim estimasi: $error' : 'Failed to send estimate: $error'),
        ),
      );
    }
  }

  Widget _buildQuotationStatusCard(bool isIndo) {
    final statusPersetujuan =
        _order['status_persetujuan_biaya'] as String? ?? 'menunggu_estimasi';
    final visitCost = _getVisitCost();
    final jasaCost = _getJasaCost();
    final sparepartCost = _getSparepartCost();
    final totalCost = visitCost + jasaCost + sparepartCost;

    if (statusPersetujuan == 'menunggu_persetujuan') {
      return Container(
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: KetokColors.surfaceLow,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: KetokColors.borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.hourglass_top_rounded,
                  color: KetokColors.darkPrimary,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  isIndo
                      ? 'Estimasi Terkirim - Menunggu Persetujuan'
                      : 'Estimate Sent - Pending Approval',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                    color: KetokColors.darkPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              isIndo
                  ? 'Menunggu konfirmasi pelanggan terhadap total estimasi biaya berikut:'
                  : 'Awaiting customer confirmation for the following cost estimate:',
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: KetokColors.borderColor),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isIndo ? 'Biaya Kunjungan' : 'Call-out Fee',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      Text(
                        _formatPrice(visitCost),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isIndo ? 'Jasa Perbaikan' : 'Service Labor',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      Text(
                        _formatPrice(jasaCost),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isIndo ? 'Sparepart/Komponen' : 'Spare Parts/Components',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      Text(
                        _formatPrice(sparepartCost),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 14, color: Color(0xFFE2E8F0)),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        isIndo ? 'Total Estimasi' : 'Total Estimate',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                          color: KetokColors.darkPrimary,
                        ),
                      ),
                      Text(
                        _formatPrice(totalCost),
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                          color: KetokColors.darkPrimary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (statusPersetujuan == 'disetujui') {
      return Container(
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFA7F3D0)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFF059669),
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isIndo
                        ? 'Estimasi Biaya Disetujui & Lunas'
                        : 'Estimate Approved & Paid',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: Color(0xFF065F46),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isIndo
                        ? 'Pelanggan telah menyetujui & melunasi total biaya ${_formatPrice(totalCost)} via Midtrans. Anda dapat melanjutkan dan menyelesaikan perbaikan.'
                        : 'Customer has approved and paid total cost of ${_formatPrice(totalCost)} via Midtrans. You can proceed to complete the repair.',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF047857),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    if (statusPersetujuan == 'ditolak') {
      return Container(
        margin: const EdgeInsets.only(bottom: 18),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF2F2),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFFECACA)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.cancel_rounded, color: Color(0xFFDC2626), size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isIndo
                        ? 'Estimasi Biaya Ditolak Pelanggan'
                        : 'Cost Estimate Declined by Customer',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      color: Color(0xFF991B1B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isIndo
                        ? 'Pelanggan tidak menyetujui estimasi biaya sebelumnya. Anda dapat berdiskusi via Chat atau mengirim ulang estimasi baru.'
                        : 'Customer declined the previous cost estimate. You can discuss via Chat or resend a new estimate.',
                    style: const TextStyle(fontSize: 12, color: Color(0xFFB91C1C)),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    // Default: menunggu_estimasi
    return Container(
      margin: const EdgeInsets.only(bottom: 18),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: KetokColors.surfaceLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: KetokColors.borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            color: KetokColors.darkPrimary,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isIndo ? 'Tahap Pemeriksaan Unit' : 'Unit Inspection Phase',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: KetokColors.darkPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isIndo
                      ? 'Cek kondisi di lokasi pelanggan, lalu gunakan tombol "Kirim Estimasi" di bawah untuk mengajukan rincian biaya pengerjaan.'
                      : 'Check condition at customer site, then use "Send Estimate" below to submit service cost details.',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isIndo = l10n.isIndonesian;

    final status = _order['status'] as String? ?? '';
    final rawCategoryName = _order['category_name'] as String? ?? (isIndo ? 'Pesanan' : 'Order');
    final title = extractServiceName(_order['catatan'] as String?, rawCategoryName);
    final customer = _order['customer_name'] as String? ?? (isIndo ? 'Pelanggan' : 'Customer');
    final location = _order['lokasi'] as String? ?? (isIndo ? 'Lokasi belum tersedia' : 'Location not available');
    final date = _formatDate(_order['jadwal'], isIndo: isIndo);
    final price = _formatPrice(_order['price']);
    final note = _order['catatan'] as String? ?? '';
    final statusPersetujuan =
        _order['status_persetujuan_biaya'] as String? ?? 'menunggu_estimasi';
    final isApproved = statusPersetujuan == 'disetujui';

    return Scaffold(
      backgroundColor: KetokColors.bgColor,
      appBar: AppBar(
        title: Text(isIndo ? 'Detail Pesanan' : 'Order Details'),
        centerTitle: true,
        backgroundColor: Colors.white,
        foregroundColor: KetokColors.darkPrimary,
        surfaceTintColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _refreshDetailFromSupabase,
          color: KetokColors.darkPrimary,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
            child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_order['status_bayar'] == 'menunggu' &&
                  (_order['status'] as String? ?? '') != 'dibatalkan') ...[
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.payments_outlined,
                        color: Color(0xFFD97706),
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          isIndo
                              ? 'Pelanggan belum menyelesaikan pembayaran kunjungan. Tunggu status pembayaran lunas sebelum menuju lokasi.'
                              : 'Customer has not completed payment yet. Wait until paid before heading to the location.',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF92400E),
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: const Color(0xFFE5E7EB)),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0D000000),
                      blurRadius: 10,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: const Color(0xFFEEF2FF),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.receipt_long_rounded,
                            color: KetokColors.darkPrimary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${isIndo ? "Pesanan" : "Order"} #${_order['id_pesanan'] ?? '-'}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _statusColor(status).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        _statusLabel(status, isIndo: isIndo),
                        style: TextStyle(
                          color: _statusColor(status),
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _buildQuotationStatusCard(isIndo),
              _infoSection(
                title: isIndo ? 'Informasi Pelanggan & Biaya' : 'Customer & Cost Information',
                items: [
                  _infoRow(Icons.person_outline_rounded, isIndo ? 'Pemesan' : 'Customer', customer),
                  _infoRow(Icons.location_on_outlined, isIndo ? 'Lokasi' : 'Location', location),
                  _infoRow(Icons.calendar_month_rounded, isIndo ? 'Jadwal' : 'Schedule', date),
                  _infoRow(
                    Icons.payments_outlined,
                    isApproved ? (isIndo ? 'Total Biaya' : 'Total Cost') : (isIndo ? 'Biaya Kunjungan' : 'Call-out Fee'),
                    price,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _openChat,
                  icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                  label: Text(
                    isIndo ? 'Hubungi Pelanggan via Chat' : 'Chat with Customer',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: KetokColors.darkPrimary,
                    side: const BorderSide(color: KetokColors.darkPrimary),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              _infoSection(
                title: isIndo ? 'Catatan & Rincian' : 'Notes & Details',
                items: [
                  if (note.isNotEmpty)
                    _infoRow(Icons.notes_rounded, isIndo ? 'Catatan' : 'Notes', note)
                  else
                    _infoRow(
                      Icons.notes_rounded,
                      isIndo ? 'Catatan' : 'Notes',
                      isIndo ? 'Tidak ada catatan tambahan' : 'No additional notes',
                    ),
                ],
              ),
              const SizedBox(height: 22),
              if (_isActive)
                Column(
                  children: [
                    if (!isApproved) ...[
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _loading ? null : _showFormEstimasiModal,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: KetokColors.darkPrimary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.request_quote_outlined),
                          label: Text(
                            statusPersetujuan == 'menunggu_persetujuan'
                                ? (isIndo ? 'Ubah Estimasi Biaya' : 'Edit Cost Estimate')
                                : (statusPersetujuan == 'ditolak'
                                    ? (isIndo ? 'Kirim Ulang Estimasi Biaya' : 'Resend Cost Estimate')
                                    : (isIndo ? 'Kirim Estimasi & Minta Persetujuan' : 'Send Estimate & Request Approval')),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ] else ...[
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _loading ? null : _completeOrder,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: KetokColors.darkPrimary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          icon: const Icon(Icons.check_circle_outline_rounded),
                          label: Text(
                            isIndo ? 'Selesaikan Pesanan' : 'Complete Order',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ],
                    if (_canCancel) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _loading ? null : _cancelOrder,
                          icon: const Icon(Icons.cancel_outlined, size: 18),
                          label: Text(
                            isIndo ? 'Batalkan Pesanan' : 'Cancel Order',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFDC2626),
                            side: const BorderSide(color: Color(0xFFFCA5A5)),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: KetokColors.darkPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      side: const BorderSide(color: Color(0xFFE2E8F0)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.close_rounded),
                    label: Text(
                      isIndo ? 'Tutup' : 'Close',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  }

  Widget _infoSection({required String title, required List<Widget> items}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE5E7EB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: KetokColors.darkPrimary,
            ),
          ),
          const SizedBox(height: 12),
          ...items,
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: const Color(0xFF64748B)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
