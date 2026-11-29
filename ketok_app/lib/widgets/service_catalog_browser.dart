import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../l10n/app_localizations.dart';
import '../screens/quick_menu/jasa_detail_screen.dart';
import '../screens/quick_menu/quick_menu_shared.dart';
import '../utils/mitra_availability.dart';
import 'ketok_colors.dart';

/// Komponen katalog & pencarian jasa yang dapat dipakai ulang oleh halaman Cari Jasa,
/// halaman Kategori Quick Menu, dan halaman Jasa Populer.
class ServiceCatalogBrowser extends StatefulWidget {
  final String? appBarTitle;
  final IconData? appBarIcon;
  final String? lockedMainCategory;
  final List<String>? matchingCategoryGroups;
  final bool showSuggestWhenEmpty;
  final bool autofocusSearch;
  final int? popularLimit;
  final String? searchHintId;
  final String? searchHintEn;

  const ServiceCatalogBrowser({
    super.key,
    this.appBarTitle,
    this.appBarIcon,
    this.lockedMainCategory,
    this.matchingCategoryGroups,
    this.showSuggestWhenEmpty = false,
    this.autofocusSearch = false,
    this.popularLimit,
    this.searchHintId,
    this.searchHintEn,
  });

  @override
  State<ServiceCatalogBrowser> createState() => _ServiceCatalogBrowserState();
}

class _ServiceCatalogBrowserState extends State<ServiceCatalogBrowser> {
  static const _recentPrefsKey = 'ketok_recent_searches_v1';

  final _searchController = TextEditingController();
  Future<_CatalogDataset>? _datasetFuture;

  String _query = '';
  String _sort = 'Semua'; // Semua | Rating | Tersedia | Harga Termurah

  // Filter Wilayah bertingkat (Provinsi -> Kota -> Kecamatan -> Kelurahan)
  String? _selectedProvinsi;
  String? _selectedKota;
  String? _selectedKecamatan;
  String? _selectedKelurahan;

  // Filter Kategori Utama -> Sub Kategori
  String? _selectedMainCategory;
  int? _selectedSubCategoryId;

  List<String> _recentSearches = [];

  bool get _isCategoryLocked => widget.lockedMainCategory != null;

  bool get _hasWilayahFilter =>
      _selectedProvinsi != null ||
      _selectedKota != null ||
      _selectedKecamatan != null ||
      _selectedKelurahan != null;

  bool get _hasCategoryFilter =>
      (!_isCategoryLocked && _selectedMainCategory != null) ||
      _selectedSubCategoryId != null;

  bool get _hasActiveFilters => _hasWilayahFilter || _hasCategoryFilter;

  int get _activeFilterCount =>
      (_hasWilayahFilter ? 1 : 0) + (_hasCategoryFilter ? 1 : 0);

  bool get _showResultsView =>
      !widget.showSuggestWhenEmpty || _query.isNotEmpty || _hasActiveFilters;

  @override
  void initState() {
    super.initState();
    _selectedMainCategory = widget.lockedMainCategory;
    _datasetFuture = _loadDataset();
    if (widget.showSuggestWhenEmpty) {
      _loadRecentSearches();
    }
    _searchController.addListener(_handleSearchChanged);
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_handleSearchChanged)
      ..dispose();
    super.dispose();
  }

  void _handleSearchChanged() {
    final next = _searchController.text.trim().toLowerCase();
    if (next != _query) {
      setState(() => _query = next);
    }
  }

  Future<void> _loadRecentSearches() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_recentPrefsKey) ?? const [];
      if (mounted) {
        setState(() => _recentSearches = list);
      }
    } catch (_) {}
  }

  Future<void> _saveRecentSearch(String term) async {
    if (!widget.showSuggestWhenEmpty) return;
    final clean = term.trim();
    if (clean.isEmpty) return;
    final updated = [
      clean,
      ..._recentSearches.where((e) => e.toLowerCase() != clean.toLowerCase()),
    ].take(8).toList();
    setState(() => _recentSearches = updated);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_recentPrefsKey, updated);
    } catch (_) {}
  }

  Future<void> _clearRecentSearches() async {
    setState(() => _recentSearches = []);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_recentPrefsKey);
    } catch (_) {}
  }

  void _applySuggestion(String term) {
    _searchController.text = term;
    _searchController.selection = TextSelection.fromPosition(
      TextPosition(offset: term.length),
    );
    _saveRecentSearch(term);
  }

  Future<_CatalogDataset> _loadDataset() async {
    final client = Supabase.instance.client;

    var baseQuery = client
        .from('mitra_layanan')
        .select(
          'id_layanan_mitra, mitra_id, katagori_id, nama_jasa, deskripsi, tarif_mulai, tarif_selesai, satuan_tarif, biaya_kunjungan, foto_url',
        )
        .eq('aktif', true)
        .order('diperbarui_pada', ascending: false);

    final rowsRaw = widget.popularLimit != null
        ? await baseQuery.limit(widget.popularLimit!)
        : await baseQuery;

    final allCatsRaw = await client
        .from('kategori_layanan')
        .select('id_katagori, nama_katagori, kelompok, deskripsi')
        .order('id_katagori');

    List<dynamic> mainCatsRaw = const [];
    try {
      mainCatsRaw = await client
          .from('kategori_utama')
          .select('id_kelompok, nama_kelompok')
          .order('id_kelompok');
    } catch (_) {}

    List<dynamic> wilayahRowsRaw = const [];
    try {
      wilayahRowsRaw = await client
          .from('wilayah_malang')
          .select('nama, tipe, parent_nama')
          .order('nama');
    } catch (_) {}

    final mitraIds =
        rowsRaw.map((r) => r['mitra_id']).whereType<int>().toSet().toList();

    final userNames = <int, String>{};
    final profileMap = <int, Map<String, dynamic>>{};
    final schedulesByMitra = <int, List<Map<String, dynamic>>>{};
    final ratingSumByMitra = <int, int>{};
    final ratingCountByMitra = <int, int>{};

    if (mitraIds.isNotEmpty) {
      final users = await client
          .from('users')
          .select('id_user, nama')
          .inFilter('id_user', mitraIds);
      for (final u in users) {
        userNames[u['id_user'] as int] =
            (u['nama'] as String?) ?? 'Mitra Ketok';
      }

      final profiles = await client
          .from('mitra_profil')
          .select(
            'user_id, nama_usaha, status_online, provinsi, kota, kecamatan, kelurahan, wilayah_operasional',
          )
          .inFilter('user_id', mitraIds);
      for (final p in profiles) {
        profileMap[p['user_id'] as int] = Map<String, dynamic>.from(p);
      }

      try {
        final scheduleRows = await client
            .from('mitra_jadwal_kerja')
            .select('mitra_id, hari, aktif, jam_mulai, jam_selesai')
            .inFilter('mitra_id', mitraIds);
        for (final row in scheduleRows) {
          final mid = row['mitra_id'];
          if (mid is int) {
            schedulesByMitra.putIfAbsent(mid, () => []).add(
                  Map<String, dynamic>.from(row),
                );
          }
        }
      } catch (_) {}

      try {
        final orderRows = await client
            .from('pesanan')
            .select('id_pesanan, mitra_id')
            .inFilter('mitra_id', mitraIds);
        final orderToMitra = <int, int>{};
        for (final o in orderRows) {
          final oid = o['id_pesanan'];
          final mid = o['mitra_id'];
          if (oid is int && mid is int) {
            orderToMitra[oid] = mid;
          }
        }
        if (orderToMitra.isNotEmpty) {
          final reviewRows = await client
              .from('ulasan')
              .select('pesanan_id, rating')
              .inFilter('pesanan_id', orderToMitra.keys.toList());
          for (final rev in reviewRows) {
            final oid = rev['pesanan_id'];
            final rating = rev['rating'];
            if (oid is int && rating is num) {
              final mid = orderToMitra[oid];
              if (mid != null) {
                ratingSumByMitra[mid] =
                    (ratingSumByMitra[mid] ?? 0) + rating.round();
                ratingCountByMitra[mid] = (ratingCountByMitra[mid] ?? 0) + 1;
              }
            }
          }
        }
      } catch (_) {}
    }

    final categoryRows = <int, Map<String, dynamic>>{};
    final mainCategoryOrder = <String>[];
    for (final m in mainCatsRaw) {
      final name = (m['nama_kelompok'] as String?)?.trim();
      if (name != null &&
          name.isNotEmpty &&
          !mainCategoryOrder.contains(name)) {
        mainCategoryOrder.add(name);
      }
    }

    final subCategoriesByMain = <String, List<_SubCategoryOption>>{};
    for (final row in allCatsRaw) {
      final id = row['id_katagori'] as int;
      final subName = (row['nama_katagori'] as String?)?.trim() ?? '';
      final mainName = (row['kelompok'] as String?)?.trim() ?? '';
      categoryRows[id] = Map<String, dynamic>.from(row);

      if (mainName.isNotEmpty) {
        if (!mainCategoryOrder.contains(mainName)) {
          mainCategoryOrder.add(mainName);
        }
        if (subName.isNotEmpty &&
            subName.toLowerCase() != mainName.toLowerCase()) {
          subCategoriesByMain
              .putIfAbsent(mainName, () => [])
              .add(_SubCategoryOption(id: id, name: subName));
        }
      }
    }

    final regionNodes = <Map<String, String?>>[];
    void addRegionNode(String? nama, String tipe, String? parent) {
      final clean = nama?.trim();
      if (clean == null || clean.isEmpty) return;
      final cleanParent = parent?.trim();
      final exists = regionNodes.any(
        (n) =>
            n['nama']!.toLowerCase() == clean.toLowerCase() &&
            n['tipe'] == tipe &&
            (n['parent_nama'] ?? '').toLowerCase() ==
                (cleanParent ?? '').toLowerCase(),
      );
      if (!exists) {
        regionNodes.add({
          'nama': clean,
          'tipe': tipe,
          'parent_nama': cleanParent,
        });
      }
    }

    for (final w in wilayahRowsRaw) {
      addRegionNode(
        w['nama'] as String?,
        (w['tipe'] as String? ?? '').toLowerCase(),
        w['parent_nama'] as String?,
      );
    }
    for (final p in profileMap.values) {
      final prov = p['provinsi'] as String?;
      final kota = p['kota'] as String?;
      final kec = p['kecamatan'] as String?;
      final kel = p['kelurahan'] as String?;
      addRegionNode(prov, 'provinsi', null);
      addRegionNode(kota, 'kota', prov);
      addRegionNode(kec, 'kecamatan', kota);
      addRegionNode(kel, 'kelurahan', kec);
    }

    final services = <_CatalogService>[];
    for (final row in rowsRaw) {
      final category = categoryRows[row['katagori_id']];
      final catName = category?['nama_katagori'] as String? ?? 'Layanan Ketok';
      final mainCatName =
          (category?['kelompok'] as String?)?.trim().isNotEmpty == true
          ? (category!['kelompok'] as String).trim()
          : catName;

      // Jika layar ini dikunci pada kategori Quick Menu tertentu, filter langsung di sumber
      if (widget.lockedMainCategory != null) {
        final target = widget.lockedMainCategory!.toLowerCase().trim();
        final groups = widget.matchingCategoryGroups ?? [target];
        final matchesLocked =
            catName.toLowerCase().trim() == target ||
            mainCatName.toLowerCase().trim() == target ||
            groups.contains(mainCatName.toLowerCase().trim()) ||
            groups.contains(catName.toLowerCase().trim());
        if (!matchesLocked) continue;
      }

      final rawNamaJasa = (row['nama_jasa'] as String?)?.trim();
      final name = (rawNamaJasa != null && rawNamaJasa.isNotEmpty)
          ? rawNamaJasa
          : catName;
      final rawDesc = (row['deskripsi'] as String?)?.trim();
      final desc = (rawDesc != null && rawDesc.isNotEmpty)
          ? rawDesc
          : (category?['deskripsi'] as String? ??
              'Layanan profesional dari mitra Ketok.');

      final mitraId = row['mitra_id'] as int;
      final p = profileMap[mitraId];
      final company = (p?['nama_usaha'] as String?)?.trim();
      final isOnline = p?['status_online'] == true;
      final provinsi = (p?['provinsi'] as String?)?.trim() ?? '';
      final kota = (p?['kota'] as String?)?.trim() ?? '';
      final kecamatan = (p?['kecamatan'] as String?)?.trim() ?? '';
      final kelurahan = (p?['kelurahan'] as String?)?.trim() ?? '';
      final wilayahOps = (p?['wilayah_operasional'] as String?)?.trim() ?? '';

      String regionLabel = '';
      if (kecamatan.isNotEmpty && kota.isNotEmpty) {
        regionLabel = '$kecamatan, $kota';
      } else if (wilayahOps.isNotEmpty) {
        regionLabel = wilayahOps;
      } else if (kota.isNotEmpty) {
        regionLabel = kota;
      } else if (provinsi.isNotEmpty) {
        regionLabel = provinsi;
      }

      final rCount = ratingCountByMitra[mitraId] ?? 0;
      final rAvg = rCount > 0 ? (ratingSumByMitra[mitraId]! / rCount) : null;
      final availability = MitraAvailabilityEvaluator.evaluate(
        isOnline: isOnline,
        schedules: schedulesByMitra[mitraId] ?? const [],
      );

      services.add(
        _CatalogService(
          idJasa: row['id_layanan_mitra'] as int?,
          name: name,
          company: (company != null && company.isNotEmpty)
              ? company
              : (userNames[mitraId] ?? 'Mitra Ketok'),
          mitraName: userNames[mitraId] ?? 'Mitra Ketok',
          description: desc,
          price: row['tarif_mulai'],
          priceEnd: row['tarif_selesai'],
          visitPrice: row['biaya_kunjungan'] ?? 50000,
          unit: row['satuan_tarif'] as String? ?? 'per layanan',
          categoryId: row['katagori_id'] as int,
          subCategoryName: catName,
          mainCategoryName: mainCatName,
          icon: _iconFor(catName),
          photoUrl: row['foto_url'] as String?,
          mitraId: mitraId,
          isAvailable: availability.isAvailable,
          availability: availability,
          rating: rAvg,
          reviewCount: rCount,
          provinsi: provinsi,
          kota: kota,
          kecamatan: kecamatan,
          kelurahan: kelurahan,
          wilayahOperasional: wilayahOps,
          regionLabel: regionLabel,
        ),
      );
    }

    final popularTerms = <String>[];
    void addPopular(String? raw) {
      final clean = raw?.trim();
      if (clean == null || clean.isEmpty) return;
      if (!popularTerms.any((e) => e.toLowerCase() == clean.toLowerCase())) {
        popularTerms.add(clean);
      }
    }

    for (final s in services) {
      addPopular(s.name);
      if (popularTerms.length >= 6) break;
    }
    for (final c in allCatsRaw) {
      if (popularTerms.length >= 10) break;
      final sub = (c['nama_katagori'] as String?)?.trim();
      final grp = (c['kelompok'] as String?)?.trim();
      if (sub != null && sub.toLowerCase() != grp?.toLowerCase()) {
        addPopular(sub);
      }
    }

    return _CatalogDataset(
      services: services,
      mainCategories: mainCategoryOrder,
      subCategoriesByMain: subCategoriesByMain,
      regionNodes: regionNodes,
      popularSuggestions: popularTerms,
    );
  }

  List<_CatalogService> _filtered(List<_CatalogService> services) {
    var list = services;

    if (_query.isNotEmpty) {
      list = list
          .where(
            (service) =>
                service.name.toLowerCase().contains(_query) ||
                service.company.toLowerCase().contains(_query) ||
                service.description.toLowerCase().contains(_query) ||
                service.mainCategoryName.toLowerCase().contains(_query) ||
                service.subCategoryName.toLowerCase().contains(_query) ||
                service.regionLabel.toLowerCase().contains(_query),
          )
          .toList();
    }

    if (_selectedProvinsi != null) {
      final pLower = _selectedProvinsi!.toLowerCase();
      list = list
          .where(
            (s) =>
                s.provinsi.toLowerCase() == pLower ||
                s.wilayahOperasional.toLowerCase().contains(pLower),
          )
          .toList();
    }
    if (_selectedKota != null) {
      final kLower = _selectedKota!.toLowerCase();
      list = list
          .where(
            (s) =>
                s.kota.toLowerCase() == kLower ||
                s.wilayahOperasional.toLowerCase().contains(kLower),
          )
          .toList();
    }
    if (_selectedKecamatan != null) {
      final kcLower = _selectedKecamatan!.toLowerCase();
      list = list
          .where(
            (s) =>
                s.kecamatan.toLowerCase() == kcLower ||
                s.wilayahOperasional.toLowerCase().contains(kcLower),
          )
          .toList();
    }
    if (_selectedKelurahan != null) {
      final klLower = _selectedKelurahan!.toLowerCase();
      list = list
          .where(
            (s) =>
                s.kelurahan.toLowerCase() == klLower ||
                s.wilayahOperasional.toLowerCase().contains(klLower),
          )
          .toList();
    }

    if (_selectedSubCategoryId != null) {
      list = list
          .where((service) => service.categoryId == _selectedSubCategoryId)
          .toList();
    } else if (!_isCategoryLocked &&
        _selectedMainCategory != null &&
        _selectedMainCategory!.isNotEmpty) {
      final mLower = _selectedMainCategory!.toLowerCase();
      list = list
          .where(
            (service) => service.mainCategoryName.toLowerCase() == mLower,
          )
          .toList();
    }

    if (_sort == 'Tersedia') {
      list = list.where((service) => service.isAvailable).toList();
    } else if (_sort == 'Rating') {
      list = List.of(list)
        ..sort((a, b) {
          final ra = a.rating ?? -1;
          final rb = b.rating ?? -1;
          final cmp = rb.compareTo(ra);
          if (cmp != 0) return cmp;
          return b.reviewCount.compareTo(a.reviewCount);
        });
    } else if (_sort == 'Harga Termurah') {
      list = List.of(list)
        ..sort((a, b) {
          final pa = (a.price is num)
              ? (a.price as num)
              : (num.tryParse(a.price.toString()) ?? 0);
          final pb = (b.price is num)
              ? (b.price as num)
              : (num.tryParse(b.price.toString()) ?? 0);
          return pa.compareTo(pb);
        });
    }

    return list;
  }

  IconData _iconFor(String name) {
    final value = name.toLowerCase();
    if (value.contains('ac')) return Icons.ac_unit_rounded;
    if (value.contains('listrik')) return Icons.electrical_services_rounded;
    if (value.contains('mesin cuci')) {
      return Icons.local_laundry_service_rounded;
    }
    if (value.contains('clean')) return Icons.cleaning_services_rounded;
    return Icons.handyman_rounded;
  }

  void _openDetail(_CatalogService service) {
    if (_query.isNotEmpty) {
      _saveRecentSearch(_searchController.text.trim());
    }
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => JasaDetailScreen(
          service: service.toMap(),
          categoryName: service.subCategoryName,
          icon: service.icon,
        ),
      ),
    );
  }

  List<String> _wilayahOptions(
    List<Map<String, String?>> nodes,
    String tipe, {
    String? parentNama,
  }) {
    final items = <String>[];
    for (final n in nodes) {
      if (n['tipe'] != tipe) continue;
      if (parentNama != null &&
          (n['parent_nama'] ?? '').toLowerCase() != parentNama.toLowerCase()) {
        continue;
      }
      final name = n['nama']!;
      if (!items.any((e) => e.toLowerCase() == name.toLowerCase())) {
        items.add(name);
      }
    }
    items.sort();
    return items;
  }

  List<_SubCategoryOption> _subCategoriesForLockedCategory(
    _CatalogDataset dataset,
  ) {
    final target = widget.lockedMainCategory?.toLowerCase().trim();
    if (target == null) return const [];
    final groups = widget.matchingCategoryGroups ?? [target];
    final result = <_SubCategoryOption>[];
    for (final entry in dataset.subCategoriesByMain.entries) {
      final k = entry.key.toLowerCase().trim();
      if (k == target || groups.contains(k)) {
        result.addAll(entry.value);
      }
    }
    return result;
  }

  Future<void> _showUnifiedFilterSheet(_CatalogDataset dataset) async {
    final isIndo = context.l10n.isIndonesian;

    String tempSort = _sort;
    String? tempProvinsi = _selectedProvinsi;
    String? tempKota = _selectedKota;
    String? tempKecamatan = _selectedKecamatan;
    String? tempKelurahan = _selectedKelurahan;
    String? tempMainCat = _selectedMainCategory;
    int? tempSubCatId = _selectedSubCategoryId;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final provinces = _wilayahOptions(dataset.regionNodes, 'provinsi');
          final cities = _wilayahOptions(
            dataset.regionNodes,
            'kota',
            parentNama: tempProvinsi,
          );
          final districts = _wilayahOptions(
            dataset.regionNodes,
            'kecamatan',
            parentNama: tempKota,
          );
          final villages = _wilayahOptions(
            dataset.regionNodes,
            'kelurahan',
            parentNama: tempKecamatan,
          );
          final activeSubCats = _isCategoryLocked
              ? _subCategoriesForLockedCategory(dataset)
              : (tempMainCat != null
                    ? (dataset.subCategoriesByMain[tempMainCat] ??
                          const <_SubCategoryOption>[])
                    : const <_SubCategoryOption>[]);

          return SafeArea(
            child: DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.78,
              minChildSize: 0.5,
              maxChildSize: 0.92,
              builder: (_, scrollController) => Column(
                children: [
                  const SizedBox(height: 12),
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.shade300,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.tune_rounded,
                          color: KetokColors.primary,
                          size: 20,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            isIndo ? 'Filter Pencarian' : 'Search Filters',
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            setSheetState(() {
                              tempSort = 'Semua';
                              tempProvinsi = null;
                              tempKota = null;
                              tempKecamatan = null;
                              tempKelurahan = null;
                              if (!_isCategoryLocked) tempMainCat = null;
                              tempSubCatId = null;
                            });
                          },
                          child: Text(
                            isIndo ? 'Reset' : 'Reset',
                            style: const TextStyle(
                              color: Color(0xFFDC2626),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      children: [
                        Text(
                          isIndo ? 'Urutkan & Tampilkan' : 'Sort & Show',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ('Semua', isIndo ? 'Semua' : 'All'),
                            ('Rating', 'Rating'),
                            ('Tersedia', isIndo ? 'Tersedia' : 'Available'),
                            (
                              'Harga Termurah',
                              isIndo ? 'Harga Termurah' : 'Lowest Price',
                            ),
                          ].map((opt) {
                            final selected = tempSort == opt.$1;
                            return ChoiceChip(
                              label: Text(opt.$2),
                              selected: selected,
                              onSelected: (_) =>
                                  setSheetState(() => tempSort = opt.$1),
                              showCheckmark: false,
                              selectedColor: KetokColors.primary,
                              backgroundColor: const Color(0xFFF1F5F9),
                              side: BorderSide.none,
                              labelStyle: TextStyle(
                                fontSize: 12.5,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFF334155),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 22),

                        Text(
                          isIndo ? 'Wilayah' : 'Region',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          isIndo
                              ? 'Pilih dari Provinsi hingga Kelurahan (opsional per tingkat)'
                              : 'Select from Province down to Village (any level)',
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        const SizedBox(height: 10),
                        _RegionDropdownField(
                          label: isIndo ? 'Provinsi' : 'Province',
                          hint: isIndo ? 'Semua Provinsi' : 'All Provinces',
                          value: tempProvinsi,
                          items: provinces,
                          onChanged: (val) {
                            setSheetState(() {
                              tempProvinsi = val;
                              tempKota = null;
                              tempKecamatan = null;
                              tempKelurahan = null;
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                        _RegionDropdownField(
                          label: isIndo ? 'Kota / Kabupaten' : 'City / Regency',
                          hint: isIndo
                              ? 'Semua Kota / Kabupaten'
                              : 'All Cities',
                          value: tempKota,
                          items: cities,
                          onChanged: (val) {
                            setSheetState(() {
                              tempKota = val;
                              tempKecamatan = null;
                              tempKelurahan = null;
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                        _RegionDropdownField(
                          label: isIndo ? 'Kecamatan' : 'District',
                          hint: isIndo ? 'Semua Kecamatan' : 'All Districts',
                          value: tempKecamatan,
                          items: districts,
                          onChanged: (val) {
                            setSheetState(() {
                              tempKecamatan = val;
                              tempKelurahan = null;
                            });
                          },
                        ),
                        const SizedBox(height: 10),
                        _RegionDropdownField(
                          label: isIndo
                              ? 'Kelurahan / Desa'
                              : 'Sub-district / Village',
                          hint: isIndo ? 'Semua Kelurahan' : 'All Villages',
                          value: tempKelurahan,
                          items: villages,
                          onChanged: (val) {
                            setSheetState(() => tempKelurahan = val);
                          },
                        ),
                        const SizedBox(height: 22),

                        if (!_isCategoryLocked) ...[
                          Text(
                            isIndo ? 'Kategori Utama' : 'Main Category',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              ChoiceChip(
                                label: Text(
                                  isIndo ? 'Semua Kategori' : 'All Categories',
                                ),
                                selected: tempMainCat == null,
                                onSelected: (_) {
                                  setSheetState(() {
                                    tempMainCat = null;
                                    tempSubCatId = null;
                                  });
                                },
                                showCheckmark: false,
                                selectedColor: KetokColors.primary,
                                backgroundColor: const Color(0xFFF1F5F9),
                                side: BorderSide.none,
                                labelStyle: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: tempMainCat == null
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: tempMainCat == null
                                      ? Colors.white
                                      : const Color(0xFF334155),
                                ),
                              ),
                              for (final mainCat in dataset.mainCategories)
                                ChoiceChip(
                                  label: Text(mainCat),
                                  selected: tempMainCat == mainCat,
                                  onSelected: (_) {
                                    setSheetState(() {
                                      tempMainCat = mainCat;
                                      tempSubCatId = null;
                                    });
                                  },
                                  showCheckmark: false,
                                  selectedColor: KetokColors.primary,
                                  backgroundColor: const Color(0xFFF1F5F9),
                                  side: BorderSide.none,
                                  labelStyle: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: tempMainCat == mainCat
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                    color: tempMainCat == mainCat
                                        ? Colors.white
                                        : const Color(0xFF334155),
                                  ),
                                ),
                            ],
                          ),
                        ],
                        if (activeSubCats.isNotEmpty) ...[
                          if (!_isCategoryLocked) const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isIndo
                                      ? 'Sub Kategori${tempMainCat != null ? ' ($tempMainCat)' : ''}'
                                      : 'Subcategories${tempMainCat != null ? ' ($tempMainCat)' : ''}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF334155),
                                  ),
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    ChoiceChip(
                                      label: Text(
                                        isIndo ? 'Semua Sub Kategori' : 'All',
                                      ),
                                      selected: tempSubCatId == null,
                                      onSelected: (_) {
                                        setSheetState(() {
                                          tempSubCatId = null;
                                        });
                                      },
                                      showCheckmark: false,
                                      selectedColor: KetokColors.primary,
                                      backgroundColor: Colors.white,
                                      side: BorderSide(
                                        color: tempSubCatId == null
                                            ? KetokColors.primary
                                            : const Color(0xFFE2E8F0),
                                      ),
                                      labelStyle: TextStyle(
                                        fontSize: 12,
                                        fontWeight: tempSubCatId == null
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: tempSubCatId == null
                                            ? Colors.white
                                            : const Color(0xFF475569),
                                      ),
                                    ),
                                    for (final sub in activeSubCats)
                                      ChoiceChip(
                                        label: Text(sub.name),
                                        selected: tempSubCatId == sub.id,
                                        onSelected: (_) {
                                          setSheetState(() {
                                            tempSubCatId = sub.id;
                                          });
                                        },
                                        showCheckmark: false,
                                        selectedColor: KetokColors.primary,
                                        backgroundColor: Colors.white,
                                        side: BorderSide(
                                          color: tempSubCatId == sub.id
                                              ? KetokColors.primary
                                              : const Color(0xFFE2E8F0),
                                        ),
                                        labelStyle: TextStyle(
                                          fontSize: 12,
                                          fontWeight: tempSubCatId == sub.id
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: tempSubCatId == sub.id
                                              ? Colors.white
                                              : const Color(0xFF475569),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
                    ),
                    child: SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: () {
                          setState(() {
                            _sort = tempSort;
                            _selectedProvinsi = tempProvinsi;
                            _selectedKota = tempKota;
                            _selectedKecamatan = tempKecamatan;
                            _selectedKelurahan = tempKelurahan;
                            _selectedMainCategory = tempMainCat;
                            _selectedSubCategoryId = tempSubCatId;
                          });
                          Navigator.pop(ctx);
                        },
                        style: FilledButton.styleFrom(
                          backgroundColor: KetokColors.primary,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          isIndo ? 'Terapkan Filter' : 'Apply Filters',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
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

  Widget _buildSearchField(bool isIndo) {
    final hint = isIndo
        ? (widget.searchHintId ?? 'Cari jasa, tukang, atau layanan...')
        : (widget.searchHintEn ?? 'Search services, technicians...');

    return Container(
      height: 42,
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: TextField(
        controller: _searchController,
        autofocus: widget.autofocusSearch,
        textInputAction: TextInputAction.search,
        onSubmitted: (val) {
          if (val.trim().isNotEmpty) {
            _saveRecentSearch(val.trim());
          }
        },
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: const TextStyle(
            color: Color(0xFF94A3B8),
            fontSize: 13.5,
            fontWeight: FontWeight.w500,
          ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: Color(0xFF64748B),
            size: 20,
          ),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  onPressed: _searchController.clear,
                  icon: const Icon(
                    Icons.cancel_rounded,
                    size: 18,
                    color: Color(0xFF94A3B8),
                  ),
                ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 10,
            vertical: 10,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isIndo = l10n.isIndonesian;
    _datasetFuture ??= _loadDataset();
    final hasAppBarTitle = widget.appBarTitle != null;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
          color: const Color(0xFF1B1D2B),
          tooltip: isIndo ? 'Kembali' : 'Back',
        ),
        titleSpacing: hasAppBarTitle ? 4 : 0,
        title: hasAppBarTitle
            ? Row(
                children: [
                  if (widget.appBarIcon != null) ...[
                    Icon(widget.appBarIcon, size: 20, color: KetokColors.primary),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      widget.appBarTitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              )
            : Padding(
                padding: const EdgeInsets.only(right: 12),
                child: _buildSearchField(isIndo),
              ),
      ),
      body: SafeArea(
        child: FutureBuilder<_CatalogDataset>(
          future: _datasetFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) {
              return Center(
                child: QuickMenuEmptyState(
                  icon: Icons.cloud_off_outlined,
                  title: isIndo
                      ? 'Layanan belum dapat dimuat'
                      : 'Unable to load services',
                  subtitle: '${snapshot.error}',
                ),
              );
            }

            final dataset = snapshot.data ??
                const _CatalogDataset(
                  services: [],
                  mainCategories: [],
                  subCategoriesByMain: {},
                  regionNodes: [],
                  popularSuggestions: [],
                );

            if (!_showResultsView) {
              return _buildSuggestSearchView(context, dataset);
            }

            final services = _filtered(dataset.services);

            return Column(
              children: [
                if (hasAppBarTitle)
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
                    child: _buildSearchField(isIndo),
                  ),
                _buildSingleFilterRow(context, dataset),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async {
                      setState(() => _datasetFuture = _loadDataset());
                      await _datasetFuture;
                    },
                    color: KetokColors.primary,
                    child: services.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              const SizedBox(height: 80),
                              QuickMenuEmptyState(
                                icon: Icons.search_off_rounded,
                                title: isIndo
                                    ? 'Jasa tidak ditemukan'
                                    : 'Service not found',
                                subtitle: isIndo
                                    ? 'Coba ubah kata kunci atau filter pencarian.'
                                    : 'Try changing keywords or filters.',
                              ),
                            ],
                          )
                        : ListView.separated(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                            itemCount: services.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 12),
                            itemBuilder: (context, index) => _ResultCard(
                              service: services[index],
                              onTap: () => _openDetail(services[index]),
                            ),
                          ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildSuggestSearchView(
    BuildContext context,
    _CatalogDataset dataset,
  ) {
    final isIndo = context.l10n.isIndonesian;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        if (_recentSearches.isNotEmpty) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                isIndo ? 'Pencarian Terakhir' : 'Recent Searches',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              TextButton(
                onPressed: _clearRecentSearches,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  isIndo ? 'Hapus' : 'Clear',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFFDC2626),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _recentSearches.map((term) {
              return ActionChip(
                avatar: const Icon(
                  Icons.history_rounded,
                  size: 16,
                  color: Color(0xFF64748B),
                ),
                label: Text(
                  term,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF334155),
                  ),
                ),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFFE2E8F0)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                onPressed: () => _applySuggestion(term),
              );
            }).toList(),
          ),
          const SizedBox(height: 22),
        ],
        if (dataset.popularSuggestions.isNotEmpty) ...[
          Text(
            isIndo ? 'Saran Pencarian' : 'Suggested Searches',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: dataset.popularSuggestions.map((term) {
              return ActionChip(
                avatar: const Icon(
                  Icons.trending_up_rounded,
                  size: 16,
                  color: KetokColors.primary,
                ),
                label: Text(
                  term,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1E293B),
                  ),
                ),
                backgroundColor: Colors.white,
                side: const BorderSide(color: Color(0xFFE2E8F0)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                onPressed: () => _applySuggestion(term),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }

  /// Satu baris horizontal bergaya GoFood:
  /// [Ikon Filter tetap di kiri] | Semua • Rating • Tersedia • Harga Termurah
  Widget _buildSingleFilterRow(
    BuildContext context,
    _CatalogDataset dataset,
  ) {
    final isIndo = context.l10n.isIndonesian;

    final sorts = [
      (isIndo ? 'Semua' : 'All', 'Semua', Icons.grid_view_rounded),
      ('Rating', 'Rating', Icons.star_rounded),
      (
        isIndo ? 'Tersedia' : 'Available',
        'Tersedia',
        Icons.check_circle_outline_rounded,
      ),
      (
        isIndo ? 'Harga Termurah' : 'Lowest Price',
        'Harga Termurah',
        Icons.sell_outlined,
      ),
    ];

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: SizedBox(
        height: 36,
        child: Row(
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 16, right: 8),
              child: InkWell(
                onTap: () => _showUnifiedFilterSheet(dataset),
                borderRadius: BorderRadius.circular(20),
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    color: _hasActiveFilters
                        ? KetokColors.primary.withValues(alpha: 0.1)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _hasActiveFilters
                          ? KetokColors.primary
                          : const Color(0xFFE2E8F0),
                      width: 1.1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 16,
                        color: _hasActiveFilters
                            ? KetokColors.primary
                            : const Color(0xFF334155),
                      ),
                      if (_activeFilterCount > 0) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: KetokColors.primary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$_activeFilterCount',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const VerticalDivider(
              width: 1,
              thickness: 1,
              indent: 6,
              endIndent: 6,
              color: Color(0xFFE2E8F0),
            ),
            Expanded(
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(left: 8, right: 16),
                children: [
                  for (var i = 0; i < sorts.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    InkWell(
                      onTap: () => setState(() => _sort = sorts[i].$2),
                      borderRadius: BorderRadius.circular(20),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _sort == sorts[i].$2
                              ? KetokColors.primary
                              : Colors.white,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: _sort == sorts[i].$2
                                ? KetokColors.primary
                                : const Color(0xFFE2E8F0),
                            width: 1.1,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              sorts[i].$3,
                              size: 14,
                              color: _sort == sorts[i].$2
                                  ? (sorts[i].$2 == 'Rating'
                                        ? const Color(0xFFFBBF24)
                                        : Colors.white)
                                  : const Color(0xFF64748B),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              sorts[i].$1,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: _sort == sorts[i].$2
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: _sort == sorts[i].$2
                                    ? Colors.white
                                    : const Color(0xFF475569),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RegionDropdownField extends StatelessWidget {
  final String label;
  final String hint;
  final String? value;
  final List<String> items;
  final ValueChanged<String?> onChanged;

  const _RegionDropdownField({
    required this.label,
    required this.hint,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveValue =
        (value != null && items.contains(value)) ? value : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 5),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String?>(
              value: effectiveValue,
              isExpanded: true,
              hint: Text(
                hint,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF94A3B8),
                ),
              ),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text(
                    hint,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
                for (final item in items)
                  DropdownMenuItem<String?>(
                    value: item,
                    child: Text(
                      item,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
              ],
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

class _ResultCard extends StatelessWidget {
  final _CatalogService service;
  final VoidCallback onTap;

  const _ResultCard({
    required this.service,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isIndo = context.l10n.isIndonesian;
    final ratingLabel = service.rating != null
        ? service.rating!.toStringAsFixed(1)
        : (isIndo ? 'Baru' : 'New');
    final isAvailable = service.isAvailable;

    final thumbChild = service.photoUrl != null
        ? Image.network(
            service.photoUrl!,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => Container(
              color: KetokColors.primary.withValues(alpha: 0.05),
              child: Icon(
                service.icon,
                size: 36,
                color: isAvailable
                    ? KetokColors.primary
                    : const Color(0xFF94A3B8),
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
              color: isAvailable
                  ? KetokColors.primary
                  : const Color(0xFF94A3B8),
            ),
          );

    return Container(
      decoration: BoxDecoration(
        color: isAvailable ? Colors.white : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isAvailable
              ? const Color(0xFFE2E8F0)
              : const Color(0xFFCBD5E1),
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
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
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
                                      ratingLabel,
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
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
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
                          if (service.regionLabel.isNotEmpty) ...[
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                const Icon(
                                  Icons.location_on_outlined,
                                  size: 13,
                                  color: Color(0xFF94A3B8),
                                ),
                                const SizedBox(width: 3),
                                Expanded(
                                  child: Text(
                                    service.regionLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: 5),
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
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isIndo ? 'Mulai dari' : 'Starting from',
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
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            isIndo
                                ? 'Kunjungan: ${formatFixedPrice(service.visitPrice)}'
                                : 'Visit: ${formatFixedPrice(service.visitPrice)}',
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

class _SubCategoryOption {
  final int id;
  final String name;

  const _SubCategoryOption({required this.id, required this.name});
}

class _CatalogDataset {
  final List<_CatalogService> services;
  final List<String> mainCategories;
  final Map<String, List<_SubCategoryOption>> subCategoriesByMain;
  final List<Map<String, String?>> regionNodes;
  final List<String> popularSuggestions;

  const _CatalogDataset({
    required this.services,
    required this.mainCategories,
    required this.subCategoriesByMain,
    required this.regionNodes,
    required this.popularSuggestions,
  });
}

class _CatalogService {
  final int? idJasa;
  final String name;
  final String company;
  final String mitraName;
  final String description;
  final dynamic price;
  final dynamic priceEnd;
  final dynamic visitPrice;
  final String unit;
  final int categoryId;
  final String subCategoryName;
  final String mainCategoryName;
  final IconData icon;
  final String? photoUrl;
  final int mitraId;
  final bool isAvailable;
  final MitraAvailabilityResult availability;
  final double? rating;
  final int reviewCount;
  final String provinsi;
  final String kota;
  final String kecamatan;
  final String kelurahan;
  final String wilayahOperasional;
  final String regionLabel;

  const _CatalogService({
    this.idJasa,
    required this.name,
    required this.company,
    required this.mitraName,
    required this.description,
    required this.price,
    this.priceEnd,
    required this.visitPrice,
    required this.unit,
    required this.categoryId,
    required this.subCategoryName,
    required this.mainCategoryName,
    required this.icon,
    required this.mitraId,
    required this.isAvailable,
    this.availability = const MitraAvailabilityResult(
      status: MitraAvailabilityStatus.available,
    ),
    this.rating,
    this.reviewCount = 0,
    this.provinsi = '',
    this.kota = '',
    this.kecamatan = '',
    this.kelurahan = '',
    this.wilayahOperasional = '',
    this.regionLabel = '',
    this.photoUrl,
  });

  Map<String, dynamic> toMap() => {
    if (idJasa != null) 'id_jasa': idJasa,
    'nama_jasa': name,
    'deskripsi': description,
    'harga_mulai': price,
    if (priceEnd != null) 'harga_selesai': priceEnd,
    'biaya_kunjungan': visitPrice,
    'satuan_tarif': unit,
    'katagori_id': categoryId,
    'mitra_id': mitraId,
    'mitra_nama': mitraName,
    'foto_url': photoUrl,
  };
}
