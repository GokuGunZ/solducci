import 'package:flutter/material.dart';
import 'package:solducci/service/profile_service_cached.dart';
import 'package:solducci/utils/app_image_helper.dart';

/// Avatar utente riutilizzabile che mostra sempre l'immagine profilo reale
/// (da `avatarUrl` o `ProfileServiceCached`), con fallback alle iniziali solo
/// quando l'utente non ha alcuna immagine configurata.
class UserProfileAvatar extends StatefulWidget {
  final String? userId;
  final String? avatarUrl;
  final String? displayName;
  final String? initials;
  final double radius;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final double? fontSize;

  const UserProfileAvatar({
    super.key,
    this.userId,
    this.avatarUrl,
    this.displayName,
    this.initials,
    this.radius = 16,
    this.backgroundColor,
    this.foregroundColor,
    this.fontSize,
  });

  @override
  State<UserProfileAvatar> createState() => _UserProfileAvatarState();
}

class _UserProfileAvatarState extends State<UserProfileAvatar> {
  String? _fetchedUrl;
  bool _fetchAttempted = false;

  @override
  void initState() {
    super.initState();
    _ensureAvatarLoaded();
  }

  @override
  void didUpdateWidget(covariant UserProfileAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId != widget.userId ||
        oldWidget.avatarUrl != widget.avatarUrl) {
      _fetchAttempted = false;
      _fetchedUrl = null;
      _ensureAvatarLoaded();
    }
  }

  void _ensureAvatarLoaded() {
    final hasDirect =
        widget.avatarUrl != null && widget.avatarUrl!.trim().isNotEmpty;
    if (hasDirect || widget.userId == null || widget.userId!.isEmpty) return;

    final cached = ProfileServiceCached().getAvatarUrl(widget.userId!);
    if (cached != null && cached.trim().isNotEmpty) {
      _fetchedUrl = cached;
      return;
    }

    if (_fetchAttempted) return;
    _fetchAttempted = true;

    ProfileServiceCached().getById(widget.userId!).then((profile) {
      if (mounted &&
          profile?.avatarUrl != null &&
          profile!.avatarUrl!.trim().isNotEmpty) {
        setState(() => _fetchedUrl = profile.avatarUrl);
      }
    }).catchError((_) {});
  }

  String _resolveInitials() {
    if (widget.initials != null && widget.initials!.trim().isNotEmpty) {
      return widget.initials!.trim().toUpperCase();
    }
    final name = widget.displayName?.trim() ?? '';
    if (name.isNotEmpty) {
      return name[0].toUpperCase();
    }
    return '?';
  }

  @override
  Widget build(BuildContext context) {
    final directUrl =
        (widget.avatarUrl != null && widget.avatarUrl!.trim().isNotEmpty)
            ? widget.avatarUrl
            : null;
    final cachedUrl = (widget.userId != null && widget.userId!.isNotEmpty)
        ? ProfileServiceCached().getAvatarUrl(widget.userId!)
        : null;
    final effectiveUrl = directUrl ?? _fetchedUrl ?? cachedUrl;
    final imageProvider = AppImageHelper.getImageProvider(effectiveUrl);

    final bgColor =
        widget.backgroundColor ?? const Color(0xFF27272A);
    final fgColor = widget.foregroundColor ?? Colors.white;

    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: bgColor,
      backgroundImage: imageProvider,
      child: imageProvider == null
          ? Text(
              _resolveInitials(),
              style: TextStyle(
                color: fgColor,
                fontSize: widget.fontSize ?? (widget.radius * 0.72),
                fontWeight: FontWeight.bold,
              ),
            )
          : null,
    );
  }
}
