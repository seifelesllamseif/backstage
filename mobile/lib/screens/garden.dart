import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backstage.dart';
import '../theme.dart';
import '../widgets/tree_view.dart';

/// Everyone who opted in, side by side, ordered by growth this week. No
/// rank numbers: a junior with +3 this week sits next to a lead, not under.
class GardenTab extends ConsumerStatefulWidget {
  const GardenTab({super.key});
  @override
  ConsumerState<GardenTab> createState() => _GardenTabState();
}

class _GardenTabState extends ConsumerState<GardenTab> {
  final tree = TreeController();

  void _draw(Json g) => tree.setGarden([
        for (final t in (g['trees'] as List).cast<Json>())
          {'id': t['member']['id'], 'name': t['member']['name'], 'state': t['state'], 'me': t['me']},
      ]);

  @override
  Widget build(BuildContext context) {
    ref.listen(gardenProvider, (_, next) {
      if (next.value != null) _draw(next.value!);
    });
    final garden = ref.watch(gardenProvider);
    final me = ref.watch(meProvider).value;
    final trees = (garden.value?['trees'] ?? []) as List;
    final joined = me?['settings']?['inGarden'] == true;

    return Scaffold(
      body: Stack(fit: StackFit.expand, children: [
        Positioned.fill(child: TreeView(controller: tree)),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Team garden', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
              Text(
                trees.isEmpty ? '' : 'Who grew the most this week',
                style: const TextStyle(color: Palette.muted),
              ),
            ]),
          ),
        ),
        if (garden.isLoading && garden.value == null) const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        if (garden.hasError && garden.value == null)
          _Card(
            text: '${garden.error}',
            action: 'Try again',
            onTap: () => ref.invalidate(gardenProvider),
          ),
        if (me != null && !joined)
          _Card(
            text: trees.isEmpty
                ? 'Nobody has planted here yet. Be the first: teammates see your tree and this week’s growth, never your habits.'
                : 'Plant your tree next to theirs. Teammates see your tree and this week’s growth, never your habits.',
            action: 'Plant my tree here',
            onTap: () async {
              await api(ref.read(workspaceProvider), 'POST', 'settings', {'inGarden': true});
              ref.invalidate(meProvider);
              ref.invalidate(gardenProvider);
            },
          ),
      ]),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.text, required this.action, required this.onTap});
  final String text, action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.bottomCenter,
        child: Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Palette.card,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 20)],
          ),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(text, style: const TextStyle(height: 1.4)),
            const SizedBox(height: 12),
            FilledButton(onPressed: onTap, child: Text(action)),
          ]),
        ),
      );
}
