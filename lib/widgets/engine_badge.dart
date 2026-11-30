import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/engine.dart';

/// Compact engine state line shown on the home tab.
class EngineBadge extends StatelessWidget {
  const EngineBadge({
    super.key,
    required this.status,
    required this.preparing,
    required this.error,
    required this.onTap,
  });

  final EngineStatus? status;
  final bool preparing;
  final String? error;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppPalette.of(context);
    final ready = status?.ready ?? false;
    final color = preparing
        ? c.amber
        : ready
            ? c.mint
            : c.danger;
    final text = preparing
        ? 'Menyiapkan mesin yt-dlp…'
        : ready
            ? 'Mesin siap · yt-dlp ${status?.version ?? ''}'
            : (error ?? 'Mesin belum siap');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: [BoxShadow(color: color.withValues(alpha: 0.5), blurRadius: 8)],
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: c.faint),
              ),
            ),
            if (preparing)
              SizedBox(
                width: 11,
                height: 11,
                child: CircularProgressIndicator(strokeWidth: 1.6, color: c.amber),
              )
            else
              Icon(Icons.chevron_right_rounded, size: 16, color: c.faint),
          ],
        ),
      ),
    );
  }
}
