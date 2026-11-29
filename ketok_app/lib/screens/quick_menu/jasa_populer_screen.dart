import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../widgets/service_catalog_browser.dart';

class JasaPopulerScreen extends StatelessWidget {
  const JasaPopulerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isIndo = context.l10n.isIndonesian;

    return ServiceCatalogBrowser(
      showSuggestWhenEmpty: false,
      autofocusSearch: false,
      popularLimit: 15,
      searchHintId: isIndo ? 'Cari jasa populer...' : 'Search popular services...',
      searchHintEn: 'Search popular services...',
    );
  }
}
