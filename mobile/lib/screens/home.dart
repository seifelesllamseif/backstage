import 'dart:math' as math;
import 'dart:convert';

import 'package:cupertino_native_better/cupertino_native_better.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../backstage.dart';
import '../reminders.dart';
import '../theme.dart';
import '../widgets/tree_view.dart';
import 'garden.dart';
import 'habits.dart';
import 'share.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  int _tab = 0;
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // Coming back to the app is when growth should show up.
    _life = AppLifecycleListener(onResume: () => ref.invalidate(meProvider));
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  void _select(int i) {
    if (i == _tab) return;
    HapticFeedback.selectionClick();
    setState(() => _tab = i);
    if (i == 2) ref.invalidate(gardenProvider);
  }

  @override
  Widget build(BuildContext context) {
    // A revoked or expired session lands back on sign-in.
    ref.listen(meProvider, (_, next) {
      final e = next.error;
      if (e is ApiError && e.status == 401) Supabase.instance.client.auth.signOut();
    });
    final err = ref.watch(meProvider).error;
    if (err is ApiError && err.code == 'tree_disabled') return const _Blocked();
    return Scaffold(
      body: Stack(
        children: [
          IndexedStack(
            index: _tab,
            children: [
              TabEntrance(active: _tab == 0, child: const TreeTab()),
              // Black page: light status bar (the sky tabs set their own).
              TabEntrance(
                active: _tab == 1,
                child: const AnnotatedRegion(value: SystemUiOverlayStyle.light, child: HabitsTab()),
              ),
              TabEntrance(active: _tab == 2, child: const GardenTab()),
            ],
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: _Dock(index: _tab, onTap: _select),
            ),
          ),
        ],
      ),
    );
  }
}

/// Compact icon-only bar, like Instagram's. On iOS 26 it sits on real
/// Liquid Glass; elsewhere on a black pill. Apple's own tab bar can't be
/// made shorter than ~62pt, hence our own.
class _Dock extends StatelessWidget {
  const _Dock({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;
  static const _items = [
    (Icons.eco_outlined, Icons.eco, 'Tree'),
    (CupertinoIcons.checkmark_circle, CupertinoIcons.checkmark_circle_fill, 'Habits'),
    (CupertinoIcons.person_2, CupertinoIcons.person_2_fill, 'Garden'),
  ];

  @override
  Widget build(BuildContext context) {
    final on = nativeGlass ? Palette.ink : Colors.white;
    final off = nativeGlass ? const Color(0xFF6E6E6E) : const Color(0xFF8A8A8A);
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, (icon, active, label)) in _items.indexed)
          Semantics(
            button: true,
            selected: i == index,
            label: label,
            child: Pressable(
              onTap: () => onTap(i),
              scale: 0.85,
              child: SizedBox(
                width: 64,
                height: 50,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                  child: Icon(
                    i == index ? active : icon,
                    key: ValueKey(i == index),
                    size: 24,
                    color: i == index ? on : off,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom > 0 ? 2 : 14),
      child: Center(
        child: nativeGlass
            ? LiquidGlassContainer(
                config: const LiquidGlassConfig(interactive: true),
                child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: row),
              )
            : Container(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: BoxDecoration(
                  color: Palette.card,
                  borderRadius: BorderRadius.circular(25),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 10))],
                ),
                child: row,
              ),
      ),
    );
  }
}

class _Blocked extends ConsumerWidget {
  const _Blocked();
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Center(child: IconTile(CupertinoIcons.tree, Palette.leaf, size: 72)),
            const SizedBox(height: 22),
            const Text('Grove is off for this workspace', textAlign: TextAlign.center, style: title),
            const SizedBox(height: 8),
            const Text(
              'An admin can turn it on in Backstage → Marketplace → Grove. Your tree grows from work you already did, so nothing is lost.',
              textAlign: TextAlign.center,
              style: body,
            ),
            const SizedBox(height: 28),
            BigButton(label: 'Check again', onTap: () => ref.invalidate(meProvider)),
            const SizedBox(height: 6),
            TextButton(onPressed: () => signOut(ref), child: const Text('Sign out')),
          ],
        ),
      ),
    ),
  );
}

Future<void> signOut(WidgetRef ref) async {
  await Reminders.clear();
  await Backstage.forget();
  ref.read(workspaceProvider.notifier).set(null);
}

(IconData, Color, String) season(Json s) {
  final away = s['daysAway'] as int, streak = s['streak'] as int;
  const autumn = Palette.flame;
  if (away >= 13) return (CupertinoIcons.snow, Palette.dusk, 'Winter · ship a task to bring spring back');
  if (away >= 7) return (CupertinoIcons.wind, autumn, 'Your leaves are falling');
  if (away >= 4) return (CupertinoIcons.wind, autumn, 'Autumn · your leaves are turning');
  if (away >= 2) return (CupertinoIcons.drop_fill, Palette.dusk, 'Thirsty · the grass is drying');
  if (streak >= 7) return (CupertinoIcons.flame_fill, Palette.flame, '$streak-day streak · lush');
  return (CupertinoIcons.sparkles, Palette.leaf, 'Healthy and growing');
}

String greeting() {
  final h = DateTime.now().hour;
  return h < 5
      ? 'Up late'
      : h < 12
      ? 'Good morning'
      : h < 18
      ? 'Good afternoon'
      : 'Good evening';
}

int leafCount(Json s) =>
    (s['skills'] as List).fold<int>(0, (n, k) => n + ((k['leaves'] ?? 0) as int)) + (s['general'] as int);

/// "12m", "3h", "Mon", "28 Nov".
String ago(String iso) {
  final t = DateTime.parse(iso).toLocal(), d = DateTime.now().difference(t);
  if (d.inMinutes < 60) return '${d.inMinutes.clamp(1, 59)}m';
  if (d.inHours < 24) return '${d.inHours}h';
  if (d.inDays < 7) return const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][t.weekday - 1];
  return '${t.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][t.month - 1]}';
}

// ─── Tree tab ──────────────────────────────────────────────────────────

class TreeTab extends ConsumerStatefulWidget {
  const TreeTab({super.key});
  @override
  ConsumerState<TreeTab> createState() => _TreeTabState();
}

class _TreeTabState extends ConsumerState<TreeTab> {
  final tree = TreeController();
  String? _shownFor; // memberId whose tree is drawn

  // First load of a session: replay "since you were last here". Draw the
  // tree as it was last time, then hand over today's state, so only what
  // grew in between animates in. First ever open plants from a seed.
  Future<void> _draw(Json me) async {
    final id = me['member']['id'] as String;
    final state = me['state'] as Json;
    final prefs = await SharedPreferences.getInstance();
    final lastRaw = prefs.getString('last:$id');
    if (_shownFor != id) {
      _shownFor = id;
      if (lastRaw == null) {
        await tree.setTree(state, plant: true, seed: id);
      } else {
        final last = jsonDecode(lastRaw) as Json;
        await tree.setTree(last, seed: id);
        await Future.delayed(const Duration(milliseconds: 900));
        await tree.setTree(state, seed: id);
        final grew = leafCount(state) - leafCount(last);
        final levelUp = (state['total'] as int) > (last['total'] as int);
        if (grew > 0 && mounted) {
          HapticFeedback.mediumImpact();
          final leaves = '+$grew ${grew == 1 ? 'leaf' : 'leaves'} since you were last here';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, tabBarSpace),
              duration: Duration(seconds: levelUp ? 8 : 4),
              content: Text(levelUp ? 'Level ${state['total']}! $leaves' : leaves),
              // Milestones are the moment people want to show off.
              action: levelUp
                  ? SnackBarAction(
                      label: 'Share',
                      textColor: Palette.leaf,
                      onPressed: () => openShare(context, me, tree),
                    )
                  : null,
            ),
          );
        }
      }
    } else {
      await tree.setTree(state, seed: id);
    }
    await prefs.setString('last:$id', jsonEncode(state));
    Reminders.schedule(state);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(meProvider, (_, next) {
      final me = next.value;
      if (me != null) _draw(me);
    });
    final me = ref.watch(meProvider);
    final data = me.value;
    final h = MediaQuery.sizeOf(context).height;
    return Stack(
      children: [
        // The scene stops where the sheet rests, so the trunk is never hidden.
        Positioned.fill(
          bottom: h * 0.3,
          child: TreeView(controller: tree),
        ),
        OverSky(
          tree: tree,
          builder: (context, dark) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 16, 0),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: data == null
                        ? const SizedBox.shrink()
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(greeting(), style: headline.copyWith(color: dark ? Colors.white70 : Palette.muted)),
                              Text(
                                (data['member']['name'] as String).split(' ').first,
                                style: largeTitle.copyWith(color: dark ? Colors.white : null),
                              ),
                              const SizedBox(height: 12),
                              _SeasonChip(data['state']),
                            ],
                          ),
                  ),
                  GlassButton(
                    symbol: 'square.and.arrow.up',
                    icon: CupertinoIcons.square_arrow_up,
                    label: 'Share my tree',
                    dark: dark,
                    onTap: data == null ? null : () => openShare(context, data, tree),
                  ),
                  const SizedBox(width: 10),
                  GlassButton(
                    symbol: 'gearshape',
                    icon: CupertinoIcons.gear_alt_fill,
                    label: 'Settings',
                    dark: dark,
                    onTap: data == null ? null : () => showSettings(context),
                  ),
                ],
              ),
            ),
          ),
        ),
        DraggableScrollableSheet(
          initialChildSize: 0.36,
          minChildSize: 0.26,
          maxChildSize: 0.92,
          snap: true,
          builder: (context, scroll) => Container(
            decoration: const BoxDecoration(
              color: Palette.bg,
              borderRadius: BorderRadius.vertical(top: Radius.circular(38)),
              boxShadow: [BoxShadow(color: Color(0x1A15241B), blurRadius: 32, offset: Offset(0, -6))],
            ),
            child: RefreshIndicator(
              color: Palette.leaf,
              onRefresh: () => ref.refresh(meProvider.future),
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, tabBarSpace + 16),
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 5,
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(color: Palette.line, borderRadius: BorderRadius.circular(3)),
                    ),
                  ),
                  if (me.isLoading && data == null)
                    const Padding(padding: EdgeInsets.all(30), child: CupertinoActivityIndicator()),
                  if (me.hasError && data == null) _Error(me.error!, onRetry: () => ref.invalidate(meProvider)),
                  if (data != null)
                    for (final (i, w) in _details(data).indexed) Reveal(index: i, child: w),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<Json?> _post(String path, Json body) async {
    try {
      return await api(ref.read(workspaceProvider), 'POST', path, body);
    } on ApiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      return null;
    } finally {
      ref.invalidate(meProvider);
    }
  }

  // One tap = one leaf. The redraw animates just the new leaf in.
  Future<void> step(Json goal) async {
    HapticFeedback.mediumImpact();
    final r = await _post('steps', {'goalId': goal['id']});
    if (r == null || !mounted) return;
    // Rapid taps replace the toast instead of queueing one per leaf.
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, tabBarSpace),
          content: Text('+1 leaf on ${goal['name']}'),
          action: SnackBarAction(
            label: 'Undo',
            textColor: Palette.leaf,
            onPressed: () => _post('steps/undo', {'stepId': r['id']}),
          ),
        ),
      );
  }

  Future<void> removeGoal(Json goal) async {
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog.adaptive(
        title: Text('Remove “${goal['name']}”?'),
        content: const Text('Its branch leaves your tree.'),
        actions: [
          dialogAction(ctx, 'Keep', () => Navigator.pop(ctx, false)),
          dialogAction(ctx, 'Remove', () => Navigator.pop(ctx, true), destructive: true),
        ],
      ),
    );
    if (ok == true) await _post('goals/remove', {'goalId': goal['id']});
  }

  Future<void> _addGoal() async {
    final name = TextEditingController();
    final ok = await showSheet<bool>(
      context,
      (c) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Add a branch', style: title),
            const SizedBox(height: 6),
            const Text('Something you’re getting better at. Log a step each time you work on it.', style: caption),
            const SizedBox(height: 16),
            TextField(
              controller: name,
              autofocus: true,
              maxLength: 40,
              textCapitalization: TextCapitalization.sentences,
              onSubmitted: (_) => Navigator.pop(c, true),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
              decoration: const InputDecoration(
                hintText: 'Gym, Spanish, guitar…',
                counterText: '',
                fillColor: Palette.card,
              ),
            ),
            const SizedBox(height: 16),
            BigButton(label: 'Grow it', onTap: () => Navigator.pop(c, true)),
          ],
        ),
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) await _post('goals', {'name': name.text.trim()});
  }

  List<Widget> _details(Json me) {
    final s = me['state'] as Json;
    final skills = (s['skills'] as List).cast<Json>();
    final recent = ((s['recent'] ?? []) as List).cast<Json>();
    final streak = s['streak'] as int;
    final goals = ((me['goals'] ?? []) as List).cast<Json>();
    final goalOf = {for (final g in goals) (g['name'] as String).toLowerCase(): g};
    // A goal with no steps yet has no branch: show it at level 0.
    final branches = [
      ...skills,
      for (final g in goals)
        if (!skills.any((k) => (k['name'] as String).toLowerCase() == (g['name'] as String).toLowerCase()))
          {...g, 'level': 0, 'leaves': 0},
    ];
    Color ringOf(int i) => Palette.rings[i % Palette.rings.length];
    final colorOf = {for (final (i, k) in branches.indexed) k['name']: ringOf(i)};
    return [
      if (branches.isNotEmpty) ...[
        _Rings(branches.take(3).toList(), colors: Palette.rings),
        const SizedBox(height: 12),
      ],
      Row(
        children: [
          Expanded(
            child: _Metric(
              icon: CupertinoIcons.tree,
              color: Palette.leaf,
              label: 'Level',
              value: s['total'],
              note: '${skills.length} ${skills.length == 1 ? 'branch' : 'branches'}',
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _Metric(
              icon: CupertinoIcons.flame_fill,
              color: Palette.flame,
              label: 'Streak',
              value: streak,
              unit: streak == 1 ? ' day' : ' days',
              note: streak == 0
                  ? 'Log a step to start one'
                  : s['daysAway'] == 0
                  ? 'Grew today'
                  : 'Grow today to keep it',
            ),
          ),
        ],
      ),
      if (s['week'] != null) ...[const SizedBox(height: 12), _Week(s)],
      const SizedBox(height: 28),
      const Padding(
        padding: EdgeInsets.only(left: 4, bottom: 10),
        child: Text('Branches', style: section),
      ),
      Group(
        indent: 74,
        children: [
          if (branches.isEmpty)
            const Padding(
              padding: EdgeInsets.all(18),
              child: Text(
                'No branches yet. Add something you’re getting better at and log a step each time you work on it. Tasks marked Done on your team’s board grow branches too.',
                style: body,
              ),
            ),
          for (final (i, k) in branches.indexed)
            _SkillRow(k, color: ringOf(i), goal: goalOf[(k['name'] as String).toLowerCase()], tab: this),
          if (goals.length < 7)
            Pressable(
              scale: 0.98,
              onTap: _addGoal,
              child: const Padding(
                padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Row(
                  children: [
                    SizedBox(width: 44, child: Icon(CupertinoIcons.plus_circle_fill, color: Palette.leaf, size: 30)),
                    SizedBox(width: 14),
                    Text('Add a branch', style: headline),
                  ],
                ),
              ),
            ),
        ],
      ),
      if (recent.isNotEmpty) ...[
        const SizedBox(height: 28),
        const Padding(
          padding: EdgeInsets.only(left: 4, bottom: 10),
          child: Text('Recent leaves', style: section),
        ),
        Group(
          indent: 66,
          children: [
            for (final t in recent.take(6))
              _LeafRow(t, color: colorOf[t['skill']] ?? Palette.leaf, taskUrl: me['taskUrl']),
          ],
        ),
      ],
    ];
  }
}

class _SeasonChip extends StatelessWidget {
  const _SeasonChip(this.state);
  final Json state;
  @override
  Widget build(BuildContext context) {
    final (icon, color, text) = season(state);
    return Frosted(
      radius: 18,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(11, 7, 14, 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 6),
            Text(text, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, letterSpacing: -0.2)),
          ],
        ),
      ),
    );
  }
}

/// One big coloured number in a dark card, Fitness style.
class _Metric extends StatelessWidget {
  const _Metric({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    required this.note,
    this.unit = '',
  });
  final IconData icon;
  final Color color;
  final String label, note, unit;
  final int value;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 14, 16),
    decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(24)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconTile(icon, color, size: 26),
            const SizedBox(width: 8),
            Text(label, style: headline.copyWith(fontSize: 15)),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Rolling('$value', style: number.copyWith(fontSize: 38, color: color)),
            Text(
              unit,
              style: headline.copyWith(color: color, fontFamily: rounded),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(note, style: caption, maxLines: 1, overflow: TextOverflow.ellipsis),
      ],
    ),
  );
}

/// Leaves per day this week, Monday first; today in green.
class _Week extends StatelessWidget {
  const _Week(this.s);
  final Json s;
  @override
  Widget build(BuildContext context) {
    final week = (s['week'] as List).cast<int>();
    final total = s['leavesThisWeek'] as int;
    final peak = week.fold<int>(1, (m, n) => n > m ? n : m);
    final today = DateTime.now().weekday - 1;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(24)),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('This week', style: headline.copyWith(fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(total == 0 ? 'Nothing grown yet' : 'Leaves grown each day', style: caption),
                  ],
                ),
              ),
              Rolling('+$total', style: number.copyWith(fontSize: 28, color: Palette.leaf)),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 112,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (week[i] > 0)
                          Text(
                            '${week[i]}',
                            style: caption.copyWith(color: i == today ? Palette.leaf : Palette.muted, fontSize: 12),
                          ),
                        const SizedBox(height: 4),
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: week[i] / peak),
                          duration: Duration(milliseconds: 600 + i * 60),
                          curve: Curves.easeOutCubic,
                          builder: (_, v, _) => Container(
                            width: 22,
                            height: 8 + 52 * v,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(11),
                              color: week[i] == 0
                                  ? (i > today ? Palette.bg : Palette.line)
                                  : i == today
                                  ? Palette.leaf
                                  : Palette.sprout,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'MTWTFSS'[i],
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: i == today ? FontWeight.w700 : FontWeight.w500,
                            color: i == today ? Palette.leaf : Palette.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SkillRow extends StatelessWidget {
  const _SkillRow(this.k, {required this.color, this.goal, required this.tab});
  final Json k;
  final Color color;
  final Json? goal; // set when this branch is a goal you log steps on
  final _TreeTabState tab;
  @override
  Widget build(BuildContext context) {
    final level = k['level'] as int, leaves = k['leaves'] as int;
    // Level L needs L(L+1)/2 tasks; the ring shows progress to the next one.
    final cur = level * (level + 1) ~/ 2, next = (level + 1) * (level + 2) ~/ 2;
    final row = Padding(
      padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
      child: Row(
        children: [
          Ring(
            value: level >= 10 ? 1 : (leaves - cur) / (next - cur),
            color: color,
            child: Rolling(
              '$level',
              style: TextStyle(color: color, fontFamily: rounded, fontWeight: FontWeight.w700, fontSize: 16),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(k['name'], style: headline),
                const SizedBox(height: 2),
                Text(level >= 10 ? 'Maxed out' : '${next - leaves} more to level ${level + 1}', style: caption),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Rolling(
                '$leaves',
                style: headline.copyWith(color: color, fontFamily: rounded, fontSize: 18),
              ),
              Text(leaves == 1 ? 'leaf' : 'leaves', style: caption),
            ],
          ),
          if (goal != null) ...[
            const SizedBox(width: 12),
            Semantics(
              container: true, // its own control, not merged into the row
              button: true,
              label: 'Log a step on ${k['name']}',
              child: _StepButton(color: color, onTap: () => tab.step(goal!)),
            ),
          ],
        ],
      ),
    );
    return goal == null ? row : GestureDetector(onLongPress: () => tab.removeGoal(goal!), child: row);
  }
}

class _LeafRow extends StatelessWidget {
  const _LeafRow(this.t, {required this.color, required this.taskUrl});
  final Json t;
  final Color color;
  final String taskUrl;
  @override
  Widget build(BuildContext context) {
    final ref = t['ref'] as String?;
    return Pressable(
      scale: 0.98,
      onTap: ref == null
          ? null
          : () => launchUrl(Uri.parse('$taskUrl${Uri.encodeComponent(ref)}'), mode: LaunchMode.externalApplication),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.14), shape: BoxShape.circle),
              child: Icon(Icons.eco_rounded, size: 18, color: color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t['title'],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: headline.copyWith(fontSize: 15),
                  ),
                  const SizedBox(height: 1),
                  Text([ref, t['skill']].whereType<String>().join(' · '), style: caption),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(ago(t['doneAt']), style: caption),
            if (ref != null) ...[
              const SizedBox(width: 6),
              const Icon(CupertinoIcons.chevron_right, size: 14, color: Palette.line),
            ],
          ],
        ),
      ),
    );
  }
}

class _Error extends StatelessWidget {
  const _Error(this.error, {required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 16),
    child: Column(
      children: [
        const Icon(CupertinoIcons.wifi_exclamationmark, size: 32, color: Palette.muted),
        const SizedBox(height: 10),
        Text('$error', textAlign: TextAlign.center, style: body),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}

// ─── Settings ──────────────────────────────────────────────────────────

void showSettings(BuildContext context) => showSheet(context, (_) => const _Settings());

Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
  final ok = await showAdaptiveDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog.adaptive(
      title: const Text('Delete your account?'),
      content: const Text('Your tree, goals and habits are deleted for good.'),
      actions: [
        dialogAction(ctx, 'Keep', () => Navigator.pop(ctx, false)),
        dialogAction(ctx, 'Delete', () => Navigator.pop(ctx, true), destructive: true),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  try {
    await api(ref.read(workspaceProvider), 'POST', 'me/delete');
    if (context.mounted) Navigator.pop(context);
    await Backstage.forget();
    ref.read(workspaceProvider.notifier).set(null);
  } on ApiError catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

class _Settings extends ConsumerWidget {
  const _Settings();

  Future<void> _save(WidgetRef ref, BuildContext context, Json patch) async {
    HapticFeedback.selectionClick();
    try {
      await api(ref.read(workspaceProvider), 'POST', 'settings', patch);
      ref.invalidate(meProvider);
      ref.invalidate(gardenProvider);
    } on ApiError catch (e) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider).value;
    if (me == null) return const SizedBox(height: 200);
    final settings = me['settings'] as Json;
    final workspaces = ((me['workspaces'] ?? []) as List).cast<Json>();
    final current = me['workspace']?['id'];
    final name = me['member']['name'] as String;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                alignment: Alignment.center,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Palette.leaf, Palette.forest],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Text(
                  name.characters.first.toUpperCase(),
                  style: const TextStyle(color: Palette.bg, fontWeight: FontWeight.w700, fontSize: 24),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: title),
                    Text(
                      '${me['workspace']?['name'] ?? ''} · ${Uri.parse(ref.watch(workspaceProvider)!.origin).host}',
                      style: caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Group(
            children: [
              _Toggle(
                icon: CupertinoIcons.tree,
                color: Palette.leaf,
                title: 'Plant my tree in the garden',
                subtitle: 'Teammates see your tree and this week’s growth. Never your habits.',
                value: settings['inGarden'] == true,
                onChanged: (v) => _save(ref, context, {'inGarden': v}),
              ),
              _Toggle(
                icon: CupertinoIcons.link,
                color: Palette.dusk,
                title: 'Public link',
                subtitle: me['publicUrl'] == null
                    ? 'Set a profile handle on the website first.'
                    : 'Anyone with the link sees your skills. Used by share cards.',
                value: settings['isPublic'] == true,
                onChanged: me['publicUrl'] == null ? null : (v) => _save(ref, context, {'isPublic': v}),
              ),
              const _ReminderToggle(),
            ],
          ),
          const SizedBox(height: 20),
          Group(children: [_ConnectAi(me['mcpUrl'] as String?)]),
          if (workspaces.length > 1) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 22, 16, 8),
              child: Text('WORKSPACE', style: caption),
            ),
            Group(
              indent: 16,
              children: [
                for (final w in workspaces)
                  Pressable(
                    scale: 0.98,
                    onTap: () async {
                      await Backstage.setCompanyId(w['id']);
                      ref.invalidate(meProvider);
                      ref.invalidate(gardenProvider);
                      if (context.mounted) Navigator.pop(context);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
                      child: Row(
                        children: [
                          Expanded(child: Text(w['name'], style: headline)),
                          if (w['id'] == current) const Icon(CupertinoIcons.checkmark_alt, color: Palette.leaf),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          Group(
            children: [
              if (isAnonymous)
                _ActionRow(
                  icon: CupertinoIcons.cloud_upload_fill,
                  color: Palette.leaf,
                  title: 'Save your tree',
                  subtitle: 'Add an email so a new phone can find it.',
                  trailing: CupertinoIcons.chevron_right,
                  onTap: () => _saveTree(context),
                )
              else
                Pressable(
                  scale: 0.98,
                  onTap: () {
                    Navigator.pop(context);
                    signOut(ref);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Sign out',
                      textAlign: TextAlign.center,
                      style: headline.copyWith(color: Palette.red),
                    ),
                  ),
                ),
            ],
          ),
          // Only grove-hosted accounts are personal; a team account is removed by its admin.
          if (kGroveHost.isNotEmpty && ref.watch(workspaceProvider)?.origin == normalizeOrigin(kGroveHost)) ...[
            const SizedBox(height: 12),
            Center(
              child: TextButton(
                onPressed: () => _deleteAccount(context, ref),
                child: Text('Delete account', style: caption.copyWith(color: Palette.red)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.value,
    this.onChanged,
  });
  final IconData icon;
  final Color color;
  final String title, subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
    child: Row(
      children: [
        IconTile(icon, color),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: headline),
              const SizedBox(height: 2),
              Text(subtitle, style: caption.copyWith(height: 1.3)),
            ],
          ),
        ),
        const SizedBox(width: 10),
        nativeGlass
            ? CNSwitch(
                value: value,
                enabled: onChanged != null,
                onChanged: onChanged ?? (_) {},
                color: Palette.leaf,
                semanticLabel: title,
              )
            : Switch.adaptive(value: value, onChanged: onChanged, activeTrackColor: Palette.leaf),
      ],
    ),
  );
}

/// Copies the workspace's MCP URL: pasted into Claude, ChatGPT or Gemini as
/// a custom connector, the assistant can read the tree and tick habits.
class _ConnectAi extends StatelessWidget {
  const _ConnectAi(this.url);
  final String? url;
  @override
  Widget build(BuildContext context) => _ActionRow(
    icon: CupertinoIcons.sparkles,
    color: Palette.plum,
    title: 'Connect your AI',
    subtitle: url == null
        ? 'Ask an admin to install the MCP plugin on the website.'
        : 'Tell your assistant “I went to the gym” and your tree grows. Tap to copy the connector URL.',
    trailing: url == null ? null : CupertinoIcons.doc_on_clipboard,
    onTap: url == null
        ? null
        : () {
            Clipboard.setData(ClipboardData(text: url!));
            HapticFeedback.selectionClick();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Copied. Add it as a custom connector in Claude, ChatGPT or Gemini.')),
            );
          },
  );
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    this.trailing,
    this.onTap,
  });
  final IconData icon;
  final Color color;
  final String title, subtitle;
  final IconData? trailing;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Pressable(
    scale: 0.98,
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
      child: Row(
        children: [
          IconTile(icon, color),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: headline),
                const SizedBox(height: 2),
                Text(subtitle, style: caption.copyWith(height: 1.3)),
              ],
            ),
          ),
          if (trailing != null) Icon(trailing, size: 20, color: Palette.muted),
        ],
      ),
    ),
  );
}

/// Anonymous accounts live on one phone until they add an email.
Future<void> _saveTree(BuildContext context) async {
  final email = TextEditingController(), password = TextEditingController();
  final ok = await showSheet<bool>(
    context,
    (c) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      child: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Save your tree', style: title),
            const SizedBox(height: 6),
            const Text('Add an email and password so you can sign in on a new phone.', style: caption),
            const SizedBox(height: 16),
            TextField(
              controller: email,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              decoration: const InputDecoration(hintText: 'Email', fillColor: Palette.card),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: password,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: const InputDecoration(hintText: 'Password (8+ characters)', fillColor: Palette.card),
            ),
            const SizedBox(height: 16),
            BigButton(label: 'Save', onTap: () => Navigator.pop(c, true)),
          ],
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final auth = Supabase.instance.client.auth;
  try {
    // Email first: with confirmations on, Supabase only lets a confirmed
    // user set a password, so that half may need the emailed link first.
    await auth.updateUser(UserAttributes(email: email.text.trim()));
    if (password.text.length >= 8) await auth.updateUser(UserAttributes(password: password.text));
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          isAnonymous ? 'Check your inbox to confirm, then your tree is saved.' : 'Saved. Your tree is safe.',
        ),
      ),
    );
  } on AuthException catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(e.message)));
  }
}

class _ReminderToggle extends StatefulWidget {
  const _ReminderToggle();
  @override
  State<_ReminderToggle> createState() => _ReminderToggleState();
}

class _ReminderToggleState extends State<_ReminderToggle> {
  bool? _on;
  @override
  void initState() {
    super.initState();
    Reminders.enabled().then((v) => setState(() => _on = v));
  }

  @override
  Widget build(BuildContext context) => _Toggle(
    icon: CupertinoIcons.bell_fill,
    color: Palette.red,
    title: 'Tree reminders',
    subtitle: 'A nudge only when your tree starts to dry out. Never while you’re active.',
    value: _on ?? false,
    onChanged: _on == null
        ? null
        : (v) async {
            final granted = await Reminders.setEnabled(v);
            setState(() => _on = granted);
          },
  );
}

/// The + on a goal: pops and flips to "+1" the moment you tap, before the
/// server answers. (Inside the card, so nothing can float outside it.)
class _StepButton extends StatefulWidget {
  const _StepButton({required this.color, required this.onTap});
  final Color color;
  final VoidCallback onTap;
  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Pressable(
    scale: 0.85,
    onTap: () {
      _c.forward(from: 0);
      widget.onTap();
    },
    child: AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = _c.value;
        final pop = math.sin(math.pi * (t * 2.5).clamp(0, 1)); // up and back in the first ~360ms
        return Transform.scale(
          scale: 1 + 0.2 * pop,
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (c, a) => ScaleTransition(
                scale: a,
                child: FadeTransition(opacity: a, child: c),
              ),
              child: _c.isAnimating
                  ? const Text(
                      '+1',
                      key: ValueKey(1),
                      style: TextStyle(color: Palette.bg, fontWeight: FontWeight.w800, fontSize: 15),
                    )
                  : const Icon(CupertinoIcons.plus, key: ValueKey(0), color: Palette.bg, size: 21, weight: 700),
            ),
          ),
        );
      },
    ),
  );
}

/// Fitness's signature: one ring per branch, nested, each filling toward its
/// next level, with the numbers beside them in the ring's colour.
class _Rings extends StatelessWidget {
  const _Rings(this.branches, {required this.colors});
  final List<Json> branches; // up to 3, outermost first
  final List<Color> colors;

  static double progress(Json k) {
    final level = k['level'] as int, leaves = k['leaves'] as int;
    if (level >= 10) return 1;
    final cur = level * (level + 1) ~/ 2, next = (level + 1) * (level + 2) ~/ 2;
    return (leaves - cur) / (next - cur);
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
    decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(24)),
    child: Row(
      children: [
        SizedBox(
          width: 132,
          height: 132,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (final (i, k) in branches.indexed)
                Ring(value: progress(k), color: colors[i], size: 132 - i * 40.0, stroke: 17),
            ],
          ),
        ),
        const SizedBox(width: 22),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, k) in branches.indexed) ...[
                if (i > 0) const SizedBox(height: 10),
                Text(k['name'], style: headline.copyWith(fontSize: 15), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: 'Lv ${k['level']}  '),
                      TextSpan(
                        text: '${(progress(k) * 100).round()}%',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                  style: TextStyle(color: colors[i], fontFamily: rounded, fontSize: 22, fontWeight: FontWeight.w700),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
