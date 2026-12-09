import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_palette.dart';
import '../../../data/models/achievement.dart';
import '../../../data/models/driver_details.dart';
import '../../../data/models/driver_tier.dart';
import '../../../data/models/trip_stats.dart';
import '../../providers/auth_provider.dart';
import '../../providers/driver_profile_provider.dart';
import '../../providers/trips_provider.dart';
import '../../widgets/greeting_header.dart';
import '../../widgets/raasta_nav_bar.dart';

/// Profile tab: who the driver is, their standing, achievements and log out.
///
/// Each control does one job: the camera badge changes the photo in place,
/// the pencil opens the details form, and the info chips only display.
/// Settings, About, FAQ and Privacy live in Settings (gear icon above).
class ProfileTab extends StatelessWidget {
  const ProfileTab({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final details = context.watch<DriverProfileProvider>().details;
    final stats = context.watch<TripsProvider>().stats;
    final achievements = Achievement.evaluate(stats);

    final user = auth.user;
    final name = (user?.name.trim().isNotEmpty ?? false)
        ? user!.name.trim()
        : 'Driver';

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          20,
          10,
          20,
          RaastaNavBar.contentInset,
        ),
        children: [
          PillAppBar(
            actions: [
              PillBarAction(
                icon: Icons.settings_outlined,
                tooltip: 'Settings',
                onTap: () =>
                    Navigator.of(context).pushNamed(AppRoutes.settings),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _HeroCard(
            name: name,
            email: user?.email ?? '',
            details: details,
            stats: stats,
          ),
          const SizedBox(height: 18),
          const _SectionTitle('Driver info'),
          const SizedBox(height: 10),
          _DriverInfoGrid(details: details),
          const SizedBox(height: 18),
          _SectionTitle(
            'Achievements',
            trailing:
                '${achievements.where((a) => a.unlocked).length}'
                ' of ${achievements.length} unlocked',
          ),
          const SizedBox(height: 10),
          _AchievementRow(achievements: achievements),
          const SizedBox(height: 26),
          Center(child: _LogOutButton(onTap: () => _confirmSignOut(context))),
        ],
      ),
    );
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'Your saved trips are kept. Log in again to pick up where you '
          'left off.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppColors.alert),
            child: const Text('Log out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    await auth.signOut();
    if (!context.mounted) return;
    Navigator.of(
      context,
    ).pushNamedAndRemoveUntil(AppRoutes.welcome, (_) => false);
  }
}

/// Light card: soft translucent fill and a hairline border, no shadow.
class _SoftCard extends StatelessWidget {
  const _SoftCard({
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.radius = 16,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final dark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: dark
            ? AppColors.white.withValues(alpha: 0.05)
            : AppColors.white.withValues(alpha: 0.72),
        border: Border.all(color: p.border.withValues(alpha: 0.8)),
      ),
      child: child,
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.trailing});

  final String text;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Row(
      children: [
        Text(
          text,
          style: GoogleFonts.sora(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const Spacer(),
        if (trailing != null)
          Text(
            trailing!,
            style: GoogleFonts.dmSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: p.textSecondary,
            ),
          ),
      ],
    );
  }
}

/// Teal hero: photo (camera badge changes it), name, email, pencil to edit
/// details, and progress toward the next tier.
class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.name,
    required this.email,
    required this.details,
    required this.stats,
  });

  final String name;
  final String email;
  final DriverDetails details;
  final TripStats stats;

  Future<void> _changePhoto(BuildContext context) async {
    final driver = context.read<DriverProfileProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 720,
        imageQuality: 85,
      );
      if (picked == null) return;
      await driver.save(driver.details.copyWith(photoPath: picked.path));
      messenger.showSnackBar(
        const SnackBar(content: Text('Profile photo updated')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the photo library.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tier = DriverTier.of(stats);
    final progress = _TierProgress.of(tier, stats);

    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.homeHeroGradient,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.tealDeep.withValues(alpha: 0.10),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Column(
          children: [
            Row(
              children: [
                _AvatarWithCamera(
                  name: name,
                  photoPath: details.photoPath,
                  onCamera: () => _changePhoto(context),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.sora(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: AppColors.white,
                        ),
                      ),
                      if (email.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.dmSans(
                            fontSize: 12.5,
                            color: AppColors.white.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      _TierChip(tier: tier),
                    ],
                  ),
                ),
                _GlassIconButton(
                  icon: Icons.edit_rounded,
                  tooltip: 'Edit details',
                  onTap: () =>
                      Navigator.of(context).pushNamed(AppRoutes.editProfile),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _TierStrip(tier: tier, progress: progress, stats: stats),
          ],
        ),
      ),
    );
  }
}

class _AvatarWithCamera extends StatelessWidget {
  const _AvatarWithCamera({
    required this.name,
    required this.photoPath,
    required this.onCamera,
  });

  final String name;
  final String photoPath;
  final VoidCallback onCamera;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: AppColors.white.withValues(alpha: 0.55),
              width: 1.5,
            ),
          ),
          child: ProfileAvatar(
            name: name,
            photoPath: photoPath,
            size: 54,
            shadow: false,
          ),
        ),
        Positioned(
          right: -4,
          bottom: -4,
          child: Tooltip(
            message: 'Change photo',
            child: Material(
              color: AppColors.white,
              shape: CircleBorder(
                side: BorderSide(
                  color: AppColors.tealDeep.withValues(alpha: 0.15),
                ),
              ),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onCamera,
                child: const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(
                    Icons.photo_camera_rounded,
                    size: 15,
                    color: AppColors.tealDeep,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _GlassIconButton extends StatelessWidget {
  const _GlassIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: AppColors.white.withValues(alpha: 0.14),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Icon(icon, size: 18, color: AppColors.white),
          ),
        ),
      ),
    );
  }
}

class _TierChip extends StatelessWidget {
  const _TierChip({required this.tier});

  final DriverTier tier;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 4, 10, 4),
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(tier.icon, size: 14, color: AppColors.white),
          const SizedBox(width: 4),
          Text(
            tier == DriverTier.newDriver ? tier.label : '${tier.label} driver',
            style: GoogleFonts.dmSans(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: AppColors.white,
            ),
          ),
        ],
      ),
    );
  }
}

/// How far the driver is toward the next tier, by trip count.
class _TierProgress {
  const _TierProgress(this.next, this.done, this.target);

  final DriverTier? next;
  final int done;
  final int target;

  double get value => target == 0 ? 1 : (done / target).clamp(0, 1);

  static _TierProgress of(DriverTier tier, TripStats stats) {
    final trips = stats.totalTrips;
    switch (tier) {
      case DriverTier.newDriver:
        return _TierProgress(DriverTier.bronze, trips, 1);
      case DriverTier.bronze:
        return _TierProgress(DriverTier.silver, trips, 10);
      case DriverTier.silver:
        return _TierProgress(DriverTier.gold, trips, 25);
      case DriverTier.gold:
        return _TierProgress(DriverTier.platinum, trips, 50);
      case DriverTier.platinum:
        return const _TierProgress(null, 0, 0);
    }
  }
}

/// Bottom of the hero: what unlocks the next tier, with a progress bar.
class _TierStrip extends StatelessWidget {
  const _TierStrip({
    required this.tier,
    required this.progress,
    required this.stats,
  });

  final DriverTier tier;
  final _TierProgress progress;
  final TripStats stats;

  @override
  Widget build(BuildContext context) {
    final next = progress.next;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: AppColors.white.withValues(alpha: 0.18), height: 1),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: Text(
                tier.nextGoal(stats),
                style: GoogleFonts.dmSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.white,
                ),
              ),
            ),
            if (next != null)
              Text(
                '${progress.done.clamp(0, progress.target)}'
                '/${progress.target} trips',
                style: GoogleFonts.dmSans(
                  fontSize: 12,
                  color: AppColors.white.withValues(alpha: 0.75),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: progress.value,
            minHeight: 5,
            backgroundColor: AppColors.white.withValues(alpha: 0.22),
            color: AppColors.white,
          ),
        ),
      ],
    );
  }
}

/// Circular avatar that falls back to initials when no photo is set.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.name,
    required this.photoPath,
    this.size = 64,
    this.shadow = true,
  });

  final String name;
  final String photoPath;
  final double size;
  final bool shadow;

  String get _initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    if (parts.isEmpty) return 'D';
    return parts.take(2).map((w) => w[0].toUpperCase()).join();
  }

  /// Web picks return blob URLs, mobile returns real file paths.
  ImageProvider? get _image {
    if (photoPath.isEmpty) return null;
    if (kIsWeb) return NetworkImage(photoPath);
    return File(photoPath).existsSync() ? FileImage(File(photoPath)) : null;
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        gradient: image == null ? AppColors.driveGradient : null,
        shape: BoxShape.circle,
        image: image == null
            ? null
            : DecorationImage(image: image, fit: BoxFit.cover),
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: AppColors.teal.withValues(alpha: 0.18),
                  blurRadius: size * 0.2,
                  offset: Offset(0, size * 0.06),
                ),
              ]
            : null,
      ),
      child: image != null
          ? null
          : Text(
              _initials,
              style: GoogleFonts.sora(
                color: AppColors.white,
                fontSize: size * 0.34,
                fontWeight: FontWeight.w700,
              ),
            ),
    );
  }
}

/// One compact card with age, experience, vehicle and plate. Display only: the
/// pencil in the hero is the one way to change them.
class _DriverInfoGrid extends StatelessWidget {
  const _DriverInfoGrid({required this.details});

  final DriverDetails details;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    final vehicleValue = [
      if (details.vehicle != null) details.vehicle!.label,
      if (details.vehicleModel.isNotEmpty) details.vehicleModel,
    ].join(' · ');

    final chips = <(IconData, String, String)>[
      (
        Icons.cake_outlined,
        'Age',
        details.age == null ? '' : '${details.age} yrs',
      ),
      (Icons.timeline_rounded, 'Experience', details.experience?.label ?? ''),
      (
        details.vehicle?.icon ?? Icons.directions_car_outlined,
        'Vehicle',
        vehicleValue,
      ),
      (Icons.confirmation_number_outlined, 'Plate', details.plate),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _SoftCard(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          radius: 14,
          child: Column(
            children: [
              for (var r = 0; r < chips.length; r += 2) ...[
                if (r > 0)
                  Divider(color: p.border.withValues(alpha: 0.7), height: 16),
                Row(
                  children: [
                    Expanded(child: _InfoItem(data: chips[r])),
                    const SizedBox(width: 12),
                    Expanded(child: _InfoItem(data: chips[r + 1])),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (details.isEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Tap the pencil above to add your details',
            style: GoogleFonts.dmSans(fontSize: 11.5, color: p.textSecondary),
          ),
        ],
      ],
    );
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem({required this.data});

  final (IconData, String, String) data;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (icon, label, value) = data;
    final empty = value.isEmpty;

    return Row(
      children: [
        Icon(icon, size: 16, color: p.brand),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: GoogleFonts.dmSans(
                  fontSize: 10.5,
                  color: p.textSecondary,
                ),
              ),
              Text(
                empty ? 'Not set' : value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.dmSans(
                  fontSize: 12.5,
                  fontWeight: empty ? FontWeight.w500 : FontWeight.w700,
                  color: empty ? p.textSecondary : p.textPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Four compact glass badges with a progress ring around each icon.
class _AchievementRow extends StatelessWidget {
  const _AchievementRow({required this.achievements});

  final List<Achievement> achievements;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < achievements.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(child: _AchievementBadge(achievement: achievements[i])),
        ],
      ],
    );
  }
}

class _AchievementBadge extends StatelessWidget {
  const _AchievementBadge({required this.achievement});

  final Achievement achievement;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final a = achievement;
    final color = a.unlocked ? AppColors.safe : p.brand;

    return Tooltip(
      message: a.requirement,
      triggerMode: TooltipTriggerMode.tap,
      child: _SoftCard(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 8),
        radius: 14,
        child: Column(
          children: [
            SizedBox(
              width: 36,
              height: 36,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: CircularProgressIndicator(
                      value: a.unlocked ? 1 : a.progress,
                      strokeWidth: 3,
                      strokeCap: StrokeCap.round,
                      backgroundColor: p.border,
                      color: color,
                    ),
                  ),
                  Icon(
                    a.icon,
                    size: 16,
                    color: a.unlocked ? color : p.textSecondary,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                a.label,
                maxLines: 1,
                style: GoogleFonts.dmSans(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              a.unlocked ? 'Unlocked' : a.progressLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.dmSans(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: a.unlocked ? AppColors.safe : p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LogOutButton extends StatelessWidget {
  const _LogOutButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.alert.withValues(alpha: 0.08),
      shape: StadiumBorder(
        side: BorderSide(color: AppColors.alert.withValues(alpha: 0.35)),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.logout_rounded,
                size: 16,
                color: AppColors.alert,
              ),
              const SizedBox(width: 8),
              Text(
                'Log out',
                style: GoogleFonts.dmSans(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.alert,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
