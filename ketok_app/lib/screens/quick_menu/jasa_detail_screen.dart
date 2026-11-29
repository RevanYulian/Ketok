import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../l10n/app_localizations.dart';
import '../../utils/mitra_availability.dart';
import '../../widgets/ketok_colors.dart';
import '../chat_screen.dart';
import 'jasa_booking_screen.dart';
import 'quick_menu_shared.dart';

const _detailBackground = Color(0xFFF8F9FB);

class JasaDetailScreen extends StatefulWidget {
  final Map<String, dynamic> service;
  final String categoryName;
  final IconData icon;

  const JasaDetailScreen({
    super.key,
    required this.service,
    required this.categoryName,
    required this.icon,
  });

  @override
  State<JasaDetailScreen> createState() => _JasaDetailScreenState();
}

class _JasaDetailScreenState extends State<JasaDetailScreen> {
  late Future<List<Map<String, dynamic>>> _reviewsFuture;
  late Future<Map<String, dynamic>> _mitraDataFuture;

  @override
  void initState() {
    super.initState();
    _reviewsFuture = _loadReviews();
    _mitraDataFuture = _loadMitraData();
  }

  Future<Map<String, dynamic>> _loadMitraData() async {
    final supabase = Supabase.instance.client;
    final mitraId = widget.service['mitra_id'];
    
    final results = await Future.wait([
      supabase.from('users').select('nama, foto_profil').eq('id_user', mitraId).maybeSingle(),
      supabase.from('mitra_jadwal_kerja').select('*').eq('mitra_id', mitraId).order('hari'),
      supabase.from('mitra_sertifikasi').select('*').eq('mitra_id', mitraId).order('nama_sertifikasi'),
      supabase.from('mitra_profil').select('nama_usaha, status_online').eq('user_id', mitraId).maybeSingle(),
    ]);

    final userMap = results[0] as Map<String, dynamic>?;
    final mitraProfilMap = results[3] as Map<String, dynamic>?;
    final scheduleList = (results[1] as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    final isOnline = mitraProfilMap?['status_online'] == true;
    final availability = MitraAvailabilityEvaluator.evaluate(
      isOnline: isOnline,
      schedules: scheduleList,
    );

    return {
      'profile': {
        ...?userMap,
        if (mitraProfilMap?['nama_usaha'] != null)
          'nama_usaha': mitraProfilMap!['nama_usaha'],
        'status_online': isOnline,
      },
      'schedule': scheduleList,
      'certificates': results[2] as List,
      'availability': availability,
    };
  }

  Future<List<Map<String, dynamic>>> _loadReviews() async {
    final supabase = Supabase.instance.client;
    final res = await supabase.from('ulasan').select('''
      rating, komentar, pesanan!inner(mitra_id, katagori_id, pengguna_id, users!pesanan_pengguna_id_fkey(nama))
    ''').eq('pesanan.mitra_id', widget.service['mitra_id']).eq('pesanan.katagori_id', widget.service['katagori_id']);
    return List<Map<String, dynamic>>.from(res);
  }

  String get _name => widget.service['nama_jasa'] as String? ?? 'Jasa Ketok';
  String get _description =>
      widget.service['deskripsi'] as String? ??
      'Layanan profesional dari mitra Ketok.';
  String get _price => formatServicePrice(widget.service['harga_mulai']);
  String get _visitPrice => formatFixedPrice(widget.service['biaya_kunjungan'] ?? 50000);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final isIndo = l10n.isIndonesian;

    return Scaffold(
      backgroundColor: _detailBackground,
      appBar: AppBar(
        backgroundColor: _detailBackground,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: isIndo ? 'Kembali' : 'Back',
        ),
        title: Text(
          isIndo ? 'Detail Layanan' : 'Service Details',
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            onPressed: () {},
            icon: const Icon(Icons.share_outlined),
            tooltip: isIndo ? 'Bagikan layanan' : 'Share service',
          ),
        ],
      ),
      body: SafeArea(
        child: Stack(
          children: [
            RefreshIndicator(
              onRefresh: () async {
                setState(() {
                  _reviewsFuture = _loadReviews();
                  _mitraDataFuture = _loadMitraData();
                });
                await Future.wait([_reviewsFuture, _mitraDataFuture]);
              },
              color: KetokColors.primary,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildHero(isIndo),
                  const SizedBox(height: 16),
                  Text(
                    _name,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _description,
                    style: const TextStyle(
                      color: KetokColors.textMuted,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 14),
                  _buildPriceCard(isIndo),
                  const SizedBox(height: 24),
                  FutureBuilder<Map<String, dynamic>>(
                    future: _mitraDataFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 10),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }
                      if (snapshot.hasError) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 24),
                          child: Text(
                            isIndo
                                ? 'Gagal memuat profil mitra: ${snapshot.error}'
                                : 'Failed to load partner profile: ${snapshot.error}',
                            style: const TextStyle(color: Colors.red),
                          ),
                        );
                      }
                      if (!snapshot.hasData) return const SizedBox();

                      final data = snapshot.data!;
                      final availability = data['availability'] as MitraAvailabilityResult?;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildSectionTitle(isIndo ? 'Profil Mitra' : 'Partner Profile'),
                          const SizedBox(height: 8),
                          _buildMitraProfile(
                            data['profile'] as Map<String, dynamic>,
                            isIndo,
                            availability: availability,
                          ),
                          const SizedBox(height: 24),
                        ],
                      );
                    },
                  ),

                  _buildSectionTitle(isIndo ? 'Alur Pengerjaan' : 'Work Process'),
                  const SizedBox(height: 8),
                  _buildSteps(isIndo),
                  const SizedBox(height: 24),

                  FutureBuilder<Map<String, dynamic>>(
                    future: _mitraDataFuture,
                    builder: (context, snapshot) {
                      if (!snapshot.hasData || snapshot.hasError) return const SizedBox();
                      final data = snapshot.data!;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildSectionTitle(isIndo ? 'Jadwal & Jam Kerja' : 'Schedule & Working Hours'),
                          const SizedBox(height: 8),
                          _buildSchedule(data['schedule'] as List<dynamic>, isIndo),
                          const SizedBox(height: 24),

                          _buildSectionTitle(isIndo ? 'Sertifikasi & Dokumen' : 'Certifications & Documents'),
                          const SizedBox(height: 8),
                          _buildCertificates(data['certificates'] as List<dynamic>, isIndo),
                          const SizedBox(height: 24),
                        ],
                      );
                    },
                  ),
                  _buildSectionTitle(isIndo ? 'Ulasan Pelanggan' : 'Customer Reviews'),
                  const SizedBox(height: 4),
                  Text(
                    isIndo
                        ? 'Rating layanan dari pengguna Ketok'
                        : 'Service ratings from Ketok users',
                    style: const TextStyle(color: KetokColors.textMuted, fontSize: 12),
                  ),
                  const SizedBox(height: 10),
                  FutureBuilder<List<Map<String, dynamic>>>(
                    future: _reviewsFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final reviews = snapshot.data ?? [];
                      if (reviews.isEmpty) {
                        return Text(
                          isIndo
                              ? 'Belum ada ulasan untuk jasa ini.'
                              : 'No reviews for this service yet.',
                          style: const TextStyle(color: KetokColors.textMuted, fontStyle: FontStyle.italic),
                        );
                      }
                      return Column(
                        children: reviews.map((r) {
                          final pesanan = r['pesanan'] as Map;
                          final user = pesanan['users'] as Map;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8.0),
                            child: _ReviewCard(
                              name: user['nama'] ?? (isIndo ? 'Pelanggan' : 'Customer'),
                              text: r['komentar'] ?? (isIndo ? 'Tidak ada komentar' : 'No written review'),
                              rating: r['rating'] as int? ?? 5,
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                decoration: const BoxDecoration(
                  color: _detailBackground,
                  border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 1,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          String mitraName = isIndo ? 'Mitra Ketok' : 'Ketok Partner';
                          String? photoUrl;
                          try {
                            final data = await _mitraDataFuture;
                            final profile = data['profile'] as Map<String, dynamic>?;
                            if (profile != null) {
                              if (profile['nama'] != null) {
                                mitraName = profile['nama'] as String;
                              }
                              if (profile['foto_profil'] != null) {
                                photoUrl = profile['foto_profil'] as String;
                              }
                            }
                          } catch (_) {}

                          if (!context.mounted) return;

                          final rawMitraId = widget.service['mitra_id'];
                          final int? mitraId = rawMitraId is int ? rawMitraId : int.tryParse(rawMitraId?.toString() ?? '');

                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ChatScreen(
                                initialMitraName: mitraName,
                                initialMitraPhotoUrl: photoUrl,
                                initialServiceName: _name,
                                initialMitraId: mitraId,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.chat_bubble_outline_rounded),
                        label: const Text('Chat'),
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
                    Expanded(
                      flex: 2,
                      child: FutureBuilder<Map<String, dynamic>>(
                        future: _mitraDataFuture,
                        builder: (context, snapshot) {
                          final isLoadingMitra =
                              snapshot.connectionState == ConnectionState.waiting;
                          final availability = snapshot.data?['availability']
                              as MitraAvailabilityResult?;
                          final canBook = !isLoadingMitra &&
                              (availability == null || availability.isAvailable);
                          final buttonLabel = isLoadingMitra
                              ? (isIndo ? 'Memeriksa...' : 'Checking...')
                              : (!canBook && availability != null)
                                  ? availability.badgeLabel(isIndo)
                                  : (isIndo ? 'Panggil & Cek' : 'Book Technician');

                          return FilledButton.icon(
                            onPressed: canBook
                                ? () => _showBookingConfirmation(context)
                                : null,
                            icon: Icon(
                              canBook
                                  ? Icons.handyman_outlined
                                  : Icons.schedule_rounded,
                            ),
                            label: Text(buttonLabel),
                            style: FilledButton.styleFrom(
                              backgroundColor: const Color(0xFF171717),
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: const Color(0xFFE2E8F0),
                              disabledForegroundColor: const Color(0xFF64748B),
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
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

  Widget _buildHero(bool isIndo) => Container(
    height: 190,
    width: double.infinity,
    decoration: BoxDecoration(
      color: KetokColors.surfaceLow,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: KetokColors.border),
      image: widget.service['foto_url'] != null
          ? DecorationImage(
              image: NetworkImage(widget.service['foto_url']),
              fit: BoxFit.cover,
            )
          : null,
    ),
    child: Stack(
      children: [
        if (widget.service['foto_url'] == null)
          Center(child: Icon(widget.icon, size: 82, color: KetokColors.primary)),
        Positioned(
          top: 12,
          left: 12,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: KetokColors.primary,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              widget.categoryName,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          bottom: 12,
          child: _HeroBadge(
            icon: Icons.verified_rounded,
            label: isIndo ? 'Garansi layanan' : 'Service warranty',
          ),
        ),
        const Positioned(
          right: 12,
          bottom: 12,
          child: _HeroBadge(icon: Icons.star_rounded, label: '4.9 Rating'),
        ),
      ],
    ),
  );

  Widget _buildPriceCard(bool isIndo) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: KetokColors.border),
    ),
    child: Column(
      children: [
        Row(
          children: [
            const Icon(Icons.payments_outlined, color: KetokColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isIndo ? 'Kisaran Harga' : 'Price Range',
                style: const TextStyle(color: KetokColors.textMuted),
              ),
            ),
            Text(
              _price,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: Divider(height: 1, color: KetokColors.border),
        ),
        Row(
          children: [
            const Icon(Icons.directions_car_filled_outlined, color: KetokColors.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                isIndo ? 'Biaya Kunjungan' : 'Visit Fee',
                style: const TextStyle(color: KetokColors.textMuted),
              ),
            ),
            Text(
              _visitPrice,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _buildMitraProfile(
    Map<String, dynamic> profile,
    bool isIndo, {
    MitraAvailabilityResult? availability,
  }) {
    final namaUsaha = (profile['nama_usaha'] as String?)?.trim();
    final isAvailable = availability?.isAvailable ?? true;

    return QuickMenuCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundImage: profile['foto_profil'] != null
                    ? NetworkImage(profile['foto_profil'])
                    : null,
                child: profile['foto_profil'] == null
                    ? const Icon(Icons.person)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile['nama'] ?? (isIndo ? 'Mitra Ketok' : 'Ketok Partner'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    if (namaUsaha != null && namaUsaha.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        namaUsaha,
                        style: const TextStyle(
                          color: KetokColors.textMuted,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      isIndo ? 'Mitra Terverifikasi' : 'Verified Partner',
                      style: const TextStyle(
                        color: KetokColors.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (availability != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isAvailable
                        ? const Color(0xFFECFDF5)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isAvailable
                          ? const Color(0xFFA7F3D0)
                          : const Color(0xFFCBD5E1),
                    ),
                  ),
                  child: Text(
                    availability.badgeLabel(isIndo),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: isAvailable
                          ? const Color(0xFF047857)
                          : const Color(0xFF475569),
                    ),
                  ),
                ),
            ],
          ),
          if (availability != null && !availability.isAvailable) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                availability.detailMessage(isIndo),
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF475569),
                  height: 1.35,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSchedule(List<dynamic> schedules, bool isIndo) {
    final days = isIndo
        ? const ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu']
        : const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
    if (schedules.isEmpty) {
      return QuickMenuCard(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              isIndo ? 'Setiap Hari (Default Ketok)' : 'Every Day (Default)',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const Text('08:00 - 19:00', style: TextStyle(color: KetokColors.textMuted)),
          ],
        ),
      );
    }
    return QuickMenuCard(
      child: Column(
        children: schedules.map((s) {
          final dayName = days[(s['hari'] as int) - 1];
          final isActiveDay = s['aktif'] == true;
          final start = (s['jam_mulai'] as String).substring(0, 5);
          final end = (s['jam_selesai'] as String).substring(0, 5);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(dayName, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  isActiveDay ? '$start - $end' : (isIndo ? 'Tutup' : 'Closed'),
                  style: TextStyle(
                    color: isActiveDay ? KetokColors.textMuted : const Color(0xFF94A3B8),
                    fontWeight: isActiveDay ? FontWeight.w400 : FontWeight.w600,
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildCertificates(List<dynamic> certificates, bool isIndo) {
    if (certificates.isEmpty) {
      return Text(
        isIndo ? 'Belum ada sertifikasi.' : 'No certifications yet.',
        style: const TextStyle(color: KetokColors.textMuted),
      );
    }
    return Column(
      children: certificates.map((c) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: QuickMenuCard(
            child: Row(
              children: [
                const Icon(Icons.verified_rounded, color: KetokColors.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(c['nama_sertifikasi'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(c['penerbit'] ?? '', style: const TextStyle(fontSize: 12, color: KetokColors.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildSectionTitle(String title) => Text(
    title,
    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
  );

  Widget _buildSteps(bool isIndo) => QuickMenuCard(
    child: Column(
      children: [
        _Step(number: '1', title: isIndo ? 'Pilih Paket & Jadwal' : 'Select Package & Schedule'),
        _Step(number: '2', title: isIndo ? 'Teknisi Datang ke Lokasi' : 'Technician Arrives at Location'),
        _Step(number: '3', title: isIndo ? 'Pengecekan & Pengerjaan' : 'Inspection & Service'),
        _Step(number: '4', title: isIndo ? 'Pembayaran & Garansi' : 'Payment & Warranty'),
      ],
    ),
  );

  void _showBookingConfirmation(BuildContext context) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => JasaBookingScreen(
          service: widget.service,
          categoryName: widget.categoryName,
          icon: widget.icon,
        ),
      ),
    );
  }
}

class _HeroBadge extends StatelessWidget {
  final IconData icon;
  final String label;

  const _HeroBadge({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: KetokColors.primary),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 10)),
      ],
    ),
  );
}

class _Step extends StatelessWidget {
  final String number;
  final String title;

  const _Step({required this.number, required this.title});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 7),
    child: Row(
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: KetokColors.primary,
          child: Text(
            number,
            style: const TextStyle(color: Colors.white, fontSize: 11),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class _ReviewCard extends StatelessWidget {
  final String name;
  final String text;
  final int rating;

  const _ReviewCard({required this.name, required this.text, required this.rating});

  @override
  Widget build(BuildContext context) => QuickMenuCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 15,
              backgroundColor: KetokColors.surfaceLow,
              child: Text(name[0]),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                name,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            ...List.generate(rating, (_) => const Icon(Icons.star_rounded, size: 17, color: Colors.amber)),
          ],
        ),
        const SizedBox(height: 8),
        Text(text, style: const TextStyle(color: KetokColors.textMuted)),
      ],
    ),
  );
}
