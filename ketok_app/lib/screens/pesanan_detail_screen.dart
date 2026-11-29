import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_localizations.dart';
import '../services/ketok_order_repository.dart';
import '../utils/order_reorder_helper.dart';
import '../widgets/ketok_colors.dart';
import '../widgets/midtrans_payment_sheet.dart';
import 'chat_screen.dart';
import 'estimasi_detail_screen.dart';

class PesananDetailScreen extends StatefulWidget {
  final KetokOrder order;
  final VoidCallback? onRefresh;

  const PesananDetailScreen({
    super.key,
    required this.order,
    this.onRefresh,
  });

  @override
  State<PesananDetailScreen> createState() => _PesananDetailScreenState();
}

class _PesananDetailScreenState extends State<PesananDetailScreen> {
  late KetokOrder _order;
  RealtimeChannel? _detailRealtimeChannel;
  bool _cancelling = false;

  bool get _canCancel =>
      ['mencari_mitra', 'diproses', 'menuju_lokasi'].contains(_order.status);

  @override
  void initState() {
    super.initState();
    _order = widget.order;
    _refreshOrder();
    _subscribeRealtime();
  }

  void _subscribeRealtime() {
    final orderId = _order.id;
    if (orderId == null) return;
    _detailRealtimeChannel = Supabase.instance.client
        .channel('pelanggan_order_detail_$orderId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'pesanan',
          callback: (payload) {
            debugPrint('Realtime order detail changed: ${payload.eventType}');
            if (mounted) _refreshOrder();
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    _detailRealtimeChannel?.unsubscribe();
    super.dispose();
  }

  Future<void> _refreshOrder() async {
    final orderId = _order.id;
    if (orderId == null) return;

    try {
      final client = Supabase.instance.client;
      final orderRow = await client
          .from('pesanan')
          .select()
          .eq('id_pesanan', orderId)
          .maybeSingle();

      if (orderRow == null) return;

      final invRow = await client
          .from('invoice')
          .select()
          .eq('pesanan_id', orderId)
          .maybeSingle();

      final ulasRow = await client
          .from('ulasan')
          .select('id_ulasan, pesanan_id, rating, komentar')
          .eq('pesanan_id', orderId)
          .maybeSingle();

      Map<int, String> mitraNames = {};
      Map<int, String?> mitraPhotos = {};
      String? servicePhotoUrl = _order.servicePhotoUrl;
      final mId = orderRow['mitra_id'];
      if (mId is int) {
        final mRow = await client
            .from('users')
            .select('id_user,nama,foto_profil')
            .eq('id_user', mId)
            .maybeSingle();
        if (mRow != null) {
          mitraNames[mId] = mRow['nama'] as String? ?? 'Mitra Ketok';
          mitraPhotos[mId] = mRow['foto_profil'] as String?;
        }
        try {
          final lRows = await client
              .from('mitra_layanan')
              .select('mitra_id, katagori_id, nama_jasa, foto_url')
              .eq('mitra_id', mId);
          final note = orderRow['catatan'] as String?;
          final orderTitle = note?.isNotEmpty == true
              ? note!.split('\n').first.replaceFirst('Jasa: ', '').trim()
              : '';
          servicePhotoUrl = KetokOrderRepository.resolveServicePhotoUrl(
            lRows.map((e) => Map<String, dynamic>.from(e)).toList(),
            mitraId: mId,
            categoryId: orderRow['katagori_id'] is int
                ? orderRow['katagori_id'] as int
                : null,
            orderTitle: orderTitle,
          );
        } catch (_) {}
      }

      final updated = KetokOrder.fromMap(
        orderRow,
        mitraNames,
        mitraPhotos: mitraPhotos,
        servicePhotoUrl: servicePhotoUrl,
        invoice: invRow,
        ulasan: ulasRow,
      );

      if (mounted) {
        setState(() {
          _order = updated;
        });
      }
    } catch (_) {}
  }

  String _formatPrice(num value) {
    final text = value.round().toString();
    final formatted = text.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return 'Rp $formatted';
  }

  String _formatDate(String? raw, {bool isIndo = true}) {
    if (raw == null || raw.isEmpty) return '-';
    final date = DateTime.tryParse(raw)?.toLocal();
    if (date == null) return raw;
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
    return '$day $month $year, $hour:$minute ${isIndo ? 'WIB' : 'UTC+7'} (${isIndo ? 'Layanan Harian Penuh' : 'Full-Day Service'})';
  }

  Color get _statusColor {
    if (_order.isUnpaid) return const Color(0xFFD97706);
    switch (_order.status) {
      case 'selesai':
        return KetokColors.success;
      case 'dibatalkan':
        return const Color(0xFFDC2626);
      case 'menuju_lokasi':
        return const Color(0xFF2563EB);
      case 'diproses':
      case 'dikerjakan':
        return const Color(0xFFD97706);
      default:
        return KetokColors.primary;
    }
  }

  IconData get _statusIcon {
    if (_order.isUnpaid) return Icons.payments_outlined;
    switch (_order.status) {
      case 'selesai':
        return Icons.check_circle_rounded;
      case 'dibatalkan':
        return Icons.cancel_rounded;
      case 'menuju_lokasi':
        return Icons.near_me_rounded;
      case 'diproses':
      case 'dikerjakan':
        return Icons.handyman_rounded;
      default:
        return Icons.access_time_rounded;
    }
  }

  void _openChat() {
    if (_order.mitraId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Mitra belum ditentukan. Anda dapat melakukan chat setelah mitra menerima pesanan.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          initialMitraName: _order.mitraName,
          initialMitraPhotoUrl: _order.mitraPhotoUrl,
          initialServiceName: _order.title,
          initialOrderId: _order.id,
          initialMitraId: _order.mitraId,
        ),
      ),
    );
  }

  Future<void> _openEstimasiDetail() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EstimasiDetailScreen(
          order: _order,
          onRefresh: () {
            _refreshOrder();
            widget.onRefresh?.call();
          },
        ),
      ),
    );
    _refreshOrder();
  }

  void _showReviewModal({bool isEditing = false}) {
    final l10n = context.l10n;
    final isIndo = l10n.isIndonesian;
    int selectedRating = _order.rating ?? 5;
    final commentController = TextEditingController(
      text: _order.ulasanKomentar ?? '',
    );
    bool isSubmitting = false;

    final ratingLabels = isIndo
        ? [
            '',
            'Sangat Kurang Memuaskan',
            'Kurang Baik',
            'Cukup Baik',
            'Bagus & Rapi',
            'Sangat Puas & Rekomended!',
          ]
        : [
            '',
            'Very Unsatisfactory',
            'Poor',
            'Fair',
            'Good & Neat',
            'Highly Satisfied & Recommended!',
          ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalContext) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(modalContext).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF3C7),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.star_rounded,
                      color: Color(0xFFD97706),
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEditing
                              ? (isIndo ? 'Ubah Ulasan Layanan' : 'Edit Service Review')
                              : (isIndo ? 'Beri Rating & Ulasan' : 'Leave Rating & Review'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _order.mitraName,
                          style: const TextStyle(
                            fontSize: 13,
                            color: KetokColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Center(
                child: Text(
                  isIndo ? 'Bagaimana kualitas layanan mitra ini?' : 'How was the service quality of this partner?',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: List.generate(5, (index) {
                    final starIndex = index + 1;
                    return IconButton(
                      onPressed: () {
                        setModalState(() {
                          selectedRating = starIndex;
                        });
                      },
                      iconSize: 42,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      icon: Icon(
                        starIndex <= selectedRating
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: starIndex <= selectedRating
                            ? Colors.amber
                            : const Color(0xFFCBD5E1),
                      ),
                    );
                  }),
                ),
              ),
              Center(
                child: Text(
                  ratingLabels[selectedRating],
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFD97706),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                isIndo ? 'Ulasan Anda (Opsional)' : 'Your Review (Optional)',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: commentController,
                maxLines: 3,
                decoration: InputDecoration(
                  hintText: isIndo
                      ? 'Tuliskan pengalaman Anda mengenai ketepatan waktu, kerapian, dan kualitas kerja mitra...'
                      : 'Share your experience regarding punctuality, neatness, and quality of work...',
                  hintStyle: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
                  filled: true,
                  fillColor: const Color(0xFFF8F9FB),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: KetokColors.primary),
                  ),
                  contentPadding: const EdgeInsets.all(14),
                ),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          if (selectedRating < 1) return;
                          setModalState(() => isSubmitting = true);

                          try {
                            final client = Supabase.instance.client;
                            final orderId = _order.id;
                            if (orderId == null) {
                              throw Exception(isIndo ? 'ID pesanan tidak valid.' : 'Invalid order ID.');
                            }

                            final comment = commentController.text.trim();

                            if (_order.hasReviewed && _order.idUlasan != null) {
                              await client.from('ulasan').update({
                                'rating': selectedRating,
                                'komentar': comment,
                              }).eq('id_ulasan', _order.idUlasan!);
                            } else {
                              await client.from('ulasan').insert({
                                'pesanan_id': orderId,
                                'rating': selectedRating,
                                'komentar': comment,
                              });
                            }

                            if (!modalContext.mounted) return;
                            Navigator.pop(modalContext);

                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: const Color(0xFF15803D),
                                  content: Text(
                                    isIndo
                                        ? 'Terima kasih! Ulasan Anda berhasil disimpan.'
                                        : 'Thank you! Your review has been saved.',
                                  ),
                                ),
                              );
                              _refreshOrder();
                              widget.onRefresh?.call();
                            }
                          } catch (e) {
                            setModalState(() => isSubmitting = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  backgroundColor: Colors.red,
                                  content: Text(
                                    isIndo ? 'Gagal mengirim ulasan: $e' : 'Failed to submit review: $e',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: KetokColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: isSubmitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : Text(
                          isEditing
                              ? (isIndo ? 'Perbarui Ulasan' : 'Update Review')
                              : (isIndo ? 'Kirim Ulasan' : 'Submit Review'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showTrackingTimelineModal() {
    final l10n = context.l10n;
    final isIndo = l10n.isIndonesian;
    final status = _order.status;
    final approval = _order.approvalStatus;

    int currentStep = 1;
    if (status == 'selesai') {
      currentStep = 5;
    } else if (status == 'dikerjakan') {
      currentStep = 4;
    } else if (approval == 'menunggu_persetujuan' || approval == 'disetujui') {
      currentStep = 3;
    } else if (status == 'menuju_lokasi' || status == 'diproses') {
      currentStep = 2;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFE2E8F0),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.timeline_rounded, color: Color(0xFF2563EB), size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isIndo ? 'Status Pengerjaan' : 'Work Progress Status',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${isIndo ? 'Nomor Pesanan' : 'Order Number'}: ${_order.invoice}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: KetokColors.textMuted,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            _buildTimelineStep(
              stepNumber: 1,
              title: isIndo ? 'Pesanan Dikonfirmasi' : 'Order Confirmed',
              description: isIndo
                  ? 'Pesanan telah dibuat dan masuk ke sistem mitra.'
                  : 'Order has been created and received by the partner.',
              isCompleted: currentStep > 1,
              isActive: currentStep == 1,
              isLast: false,
            ),
            _buildTimelineStep(
              stepNumber: 2,
              title: isIndo ? 'Mitra Menuju Lokasi' : 'Partner En Route',
              description: currentStep >= 2
                  ? (isIndo
                      ? 'Mitra teknisi sedang bersiap atau dalam perjalanan ke alamat Anda.'
                      : 'The technician is preparing or on the way to your address.')
                  : (isIndo
                      ? 'Mitra akan segera berangkat ke lokasi pengerjaan.'
                      : 'Partner will depart to the work location shortly.'),
              isCompleted: currentStep > 2,
              isActive: currentStep == 2,
              isLast: false,
            ),
            _buildTimelineStep(
              stepNumber: 3,
              title: isIndo ? 'Pemeriksaan & Estimasi Biaya' : 'Inspection & Cost Estimate',
              description: approval == 'menunggu_persetujuan'
                  ? (isIndo
                      ? 'Teknisi telah mengajukan rincian estimasi biaya untuk disetujui.'
                      : 'The technician has submitted a cost estimate for approval.')
                  : (isIndo
                      ? 'Pemeriksaan kendala di tempat & kalkulasi biaya suku cadang/jasa.'
                      : 'On-site issue inspection & calculation of parts/labor costs.'),
              isCompleted: currentStep > 3,
              isActive: currentStep == 3,
              isLast: false,
            ),
            _buildTimelineStep(
              stepNumber: 4,
              title: isIndo ? 'Pengerjaan Servis' : 'Service Work',
              description: isIndo
                  ? 'Teknisi melakukan perbaikan dan pengujian perangkat.'
                  : 'The technician is carrying out repairs and equipment testing.',
              isCompleted: currentStep > 4,
              isActive: currentStep == 4,
              isLast: false,
            ),
            _buildTimelineStep(
              stepNumber: 5,
              title: isIndo ? 'Pesanan Selesai' : 'Order Completed',
              description: isIndo
                  ? 'Pengerjaan tuntas dan pelanggan dapat memberikan penilaian.'
                  : 'Work completed and customer can leave a review.',
              isCompleted: currentStep == 5,
              isActive: false,
              isLast: true,
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(modalContext),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF171717),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(isIndo ? 'Tutup' : 'Close', style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTimelineStep({
    required int stepNumber,
    required String title,
    required String description,
    required bool isCompleted,
    required bool isActive,
    required bool isLast,
  }) {
    final color = isCompleted
        ? const Color(0xFF16A34A)
        : isActive
            ? const Color(0xFF2563EB)
            : const Color(0xFF94A3B8);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isCompleted
                    ? const Color(0xFF16A34A)
                    : isActive
                        ? const Color(0xFF2563EB)
                        : Colors.white,
                border: Border.all(
                  color: color,
                  width: 2,
                ),
              ),
              child: Center(
                child: isCompleted
                    ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                    : Text(
                        '$stepNumber',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: isActive ? Colors.white : const Color(0xFF94A3B8),
                        ),
                      ),
              ),
            ),
            if (!isLast)
              Container(
                width: 2,
                height: 44,
                color: isCompleted ? const Color(0xFF16A34A) : const Color(0xFFE2E8F0),
              ),
          ],
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isCompleted || isActive
                        ? const Color(0xFF0F172A)
                        : const Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _confirmCompleteOrder() async {
    final orderId = _order.id;
    if (orderId == null) return;

    final l10n = context.l10n;
    final isIndo = l10n.isIndonesian;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          isIndo ? 'Konfirmasi Pekerjaan Selesai' : 'Confirm Work Completed',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        content: Text(
          isIndo
              ? 'Pastikan teknisi telah menyelesaikan perbaikan bodi mobil dengan baik sesuai pesanan. Setelah Anda mengonfirmasi selesai, pesanan ini akan ditutup dan mitra akan kembali tersedia untuk menerima pesanan hari berikutnya.'
              : 'Please ensure the technician has finished the work satisfactorily. Once confirmed, this order will be closed and the partner becomes available for future bookings.',
          style: const TextStyle(fontSize: 13, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(isIndo ? 'Batal' : 'Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
            ),
            child: Text(isIndo ? 'Ya, Selesai' : 'Yes, Completed'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final client = Supabase.instance.client;
      await client
          .from('pesanan')
          .update({'status': 'selesai'})
          .eq('id_pesanan', orderId);

      await client
          .from('invoice')
          .update({'status_bayar': 'lunas'})
          .eq('pesanan_id', orderId);

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isIndo
                ? 'Pekerjaan berhasil dikonfirmasi selesai! Mitra kini kembali berstatus tersedia.'
                : 'Service successfully confirmed as completed! Partner is now available again.',
          ),
          backgroundColor: const Color(0xFF10B981),
        ),
      );
      _refreshOrder();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal konfirmasi selesai: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _cancelOrder() async {
    final orderId = _order.id;
    if (orderId == null || _cancelling) return;

    final isIndo = context.l10n.isIndonesian;
    final reasons = isIndo
        ? [
            'Ubah jadwal / salah pesan',
            'Sudah mendapatkan teknisi lain',
            'Ingin mengganti layanan',
            'Lainnya',
          ]
        : [
            'Reschedule / booked by mistake',
            'Found another technician',
            'Want to change service',
            'Other',
          ];

    String selectedReason = reasons.first;
    final customController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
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
                          ? 'Pesanan #KTK-$orderId akan dibatalkan dan tidak dapat dikembalikan.'
                          : 'Order #KTK-$orderId will be cancelled and cannot be undone.',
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
                        final isSelected = selectedReason == r;
                        return ChoiceChip(
                          label: Text(
                            r,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected
                                  ? Colors.white
                                  : const Color(0xFF334155),
                            ),
                          ),
                          selected: isSelected,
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
                      controller: customController,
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
                          borderSide:
                              const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide:
                              const BorderSide(color: Color(0xFFE2E8F0)),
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
            );
          },
        );
      },
    );

    final customNote = customController.text.trim();
    customController.dispose();

    if (confirmed != true) return;

    setState(() => _cancelling = true);
    try {
      final client = Supabase.instance.client;
      final fullReason =
          customNote.isNotEmpty ? '$selectedReason ($customNote)' : selectedReason;
      final existingNote = _order.catatan ?? '';
      final updatedNote = existingNote.isNotEmpty
          ? '$existingNote\n[Dibatalkan Pelanggan: $fullReason]'
          : '[Dibatalkan Pelanggan: $fullReason]';

      await client
          .from('pesanan')
          .update({
            'status': 'dibatalkan',
            'catatan': updatedNote,
          })
          .eq('id_pesanan', orderId);

      // Kembalikan voucher promo jika ada yang terpakai pada pesanan ini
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

      // Kirim notifikasi ke mitra & pelanggan
      try {
        if (_order.mitraId != null) {
          await client.from('notifikasi').insert({
            'user_id': _order.mitraId,
            'judul':
                'Pesanan #KTK-$orderId dibatalkan pelanggan: $fullReason',
            'status_baca': 'belum',
          });
        }
        final authUser = client.auth.currentUser;
        if (authUser != null) {
          final userRow = await client
              .from('users')
              .select('id_user')
              .eq('auth_uid', authUser.id)
              .maybeSingle();
          if (userRow != null && userRow['id_user'] != null) {
            await client.from('notifikasi').insert({
              'user_id': userRow['id_user'],
              'judul': 'Pesanan #KTK-$orderId berhasil dibatalkan.',
              'status_baca': 'belum',
            });
          }
        }
      } catch (_) {}

      await _refreshOrder();
      widget.onRefresh?.call();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isIndo
                ? 'Pesanan #KTK-$orderId berhasil dibatalkan.'
                : 'Order #KTK-$orderId cancelled successfully.',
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
      if (mounted) setState(() => _cancelling = false);
    }
  }

  Future<void> _reorderService() => reorderServiceFromOrder(context, _order);

  Widget _buildMainActionButton() {
    final l10n = context.l10n;
    final isIndo = l10n.isIndonesian;

    if (_order.isUnpaid) {
      return FilledButton.icon(
        onPressed: () => resumeOrderPayment(
          context: context,
          order: _order,
          onUpdated: () {
            _refreshOrder();
            widget.onRefresh?.call();
          },
        ),
        icon: const Icon(Icons.payment_rounded, size: 20),
        label: Text(
          isIndo ? 'Bayar Sekarang' : 'Pay Now',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFD97706),
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }

    if (_order.status == 'selesai') {
      return FilledButton.icon(
        onPressed: _reorderService,
        icon: const Icon(Icons.replay_rounded, size: 20),
        label: Text(
          isIndo ? 'Pesan Lagi' : 'Book Again',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF171717),
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }

    if (_order.status == 'dibatalkan') {
      return FilledButton.icon(
        onPressed: _reorderService,
        icon: const Icon(Icons.replay_rounded, size: 20),
        label: Text(
          isIndo ? 'Pesan Lagi' : 'Book Again',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF171717),
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }

    if (_order.approvalStatus == 'menunggu_persetujuan') {
      return FilledButton.icon(
        onPressed: _openEstimasiDetail,
        icon: const Icon(Icons.request_quote_rounded, size: 20),
        label: Text(
          _order.isEstimationPendingPayment
              ? (isIndo
                  ? 'Lanjutkan Bayar Estimasi'
                  : 'Continue Estimate Payment')
              : (isIndo ? 'Tinjau & Bayar Estimasi' : 'Review & Pay Estimate'),
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFD97706),
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }

    if (_order.approvalStatus == 'disetujui') {
      return FilledButton.icon(
        onPressed: _openEstimasiDetail,
        icon: const Icon(Icons.assignment_turned_in_rounded, size: 20),
        label: Text(
          isIndo ? 'Estimasi Disetujui' : 'Estimate Approved',
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFF15803D),
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    }

    if (_order.status == 'dikerjakan') {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.icon(
            onPressed: _confirmCompleteOrder,
            icon: const Icon(Icons.check_circle_outline_rounded, size: 20),
            label: Text(
              isIndo ? 'Konfirmasi Pekerjaan Selesai' : 'Confirm Work Completed',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _showTrackingTimelineModal,
            icon: const Icon(Icons.timeline_rounded, size: 18),
            label: Text(
              isIndo ? 'Lihat Progress Pengerjaan' : 'View Work Progress',
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      );
    }

    // Default untuk status aktif (diproses, menuju_lokasi, dll)
    return FilledButton.icon(
      onPressed: _showTrackingTimelineModal,
      icon: const Icon(Icons.timeline_rounded, size: 20),
      label: Text(
        isIndo ? 'Status Pengerjaan' : 'Work Progress',
        style: const TextStyle(
          fontWeight: FontWeight.w800,
          fontSize: 14,
        ),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: const Color(0xFF171717),
        foregroundColor: Colors.white,
        minimumSize: const Size.fromHeight(48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isIndo = l10n.isIndonesian;

    return Scaffold(
      backgroundColor: KetokColors.background,
      appBar: AppBar(
        title: Text(isIndo ? 'Detail Pesanan' : 'Order Details'),
        backgroundColor: KetokColors.background,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: isIndo ? 'Kembali' : 'Back',
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: RefreshIndicator(
              onRefresh: _refreshOrder,
              color: const Color(0xFF171717),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                      // 1. Status Banner
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 46,
                              height: 46,
                              decoration: BoxDecoration(
                                color: _statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(_statusIcon, color: _statusColor, size: 24),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _order.localizedStatusLabel(isIndo),
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: _statusColor,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    _order.invoice,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: KetokColors.textMuted,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      if (_order.isUnpaid) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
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
                                      ? 'Tagihan kunjungan belum dibayar. Selesaikan pembayaran agar pesanan dapat langsung diproses oleh mitra.'
                                      : 'Call-out invoice is unpaid. Complete payment so the partner can process your order.',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF92400E),
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      // 2. Info Mitra Card
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isIndo ? 'Mitra Penyedia Jasa' : 'Service Provider Partner',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: KetokColors.textMuted,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const Divider(height: 18),
                            Row(
                              children: [
                                CircleAvatar(
                                  radius: 24,
                                  backgroundColor: KetokColors.surfaceLow,
                                  backgroundImage: _order.mitraPhotoUrl != null &&
                                          _order.mitraPhotoUrl!.isNotEmpty
                                      ? NetworkImage(_order.mitraPhotoUrl!)
                                      : null,
                                  child: _order.mitraPhotoUrl == null ||
                                          _order.mitraPhotoUrl!.isEmpty
                                      ? const Icon(Icons.person_rounded,
                                          size: 26, color: Color(0xFF64748B))
                                      : null,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _order.mitraName,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF030813),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          const Icon(Icons.verified_rounded,
                                              size: 14, color: Color(0xFF16A34A)),
                                          const SizedBox(width: 4),
                                          Text(
                                            isIndo ? 'Mitra Terverifikasi Ketok' : 'Ketok Verified Partner',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                              color: Color(0xFF16A34A),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.verified_user_rounded,
                                          size: 14, color: Color(0xFF0F172A)),
                                      const SizedBox(width: 4),
                                      Text(
                                        isIndo ? 'Mitra Resmi' : 'Official Partner',
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 3. Layanan & Lokasi Card
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isIndo ? 'Informasi Pengerjaan' : 'Service Information',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: KetokColors.textMuted,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const Divider(height: 18),
                            if (_order.servicePhotoUrl != null &&
                                _order.servicePhotoUrl!.isNotEmpty) ...[
                              Row(
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(10),
                                    child: Image.network(
                                      _order.servicePhotoUrl!,
                                      width: 56,
                                      height: 56,
                                      fit: BoxFit.cover,
                                      errorBuilder: (_, _, _) => Container(
                                        width: 56,
                                        height: 56,
                                        color: KetokColors.surfaceLow,
                                        child: Icon(_order.icon, size: 26),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isIndo
                                              ? 'Jenis Layanan'
                                              : 'Service Type',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: KetokColors.textMuted,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _order.title,
                                          style: const TextStyle(
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            color: Color(0xFF1E293B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ] else
                              _buildInfoRow(
                                Icons.handyman_outlined,
                                isIndo ? 'Jenis Layanan' : 'Service Type',
                                _order.title,
                              ),
                            const SizedBox(height: 12),
                            _buildInfoRow(
                              Icons.calendar_today_outlined,
                              isIndo ? 'Waktu Jadwal' : 'Scheduled Time',
                              _formatDate(_order.jadwal, isIndo: isIndo),
                            ),
                            const SizedBox(height: 12),
                            _buildInfoRow(
                              Icons.location_on_outlined,
                              isIndo ? 'Lokasi Pengerjaan' : 'Service Location',
                              _order.location,
                            ),
                            if (_order.catatan != null &&
                                _order.catatan!.trim().isNotEmpty) ...[
                              const SizedBox(height: 12),
                              _buildInfoRow(
                                Icons.notes_rounded,
                                isIndo ? 'Catatan Tambahan' : 'Additional Notes',
                                _order.catatan!,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // 4. Rincian Biaya
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  isIndo ? 'Rincian Pembayaran' : 'Payment Breakdown',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: KetokColors.textMuted,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                                const Spacer(),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: _order.approvalStatus == 'disetujui'
                                        ? const Color(0xFFDCFCE7)
                                        : _order.approvalStatus == 'menunggu_persetujuan'
                                            ? const Color(0xFFFEF3C7)
                                            : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    _order.approvalStatus == 'disetujui'
                                        ? (isIndo ? 'Biaya Disetujui' : 'Cost Approved')
                                        : _order.approvalStatus == 'menunggu_persetujuan'
                                            ? (isIndo ? 'Menunggu Persetujuan' : 'Pending Approval')
                                            : (isIndo ? 'Biaya Kunjungan Awal' : 'Initial Call-out Fee'),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: _order.approvalStatus == 'disetujui'
                                          ? const Color(0xFF15803D)
                                          : _order.approvalStatus == 'menunggu_persetujuan'
                                              ? const Color(0xFFB45309)
                                              : const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 18),
                            _buildPriceLine(isIndo ? 'Biaya Kunjungan & Cek' : 'Call-out & Inspection Fee', _formatPrice(_order.biayaKunjungan)),
                            if (_order.biayaJasa > 0) ...[
                              const SizedBox(height: 8),
                              _buildPriceLine(isIndo ? 'Biaya Pengerjaan / Jasa' : 'Service / Labor Fee', _formatPrice(_order.biayaJasa)),
                            ],
                            if (_order.biayaSparepart > 0) ...[
                              const SizedBox(height: 8),
                              _buildPriceLine(isIndo ? 'Biaya Suku Cadang' : 'Spare Parts Cost', _formatPrice(_order.biayaSparepart)),
                            ],
                            const Divider(height: 20),
                            Row(
                              children: [
                                Text(
                                  isIndo ? 'Total Biaya' : 'Total Cost',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF030813),
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  _order.price,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFF030813),
                                  ),
                                ),
                              ],
                            ),
                            if (_order.approvalStatus == 'menunggu_persetujuan') ...[
                              const SizedBox(height: 14),
                              SizedBox(
                                width: double.infinity,
                                child: FilledButton.icon(
                                  onPressed: _openEstimasiDetail,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFFD97706),
                                    padding: const EdgeInsets.symmetric(vertical: 12),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: const Icon(Icons.request_quote_rounded, size: 18),
                                  label: Text(
                                    _order.isEstimationPendingPayment
                                        ? (isIndo
                                            ? 'Lanjutkan Bayar Estimasi (Midtrans)'
                                            : 'Continue Estimation Payment')
                                        : (isIndo
                                            ? 'Tinjau & Bayar Estimasi Biaya'
                                            : 'Review & Pay Cost Estimate'),
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),

                      // Tombol Batalkan Pesanan (sebelum dikerjakan/selesai/dibatalkan)
                      if (_canCancel) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: const Color(0xFFFECACA)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isIndo
                                    ? 'Pembatalan Pesanan'
                                    : 'Order Cancellation',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF991B1B),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                isIndo
                                    ? 'Anda dapat membatalkan pesanan ini sebelum teknisi mulai mengerjakan layanan.'
                                    : 'You can cancel this order before the technician begins work.',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFF64748B),
                                  height: 1.35,
                                ),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: OutlinedButton.icon(
                                  onPressed: _cancelling ? null : _cancelOrder,
                                  icon: _cancelling
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Color(0xFFDC2626),
                                          ),
                                        )
                                      : const Icon(
                                          Icons.cancel_outlined,
                                          size: 18,
                                        ),
                                  label: Text(
                                    _cancelling
                                        ? (isIndo
                                            ? 'Membatalkan...'
                                            : 'Cancelling...')
                                        : (isIndo
                                            ? 'Batalkan Pesanan'
                                            : 'Cancel Order'),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFFDC2626),
                                    side: const BorderSide(
                                      color: Color(0xFFFCA5A5),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 12,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],

                      // 5. Bagian Rating & Ulasan (Khusus Selesai)
                      if (_order.status == 'selesai') ...[
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _order.hasReviewed
                                  ? const Color(0xFFFDE68A)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.rate_review_rounded,
                                    size: 18,
                                    color: Color(0xFFD97706),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    isIndo ? 'Ulasan & Penilaian Anda' : 'Your Rating & Review',
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF1E293B),
                                    ),
                                  ),
                                  const Spacer(),
                                  if (_order.hasReviewed)
                                    TextButton(
                                      onPressed: () => _showReviewModal(isEditing: true),
                                      style: TextButton.styleFrom(
                                        padding: EdgeInsets.zero,
                                        minimumSize: Size.zero,
                                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      child: Text(
                                        isIndo ? 'Ubah' : 'Edit',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF2563EB),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const Divider(height: 18),
                              if (_order.hasReviewed) ...[
                                Row(
                                  children: [
                                    Row(
                                      children: List.generate(5, (i) {
                                        return Icon(
                                          i < (_order.rating ?? 0)
                                              ? Icons.star_rounded
                                              : Icons.star_outline_rounded,
                                          size: 22,
                                          color: Colors.amber,
                                        );
                                      }),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      '${_order.rating}/5',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 14,
                                        color: Color(0xFF030813),
                                      ),
                                    ),
                                  ],
                                ),
                                if (_order.ulasanKomentar != null &&
                                    _order.ulasanKomentar!.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    '"${_order.ulasanKomentar!}"',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontStyle: FontStyle.italic,
                                      color: Color(0xFF334155),
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ] else ...[
                                Text(
                                  isIndo
                                      ? 'Pesanan telah selesai! Berikan rating dan ulasan Anda untuk membantu mitra meningkatkan kualitas pelayanannya.'
                                      : 'Order completed! Leave your rating and review to help the partner improve service quality.',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: KetokColors.textMuted,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                SizedBox(
                                  width: double.infinity,
                                  child: OutlinedButton.icon(
                                    onPressed: () => _showReviewModal(isEditing: false),
                                    icon: const Icon(Icons.star_outline_rounded, color: Colors.amber),
                                    label: Text(
                                      isIndo ? 'Beri Rating & Ulasan Sekarang' : 'Leave Rating & Review Now',
                                      style: const TextStyle(
                                        color: Color(0xFF030813),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      side: const BorderSide(color: Color(0xFFCBD5E1)),
                                      padding: const EdgeInsets.symmetric(vertical: 12),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

                // 6. Bottom Sticky Action Bar (1/4 Chat + 3/4 Action Button)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: const Border(
                      top: BorderSide(color: Color(0xFFE5E7EB)),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.04),
                        blurRadius: 10,
                        offset: const Offset(0, -3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      // Tombol 1/4 (flex: 1) untuk Chat Mitra
                      Expanded(
                        flex: 1,
                        child: OutlinedButton.icon(
                          onPressed: _openChat,
                          icon: const Icon(Icons.chat_bubble_outline_rounded, size: 18),
                          label: Text(l10n.navChat),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF171717),
                            side: const BorderSide(color: Color(0xFF171717)),
                            minimumSize: const Size.fromHeight(48),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),

                      // Tombol 3/4 (flex: 3) untuk Aksi Utama Kontekstual
                      Expanded(
                        flex: 3,
                        child: _buildMainActionButton(),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: const Color(0xFF64748B)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(fontSize: 11, color: KetokColors.textMuted),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF1E293B),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPriceLine(String label, String value) {
    return Row(
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
        ),
        const Spacer(),
        Text(
          value,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Color(0xFF1E293B),
          ),
        ),
      ],
    );
  }
}
