import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_localizations.dart';
import '../services/ketok_order_repository.dart';
import '../widgets/ketok_colors.dart';
import '../widgets/midtrans_payment_sheet.dart';
import 'app.dart';
import 'chat_screen.dart';
import 'estimasi_detail_screen.dart';
import 'pesanan_detail_screen.dart';

class PesananScreen extends StatefulWidget {
  const PesananScreen({super.key});

  @override
  State<PesananScreen> createState() => _PesananScreenState();
}

class _PesananScreenState extends State<PesananScreen> {
  late Future<List<KetokOrder>> _ordersFuture;
  String _filter = 'all';
  RealtimeChannel? _realtimeChannel;

  @override
  void initState() {
    super.initState();
    _ordersFuture = KetokOrderRepository().getOrders();
    _subscribeRealtime();
  }

  void _subscribeRealtime() {
    _realtimeChannel = Supabase.instance.client
        .channel('pelanggan_pesanan_channel')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'pesanan',
          callback: (payload) {
            debugPrint('Realtime pesanan changed for customer: ${payload.eventType}');
            if (mounted) _refreshOrders();
          },
        )
        .subscribe();
  }

  @override
  void dispose() {
    _realtimeChannel?.unsubscribe();
    super.dispose();
  }

  void _refreshOrders() {
    setState(() {
      _ordersFuture = KetokOrderRepository().getOrders();
    });
  }

  Future<void> _handleRefresh() async {
    _refreshOrders();
    await _ordersFuture;
  }

  Future<void> _toggleOrderStar(KetokOrder order) async {
    final orderId = order.id;
    if (orderId == null) return;
    final isIndo = context.l10n.isIndonesian;
    final nextStar = !order.dibintangiPelanggan;
    try {
      await KetokOrderRepository().toggleOrderStar(orderId, nextStar);
      if (!mounted) return;
      _refreshOrders();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            nextStar
                ? (isIndo
                    ? 'Pesanan ${order.invoice} ditandai bintang.'
                    : 'Order ${order.invoice} starred.')
                : (isIndo
                    ? 'Bintang pesanan ${order.invoice} dihapus.'
                    : 'Star removed from ${order.invoice}.'),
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
                ? 'Gagal memperbarui bintang: $e'
                : 'Failed to update star: $e',
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showOrderActionsSheet(KetokOrder order) {
    final isIndo = context.l10n.isIndonesian;
    final isStarred = order.dibintangiPelanggan;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${order.invoice} • ${order.title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: Icon(
                  isStarred ? Icons.star_rounded : Icons.star_outline_rounded,
                  color: const Color(0xFFF59E0B),
                ),
                title: Text(
                  isStarred
                      ? (isIndo ? 'Hapus Bintang' : 'Remove Star')
                      : (isIndo ? 'Bintangi Pesanan' : 'Star Order'),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _toggleOrderStar(order);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: KetokResponsiveContent(
      child: Column(
        children: [
          const KetokScreenHeader(),
          _FilterChips(
            selected: _filter,
            onSelected: (value) => setState(() => _filter = value),
          ),
          Expanded(
            child: FutureBuilder<List<KetokOrder>>(
              future: _ordersFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }
                final orders = _filterOrders(snapshot.data ?? const []);
                return RefreshIndicator(
                  onRefresh: _handleRefresh,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      if (snapshot.hasError) const _BackendNotice(),
                      ...orders.map(
                        (order) => _OrderCard(
                          order: order,
                          onRefresh: _refreshOrders,
                          onLongPress: order.id != null
                              ? () => _showOrderActionsSheet(order)
                              : null,
                        ),
                      ),
                      if (orders.isEmpty) const _EmptyOrders(),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    ),
  );

  List<KetokOrder> _filterOrders(List<KetokOrder> orders) {
    if (_filter == 'all' || _filter == 'Semua') {
      return orders;
    }
    if (_filter == 'unpaid' || _filter == 'Belum Bayar') {
      return orders.where((order) => order.isUnpaid).toList();
    }
    if (_filter == 'active' || _filter == 'Berjalan') {
      return orders.where((order) => order.isActive && !order.isUnpaid).toList();
    }
    if (_filter == 'completed' || _filter == 'Selesai') {
      return orders.where((order) => order.status == 'selesai').toList();
    }
    if (_filter == 'starred' || _filter == 'Berbintang') {
      return orders.where((order) => order.dibintangiPelanggan).toList();
    }
    return orders.where((order) => order.status == 'dibatalkan').toList();
  }
}

class _FilterChips extends StatelessWidget {
  final String selected;
  final ValueChanged<String> onSelected;
  const _FilterChips({required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final options = [
      ('all', l10n.tabAll),
      ('unpaid', l10n.isIndonesian ? 'Belum Bayar' : 'Unpaid'),
      ('active', l10n.tabInProgress),
      ('completed', l10n.tabCompleted),
      ('cancelled', l10n.tabCancelled),
      ('starred', l10n.isIndonesian ? 'Berbintang' : 'Starred'),
    ];

    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE5E7EB))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: options.map((opt) {
            final isSelected = selected == opt.$1 || selected == opt.$2;
            return Padding(
              padding: EdgeInsets.only(right: opt.$1 == 'starred' ? 0 : 8),
              child: ChoiceChip(
                label: Text(opt.$2),
                selected: isSelected,
                onSelected: (_) => onSelected(opt.$1),
                showCheckmark: false,
                labelStyle: TextStyle(
                  color: isSelected ? Colors.white : KetokColors.textMuted,
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                ),
                backgroundColor: KetokColors.surfaceLow,
                selectedColor: KetokColors.primary,
                side: BorderSide.none,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 7,
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  final KetokOrder order;
  final VoidCallback? onRefresh;
  final VoidCallback? onLongPress;

  const _OrderCard({
    required this.order,
    this.onRefresh,
    this.onLongPress,
  });

  void _openDetail(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PesananDetailScreen(
          order: order,
          onRefresh: onRefresh,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final statusColor = order.isUnpaid
        ? const Color(0xFFD97706)
        : order.status == 'selesai'
        ? KetokColors.success
        : order.status == 'dibatalkan'
        ? Colors.redAccent
        : KetokColors.primary;
    return Card(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: order.isUnpaid
              ? const Color(0xFFFDE68A)
              : const Color(0xFFE5E7EB),
        ),
      ),
      margin: const EdgeInsets.only(bottom: 14),
      child: InkWell(
        onTap: () => _openDetail(context),
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
            Row(
              children: [
                Icon(
                  order.isUnpaid
                      ? Icons.payments_outlined
                      : order.status == 'selesai'
                      ? Icons.check_circle_outline
                      : Icons.access_time_rounded,
                  color: statusColor,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Text(
                  order.localizedStatusLabel(l10n.isIndonesian),
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (order.dibintangiPelanggan) ...[
                  const Icon(
                    Icons.star_rounded,
                    size: 18,
                    color: Color(0xFFF59E0B),
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    order.invoice,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: KetokColors.textMuted),
                  ),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 66,
                  height: 66,
                  decoration: BoxDecoration(
                    color: KetokColors.surfaceLow,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: order.servicePhotoUrl != null &&
                          order.servicePhotoUrl!.isNotEmpty
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.network(
                            order.servicePhotoUrl!,
                            width: 66,
                            height: 66,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                Icon(order.icon, size: 30),
                          ),
                        )
                      : Icon(order.icon, size: 30),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        order.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        order.mitraName,
                        style: const TextStyle(color: KetokColors.textMuted),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        order.location,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: KetokColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 15),
            Row(
              children: [
                Text(
                  order.approvalStatus == 'disetujui' || order.status == 'selesai'
                      ? (l10n.isIndonesian ? 'Total Biaya' : 'Total Cost')
                      : (l10n.isIndonesian ? 'Biaya Kunjungan' : 'Call-out Fee'),
                  style: TextStyle(color: Colors.grey.shade600),
                ),
                const Spacer(),
                Text(
                  order.price,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (order.isUnpaid) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.payments_outlined, size: 16, color: Color(0xFFD97706)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.isIndonesian
                            ? 'Pesanan belum dibayar. Selesaikan pembayaran agar teknisi dapat memproses pesanan.'
                            : 'Order is unpaid. Complete payment so technician can proceed.',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF92400E)),
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (order.approvalStatus == 'menunggu_estimasi') ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, size: 16, color: Color(0xFF64748B)),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.isIndonesian
                            ? 'Estimasi Biaya: Menunggu teknisi memeriksa kondisi di lokasi.'
                            : 'Cost Estimate: Waiting for technician inspection on site.',
                        style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (order.approvalStatus == 'menunggu_persetujuan') ...[
              Container(
                padding: const EdgeInsets.all(14),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.request_quote_rounded,
                          size: 18,
                          color: Color(0xFFD97706),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            l10n.isIndonesian ? 'Estimasi Biaya Masuk' : 'Cost Estimation Received',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),
                        Text(
                          'Rp ${order.totalCost.round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.')}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: Color(0xFF92400E),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      l10n.isIndonesian
                          ? 'Mitra telah mengirimkan rincian estimasi biaya (jasa & sparepart). Buka halaman detail untuk meninjau dan memberi persetujuan.'
                          : 'Partner technician has submitted cost estimation (service & parts). Open details to review and approve.',
                      style: const TextStyle(fontSize: 11.5, color: Color(0xFF78350F), height: 1.3),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EstimasiDetailScreen(
                                order: order,
                                onRefresh: onRefresh,
                              ),
                            ),
                          );
                          onRefresh?.call();
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: KetokColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.assignment_outlined, size: 16),
                        label: Text(
                          order.isEstimationPendingPayment
                              ? (l10n.isIndonesian
                                  ? 'Lanjutkan Bayar Estimasi (Midtrans)'
                                  : 'Continue Estimation Payment')
                              : (l10n.isIndonesian
                                  ? 'Lihat Estimasi & Bayar'
                                  : 'View Estimate & Pay'),
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else if (order.approvalStatus == 'disetujui') ...[
              InkWell(
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EstimasiDetailScreen(
                        order: order,
                        onRefresh: onRefresh,
                      ),
                    ),
                  );
                  onRefresh?.call();
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.check_circle_rounded, size: 16, color: Color(0xFF059669)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.isIndonesian ? 'Estimasi Biaya Disetujui' : 'Cost Estimation Approved',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF065F46),
                          ),
                        ),
                      ),
                      Text(
                        l10n.isIndonesian ? 'Lihat Rincian' : 'View Details',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF059669),
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFF059669)),
                    ],
                  ),
                ),
              ),
            ] else if (order.approvalStatus == 'ditolak') ...[
              InkWell(
                onTap: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => EstimasiDetailScreen(
                        order: order,
                        onRefresh: onRefresh,
                      ),
                    ),
                  );
                  onRefresh?.call();
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.cancel_rounded, size: 16, color: Color(0xFFDC2626)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.isIndonesian ? 'Estimasi Biaya Ditolak' : 'Cost Estimation Rejected',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF991B1B),
                          ),
                        ),
                      ),
                      Text(
                        l10n.isIndonesian ? 'Lihat Rincian' : 'View Details',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFDC2626),
                          decoration: TextDecoration.underline,
                        ),
                      ),
                      const Icon(Icons.chevron_right_rounded, size: 16, color: Color(0xFFDC2626)),
                    ],
                  ),
                ),
              ),
            ],
            Row(
              children: [
                // Tombol 1/4 (flex: 1) untuk Chat Mitra
                Expanded(
                  flex: 1,
                  child: OutlinedButton.icon(
                    onPressed: () {
                      if (order.mitraId == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Mitra belum ditentukan untuk pesanan ini.'),
                            backgroundColor: Colors.orange,
                          ),
                        );
                        return;
                      }
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatScreen(
                            initialMitraName: order.mitraName,
                            initialMitraPhotoUrl: order.mitraPhotoUrl,
                            initialServiceName: order.title,
                            initialOrderId: order.id,
                            initialMitraId: order.mitraId,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.chat_bubble_outline_rounded, size: 16),
                    label: Text(
                      l10n.navChat,
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF171717),
                      side: const BorderSide(color: Color(0xFF171717)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // Tombol 3/4 (flex: 3) untuk Bayar Sekarang / Detail / Rating
                Expanded(
                  flex: 3,
                  child: FilledButton.icon(
                    onPressed: order.isUnpaid
                        ? () => resumeOrderPayment(
                              context: context,
                              order: order,
                              onUpdated: onRefresh,
                            )
                        : () => _openDetail(context),
                    icon: Icon(
                      order.isUnpaid
                          ? Icons.payment_rounded
                          : (order.status == 'selesai' && !order.hasReviewed)
                          ? Icons.star_outline_rounded
                          : Icons.receipt_long_rounded,
                      size: 18,
                      color: (!order.isUnpaid &&
                              order.status == 'selesai' &&
                              !order.hasReviewed)
                          ? Colors.amber
                          : Colors.white,
                    ),
                    label: Text(
                      order.isUnpaid
                          ? (l10n.isIndonesian ? 'Bayar Sekarang' : 'Pay Now')
                          : (order.status == 'selesai' && !order.hasReviewed)
                          ? (l10n.isIndonesian
                              ? 'Beri Rating & Ulasan'
                              : 'Leave Rating & Review')
                          : (l10n.isIndonesian
                              ? 'Detail Pesanan'
                              : 'Order Details'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: order.isUnpaid
                          ? const Color(0xFFD97706)
                          : const Color(0xFF171717),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
}

class _BackendNotice extends StatelessWidget {
  const _BackendNotice();
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF4D6),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        l10n.isIndonesian
            ? 'Menampilkan pesanan contoh. Hubungkan tabel Supabase untuk data langsung.'
            : 'Showing sample orders. Connect Supabase table for live data.',
        style: const TextStyle(fontSize: 12),
      ),
    );
  }
}

class _EmptyOrders extends StatelessWidget {
  const _EmptyOrders();
  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 80),
      child: Column(
        children: [
          const Icon(Icons.receipt_long_outlined, size: 50, color: Colors.grey),
          const SizedBox(height: 12),
          Text(
            l10n.emptyOrders,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 5),
          Text(
            l10n.emptyOrdersDesc,
            style: const TextStyle(color: KetokColors.textMuted),
          ),
        ],
      ),
    );
  }
}
