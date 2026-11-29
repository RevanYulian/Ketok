import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_localizations.dart';
import '../widgets/ketok_colors.dart';
import '../services/app_config_service.dart';
import '../services/banner_service.dart';
import '../utils/mitra_availability.dart';
import 'app.dart';
import 'quick_menu/jasa_detail_screen.dart';
import 'quick_menu/jasa_kategori_screen.dart';
import 'quick_menu/quick_menu_shared.dart';
import 'quick_menu/cari_jasa_screen.dart';
import 'quick_menu/semua_kategori_screen.dart';
import 'quick_menu/tips_artikel_screen.dart';
import 'quick_menu/tips_detail_screen.dart';
import 'quick_menu/jasa_populer_screen.dart';

class BerandaScreen extends StatefulWidget {
  final String? userName;

  const BerandaScreen({super.key, this.userName});

  @override
  State<BerandaScreen> createState() => _BerandaScreenState();
}

class _BerandaScreenState extends State<BerandaScreen>
    with WidgetsBindingObserver {
  final _searchController = TextEditingController();
  late Future<List<_PopularService>> _popularServicesFuture;
  late Future<List<Map<String, dynamic>>> _tipsFuture;
  final String _searchTerm = '';
  String? _loadedUserName;
  RealtimeChannel? _availabilityRealtime;
  Timer? _availabilityTimer;
  Timer? _availabilityDebounce;

  List<(String, IconData)> _getLocalizedCategories(BuildContext context) {
    final isIndo = context.l10n.isIndonesian;
    return [
      (isIndo ? 'Teknisi & Perbaikan' : 'Technician & Repair', Icons.home_repair_service_outlined),
      (isIndo ? 'Kebersihan & Laundry' : 'Cleaning & Laundry', Icons.cleaning_services_outlined),
      (isIndo ? 'Pertukangan & Bangunan' : 'Carpentry & Building', Icons.construction_outlined),
      (isIndo ? 'Elektronik & Gadget' : 'Electronics & Gadgets', Icons.devices_other_outlined),
      (isIndo ? 'Gaya Hidup & Perawatan' : 'Lifestyle & Grooming', Icons.spa_outlined),
      (isIndo ? 'Logistik & Lainnya' : 'Logistics & Others', Icons.local_shipping_outlined),
    ];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _popularServicesFuture = _loadPopularServices();
    _tipsFuture = _loadTips();
    _loadUserName();
    _subscribeAvailabilityRealtime();
    _availabilityTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refreshPopularServicesOnly(),
    );
  }

  void _subscribeAvailabilityRealtime() {
    _availabilityRealtime?.unsubscribe();
    _availabilityRealtime = Supabase.instance.client
        .channel('pelanggan_beranda_availability')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'mitra_jadwal_kerja',
          callback: (_) => _scheduleAvailabilityRefresh(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'mitra_profil',
          callback: (_) => _scheduleAvailabilityRefresh(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'mitra_layanan',
          callback: (_) => _scheduleAvailabilityRefresh(),
        )
        .subscribe();
  }

  void _scheduleAvailabilityRefresh() {
    _availabilityDebounce?.cancel();
    _availabilityDebounce = Timer(const Duration(milliseconds: 200), () {
      _refreshPopularServicesOnly();
    });
  }

  void _refreshPopularServicesOnly() {
    if (!mounted) return;
    setState(() {
      _popularServicesFuture = _loadPopularServices();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _refreshPopularServicesOnly();
    }
  }

  Future<void> _loadUserName() async {
    final client = Supabase.instance.client;
    final authUser = client.auth.currentUser;
    if (authUser == null) return;
    try {
      final profile = await client
          .from('users')
          .select('nama')
          .eq('auth_uid', authUser.id)
          .maybeSingle();
      final dbName = (profile?['nama'] as String?)?.trim();
      final metaName =
          (authUser.userMetadata?['full_name'] ??
                  authUser.userMetadata?['name'])
              ?.toString()
              .trim();
      final resolved = (dbName != null && dbName.isNotEmpty)
          ? dbName
          : (metaName != null && metaName.isNotEmpty)
          ? metaName
          : authUser.email?.split('@').first;
      if (mounted && resolved != null && resolved.isNotEmpty) {
        setState(() => _loadedUserName = resolved);
      }
    } catch (_) {}
  }

  Future<void> _refreshHome() async {
    await Future.wait([
      AppConfigService.instance.loadConfig(),
      BannerService.instance.loadBanners(),
    ]);
    if (mounted) {
      setState(() {
        _popularServicesFuture = _loadPopularServices();
        _tipsFuture = _loadTips();
      });
      await Future.wait([_popularServicesFuture, _tipsFuture, _loadUserName()]);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _availabilityTimer?.cancel();
    _availabilityDebounce?.cancel();
    _availabilityRealtime?.unsubscribe();
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: KetokResponsiveContent(
        child: Column(
          children: [
            Container(
              color: Theme.of(context).scaffoldBackgroundColor,
              child: const KetokScreenHeader(),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refreshHome,
                color: KetokColors.primary,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                  SliverToBoxAdapter(
                    child: _GreetingSection(
                      userName:
                          (widget.userName != null &&
                              widget.userName!.trim().isNotEmpty)
                          ? widget.userName!.trim()
                          : _loadedUserName,
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: _HomeSearchBar(
                      onTap: () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(builder: (_) => const CariJasaScreen()),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _InfoBannerSection(
                        onTap: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(builder: (_) => const CariJasaScreen()),
                        ),
                      ),
                    ),
                  ),
            SliverToBoxAdapter(
              child: _SectionTitle(title: context.l10n.mainCategories),
            ),
            SliverToBoxAdapter(child: _CategoryGrid(categories: _getLocalizedCategories(context))),
            SliverToBoxAdapter(
              child: _SectionTitle(
                title: context.l10n.popularServices,
                onSeeAll: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => const JasaPopulerScreen()),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: FutureBuilder<List<_PopularService>>(
                future: _popularServicesFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final query = _searchTerm.trim().toLowerCase();
                  final services = (snapshot.data ?? [])
                      .where(
                        (service) =>
                            query.isEmpty ||
                            service.name.toLowerCase().contains(query) ||
                            service.company.toLowerCase().contains(query),
                      )
                      .toList();
                  if (snapshot.hasError || services.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: Text(
                        context.l10n.isIndonesian
                            ? 'Belum ada jasa dari mitra yang tersedia.'
                            : 'No partner services available yet.',
                        style: const TextStyle(color: KetokColors.textMuted),
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    child: Column(
                      children: services
                          .map(
                            (service) => _ServiceTile(
                              service: service,
                              onTap: () => _openService(context, service),
                            ),
                          )
                          .toList(),
                    ),
                  );
                },
              ),
            ),
            SliverToBoxAdapter(
              child: _SectionTitle(
                title: context.l10n.tipsAndInsights,
                onSeeAll: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => const TipsArtikelScreen()),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _tipsFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Padding(
                      padding: EdgeInsets.all(28),
                      child: Center(child: CircularProgressIndicator()),
                    );
                  }
                  final tips = snapshot.data ?? [];
                  if (snapshot.hasError || tips.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      child: Text(
                        context.l10n.isIndonesian
                            ? 'Belum ada tips & artikel.'
                            : 'No tips & articles yet.',
                        style: const TextStyle(color: KetokColors.textMuted),
                      ),
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    child: Column(
                      children: tips.map((tip) {
                        return InkWell(
                          onTap: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => TipsDetailScreen(tip: tip),
                            ),
                          ),
                          borderRadius: BorderRadius.circular(16),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(color: const Color(0xFFF3F4F6)),
                              boxShadow: const [
                                BoxShadow(
                                  color: Color(0x0A000000),
                                  blurRadius: 10,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tip['judul'] as String? ?? 'Tips',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  tip['ringkasan'] as String? ?? '',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: KetokColors.textMuted,
                                    height: 1.4,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    Text(
                                      context.l10n.isIndonesian
                                          ? 'Baca selengkapnya'
                                          : 'Read more',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: KetokColors.primary,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.arrow_forward_rounded,
                                      size: 14,
                                      color: KetokColors.primary,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
    ],
  ),
),
);
}

  Future<List<_PopularService>> _loadPopularServices() async {
    final client = Supabase.instance.client;
    final rows = await client
        .from('mitra_layanan')
        .select(
          'id_layanan_mitra, mitra_id, katagori_id, nama_jasa, deskripsi, tarif_mulai, satuan_tarif, biaya_kunjungan, foto_url',
        )
        .eq('aktif', true)
        .order('diperbarui_pada', ascending: false)
        .limit(8);
    if (rows.isEmpty) return [];

    final mitraIds = rows.map((row) => row['mitra_id'] as int).toSet().toList();
    final categoryIds = rows
        .map((row) => row['katagori_id'] as int)
        .toSet()
        .toList();
    final users = await client
        .from('users')
        .select('id_user, nama')
        .inFilter('id_user', mitraIds);
    final profiles = await client
        .from('mitra_profil')
        .select('user_id, nama_usaha, status_online')
        .inFilter('user_id', mitraIds);
    final schedulesByMitra = <int, List<Map<String, dynamic>>>{};
    try {
      final scheduleRows = await client
          .from('mitra_jadwal_kerja')
          .select('mitra_id, hari, aktif, jam_mulai, jam_selesai')
          .inFilter('mitra_id', mitraIds);
      for (final s in scheduleRows) {
        final mid = s['mitra_id'];
        if (mid is int) {
          schedulesByMitra.putIfAbsent(mid, () => []).add(
                Map<String, dynamic>.from(s),
              );
        }
      }
    } catch (_) {}
    final categories = await client
        .from('kategori_layanan')
        .select('id_katagori, nama_katagori, kelompok, deskripsi')
        .inFilter('id_katagori', categoryIds);
    final userNames = {
      for (final row in users)
        row['id_user'] as int: row['nama'] as String? ?? 'Mitra Ketok',
    };
    final companies = {
      for (final row in profiles)
        row['user_id'] as int: row['nama_usaha'] as String? ?? '',
    };
    final onlineMap = {
      for (final row in profiles)
        row['user_id'] as int: row['status_online'] == true,
    };
    final categoryRows = {
      for (final row in categories) row['id_katagori'] as int: row,
    };

    return rows.map((row) {
      final category = categoryRows[row['katagori_id']];
      final categoryName =
          category?['nama_katagori'] as String? ?? 'Layanan Ketok';
      final menuName = category?['kelompok'] as String? ?? categoryName;
      final rawNamaJasa = (row['nama_jasa'] as String?)?.trim();
      final displayName = (rawNamaJasa != null && rawNamaJasa.isNotEmpty)
          ? rawNamaJasa
          : menuName;
      final rawDesc = (row['deskripsi'] as String?)?.trim();
      final displayDesc = (rawDesc != null && rawDesc.isNotEmpty)
          ? rawDesc
          : (category?['deskripsi'] as String? ?? 'Layanan profesional dari mitra.');
      final mitraId = row['mitra_id'] as int;
      final availability = MitraAvailabilityEvaluator.evaluate(
        isOnline: onlineMap[mitraId] ?? false,
        schedules: schedulesByMitra[mitraId] ?? const [],
      );

      return _PopularService(
        name: displayName,
        company: companies[mitraId]?.isNotEmpty == true
            ? companies[mitraId]!
            : userNames[mitraId] ?? 'Mitra Ketok',
        description: displayDesc,
        price: row['tarif_mulai'],
        visitPrice: row['biaya_kunjungan'] ?? 50000,
        unit: row['satuan_tarif'] as String? ?? 'per layanan',
        mitraId: mitraId,
        categoryId: row['katagori_id'] as int,
        categoryName: menuName,
        icon: _iconForCategory(categoryName),
        photoUrl: row['foto_url'] as String?,
        availability: availability,
      );
    }).toList();
  }

  Future<List<Map<String, dynamic>>> _loadTips() async {
    try {
      final rows = await Supabase.instance.client
          .from('tips_artikel')
          .select('id_tips, judul, ringkasan, dibuat_pada')
          .eq('aktif', true)
          .order('dibuat_pada', ascending: false)
          .limit(3);
      return rows;
    } catch (_) {
      return [];
    }
  }

  IconData _iconForCategory(String name) {
    final normalized = name.toLowerCase();
    if (normalized.contains('ac')) return Icons.ac_unit_rounded;
    if (normalized.contains('listrik')) {
      return Icons.electrical_services_rounded;
    }
    if (normalized.contains('mesin cuci')) {
      return Icons.local_laundry_service_rounded;
    }
    if (normalized.contains('clean')) return Icons.cleaning_services_rounded;
    return Icons.handyman_rounded;
  }

  void _openService(BuildContext context, _PopularService service) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => JasaDetailScreen(
          service: {
            'nama_jasa': service.name,
            'deskripsi': service.description,
            'harga_mulai': service.price,
            'biaya_kunjungan': service.visitPrice,
            'katagori_id': service.categoryId,
            'mitra_id': service.mitraId,
            'foto_url': service.photoUrl,
          },
          categoryName: service.categoryName,
          icon: service.icon,
        ),
      ),
    );
  }
}

class _PopularService {
  final String name;
  final String company;
  final String description;
  final dynamic price;
  final dynamic visitPrice;
  final String unit;
  final int categoryId;
  final String categoryName;
  final IconData icon;
  final String? photoUrl;
  final int mitraId;
  final MitraAvailabilityResult availability;

  const _PopularService({
    required this.name,
    required this.company,
    required this.description,
    required this.price,
    required this.visitPrice,
    required this.unit,
    required this.categoryId,
    required this.categoryName,
    required this.icon,
    required this.mitraId,
    this.availability = const MitraAvailabilityResult(
      status: MitraAvailabilityStatus.available,
    ),
    this.photoUrl,
  });
}

class _GreetingSection extends StatelessWidget {
  final String? userName;

  const _GreetingSection({this.userName});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final displayName = (userName != null && userName!.isNotEmpty)
        ? userName!
        : (l10n.isIndonesian ? 'Pengguna Ketok' : 'Ketok User');

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.isIndonesian ? 'Halo, $displayName' : 'Hello, $displayName',
            style: const TextStyle(color: KetokColors.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            l10n.isIndonesian ? 'Butuh bantuan hari ini?' : 'Need any help today?',
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  final VoidCallback? onSeeAll;
  const _SectionTitle({required this.title, this.onSeeAll});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
    child: Row(
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        const Spacer(),
        if (onSeeAll != null)
          TextButton(
            onPressed: onSeeAll,
            child: Text(context.l10n.viewAll),
          ),
      ],
    ),
  );
}

class _HomeSearchBar extends StatelessWidget {
  final VoidCallback onTap;

  const _HomeSearchBar({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.05),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.02),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: KetokColors.primary.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.search_rounded,
                      color: KetokColors.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      context.l10n.searchServiceHint,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoBannerSection extends StatefulWidget {
  final VoidCallback onTap;
  const _InfoBannerSection({required this.onTap});

  @override
  State<_InfoBannerSection> createState() => _InfoBannerSectionState();
}

class _InfoBannerSectionState extends State<_InfoBannerSection> {
  late final PageController _pageController;
  Timer? _autoSlideTimer;
  int _currentPage = 0;
  int _bannerCount = 3;
  final Map<String, Uint8List> _decodedDataUris = <String, Uint8List>{};

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _startTimer();
  }

  void _startTimer() {
    _autoSlideTimer?.cancel();
    _autoSlideTimer = Timer.periodic(const Duration(seconds: 4), (timer) {
      if (!mounted || !_pageController.hasClients || _bannerCount <= 1) return;
      final nextPage = (_currentPage + 1) % _bannerCount;
      _pageController.animateToPage(
        nextPage,
        duration: const Duration(milliseconds: 650),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  @override
  void dispose() {
    _autoSlideTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  VoidCallback? _resolveBannerTap(BuildContext context, String target) {
    switch (target) {
      case 'none':
        return null;
      case 'jasa_populer':
        return () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const JasaPopulerScreen()),
        );
      case 'semua_kategori':
        return () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const SemuaKategoriScreen()),
        );
      case 'tips_artikel':
        return () => Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => const TipsArtikelScreen()),
        );
      case 'cari_jasa':
      default:
        return widget.onTap;
    }
  }

  Uint8List? _decodeDataUri(String uri) {
    final cached = _decodedDataUris[uri];
    if (cached != null) return cached;
    try {
      final bytes = UriData.parse(uri).contentAsBytes();
      _decodedDataUris[uri] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isIndo = context.l10n.isIndonesian;
    return ValueListenableBuilder<List<AppBanner>>(
      valueListenable: BannerService.instance.bannersNotifier,
      builder: (context, dynamicBanners, _) {
        return ValueListenableBuilder<AppConfig?>(
          valueListenable: AppConfigService.instance.configNotifier,
          builder: (context, config, _) {
            final banners = <Widget>[];

            if (dynamicBanners.isNotEmpty) {
              for (final banner in dynamicBanners) {
                banners.add(
                  _buildImageBanner(
                    context,
                    banner.gambarUrl,
                    onTap: _resolveBannerTap(context, banner.tautanTujuan),
                  ),
                );
              }
            } else {
              final bannerUrl = config?.bannerPromoUrl;
              final hasCustomBanner = bannerUrl != null &&
                  (bannerUrl.startsWith('http://') ||
                      bannerUrl.startsWith('https://') ||
                      bannerUrl.startsWith('data:image/'));

              if (hasCustomBanner) {
                banners.add(
                  _buildImageBanner(context, bannerUrl, onTap: widget.onTap),
                );
              } else {
                banners.add(
                  _buildGradientBanner(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    tag: isIndo ? 'PROMO SPESIAL' : 'SPECIAL PROMO',
                    tagColor: const Color(0xFF38BDF8),
                    title: isIndo
                        ? 'Diskon 30% Layanan Pertama'
                        : '30% Off First Service',
                    subtitle: isIndo
                        ? 'Khusus pengguna baru Ketok. Tukang & teknisi profesional bergaransi.'
                        : 'Exclusive for new Ketok users. Guaranteed professional handymen & technicians.',
                    icon: Icons.handyman_rounded,
                  ),
                );
              }

              banners.addAll([
                _buildGradientBanner(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF065F46), Color(0xFF047857)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  tag: isIndo ? 'LAYANAN CEPAT' : 'FAST SERVICE',
                  tagColor: const Color(0xFF34D399),
                  title: isIndo
                      ? 'Teknisi Siap Datang Cepat'
                      : 'Technicians Ready Quickly',
                  subtitle: isIndo
                      ? 'Perbaikan darurat AC, pipa bocor & kelistrikan ditangani dalam hitungan jam.'
                      : 'Emergency repairs for AC, pipe leaks & electricity handled within hours.',
                  icon: Icons.flash_on_rounded,
                ),
                _buildGradientBanner(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF312E81), Color(0xFF1E1B4B)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  tag: isIndo ? 'GARANSI LAYANAN' : 'SERVICE GUARANTEE',
                  tagColor: const Color(0xFFA5B4FC),
                  title: isIndo
                      ? 'Tarif Pasti & Garansi Servis'
                      : 'Fixed Rates & Service Warranty',
                  subtitle: isIndo
                      ? 'Transparan tanpa biaya tersembunyi dengan jaminan servis hingga 30 hari.'
                      : 'Transparent with no hidden fees and up to 30 days service warranty.',
                  icon: Icons.verified_user_rounded,
                ),
              ]);
            }

            _bannerCount = banners.length;
            if (_currentPage >= _bannerCount) {
              _currentPage = 0;
            }

            return Column(
              children: [
                SizedBox(
                  height: 160,
                  child: PageView.builder(
                    controller: _pageController,
                    itemCount: banners.length,
                    onPageChanged: (index) {
                      setState(() => _currentPage = index);
                      _startTimer();
                    },
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: banners[index],
                    ),
                  ),
                ),
                if (banners.length > 1) ...[
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: List.generate(banners.length, (index) {
                      final isActive = index == _currentPage;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        height: 5,
                        width: isActive ? 20 : 6,
                        decoration: BoxDecoration(
                          color: isActive
                              ? KetokColors.primary
                              : const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      );
                    }),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildImageBanner(
    BuildContext context,
    String url, {
    VoidCallback? onTap,
  }) {
    final isIndo = context.l10n.isIndonesian;
    final fallbackBanner = _buildGradientBanner(
      gradient: const LinearGradient(
        colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
      ),
      tag: isIndo ? 'PROMO SPESIAL' : 'SPECIAL PROMO',
      tagColor: const Color(0xFF38BDF8),
      title: isIndo ? 'Diskon 30% Layanan Pertama' : '30% Off First Service',
      subtitle: isIndo
          ? 'Khusus pengguna baru Ketok. Tukang & teknisi terpercaya.'
          : 'Exclusive for new Ketok users. Trusted handymen & technicians.',
      icon: Icons.handyman_rounded,
    );

    Widget imageWidget;
    if (url.startsWith('data:image/')) {
      final bytes = _decodeDataUri(url);
      imageWidget = bytes != null
          ? Image.memory(
              bytes,
              fit: BoxFit.cover,
              width: double.infinity,
              height: double.infinity,
              errorBuilder: (context, error, stackTrace) => fallbackBanner,
            )
          : fallbackBanner;
    } else {
      imageWidget = Image.network(
        url,
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (context, error, stackTrace) => fallbackBanner,
      );
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: AspectRatio(aspectRatio: 16 / 7, child: imageWidget),
      ),
    );
  }

  Widget _buildGradientBanner({
    required LinearGradient gradient,
    required String tag,
    required Color tagColor,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    return InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF0F172A).withValues(alpha: 0.18),
              blurRadius: 12,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Stack(
          children: [
            Positioned(
              right: -10,
              bottom: -10,
              child: Opacity(
                opacity: 0.12,
                child: Icon(icon, size: 100, color: Colors.white),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        tag,
                        style: TextStyle(
                          color: tagColor,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 12,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryGrid extends StatelessWidget {
  final List<(String, IconData)> categories;
  const _CategoryGrid({required this.categories});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: categories.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 10,
        childAspectRatio: 1.1,
      ),
      itemBuilder: (context, index) {
        final category = categories[index];
        return InkWell(
          onTap: () => Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => JasaKategoriScreen(
                categoryName: category.$1,
                icon: category.$2,
              ),
            ),
          ),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: KetokColors.surfaceLow,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    category.$2,
                    size: 22,
                    color: const Color(0xFF030813),
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  category.$1,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF191C1E),
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _ServiceTile extends StatelessWidget {
  final _PopularService service;
  final VoidCallback onTap;

  const _ServiceTile({required this.service, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isIndo = context.l10n.isIndonesian;
    final isAvailable = service.availability.isAvailable;

    final thumbChild = service.photoUrl != null
        ? Image.network(
            service.photoUrl!,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => Container(
              color: KetokColors.primary.withValues(alpha: 0.05),
              child: Icon(
                service.icon,
                size: 36,
                color: isAvailable ? KetokColors.primary : const Color(0xFF94A3B8),
              ),
            ),
          )
        : Container(
            color: isAvailable
                ? KetokColors.primary.withValues(alpha: 0.05)
                : const Color(0xFFE2E8F0),
            child: Icon(
              service.icon,
              size: 36,
              color: isAvailable ? KetokColors.primary : const Color(0xFF94A3B8),
            ),
          );

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isAvailable ? Colors.white : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isAvailable ? const Color(0xFFE2E8F0) : const Color(0xFFCBD5E1),
          width: 1.1,
        ),
        boxShadow: isAvailable
            ? [
                BoxShadow(
                  color: const Color(0xFF0F172A).withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Compact thumbnail (84 x 84)
                    Container(
                      width: 84,
                      height: 84,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: isAvailable
                            ? thumbChild
                            : ColorFiltered(
                                colorFilter: ketokGreyscaleColorFilter,
                                child: thumbChild,
                              ),
                      ),
                    ),
                    const SizedBox(width: 14),

                    // Service detail info
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  service.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    color: isAvailable
                                        ? const Color(0xFF0F172A)
                                        : const Color(0xFF64748B),
                                    height: 1.25,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                decoration: BoxDecoration(
                                  color: isAvailable
                                      ? const Color(0xFFFEF3C7)
                                      : const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.star_rounded,
                                      size: 14,
                                      color: isAvailable
                                          ? const Color(0xFFD97706)
                                          : const Color(0xFF64748B),
                                    ),
                                    const SizedBox(width: 3),
                                    Text(
                                      '4.9',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: isAvailable
                                            ? const Color(0xFFB45309)
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Row(
                            children: [
                              const Icon(
                                Icons.storefront_outlined,
                                size: 14,
                                color: Color(0xFF64748B),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  service.company,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ),
                              Container(
                                margin: const EdgeInsets.only(left: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isAvailable
                                      ? const Color(0xFFECFDF5)
                                      : const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  service.availability.badgeLabel(isIndo),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                    color: isAvailable
                                        ? const Color(0xFF059669)
                                        : const Color(0xFF475569),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            service.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF94A3B8),
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(color: Color(0xFFF1F5F9), height: 1),
                const SizedBox(height: 10),

                // Clean Footer row with Price and Visit badge
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isIndo ? 'Mulai dari' : 'Starts from',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            formatServicePrice(service.price),
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              color: isAvailable
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${context.l10n.isIndonesian ? 'Kunjungan' : 'Visit'}: ${formatFixedPrice(service.visitPrice)}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF475569),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 13,
                          color: Color(0xFF94A3B8),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
