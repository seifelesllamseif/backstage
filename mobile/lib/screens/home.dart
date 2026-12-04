import 'dart:convert';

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

/// Room the floating tab bar takes at the bottom of every tab.
const tabBarSpace = 104.0;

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
      extendBody: true,
      body: IndexedStack(index: _tab, children: const [TreeTab(), HabitsTab(), GardenTab()]),
      bottomNavigationBar: _TabBar(
        index: _tab,
        onTap: (i) {
          setState(() => _tab = i);
          if (i == 2) ref.invalidate(gardenProvider);
        },
      ),
    );
  }
}

/// Floating frosted pill instead of a full-width Material bar.
class _TabBar extends StatelessWidget {
  const _TabBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;
  static const _items = [
    (Icons.park_rounded, 'Tree'),
    (Icons.local_florist_rounded, 'Habits'),
    (Icons.forest_rounded, 'Garden'),
  ];

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottom > 0 ? bottom : 12),
      child: Container(
        height: 66,
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: Palette.card,
          borderRadius: BorderRadius.circular(26),
          boxShadow: const [BoxShadow(color: Color(0x241E3A2B), blurRadius: 24, offset: Offset(0, 8))],
        ),
        child: Row(
          children: [
            for (final (i, (icon, text)) in _items.indexed)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: i == index,
                  label: text,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onTap(i);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      decoration: BoxDecoration(
                        color: i == index ? Palette.leafSoft : Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon, size: 24, color: i == index ? Palette.leafDark : Palette.muted),
                          AnimatedSize(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                            child: i == index
                                ? Padding(
                                    padding: const EdgeInsets.only(left: 7),
                                    child: Text(
                                      text,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                        fontSize: 15,
                                        color: Palette.leafDark,
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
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
            const Text('🌱', style: TextStyle(fontSize: 64), textAlign: TextAlign.center),
            const SizedBox(height: 18),
            const Text('Grove is off for this workspace', textAlign: TextAlign.center, style: h2),
            const SizedBox(height: 10),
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

(String, String) season(Json s) {
  final away = s['daysAway'] as int;
  if (away >= 13) return ('❄️', 'Winter · ship one task to bring spring back');
  if (away >= 7) return ('🍂', 'Your leaves are falling');
  if (away >= 4) return ('🍂', 'Autumn · your leaves are turning');
  if (away >= 2) return ('💧', 'Thirsty · the grass is drying');
  if ((s['streak'] as int) >= 7) return ('🔥', '${s['streak']}-day streak · lush');
  return ('🌱', 'Healthy and growing');
}

String greeting() {
  final h = DateTime.now().hour;
  return h < 5
      ? 'Up late,'
      : h < 12
      ? 'Good morning,'
      : h < 18
      ? 'Good afternoon,'
      : 'Good evening,';
}

int leafCount(Json s) =>
    (s['skills'] as List).fold<int>(0, (n, k) => n + ((k['leaves'] ?? 0) as int)) + (s['general'] as int);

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
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, tabBarSpace),
              duration: Duration(seconds: levelUp ? 8 : 4),
              content: Text(
                levelUp
                    ? '🌳  Level ${state['total']}! +$grew ${grew == 1 ? 'leaf' : 'leaves'} since you were last here'
                    : '🍃  +$grew ${grew == 1 ? 'leaf' : 'leaves'} since you were last here',
              ),
              // Milestones are the moment people want to show off.
              action: levelUp
                  ? SnackBarAction(
                      label: 'Share',
                      textColor: Palette.sun,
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
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 10, 16, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: data == null
                      ? const SizedBox.shrink()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              greeting(),
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Palette.muted),
                            ),
                            Text((data['member']['name'] as String).split(' ').first, style: h1),
                            const SizedBox(height: 10),
                            _SeasonChip(data['state']),
                          ],
                        ),
                ),
                GlassButton(
                  icon: Icons.ios_share_rounded,
                  label: 'Share my tree',
                  onTap: data == null ? null : () => openShare(context, data, tree),
                ),
                const SizedBox(width: 10),
                GlassButton(
                  icon: Icons.tune_rounded,
                  label: 'Settings',
                  onTap: data == null ? null : () => showSettings(context),
                ),
              ],
            ),
          ),
        ),
        DraggableScrollableSheet(
          initialChildSize: 0.36,
          minChildSize: 0.24,
          maxChildSize: 0.9,
          snap: true,
          builder: (context, scroll) => Container(
            decoration: const BoxDecoration(
              color: Palette.card,
              borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
              boxShadow: [BoxShadow(color: Color(0x161E3A2B), blurRadius: 30, offset: Offset(0, -8))],
            ),
            child: RefreshIndicator(
              color: Palette.leaf,
              onRefresh: () => ref.refresh(meProvider.future),
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, tabBarSpace + 16),
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 5,
                      margin: const EdgeInsets.only(bottom: 18),
                      decoration: BoxDecoration(color: Palette.line, borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  if (me.isLoading && data == null)
                    const Padding(padding: EdgeInsets.all(30), child: CupertinoActivityIndicator()),
                  if (me.hasError && data == null) _Error(me.error!, onRetry: () => ref.invalidate(meProvider)),
                  if (data != null) ..._details(data),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _details(Json me) {
    final s = me['state'] as Json;
    final skills = (s['skills'] as List).cast<Json>();
    final recent = ((s['recent'] ?? []) as List).cast<Json>();
    return [
      Row(
        children: [
          _Stat(emoji: '🌳', value: s['total'], label: 'Level', bg: Palette.leafSoft),
          const SizedBox(width: 10),
          _Stat(emoji: '🔥', value: s['streak'], suffix: 'd', label: 'Streak', bg: Palette.sunSoft),
          const SizedBox(width: 10),
          _Stat(emoji: '🍃', value: s['leavesThisWeek'], prefix: '+', label: 'This week', bg: Palette.skySoft),
        ],
      ),
      const SizedBox(height: 28),
      const Text('BRANCHES', style: label),
      const SizedBox(height: 10),
      if (skills.isEmpty)
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: Palette.paper, borderRadius: BorderRadius.circular(20)),
          child: const Text(
            'No branches yet. Ask your lead to label tasks with skills like “Design” or “Frontend”. Every labelled task marked Done grows that branch.',
            style: body,
          ),
        ),
      for (final k in skills) _SkillCard(k),
      if (recent.isNotEmpty) ...[
        const SizedBox(height: 22),
        const Text('RECENT LEAVES', style: label),
        const SizedBox(height: 6),
        for (final t in recent.take(8))
          Pressable(
            onTap: t['ref'] == null
                ? null
                : () => launchUrl(
                    Uri.parse('${me['taskUrl']}${Uri.encodeComponent(t['ref'])}'),
                    mode: LaunchMode.externalApplication,
                  ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: Palette.leafSoft, borderRadius: BorderRadius.circular(13)),
                    child: const Text('🍃', style: TextStyle(fontSize: 18)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t['title'],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                        Text(
                          [t['ref'], t['skill']].whereType<String>().join(' · '),
                          style: const TextStyle(color: Palette.muted, fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right_rounded, color: Palette.muted),
                ],
              ),
            ),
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
    final (emoji, text) = season(state);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 14, 6),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(20)),
      child: Text('$emoji  $text', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
    );
  }
}

/// Big number that counts up the first time it shows.
class _Stat extends StatelessWidget {
  const _Stat({
    required this.emoji,
    required this.value,
    required this.label,
    required this.bg,
    this.prefix = '',
    this.suffix = '',
  });
  final String emoji, label, prefix, suffix;
  final int value;
  final Color bg;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(22)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(emoji, style: const TextStyle(fontSize: 20)),
          const SizedBox(height: 6),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: value.toDouble()),
            duration: const Duration(milliseconds: 900),
            curve: Curves.easeOutCubic,
            builder: (_, v, _) => Text(
              '$prefix${v.round()}$suffix',
              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w900, height: 1, letterSpacing: -0.5),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Palette.muted),
          ),
        ],
      ),
    ),
  );
}

class _SkillCard extends StatelessWidget {
  const _SkillCard(this.k);
  final Json k;
  @override
  Widget build(BuildContext context) {
    final level = k['level'] as int, leaves = k['leaves'] as int;
    // Level L needs L(L+1)/2 tasks; show progress to the next one.
    final cur = level * (level + 1) ~/ 2, next = (level + 1) * (level + 2) ~/ 2;
    final p = level >= 10 ? 1.0 : (leaves - cur) / (next - cur);
    final color = hexColor(k['color']);
    final name = k['name'] as String;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Palette.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Palette.line, width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(15)),
            child: Text(
              name.isEmpty ? '?' : name.characters.first.toUpperCase(),
              style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 22),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(name, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    ),
                    if (level >= 5) const Text('🍎 ', style: TextStyle(fontSize: 14)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10)),
                      child: Text(
                        'Lv $level',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 9),
                Stack(
                  children: [
                    Container(
                      height: 10,
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: p.clamp(0.04, 1)),
                      duration: const Duration(milliseconds: 900),
                      curve: Curves.easeOutCubic,
                      builder: (_, v, _) => FractionallySizedBox(
                        widthFactor: v,
                        child: Container(
                          height: 10,
                          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  level >= 10
                      ? '$leaves leaves · maxed out'
                      : '$leaves leaves · ${next - leaves} more to Lv ${level + 1}',
                  style: const TextStyle(color: Palette.muted, fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ],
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
        const Text('🥀', style: TextStyle(fontSize: 36)),
        const SizedBox(height: 8),
        Text('$error', textAlign: TextAlign.center, style: body),
        TextButton(onPressed: onRetry, child: const Text('Try again')),
      ],
    ),
  );
}

// ─── Settings ──────────────────────────────────────────────────────────

void showSettings(BuildContext context) => showModalBottomSheet(
  context: context,
  backgroundColor: Palette.paper,
  isScrollControlled: true,
  builder: (_) => const _Settings(),
);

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
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: Palette.leaf,
                  child: Text(
                    name.characters.first.toUpperCase(),
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 22),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: h2),
                      Text(
                        Uri.parse(ref.watch(workspaceProvider)!.origin).host,
                        style: const TextStyle(color: Palette.muted, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _Group(
              children: [
                _Toggle(
                  icon: '🌳',
                  title: 'Plant my tree in the garden',
                  subtitle: 'Teammates see your tree and this week’s growth. Never your habits.',
                  value: settings['inGarden'] == true,
                  onChanged: (v) => _save(ref, context, {'inGarden': v}),
                ),
                _Toggle(
                  icon: '🔗',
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
            if (workspaces.length > 1) ...[
              const SizedBox(height: 18),
              const Padding(
                padding: EdgeInsets.only(left: 6, bottom: 8),
                child: Text('WORKSPACE', style: label),
              ),
              _Group(
                children: [
                  for (final w in workspaces)
                    Pressable(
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
                            Expanded(
                              child: Text(w['name'], style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                            ),
                            if (w['id'] == current) const Icon(Icons.check_circle_rounded, color: Palette.leaf),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            _Group(
              children: [
                Pressable(
                  onTap: () {
                    Navigator.pop(context);
                    signOut(ref);
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Sign out',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFFD9534F), fontWeight: FontWeight.w900, fontSize: 16),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS-style grouped section: one white card, hairlines between rows.
class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(color: Palette.card, borderRadius: BorderRadius.circular(20)),
    child: Column(
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) const Divider(height: 1, thickness: 1, indent: 16, endIndent: 16, color: Palette.line),
          c,
        ],
      ],
    ),
  );
}

class _Toggle extends StatelessWidget {
  const _Toggle({required this.icon, required this.title, required this.subtitle, required this.value, this.onChanged});
  final String icon, title, subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 13, 12, 13),
    child: Row(
      children: [
        Text(icon, style: const TextStyle(fontSize: 22)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(color: Palette.muted, fontWeight: FontWeight.w600, fontSize: 13, height: 1.3),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Switch.adaptive(value: value, onChanged: onChanged, activeTrackColor: Palette.leaf),
      ],
    ),
  );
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
    icon: '🔔',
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
