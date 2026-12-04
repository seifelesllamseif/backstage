import 'package:flutter/cupertino.dart';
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
    final grew = trees.fold<int>(0, (n, t) => n + ((t['state']['leavesThisWeek'] ?? 0) as int));

    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(child: TreeView(controller: tree)),
          OverSky(
            tree: tree,
            builder: (context, dark) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Team garden', style: largeTitle.copyWith(color: dark ? Colors.white : null)),
                    const SizedBox(height: 4),
                    if (trees.isNotEmpty)
                      Text(
                        '${trees.length} ${trees.length == 1 ? 'tree' : 'trees'} · +$grew leaves together this week',
                        style: headline.copyWith(
                          color: dark ? Colors.white70 : Palette.muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (garden.isLoading && garden.value == null) const Center(child: CupertinoActivityIndicator(radius: 14)),
          if (garden.hasError && garden.value == null)
            _Card(
              icon: CupertinoIcons.wifi_exclamationmark,
              color: Palette.muted,
              text: '${garden.error}',
              action: 'Try again',
              onTap: () => ref.invalidate(gardenProvider),
            ),
          if (me != null && !joined)
            _Card(
              icon: CupertinoIcons.tree,
              color: Palette.leaf,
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
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.icon, required this.color, required this.text, required this.action, required this.onTap});
  final IconData icon;
  final Color color;
  final String text, action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.bottomCenter,
    child: Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, tabBarSpace),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Palette.card,
        borderRadius: BorderRadius.circular(30),
        boxShadow: const [BoxShadow(color: Color(0x1415241B), blurRadius: 24, offset: Offset(0, 8))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon, color, size: 36),
              const SizedBox(width: 14),
              Expanded(
                child: Text(text, style: body.copyWith(color: Palette.ink)),
              ),
            ],
          ),
          const SizedBox(height: 16),
          BigButton(label: action, onTap: onTap),
        ],
      ),
    ),
  );
}
