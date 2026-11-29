import 'package:flutter/material.dart';

import '../../widgets/service_catalog_browser.dart';

class CariJasaScreen extends StatelessWidget {
  const CariJasaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ServiceCatalogBrowser(
      showSuggestWhenEmpty: true,
      autofocusSearch: true,
    );
  }
}
