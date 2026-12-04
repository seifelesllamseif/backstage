import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../backstage.dart';
import '../theme.dart';
import '../widgets/tree_view.dart';

/// The flex: a card with your tree, level and top skills, plus a QR to the
/// live public tree. Sharing is the only social feature; no social login.
Future<void> openShare(BuildContext context, Json me, TreeController tree) async {
  final shot = await tree.snapshot();
  if (!context.mounted) return;
  await showSheet(context, (_) => _ShareSheet(shot: shot));
}

class _ShareSheet extends ConsumerStatefulWidget {
  const _ShareSheet({required this.shot});
  final Uint8List? shot;
  @override
  ConsumerState<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends ConsumerState<_ShareSheet> {
  final _card = GlobalKey();
  bool _busy = false;

  Future<void> _share(Json me) async {
    setState(() => _busy = true);
    try {
      final boundary = _card.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final url = me['settings']['isPublic'] == true ? me['publicUrl'] : null;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(png!.buffer.asUint8List(), mimeType: 'image/png', name: 'grove.png')],
          text: url == null ? 'My tree on Grove' : 'My tree on Grove: $url',
          sharePositionOrigin: const Rect.fromLTWH(0, 0, 1, 1),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider).value;
    if (me == null) return const SizedBox(height: 200);
    final isPublic = me['settings']['isPublic'] == true && me['publicUrl'] != null;
    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            RepaintBoundary(
              key: _card,
              child: ShareCard(me: me, shot: widget.shot, qr: isPublic),
            ),
            const SizedBox(height: 14),
            if (!isPublic && me['publicUrl'] != null)
              TextButton(
                onPressed: () async {
                  await api(ref.read(workspaceProvider), 'POST', 'settings', {'isPublic': true});
                  ref.invalidate(meProvider);
                },
                child: const Text('Add a QR to my live tree'),
              ),
            BigButton(label: 'Share', icon: Icons.ios_share_rounded, busy: _busy, onTap: () => _share(me)),
          ],
        ),
      ),
    );
  }
}

class ShareCard extends StatelessWidget {
  const ShareCard({super.key, required this.me, required this.shot, required this.qr});
  final Json me;
  final Uint8List? shot;
  final bool qr;

  @override
  Widget build(BuildContext context) {
    final s = me['state'] as Json;
    final skills = (s['skills'] as List).cast<Json>().take(3);
    return Container(
      decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 1.05,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(
                  color: Palette.sky,
                  child: shot == null
                      ? const Center(child: Text('🌳', style: TextStyle(fontSize: 80)))
                      : Image.memory(shot!, fit: BoxFit.cover),
                ),
                Positioned(
                  left: 16,
                  top: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(CupertinoIcons.tree, size: 15, color: Palette.leaf),
                        SizedBox(width: 5),
                        Text(
                          'Grove',
                          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: Palette.ink),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 18, 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(me['member']['name'], style: title.copyWith(fontSize: 24)),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Text('Level ${s['total']}', style: caption.copyWith(fontSize: 15)),
                          if ((s['streak'] as int) > 0) ...[
                            const Text('  ·  ', style: caption),
                            const Icon(CupertinoIcons.flame_fill, size: 14, color: Palette.flame),
                            Text(' ${s['streak']}-day streak', style: caption.copyWith(fontSize: 15)),
                          ],
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final k in skills)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                              decoration: BoxDecoration(
                                color: hexColor(k['color']).withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '${k['name']} · Lv ${k['level']}',
                                style: TextStyle(
                                  color: hexColor(k['color']),
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (qr) ...[
                  const SizedBox(width: 12),
                  Column(
                    children: [
                      QrImageView(
                        data: me['publicUrl'],
                        size: 76,
                        padding: EdgeInsets.zero,
                        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.circle, color: Palette.ink),
                        dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.circle,
                          color: Palette.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'see it live',
                        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Palette.muted),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
