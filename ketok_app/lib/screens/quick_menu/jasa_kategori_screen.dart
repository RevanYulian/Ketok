import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../widgets/service_catalog_browser.dart';

class JasaKategoriScreen extends StatelessWidget {
  final String categoryName;
  final IconData icon;

  const JasaKategoriScreen({
    super.key,
    required this.categoryName,
    required this.icon,
  });

  List<String> _getMatchingGroups(String categoryName) {
    switch (categoryName.toLowerCase().trim()) {
      case 'teknisi & perbaikan':
      case 'technician & repair':
        return ['perbaikan & instalasi rumah', 'teknisi & perbaikan'];
      case 'kebersihan & laundry':
      case 'cleaning & laundry':
        return ['kebersihan', 'kebersihan & laundry'];
      case 'pertukangan & bangunan':
      case 'carpentry & building':
      case 'carpentry & construction':
        return ['renovasi & konstruksi ringan', 'pertukangan & bangunan'];
      case 'elektronik & gadget':
      case 'electronics & gadgets':
        return ['elektronik & gadget'];
      case 'gaya hidup & perawatan':
      case 'lifestyle & grooming':
      case 'lifestyle & care':
        return ['gaya hidup & perawatan'];
      case 'logistik & lainnya':
      case 'logistics & others':
        return ['outdoor & kendaraan', 'logistik & lainnya'];
      default:
        return [categoryName.toLowerCase().trim()];
    }
  }

  String _localizedCategoryName(String cat, bool isIndo) {
    if (isIndo) return cat;
    switch (cat.toLowerCase().trim()) {
      case 'teknisi & perbaikan':
        return 'Technician & Repair';
      case 'kebersihan & laundry':
        return 'Cleaning & Laundry';
      case 'pertukangan & bangunan':
        return 'Carpentry & Construction';
      case 'elektronik & gadget':
        return 'Electronics & Gadgets';
      case 'gaya hidup & perawatan':
        return 'Lifestyle & Care';
      case 'logistik & lainnya':
        return 'Logistics & Others';
      default:
        return cat;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isIndo = context.l10n.isIndonesian;
    final displayTitle = _localizedCategoryName(categoryName, isIndo);

    return ServiceCatalogBrowser(
      lockedMainCategory: categoryName,
      matchingCategoryGroups: _getMatchingGroups(categoryName),
      showSuggestWhenEmpty: false,
      autofocusSearch: false,
      searchHintId: 'Cari di $displayTitle...',
      searchHintEn: 'Search in $displayTitle...',
    );
  }
}
