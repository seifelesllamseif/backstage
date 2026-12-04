import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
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
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: Palette.paper,
    showDragHandle: true,
    builder: (_) => _ShareSheet(shot: shot),
  );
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
      final file = File('${(await getTemporaryDirectory()).path}/grove.png');
      await file.writeAsBytes(png!.buffer.asUint8List());
      final url = me['settings']['isPublic'] == true ? me['publicUrl'] : null;
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: 'image/png')],
        text: url == null ? 'My tree on Grove' : 'My tree on Grove: $url',
        sharePositionOrigin: const Rect.fromLTWH(0, 0, 1, 1),
      ));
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
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          RepaintBoundary(key: _card, child: ShareCard(me: me, shot: widget.shot, qr: isPublic)),
          const SizedBox(height: 14),
          if (!isPublic && me['publicUrl'] != null)
            TextButton(
              onPressed: () async {
                await api(ref.read(workspaceProvider), 'POST', 'settings', {'isPublic': true});
                ref.invalidate(meProvider);
              },
              child: const Text('Add a QR to my live tree (turns on the public link)'),
            ),
          FilledButton.icon(
            onPressed: _busy ? null : () => _share(me),
            icon: const Icon(Icons.ios_share),
            label: const Text('Share'),
          ),
        ]),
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
      decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: 1.1,
          child: Container(
            color: Palette.paper,
            child: shot == null ? const Center(child: Text('🌳', style: TextStyle(fontSize: 80))) : Image.memory(shot!, fit: BoxFit.cover),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(18),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(me['member']['name'], style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                Text('Level ${s['total']} · ${s['streak']}-day streak', style: const TextStyle(color: Palette.muted)),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final k in skills)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: hexColor(k['color']).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text('${k['name']} ${k['level']}',
                          style: TextStyle(color: hexColor(k['color']), fontWeight: FontWeight.w700, fontSize: 12)),
                    ),
                ]),
              ]),
            ),
            if (qr) QrImageView(data: me['publicUrl'], size: 78, padding: EdgeInsets.zero),
          ]),
        ),
      ]),
    );
  }
}
