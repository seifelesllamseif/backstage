import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backstage.dart';
import '../theme.dart';
import 'home.dart' show tabBarSpace;

const habitColors = ['#ff7a9c', '#ffd84d', '#9db8ff', '#fbfbfb', '#c79bff', '#7fe0c2'];

String today() => DateTime.now().toIso8601String().substring(0, 10);

/// The white habit colour needs a visible stand-in for checks and dots.
Color strong(Color c) => c.computeLuminance() > 0.85 ? const Color(0xFFB9B2A3) : c;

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
          padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 12, 20, tabBarSpace + 20),
          children: [
            Row(children: [
              const Expanded(child: Text('Habits', style: h1)),
              if (me.value != null && flowers.length < 8)
                Semantics(
                  button: true,
                  label: 'Plant a habit',
                  child: Pressable(
                    onTap: () => _add(context),
                    scale: 0.9,
                    child: Container(
                      width: 46,
                      height: 46,
                      decoration: const BoxDecoration(color: Palette.leaf, shape: BoxShape.circle),
                      child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 4),
            const Row(children: [
              Icon(Icons.lock_rounded, size: 14, color: Palette.muted),
              SizedBox(width: 5),
              Text('Private. Only you see these.', style: TextStyle(color: Palette.muted, fontWeight: FontWeight.w700)),
            ]),
            const SizedBox(height: 18),
            if (me.hasError && me.value == null) Text('${me.error}', style: body),
            if (me.value != null && flowers.isEmpty) _Empty(onAdd: () => _add(context)),
            if (flowers.isNotEmpty) ...[
              _Today(done: doneCount, total: flowers.length),
              const SizedBox(height: 14),
              for (final f in flowers) _card(f),
            ],
          ],
        ),
      ),
    );
  }

  Widget _card(Json f) {
    final done = _done(f);
    final count = ((f['count'] as int) + (done == (f['today'] == true) ? 0 : (done ? 1 : -1))).clamp(0, 7);
    final color = hexColor(f['color']);
    final c = strong(color);
    return Dismissible(
      key: ValueKey(f['id']),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete_rounded, color: Color(0xFFD9534F)),
      ),
      confirmDismiss: (_) => showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Palette.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Text('Remove “${f['name']}”?', style: h2),
          content: const Text('The flower leaves your tree. Your past ticks are kept.', style: body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep')),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Remove', style: TextStyle(color: Color(0xFFD9534F))),
            ),
          ],
        ),
      ),
      onDismissed: (_) => _post('habits/remove', {'habitId': f['id']}),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
        decoration: BoxDecoration(
          color: Color.alphaBlend(c.withValues(alpha: done ? 0.22 : 0.1), Palette.card),
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Palette.card, shape: BoxShape.circle),
            child: Text('✿', style: TextStyle(fontSize: 30, color: c, height: 1.1)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f['name'], style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Row(children: [
                for (var i = 0; i < 7; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < count ? c : Colors.white.withValues(alpha: 0.9),
                    ),
                  ),
                const SizedBox(width: 4),
                Text('$count/7', style: const TextStyle(fontSize: 13, color: Palette.muted, fontWeight: FontWeight.w800)),
              ]),
            ]),
          ),
          _Check(done: done, color: c, onTap: () => _toggle(f)),
        ]),
      ),
    );
  }

  Future<void> _add(BuildContext context) async {
    final name = TextEditingController();
    var color = habitColors.first;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.of(c).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('✿', style: TextStyle(fontSize: 34, color: strong(hexColor(color)))),
              const SizedBox(width: 10),
              const Text('Plant a habit', style: h2),
            ]),
            const SizedBox(height: 16),
            TextField(
              controller: name,
              autofocus: true,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              decoration: const InputDecoration(hintText: 'Gym, read 10 pages, sleep by 11…', counterText: ''),
            ),
            const SizedBox(height: 16),
            const Text('FLOWER COLOUR', style: label),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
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
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: hexColor(h),
                        shape: BoxShape.circle,
                        border: Border.all(color: h == color ? Palette.ink : Palette.line, width: h == color ? 3 : 1.5),
                      ),
                      child: h == color ? Icon(Icons.check_rounded, color: shade(strong(hexColor(h)), 0.3)) : null,
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 22),
            BigButton(label: 'Plant it', onTap: () => Navigator.pop(c, true)),
          ]),
        ),
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await _post('habits', {'name': name.text.trim(), 'color': color});
    }
  }
}

/// Big round check that pops when ticked.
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
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: done ? color : Colors.white,
                shape: BoxShape.circle,
                border: done ? null : Border.all(color: color.withValues(alpha: 0.5), width: 3),
                boxShadow: done ? [BoxShadow(color: shade(color, 0.12), offset: const Offset(0, 3))] : null,
              ),
              child: Icon(Icons.check_rounded, size: 30, color: done ? Colors.white : color.withValues(alpha: 0.45)),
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
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: all ? const [Color(0xFF5DB86B), Palette.leaf] : const [Color(0xFF2F5D45), Palette.ink],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(all ? 'All done today 🌸' : 'Today',
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(
              all ? 'Every flower on your tree got water.' : '$done of $total done. Each tick grows a flower.',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: total == 0 ? 0 : done / total),
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => LinearProgressIndicator(
                  value: v,
                  minHeight: 9,
                  color: all ? Colors.white : Palette.sun,
                  backgroundColor: Colors.white.withValues(alpha: 0.2),
                ),
              ),
            ),
          ]),
        ),
        const SizedBox(width: 16),
        Text('$done/$total',
            style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w900, letterSpacing: -1)),
      ]),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});
  final VoidCallback onAdd;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(22, 30, 22, 22),
        decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(28)),
        child: Column(children: [
          const Text('🌼', style: TextStyle(fontSize: 64)),
          const SizedBox(height: 12),
          const Text('Grow flowers, not guilt', style: h2, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          const Text(
            'Each habit is a flower at the foot of your tree. Tick it and it blooms. Miss a day and nothing dies.',
            textAlign: TextAlign.center,
            style: body,
          ),
          const SizedBox(height: 20),
          BigButton(label: 'Plant your first habit', icon: Icons.add_rounded, onTap: onAdd),
        ]),
      );
}
