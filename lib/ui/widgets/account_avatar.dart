import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/theme/app_color.dart';
import '../../core/theme/app_typography.dart';
import '../../services/auth/supabase_auth_service.dart';

/// Displays the signed-in user's profile avatar with initials fallback and an
/// optional Google/Apple provider badge.
class AccountAvatar extends StatelessWidget {
  final AuthUser user;
  final double size;
  final bool showProviderBadge;

  const AccountAvatar({
    super.key,
    required this.user,
    this.size = 44,
    this.showProviderBadge = false,
  });

  /// Derives 1-2 uppercase initials from [user.displayName] or [user.email].
  static String initialsFor(AuthUser user) {
    final name = (user.displayName ?? '').trim();
    if (name.isNotEmpty) {
      final parts = name.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
      if (parts.length >= 2) {
        return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
      }
      if (parts.isNotEmpty) {
        final word = parts.first;
        return word.substring(0, word.length >= 2 ? 2 : 1).toUpperCase();
      }
    }

    final email = user.email.trim();
    if (email.isNotEmpty) {
      final local = email.split('@').first.trim();
      if (local.isNotEmpty) {
        return local[0].toUpperCase();
      }
    }
    return '';
  }

  /// Human-readable provider label for [provider].
  static String providerLabel(String provider) {
    switch (provider.trim().toLowerCase()) {
      case 'google':
        return 'Google';
      case 'apple':
        return 'Apple';
      default:
        return 'Cloud account';
    }
  }

  /// Sign-in attribution text shown inside account profile cards.
  static String signedInWithLabel(String provider) {
    switch (provider.trim().toLowerCase()) {
      case 'google':
        return 'Signed in with Google';
      case 'apple':
        return 'Signed in with Apple';
      default:
        return 'Signed in';
    }
  }

  @override
  Widget build(BuildContext context) {
    final initials = initialsFor(user);
    final avatarUrl = user.avatarUrl?.trim() ?? '';
    final hasRemoteAvatar = avatarUrl.startsWith('http://') ||
        avatarUrl.startsWith('https://');
    final normalizedProvider = user.provider.trim().toLowerCase();
    final showBadge = showProviderBadge &&
        (normalizedProvider == 'google' || normalizedProvider == 'apple');

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColor.brandTint,
              border: Border.all(
                color: AppColor.brandTintStrong,
                width: 1,
              ),
            ),
            child: Center(
              child: initials.isNotEmpty
                  ? Padding(
                      padding: EdgeInsets.all(size * 0.16),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          initials,
                          style: (size >= 56
                                  ? AppType.titleSmall
                                  : size >= 36
                                      ? AppType.cardTitle
                                      : AppType.navLabel)
                              .copyWith(
                            color: AppColor.brand,
                            fontWeight: FontWeight.w700,
                            height: 1,
                          ),
                        ),
                      ),
                    )
                  : Icon(
                      LucideIcons.user,
                      size: size * 0.48,
                      color: AppColor.brand,
                    ),
            ),
          ),
          if (hasRemoteAvatar)
            ClipOval(
              child: Image.network(
                avatarUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const SizedBox.shrink(),
              ),
            ),
          if (showBadge)
            Positioned(
              bottom: -1,
              right: -1,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColor.hairline,
                    width: 1.5,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: AppColor.scrimSoft,
                      blurRadius: 4,
                      offset: Offset(0, 1),
                    ),
                  ],
                ),
                child: Center(
                  child: normalizedProvider == 'google'
                      ? SvgPicture.asset(
                          'google.svg',
                          width: 11,
                          height: 11,
                        )
                      : SvgPicture.asset(
                          'apple.svg',
                          width: 11,
                          height: 11,
                          colorFilter: const ColorFilter.mode(
                            AppColor.ink,
                            BlendMode.srcIn,
                          ),
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
