import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backstage.dart';
import '../theme.dart';

const habitColors = ['#ff7a9c', '#ffd84d', '#9db8ff', '#fbfbfb', '#c79bff', '#7fe0c2'];

String today() => DateTime.now().toIso8601String().substring(0, 10);

/// Private habits. Each one is a flower at the foot of your tree; it blooms
/// a little more every day you tick it this week. Teammates never see them.
class HabitsTab extends ConsumerStatefulWidget {
  const HabitsTab({super.key});
  @override
  ConsumerState<HabitsTab> createState() => _HabitsTabState();
}

class _HabitsTabState extends ConsumerState<HabitsTab> {
  // Optimistic ticks so the switch answers instantly; cleared on refetch.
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

  void _toggle(Json f) {
    final done = !(_pending[f['id']] ?? f['today'] == true);
    HapticFeedback.lightImpact();
    setState(() => _pending[f['id']] = done);
    _post('habits/check', {'habitId': f['id'], 'day': today(), 'done': done});
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(meProvider);
    final flowers = ((me.value?['state']?['flowers'] ?? []) as List).cast<Json>();
    return Scaffold(
      appBar: AppBar(title: const Text('Habits', style: TextStyle(fontWeight: FontWeight.w800))),
      floatingActionButton: flowers.length >= 8 || me.value == null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: Palette.ink,
              foregroundColor: Colors.white,
              onPressed: () => _add(context),
              icon: const Icon(Icons.add),
              label: const Text('Plant a habit'),
            ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(meProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
          children: [
            const Text('Private. Each habit is a flower at the foot of your tree, and only you see it.',
                style: TextStyle(color: Palette.muted)),
            const SizedBox(height: 16),
            if (me.hasError && me.value == null) Text('${me.error}', style: const TextStyle(color: Palette.muted)),
            if (me.value != null && flowers.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: Text('🌼\n\nNo habits yet. Plant one: gym, reading, sleep by 11.',
                    textAlign: TextAlign.center, style: TextStyle(color: Palette.muted, height: 1.4)),
              ),
            for (final f in flowers) _row(f),
          ],
        ),
      ),
    );
  }

  Widget _row(Json f) {
    final done = _pending[f['id']] ?? f['today'] == true;
    final count = (f['count'] as int) + (done == (f['today'] == true) ? 0 : (done ? 1 : -1));
    final color = hexColor(f['color']);
    return Dismissible(
      key: ValueKey(f['id']),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        child: const Icon(Icons.delete_outline, color: Colors.redAccent),
      ),
      confirmDismiss: (_) => showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Remove “${f['name']}”?'),
          content: const Text('The flower leaves your tree. Your past ticks are kept.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep')),
            TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
          ],
        ),
      ),
      onDismissed: (_) => _post('habits/remove', {'habitId': f['id']}),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          Text('✿', style: TextStyle(fontSize: 26, color: color == const Color(0xFFFBFBFB) ? Palette.muted : color)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f['name'], style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Row(children: [
                for (var i = 0; i < 7; i++)
                  Container(
                    width: 9,
                    height: 9,
                    margin: const EdgeInsets.only(right: 4),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < count ? Palette.leaf : Palette.paper,
                      border: Border.all(color: Palette.line),
                    ),
                  ),
                const SizedBox(width: 4),
                Text('$count this week', style: const TextStyle(fontSize: 12, color: Palette.muted)),
              ]),
            ]),
          ),
          IconButton(
            iconSize: 34,
            tooltip: done ? 'Undo today' : 'Done today',
            onPressed: () => _toggle(f),
            icon: Icon(done ? Icons.check_circle : Icons.radio_button_unchecked,
                color: done ? Palette.leaf : Palette.muted),
          ),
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
      backgroundColor: Palette.card,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(c).viewInsets.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('Plant a habit', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            TextField(
              controller: name,
              autofocus: true,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(hintText: 'Gym, read 10 pages, sleep by 11…', counterText: ''),
            ),
            const SizedBox(height: 12),
            Row(children: [
              for (final h in habitColors)
                GestureDetector(
                  onTap: () => setSheet(() => color = h),
                  child: Container(
                    width: 36,
                    height: 36,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      color: hexColor(h),
                      shape: BoxShape.circle,
                      border: Border.all(color: h == color ? Palette.ink : Palette.line, width: h == color ? 3 : 1),
                    ),
                  ),
                ),
            ]),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Plant')),
          ]),
        ),
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await _post('habits', {'name': name.text.trim(), 'color': color});
    }
  }
}
