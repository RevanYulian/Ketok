import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../screens/quick_menu/cari_jasa_screen.dart';
import '../screens/quick_menu/jasa_detail_screen.dart';
import '../services/ketok_order_repository.dart';

/// Membuka ulang halaman detail jasa dari pesanan sebelumnya, atau Cari Jasa bila layanan nonaktif.
Future<void> reorderServiceFromOrder(
  BuildContext context,
  KetokOrder order,
) async {
  final mitraId = order.mitraId;
  if (mitraId != null) {
    try {
      final client = Supabase.instance.client;
      final services = await client
          .from('mitra_layanan')
          .select(
            'mitra_id, katagori_id, nama_jasa, deskripsi, tarif_mulai, biaya_kunjungan, foto_url',
          )
          .eq('mitra_id', mitraId)
          .eq('aktif', true);

      if (services.isNotEmpty) {
        final orderTitleLower = order.title.toLowerCase();
        final chosen = services.firstWhere(
          (s) =>
              (s['nama_jasa'] as String? ?? '').toLowerCase() ==
              orderTitleLower,
          orElse: () => services.first,
        );
        final catRow = await client
            .from('kategori_layanan')
            .select('nama_katagori')
            .eq('id_katagori', chosen['katagori_id'])
            .maybeSingle();
        final catName =
            catRow?['nama_katagori'] as String? ?? 'Layanan Ketok';

        final serviceMap = <String, dynamic>{
          'mitra_id': chosen['mitra_id'],
          'katagori_id': chosen['katagori_id'],
          'nama_jasa': chosen['nama_jasa'] ?? order.title,
          'deskripsi': chosen['deskripsi'],
          'harga_mulai': chosen['tarif_mulai'],
          'biaya_kunjungan': chosen['biaya_kunjungan'] ?? order.biayaKunjungan,
          'foto_url': chosen['foto_url'],
        };

        if (!context.mounted) return;
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => JasaDetailScreen(
              service: serviceMap,
              categoryName: catName,
              icon: order.icon,
            ),
          ),
        );
        return;
      }
    } catch (_) {}
  }

  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => const CariJasaScreen()),
  );
}
