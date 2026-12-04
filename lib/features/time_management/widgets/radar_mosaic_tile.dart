import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:solducci/features/time_management/models/radar_availability.dart';

/// Renders the circular mosaic of selected activity icons.
class RadarActivityMosaic extends StatelessWidget {
  final List<String> activities;
  final double size;

  const RadarActivityMosaic({
    super.key,
    required this.activities,
    this.size = 64,
  });

  @override
  Widget build(BuildContext context) {
    final resolved = activities
        .take(4)
        .map(RadarActivityOption.resolve)
        .toList();

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(2.5),
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: ClipOval(
        child: Container(
          color: const Color(0xFF141417),
          child: _buildMosaicGrid(resolved),
        ),
      ),
    );
  }

  Widget _buildMosaicGrid(List<RadarActivityOption> items) {
    if (items.isEmpty) {
      return const Center(
        child: Icon(Icons.radar_rounded, color: Color(0xFF8B5CF6), size: 26),
      );
    }
    if (items.length == 1) {
      final a = items.first;
      return Container(
        color: a.color.withOpacity(0.18),
        child: Center(child: Icon(a.icon, color: a.color, size: size * 0.44)),
      );
    }
    if (items.length == 2) {
      return Row(
        children: items
            .map(
              (a) => Expanded(
                child: Container(
                  height: double.infinity,
                  color: a.color.withOpacity(0.18),
                  child: Center(
                    child: Icon(a.icon, color: a.color, size: size * 0.30),
                  ),
                ),
              ),
            )
            .toList(),
      );
    }
    if (items.length == 3) {
      return Column(
        children: [
          Expanded(
            child: Row(
              children: [
                _mosaicCell(items[0], size * 0.24),
                _mosaicCell(items[1], size * 0.24),
              ],
            ),
          ),
          Expanded(
            child: Row(
              children: [_mosaicCell(items[2], size * 0.24)],
            ),
          ),
        ],
      );
    }
    // 4+ items -> 2x2 mosaic
    return Column(
      children: [
        Expanded(
          child: Row(
            children: [
              _mosaicCell(items[0], size * 0.22),
              _mosaicCell(items[1], size * 0.22),
            ],
          ),
        ),
        Expanded(
          child: Row(
            children: [
              _mosaicCell(items[2], size * 0.22),
              _mosaicCell(items[3], size * 0.22),
            ],
          ),
        ),
      ],
    );
  }

  Widget _mosaicCell(RadarActivityOption a, double iconSize) {
    return Expanded(
      child: Container(
        color: a.color.withOpacity(0.18),
        child: Center(
          child: Icon(a.icon, color: a.color, size: iconSize),
        ),
      ),
    );
  }
}

/// Small creator avatar badge overlaid at the bottom-right of the Radar mosaic circle.
class RadarCreatorAvatarBadge extends StatelessWidget {
  final String name;
  final String? avatarUrl;
  final double size;

  const RadarCreatorAvatarBadge({
    super.key,
    required this.name,
    this.avatarUrl,
    this.size = 24,
  });

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isNotEmpty ? name.trim()[0].toUpperCase() : '?';
    final hasImage = avatarUrl != null && avatarUrl!.trim().isNotEmpty;

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF27272A),
        border: Border.all(color: const Color(0xFF09090B), width: 2),
      ),
      child: ClipOval(
        child: hasImage
            ? Image.network(
                avatarUrl!,
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _initialFallback(initial),
              )
            : _initialFallback(initial),
      ),
    );
  }

  Widget _initialFallback(String initial) {
    return Container(
      color: const Color(0xFF6366F1),
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            color: Colors.white,
            fontSize: size * 0.45,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// Complete Radar tile displayed in the horizontal Radar row:
/// - Big circle with activity mosaic
/// - Small creator avatar overlaid at bottom-right
/// - Timeframe line (Violet)
/// - Person's name line (Amber)
class RadarMosaicTile extends StatelessWidget {
  final RadarAvailabilityData data;
  final VoidCallback onTap;

  const RadarMosaicTile({
    super.key,
    required this.data,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: Key('radar_tile_${data.scenario.id}'),
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        width: 82,
        margin: const EdgeInsets.only(right: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 70,
              height: 70,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: RadarActivityMosaic(
                      activities: data.activities,
                      size: 68,
                    ),
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: RadarCreatorAvatarBadge(
                      key: Key('radar_avatar_${data.scenario.id}'),
                      name: data.creatorName,
                      avatarUrl: data.creatorAvatarUrl,
                      size: 25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              data.timeframeLabel,
              key: Key('radar_time_${data.scenario.id}'),
              style: const TextStyle(
                color: Color(0xFFA78BFA), // Violet accent for time window
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 1),
            Text(
              data.creatorName,
              key: Key('radar_name_${data.scenario.id}'),
              style: const TextStyle(
                color: Color(0xFFFBBF24), // Distinct warm amber for person name
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
