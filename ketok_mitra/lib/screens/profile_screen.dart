import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/locale_service.dart';
import '../widgets/ketok_colors.dart';
import '../widgets/ketok_app_bar.dart';
import '../widgets/profile_avatar.dart';
import 'manajemen_pekerjaan_screen.dart';
import 'profile_setup_screen.dart';
import 'verifikasi_ktp_screen.dart';
import 'notifikasi_screen.dart';
import 'ubah_sandi_screen.dart';
import 'bantuan_screen.dart';
import 'syarat_ketentuan_screen.dart';
import 'kebijakan_privasi_screen.dart';
import '../services/app_config_service.dart';

class ProfileScreen extends StatelessWidget {
  final String userName;
  final String userEmail;
  final String phoneNumber;
  final String approvalStatus;
  final String? photoUrl;
  final bool isOnline;
  final int completedOrdersCount;
  final double rating;
  final ValueChanged<bool> onOnlineChanged;
  final VoidCallback onLogout;
  final VoidCallback? onProfileUpdated;
  final VoidCallback? onNotificationTap;

  const ProfileScreen({
    super.key,
    required this.userName,
    required this.userEmail,
    this.phoneNumber = '',
    required this.approvalStatus,
    this.photoUrl,
    required this.isOnline,
    this.completedOrdersCount = 0,
    this.rating = 0.0,
    required this.onOnlineChanged,
    required this.onLogout,
    this.onProfileUpdated,
    this.onNotificationTap,
  });

  String get _displayName => userName.trim().isNotEmpty ? userName : 'Mitra';

  @override
  Widget build(BuildContext context) {
    final isApproved = approvalStatus == 'terverifikasi';
    final l10n = context.l10n;

    return Scaffold(
      backgroundColor: const Color(0xFFF8F9FB),
      body: SafeArea(
        child: Column(
          children: [
            KetokAppBar(
              onNotificationTap: onNotificationTap ??
                  () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const NotifikasiScreen(),
                        ),
                      ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () async {
                  onProfileUpdated?.call();
                  await Future.delayed(const Duration(milliseconds: 400));
                },
                color: KetokColors.darkPrimary,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildAccountCard(context),
                      const SizedBox(height: 22),
                      _buildOnlineCard(context),
                      const SizedBox(height: 16),
                      _buildStats(context),
                      const SizedBox(height: 24),
                      _buildSectionLabel(l10n.sectionMitraService),
                      _buildSettingsGroup([
                        _SettingItem(
                          Icons.badge_outlined,
                          l10n.ktpVerificationTitle,
                          l10n.ktpStatusItemSubtitle,
                          () => _openVerifikasiKtp(context),
                          trailingBadge: _buildKtpBadge(context),
                        ),
                        _SettingItem(
                          Icons.build_circle_outlined,
                          l10n.servicesAndRates,
                          isApproved ? l10n.servicesAndRatesSubtitle : l10n.lockedWaitingKtp,
                          isApproved ? () => _openWorkManagement(context, 'services') : () => _showLockedWorkManagement(context),
                          isLocked: !isApproved,
                        ),
                        _SettingItem(
                          Icons.event_available_outlined,
                          l10n.workSchedule,
                          isApproved ? l10n.workScheduleSubtitle : l10n.lockedWaitingKtp,
                          isApproved ? () => _openWorkManagement(context, 'schedule') : () => _showLockedWorkManagement(context),
                          isLocked: !isApproved,
                        ),
                        _SettingItem(
                          Icons.verified_user_outlined,
                          l10n.extraCertificates,
                          isApproved ? l10n.extraCertificatesSubtitle : l10n.lockedWaitingKtp,
                          isApproved ? () => _openWorkManagement(context, 'certificate') : () => _showLockedWorkManagement(context),
                          isLocked: !isApproved,
                        ),
                      ]),
                      const SizedBox(height: 22),
                      _buildSectionLabel(l10n.sectionSecurity),
                      _buildSettingsGroup([
                        _SettingItem(
                          Icons.notifications_outlined,
                          l10n.notificationCenter,
                          l10n.notificationCenterSubtitle,
                          onNotificationTap ??
                              () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => const NotifikasiScreen(),
                                    ),
                                  ),
                        ),
                        _SettingItem(
                          Icons.notifications_active_outlined,
                          l10n.orderNotifications,
                          l10n.orderNotificationsSubtitle,
                          () => _showComingSoon(context),
                          toggle: true,
                        ),
                        _SettingItem(
                          Icons.lock_outline_rounded,
                          l10n.accountSecurity,
                          l10n.accountSecuritySubtitle,
                          () => Navigator.push(context, MaterialPageRoute(builder: (_) => const UbahSandiScreen())),
                        ),
                        _SettingItem(
                          Icons.translate_rounded,
                          l10n.appLanguage,
                          l10n.currentLanguageName,
                          () => _showLanguageModal(context),
                        ),
                      ]),
                      const SizedBox(height: 22),
                      _buildSectionLabel(l10n.sectionHelp),
                      _buildSettingsGroup([
                        _SettingItem(
                          Icons.help_outline_rounded,
                          l10n.helpCenter,
                          '',
                          () => Navigator.push(context, MaterialPageRoute(builder: (_) => const BantuanScreen())),
                        ),
                        _SettingItem(
                          Icons.gavel_rounded,
                          l10n.termsConditions,
                          '',
                          () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SyaratKetentuanScreen())),
                        ),
                        _SettingItem(
                          Icons.shield_outlined,
                          l10n.privacyPolicy,
                          '',
                          () => Navigator.push(context, MaterialPageRoute(builder: (_) => const KebijakanPrivasiScreen())),
                        ),
                      ]),
                      const SizedBox(height: 28),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: onLogout,
                          icon: const Icon(Icons.logout_rounded),
                          label: Text(l10n.logoutButton),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFFFFD8D6),
                            foregroundColor: const Color(0xFF9B1C1C),
                            minimumSize: const Size.fromHeight(44),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      ValueListenableBuilder<AppConfig?>(
                        valueListenable: AppConfigService.instance.configNotifier,
                        builder: (context, config, _) {
                          final version = config?.versiAplikasi ?? '1.0.0';
                          final tagline = config?.tagline ?? 'Platform Jasa Teknisi On-Demand Terpercaya';
                          return Center(
                            child: Text(
                              'Versi $version (Ketok Mitra)\n$tagline',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF8B8F96),
                                height: 1.8,
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountCard(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [BoxShadow(color: Color(0x0C000000), blurRadius: 6)],
      ),
      child: Column(
        children: [
          Row(
            children: [
              ProfileAvatar(
                name: _displayName,
                photoUrl: photoUrl,
                radius: 36,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          _displayName,
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        _MitraBadge(approved: approvalStatus == 'terverifikasi'),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      phoneNumber.isNotEmpty
                          ? phoneNumber
                          : l10n.phoneNotSet,
                      style: const TextStyle(
                        fontSize: 12,
                        color: KetokColors.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      userEmail.isNotEmpty ? userEmail : l10n.emailNotSet,
                      style: const TextStyle(
                        fontSize: 12,
                        color: KetokColors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _openProfileSetup(context),
              icon: const Icon(Icons.edit_note_rounded, size: 18),
              label: Text(l10n.editProfile),
              style: OutlinedButton.styleFrom(
                foregroundColor: KetokColors.darkPrimary,
                side: const BorderSide(color: Color(0xFFCBD5E1)),
                minimumSize: const Size.fromHeight(40),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStats(BuildContext context) {
    final l10n = context.l10n;
    final ratingDisplay = rating > 0 ? rating.toStringAsFixed(1) : '-';
    final ordersDisplay = '$completedOrdersCount';
    return Row(
      children: [
        Expanded(
          child: _StatCard(
            icon: Icons.star_rounded,
            value: ratingDisplay,
            label: l10n.ratingLabel,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatCard(
            icon: Icons.verified_outlined,
            value: ordersDisplay,
            label: l10n.ordersCompletedLabel,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _StatCard(
            icon: Icons.bolt_rounded,
            value: isOnline ? 'Online' : 'Offline',
            label: l10n.statusLabel,
          ),
        ),
      ],
    );
  }

  Widget _buildSectionLabel(String title) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 10),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        letterSpacing: .6,
      ),
    ),
  );

  Widget _buildSettingsGroup(List<_SettingItem> items) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
    ),
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: items.asMap().entries.map((entry) {
        final item = entry.value;
        return Column(
          children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 4,
              ),
              leading: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: item.isLocked ? const Color(0xFFF3F4F6) : KetokColors.surfaceLow,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Icon(
                  item.icon,
                  size: 18,
                  color: item.isLocked ? const Color(0xFF9CA3AF) : KetokColors.onSurface,
                ),
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: item.isLocked ? const Color(0xFF9CA3AF) : KetokColors.onSurface,
                      ),
                    ),
                  ),
                  if (item.trailingBadge != null) item.trailingBadge!,
                ],
              ),
              subtitle: item.subtitle.isEmpty
                  ? null
                  : Text(
                      item.subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: item.isLocked ? const Color(0xFF9CA3AF) : KetokColors.onSurfaceVariant,
                      ),
                    ),
              trailing: item.toggle
                  ? Switch(value: isOnline, onChanged: onOnlineChanged)
                  : item.isLocked
                      ? const Icon(Icons.lock_outline_rounded, size: 18, color: Color(0xFF9CA3AF))
                      : const Icon(Icons.chevron_right_rounded),
              onTap: item.onTap,
            ),
            if (entry.key < items.length - 1)
              const Divider(height: 1, indent: 62),
          ],
        );
      }).toList(),
    ),
  );

  Widget _buildOnlineCard(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: isOnline ? const Color(0xFFF0FDF4) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isOnline ? const Color(0xFFBBF7D0) : KetokColors.borderColor,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: isOnline
                  ? const Color(0xFF16A34A)
                  : KetokColors.onSurfaceVariant,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isOnline ? l10n.onlineNow : l10n.offlineNow,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  isOnline
                      ? l10n.onlineDescription
                      : l10n.offlineDescription,
                  style: const TextStyle(
                    color: KetokColors.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: isOnline,
            onChanged: (val) {
              if (val && approvalStatus != 'terverifikasi') {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(l10n.ktpRequiredToOnline),
                    backgroundColor: const Color(0xFFDC2626),
                  ),
                );
                return;
              }
              onOnlineChanged(val);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildKtpBadge(BuildContext context) {
    final l10n = context.l10n;
    Color bg;
    Color text;
    String label;

    switch (approvalStatus) {
      case 'terverifikasi':
        bg = const Color(0xFFE8F5E9);
        text = const Color(0xFF2E7D32);
        label = l10n.ktpVerified;
        break;
      case 'menunggu':
        bg = const Color(0xFFFFF7ED);
        text = const Color(0xFFC2410C);
        label = l10n.ktpPending;
        break;
      case 'ditolak':
        bg = const Color(0xFFFFEBEE);
        text = const Color(0xFFC62828);
        label = l10n.rejectedBadge;
        break;
      default:
        bg = const Color(0xFFF3F4F6);
        text = const Color(0xFF4B5563);
        label = l10n.notUploaded;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: text),
      ),
    );
  }

  void _showLockedWorkManagement(BuildContext context) {
    final l10n = context.l10n;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            const Icon(Icons.lock_rounded, color: Color(0xFFD97706), size: 22),
            const SizedBox(width: 8),
            Text(l10n.lockedFeatureTitle, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ],
        ),
        content: Text(
          l10n.lockedWorkManagementDesc,
          style: const TextStyle(fontSize: 12, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.close, style: const TextStyle(color: KetokColors.onSurfaceVariant)),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _openVerifikasiKtp(context);
            },
            style: FilledButton.styleFrom(
              backgroundColor: KetokColors.darkPrimary,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(l10n.checkKtpStatus),
          ),
        ],
      ),
    );
  }

  void _showLanguageModal(BuildContext context) {
    final l10n = context.l10n;
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      backgroundColor: Colors.white,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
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
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              l10n.selectLanguageTitle,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 14),
            _LanguageOption(
              locale: const Locale('id', 'ID'),
              flag: '🇮🇩',
              name: 'Bahasa Indonesia',
              isSelected: LocaleService.instance.currentLocale.languageCode == 'id',
              onTap: () async {
                await LocaleService.instance.setLocale(const Locale('id', 'ID'));
                if (context.mounted) Navigator.pop(ctx);
              },
            ),
            _LanguageOption(
              locale: const Locale('en', 'US'),
              flag: '🇺🇸',
              name: 'English (US)',
              isSelected: LocaleService.instance.currentLocale.languageCode == 'en',
              onTap: () async {
                await LocaleService.instance.setLocale(const Locale('en', 'US'));
                if (context.mounted) Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openVerifikasiKtp(BuildContext context) async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const VerifikasiKtpScreen()),
    );
    if (updated == true) {
      onProfileUpdated?.call();
    }
  }

  Future<void> _openWorkManagement(BuildContext context, String section) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ManajemenPekerjaanScreen(initialSection: section),
      ),
    );
  }

  void _showComingSoon(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.l10n.comingSoon)),
    );
  }

  Future<void> _openProfileSetup(BuildContext context) async {
    final updated = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const ProfileSetupScreen()),
    );
    if (updated == true) {
      onProfileUpdated?.call();
    }
  }
}

class _MitraBadge extends StatelessWidget {
  final bool approved;
  const _MitraBadge({required this.approved});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: approved ? const Color(0xFFE8F5E9) : const Color(0xFFFFF7ED),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: approved ? const Color(0xFF81C784) : const Color(0xFFFFB74D),
          width: .8,
        ),
      ),
      child: Text(
        approved ? l10n.ktpVerified : l10n.ktpPending,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: approved ? const Color(0xFF2E7D32) : const Color(0xFFC2410C),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;

  const _StatCard({
    required this.icon,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(10),
      boxShadow: const [BoxShadow(color: Color(0x06000000), blurRadius: 4)],
    ),
    child: Column(
      children: [
        Icon(icon, size: 20, color: KetokColors.darkPrimary),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 10,
            color: KetokColors.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

class _SettingItem {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool toggle;
  final bool isLocked;
  final Widget? trailingBadge;

  const _SettingItem(
    this.icon,
    this.title,
    this.subtitle,
    this.onTap, {
    this.toggle = false,
    this.isLocked = false,
    this.trailingBadge,
  });
}

class _LanguageOption extends StatelessWidget {
  final Locale locale;
  final String flag;
  final String name;
  final bool isSelected;
  final VoidCallback onTap;

  const _LanguageOption({
    required this.locale,
    required this.flag,
    required this.name,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isSelected ? const Color(0xFFF1F5F9) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isSelected ? KetokColors.darkPrimary : const Color(0xFFE2E8F0),
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: ListTile(
        onTap: onTap,
        leading: Text(flag, style: const TextStyle(fontSize: 22)),
        title: Text(
          name,
          style: TextStyle(
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            fontSize: 14,
            color: isSelected ? KetokColors.darkPrimary : const Color(0xFF0F172A),
          ),
        ),
        trailing: isSelected
            ? const Icon(Icons.check_circle_rounded, color: KetokColors.darkPrimary, size: 20)
            : null,
      ),
    );
  }
}
