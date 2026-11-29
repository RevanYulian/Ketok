import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/app_localizations.dart';
import '../../widgets/ketok_colors.dart';
import 'quick_menu_shared.dart';
import 'tip_detail_screen.dart';

class ArtikelMitraScreen extends StatefulWidget {
  const ArtikelMitraScreen({super.key});

  @override
  State<ArtikelMitraScreen> createState() => _ArtikelMitraScreenState();
}

class _ArtikelMitraScreenState extends State<ArtikelMitraScreen> {
  final _searchController = TextEditingController();
  bool _loading = true;
  String? _errorMessage;
  String _searchQuery = '';
  List<Map<String, dynamic>> _articles = [];

  @override
  void initState() {
    super.initState();
    _loadArticles();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _cleanText(String? value) => (value ?? '')
      .replaceAll(r'\r\n', ' ')
      .replaceAll(r'\n', ' ')
      .replaceAll('\n', ' ')
      .trim();

  Future<void> _loadArticles() async {
    setState(() {
      _loading = true;
      _errorMessage = null;
    });
    try {
      final rows = await Supabase.instance.client
          .from('artikel')
          .select('id_artikel, judul, ringkasan, isi, gambar_url, dibuat_pada')
          .eq('aktif', true)
          .order('dibuat_pada', ascending: false);
      if (!mounted) return;
      setState(() {
        _articles = rows
            .map((row) => Map<String, dynamic>.from(row))
            .toList(growable: false);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = quickMenuError(error);
      });
    }
  }

  List<Map<String, dynamic>> get _filteredArticles {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _articles;
    return _articles.where((item) {
      final judul = _cleanText(item['judul'] as String?).toLowerCase();
      final ringkasan = _cleanText(item['ringkasan'] as String?).toLowerCase();
      return judul.contains(q) || ringkasan.contains(q);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final isIndo = context.l10n.isIndonesian;
    final filtered = _filteredArticles;

    return QuickMenuScaffold(
      title: isIndo ? 'Artikel' : 'Articles',
      icon: Icons.article_outlined,
      onRefresh: _loadArticles,
      child: QuickMenuContent(
        loading: _loading,
        errorMessage: _errorMessage,
        onRetry: _loadArticles,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _searchQuery = value),
                decoration: InputDecoration(
                  hintText: isIndo ? 'Cari artikel...' : 'Search articles...',
                  prefixIcon: const Icon(Icons.search_rounded, size: 20),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                          icon: const Icon(Icons.close_rounded, size: 18),
                        )
                      : null,
                  filled: true,
                  fillColor: Colors.white,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: KetokColors.borderColor,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: KetokColors.borderColor,
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: KetokColors.darkPrimary,
                      width: 1.4,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: filtered.isEmpty
                  ? QuickMenuEmptyState(
                      icon: Icons.article_outlined,
                      title: isIndo
                          ? 'Belum ada artikel'
                          : 'No articles yet',
                      subtitle: _searchQuery.trim().isNotEmpty
                          ? (isIndo
                              ? 'Tidak ditemukan artikel yang cocok dengan pencarian Anda.'
                              : 'No articles match your search.')
                          : (isIndo
                              ? 'Artikel panduan untuk mitra akan muncul di sini.'
                              : 'Guide articles for partners will appear here.'),
                    )
                  : ListView.separated(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 12),
                      itemBuilder: (context, index) =>
                          _buildArticleCard(context, filtered[index], isIndo),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildArticleCard(
    BuildContext context,
    Map<String, dynamic> article,
    bool isIndo,
  ) {
    final title = _cleanText(article['judul'] as String?);
    final summary = _cleanText(article['ringkasan'] as String?);
    final date = article['dibuat_pada'];

    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => TipDetailScreen(tip: article),
          ),
        );
      },
      borderRadius: BorderRadius.circular(16),
      child: QuickMenuCard(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: KetokColors.darkPrimary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.article_outlined,
                color: KetokColors.darkPrimary,
                size: 24,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isNotEmpty ? title : 'Artikel',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: KetokColors.onSurface,
                      height: 1.3,
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: KetokColors.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ],
                  if (date != null) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.access_time_rounded,
                          size: 13,
                          color: KetokColors.onSurfaceVariant,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          formatQuickMenuDate(date, isIndo),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: KetokColors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(
              Icons.chevron_right_rounded,
              color: KetokColors.onSurfaceVariant,
              size: 22,
            ),
          ],
        ),
      ),
    );
  }
}
