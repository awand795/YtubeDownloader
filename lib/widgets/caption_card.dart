import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';
import '../services/engine.dart';

/// Shows the post caption/description with copy and "save as .txt" actions.
class CaptionCard extends StatefulWidget {
  const CaptionCard({
    super.key,
    required this.title,
    required this.description,
  });

  final String title;
  final String description;

  @override
  State<CaptionCard> createState() => _CaptionCardState();
}

class _CaptionCardState extends State<CaptionCard> {
  bool _expanded = false;
  bool _saving = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.description));
    if (!mounted) return;
    _toast('Caption disalin');
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await YtEngine.instance.saveCaption(
        title: widget.title,
        content: widget.description,
      );
      if (!mounted) return;
      _toast('Caption disimpan di Download/YtubeDownloader');
    } on EngineException catch (error) {
      if (!mounted) return;
      _toast(error.message);
    } catch (error) {
      if (!mounted) return;
      _toast('Gagal menyimpan caption: $error');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.description.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final c = AppPalette.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.stroke),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.notes_rounded, size: 14, color: c.faint),
              const SizedBox(width: 6),
              Text(
                'Caption',
                style: TextStyle(
                  fontSize: 10,
                  letterSpacing: 1.2,
                  fontWeight: FontWeight.w700,
                  color: c.faint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            text,
            maxLines: _expanded ? null : 4,
            overflow: _expanded ? null : TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, height: 1.5, color: c.muted),
          ),
          if (text.length > 160)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(_expanded ? 'Tutup' : 'Selengkapnya'),
              ),
            ),
          Row(
            children: [
              TextButton.icon(
                onPressed: _copy,
                icon: const Icon(Icons.copy_rounded, size: 14),
                label: const Text('Salin'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
              const SizedBox(width: 6),
              TextButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(strokeWidth: 2, color: c.muted),
                      )
                    : const Icon(Icons.save_alt_rounded, size: 14),
                label: const Text('Simpan .txt'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
