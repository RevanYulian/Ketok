import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class AppBanner {
  final int idBanner;
  final String tipeApp;
  final String? judul;
  final String? subjudul;
  final String gambarUrl;
  final String tautanTujuan;
  final int urutan;
  final bool aktif;

  const AppBanner({
    required this.idBanner,
    required this.tipeApp,
    this.judul,
    this.subjudul,
    required this.gambarUrl,
    this.tautanTujuan = 'cari_jasa',
    this.urutan = 0,
    this.aktif = true,
  });

  factory AppBanner.fromMap(Map<String, dynamic> map) {
    final rawUrutan = map['urutan'];
    final urutan = rawUrutan is int
        ? rawUrutan
        : int.tryParse(rawUrutan?.toString() ?? '') ?? 0;

    final rawAktif = map['aktif'];
    final isActive = rawAktif == null
        ? true
        : (rawAktif == true ||
            rawAktif == 1 ||
            rawAktif == '1' ||
            rawAktif == 'true');

    return AppBanner(
      idBanner: map['id_banner'] as int? ?? 0,
      tipeApp: map['tipe_app'] as String? ?? 'ketok_app',
      judul: map['judul'] as String?,
      subjudul: map['subjudul'] as String?,
      gambarUrl: (map['gambar_url'] as String? ?? '').trim(),
      tautanTujuan: (map['tautan_tujuan'] as String? ?? 'cari_jasa').trim(),
      urutan: urutan,
      aktif: isActive,
    );
  }
}

class BannerService {
  static final BannerService instance = BannerService._();
  BannerService._();

  final ValueNotifier<List<AppBanner>> bannersNotifier =
      ValueNotifier<List<AppBanner>>(<AppBanner>[]);
  RealtimeChannel? _subscription;

  Future<void> loadBanners() async {
    try {
      final client = Supabase.instance.client;
      final response = await client
          .from('banner_aplikasi')
          .select(
            'id_banner, tipe_app, judul, subjudul, gambar_url, tautan_tujuan, urutan, aktif',
          )
          .eq('tipe_app', 'ketok_app')
          .eq('aktif', true)
          .order('urutan', ascending: true)
          .order('id_banner', ascending: true)
          .timeout(const Duration(seconds: 6));

      final rows = (response as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(AppBanner.fromMap)
          .where((b) => b.gambarUrl.isNotEmpty)
          .toList(growable: false);

      bannersNotifier.value = rows;
    } catch (e) {
      debugPrint('Error loading dynamic banners: $e');
    }
  }

  void subscribeBanners() {
    try {
      if (_subscription != null) return;
      final client = Supabase.instance.client;
      _subscription = client
          .channel('public:banner_aplikasi:ketok_app')
          .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'banner_aplikasi',
            callback: (_) {
              loadBanners();
            },
          )
          .subscribe();
    } catch (e) {
      debugPrint('Error subscribing to dynamic banners: $e');
    }
  }
}
