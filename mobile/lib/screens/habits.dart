import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backstage.dart';
import '../theme.dart';

const habitColors = ['#ff7a9c', '#ffd84d', '#9db8ff', '#fbfbfb', '#c79bff', '#7fe0c2'];

String today() => DateTime.now().toIso8601String().substring(0, 10);

/// The white habit colour needs a visible stand-in for checks and dots.
// Mono: habit flowers keep their colour on the tree, the list stays ink.
Color strong(Color c) => Palette.ink;

/// Private habits. Each one is a flower at the foot of your tree; it blooms
/// a little more every day you tick it this week. Teammates never see them.
class HabitsTab extends ConsumerStatefulWidget {
  const HabitsTab({super.key});
  @override
  ConsumerState<HabitsTab> createState() => _HabitsTabState();
}

class _HabitsTabState extends ConsumerState<HabitsTab> {
  // Optimistic ticks so the check answers instantly; cleared on refetch.
  final _pending = <String, bool>{};

  Future<void> _post(String path, Json body) async {
    try {
      await api(ref.read(workspaceProvider), 'POST', path, body);
    } on ApiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
    _pending.clear();
    ref.invalidate(meProvider);
  }

  bool _done(Json f) => _pending[f['id']] ?? f['today'] == true;

  void _toggle(Json f) {
    final done = !_done(f);
    done ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact();
    setState(() => _pending[f['id']] = done);
    _post('habits/check', {'habitId': f['id'], 'day': today(), 'done': done});
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final flowers = ((me.value?['state']?['flowers'] ?? []) as List).cast<Json>();
    final doneCount = flowers.where(_done).length;
    return Scaffold(
      body: RefreshIndicator(
        color: Palette.leaf,
        onRefresh: () => ref.refresh(meProvider.future),
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 8, 16, tabBarSpace + 20),
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Row(
                children: [
                  const Expanded(child: Text('Habits', style: largeTitle)),
                  if (me.value != null && flowers.length < 8)
                    GlassButton(
                      symbol: 'plus',
                      icon: CupertinoIcons.plus,
                      label: 'Plant a habit',
                      tint: Palette.forest,
                      onTap: () => _add(context),
                    ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 2, 0, 18),
              child: Row(
                children: [
                  Icon(CupertinoIcons.lock_fill, size: 12, color: Palette.muted),
                  SizedBox(width: 5),
                  Text('Private. Only you see these.', style: caption),
                ],
              ),
            ),
            if (me.hasError && me.value == null) Text('${me.error}', style: body),
            if (me.value != null && flowers.isEmpty) _Empty(onAdd: () => _add(context)),
            if (flowers.isNotEmpty) ...[
              Reveal(
                child: _Today(done: doneCount, total: flowers.length),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 28, 0, 10),
                child: Text('This week', style: section),
              ),
              Group(
                indent: 72,
                children: [
                  for (final (i, f) in flowers.indexed) Reveal(key: ValueKey(f['id']), index: i + 1, child: _row(f)),
                ],
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text('Swipe left to remove a habit. Flowers reset every Monday.', style: caption),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _row(Json f) {
    final done = _done(f);
    final count = ((f['count'] as int) + (done == (f['today'] == true) ? 0 : (done ? 1 : -1))).clamp(0, 7);
    final c = strong(hexColor(f['color']));
    return Dismissible(
      key: ValueKey(f['id']),
      direction: DismissDirection.endToStart,
      background: Container(
        color: Palette.red,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(CupertinoIcons.trash_fill, color: Colors.white),
      ),
      confirmDismiss: (_) => showAdaptiveDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog.adaptive(
          title: Text('Remove “${f['name']}”?'),
          content: const Text('The flower leaves your tree. Your past ticks are kept.'),
          actions: [
            dialogAction(ctx, 'Keep', () => Navigator.pop(ctx, false)),
            dialogAction(ctx, 'Remove', () => Navigator.pop(ctx, true), destructive: true),
          ],
        ),
      ),
      onDismissed: (_) => _post('habits/remove', {'habitId': f['id']}),
      child: ColoredBox(
        color: Palette.card,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: c.withValues(alpha: 0.16), shape: BoxShape.circle),
                child: Icon(Icons.local_florist_rounded, color: c, size: 24),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(f['name'], style: headline),
                    const SizedBox(height: 7),
                    Row(
                      children: [
                        for (var i = 0; i < 7; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            width: 8,
                            height: 8,
                            margin: const EdgeInsets.only(right: 4),
                            decoration: BoxDecoration(shape: BoxShape.circle, color: i < count ? c : Palette.line),
                          ),
                        const SizedBox(width: 6),
                        Text('$count of 7', style: caption.copyWith(fontSize: 12)),
                      ],
                    ),
                  ],
                ),
              ),
              _Check(done: done, color: c, onTap: () => _toggle(f)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final name = TextEditingController();
    var color = habitColors.first;
    final ok = await showSheet<bool>(
      context,
      (c) => StatefulBuilder(
        builder: (c, setSheet) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: strong(hexColor(color)).withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.local_florist_rounded, color: strong(hexColor(color)), size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Text('Plant a habit', style: title),
                ],
              ),
              const SizedBox(height: 18),
              TextField(
                controller: name,
                autofocus: true,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
                decoration: const InputDecoration(
                  hintText: 'Gym, read 10 pages, sleep by 11…',
                  counterText: '',
                  fillColor: Palette.card,
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 20, 0, 10),
                child: Text('FLOWER COLOUR', style: caption),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final h in habitColors)
                    Semantics(
                      button: true,
                      selected: h == color,
                      label: 'Colour $h',
                      child: Pressable(
                        onTap: () => setSheet(() => color = h),
                        scale: 0.85,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: hexColor(h),
                            shape: BoxShape.circle,
                            border: Border.all(color: Palette.bg, width: 3),
                            boxShadow: [
                              BoxShadow(
                                color: h == color ? Palette.ink : Palette.line,
                                spreadRadius: h == color ? 2 : 1,
                              ),
                            ],
                          ),
                          child: h == color
                              ? const Icon(CupertinoIcons.checkmark_alt, color: Palette.ink, size: 20)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              BigButton(label: 'Plant it', onTap: () => Navigator.pop(c, true)),
            ],
          ),
        ),
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await _post('habits', {'name': name.text.trim(), 'color': color});
    }
  }
}

Widget dialogAction(BuildContext context, String text, VoidCallback onPressed, {bool destructive = false}) =>
    Theme.of(context).platform == TargetPlatform.iOS
    ? CupertinoDialogAction(isDestructiveAction: destructive, onPressed: onPressed, child: Text(text))
    : TextButton(
        onPressed: onPressed,
        child: Text(text, style: destructive ? const TextStyle(color: Palette.red) : null),
      );

/// Round check that pops when ticked.
class _Check extends StatelessWidget {
  const _Check({required this.done, required this.color, required this.onTap});
  final bool done;
  final Color color;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    checked: done,
    label: done ? 'Undo today' : 'Done today',
    child: Pressable(
      onTap: onTap,
      scale: 0.85,
      child: TweenAnimationBuilder<double>(
        key: ValueKey(done),
        tween: Tween(begin: done ? 0.6 : 1, end: 1),
        duration: const Duration(milliseconds: 420),
        curve: Curves.elasticOut,
        builder: (_, s, child) => Transform.scale(scale: s, child: child),
        child: Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: done ? color : Colors.transparent,
            shape: BoxShape.circle,
            border: done ? null : Border.all(color: color.withValues(alpha: 0.45), width: 2),
          ),
          child: done ? const Icon(CupertinoIcons.checkmark_alt, size: 22, color: Palette.bg) : null,
        ),
      ),
    ),
  );
}

class _Today extends StatelessWidget {
  const _Today({required this.done, required this.total});
  final int done, total;
  @override
  Widget build(BuildContext context) {
    final all = done == total;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(24)),
      child: Row(
        children: [
          Ring(
            value: total == 0 ? 0 : done / total,
            color: Palette.leaf,
            size: 68,
            stroke: 8,
            child: Text('$done/$total', style: number.copyWith(fontSize: 18, letterSpacing: -0.5)),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(all ? 'All done today' : '${total - done} left today', style: title.copyWith(fontSize: 20)),
                const SizedBox(height: 3),
                Text(
                  all
                      ? 'Every flower on your tree got water.'
                      : 'Each tick makes a flower bloom at the foot of your tree.',
                  style: body.copyWith(fontSize: 14),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});
  final VoidCallback onAdd;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
    decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(24)),
    child: Column(
      children: [
        Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(color: Palette.blossom.withValues(alpha: 0.18), shape: BoxShape.circle),
          child: const Icon(Icons.local_florist_rounded, size: 40, color: Palette.blossom),
        ),
        const SizedBox(height: 16),
        const Text('Grow flowers, not guilt', style: title, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        const Text(
          'Each habit is a flower at the foot of your tree. Tick it and it blooms. Miss a day and nothing dies.',
          textAlign: TextAlign.center,
          style: body,
        ),
        const SizedBox(height: 22),
        BigButton(label: 'Plant your first habit', icon: CupertinoIcons.plus, onTap: onAdd),
      ],
    ),
  );
}
