import 'dart:convert';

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

  @override
  Widget build(BuildContext context) {
    // A revoked or expired session lands back on sign-in.
    ref.listen(meProvider, (_, next) {
      final e = next.error;
      if (e is ApiError && e.status == 401) Supabase.instance.client.auth.signOut();
    });
    final me = ref.watch(meProvider);
    final err = me.error;
    if (err is ApiError && err.code == 'tree_disabled') return const _Blocked();
    return Scaffold(
      body: IndexedStack(index: _tab, children: const [TreeTab(), HabitsTab(), GardenTab()]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) {
          HapticFeedback.selectionClick();
          setState(() => _tab = i);
          if (i == 2) ref.invalidate(gardenProvider);
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.park_outlined), selectedIcon: Icon(Icons.park), label: 'Tree'),
          NavigationDestination(icon: Icon(Icons.local_florist_outlined), selectedIcon: Icon(Icons.local_florist), label: 'Habits'),
          NavigationDestination(icon: Icon(Icons.forest_outlined), selectedIcon: Icon(Icons.forest), label: 'Garden'),
        ],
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
                const Text('🌱', style: TextStyle(fontSize: 56), textAlign: TextAlign.center),
                const SizedBox(height: 16),
                const Text('Skill Tree is off for this workspace',
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                const Text('An admin can turn it on in Backstage → Marketplace → Skill Tree. Your tree grows from work you already did, so nothing is lost.',
                    textAlign: TextAlign.center, style: TextStyle(color: Palette.muted, height: 1.4)),
                const SizedBox(height: 24),
                FilledButton(onPressed: () => ref.invalidate(meProvider), child: const Text('Check again')),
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

String seasonLine(Json s) {
  final away = s['daysAway'] as int;
  if (away >= 13) return '❄️ Winter. Ship one task to bring spring back.';
  if (away >= 7) return '🍂 Your leaves are falling.';
  if (away >= 4) return '🍂 Autumn. Your leaves are turning.';
  if (away >= 2) return '💧 Thirsty. The grass is drying.';
  if ((s['streak'] as int) >= 7) return '🔥 ${s['streak']}-day streak. Lush.';
  return '🌱 Healthy and growing.';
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
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: levelUp ? 8 : 4),
            content: Text(levelUp
                ? '🌳 Level ${state['total']}! +$grew ${grew == 1 ? 'leaf' : 'leaves'} since you were last here'
                : '🍃 +$grew ${grew == 1 ? 'leaf' : 'leaves'} since you were last here'),
            // Milestones are the moment people want to show off.
            action: levelUp ? SnackBarAction(label: 'Share', onPressed: () => openShare(context, me, tree)) : null,
          ));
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
    return Stack(
      children: [
        // Stop the scene where the sheet starts so the sheet never hides the trunk.
        Positioned.fill(bottom: MediaQuery.sizeOf(context).height * 0.27, child: TreeView(controller: tree)),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                if (data != null) _Pill(name: data['member']['name'], state: data['state']),
                const Spacer(),
                _RoundButton(
                  icon: Icons.ios_share,
                  label: 'Share my tree',
                  onTap: data == null ? null : () => openShare(context, data, tree),
                ),
                const SizedBox(width: 8),
                _RoundButton(icon: Icons.tune, label: 'Settings', onTap: data == null ? null : () => showSettings(context)),
              ],
            ),
          ),
        ),
        DraggableScrollableSheet(
          initialChildSize: 0.3,
          minChildSize: 0.14,
          maxChildSize: 0.86,
          snap: true,
          builder: (context, scroll) => Container(
            decoration: const BoxDecoration(
              color: Palette.card,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              boxShadow: [BoxShadow(color: Color(0x1A000000), blurRadius: 24, offset: Offset(0, -6))],
            ),
            child: RefreshIndicator(
              onRefresh: () => ref.refresh(meProvider.future),
              child: ListView(
                controller: scroll,
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 32),
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 14),
                      decoration: BoxDecoration(color: Palette.line, borderRadius: BorderRadius.circular(4)),
                    ),
                  ),
                  if (me.isLoading && data == null) const _Loading(),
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
      Row(children: [
        _Stat(label: 'Level', value: '${s['total']}'),
        _Stat(label: 'Streak', value: '${s['streak']}d'),
        _Stat(label: 'This week', value: '+${s['leavesThisWeek']}'),
      ]),
      const SizedBox(height: 12),
      Text(seasonLine(s), style: const TextStyle(color: Palette.muted, fontSize: 14)),
      const SizedBox(height: 22),
      const _Heading('Branches'),
      if (skills.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'No branches yet. Ask your lead to label tasks with skills like “Design” or “Frontend”. Every labelled task marked Done grows that branch.',
            style: TextStyle(color: Palette.muted, height: 1.4),
          ),
        ),
      for (final k in skills) _SkillRow(k),
      if (recent.isNotEmpty) ...[
        const SizedBox(height: 20),
        const _Heading('Recent leaves'),
        for (final t in recent.take(8))
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: const Text('🍃', style: TextStyle(fontSize: 18)),
            title: Text(t['title'], maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text([t['ref'], t['skill']].whereType<String>().join(' · ')),
            trailing: const Icon(Icons.open_in_new, size: 16, color: Palette.muted),
            onTap: t['ref'] == null
                ? null
                : () => launchUrl(Uri.parse('${me['taskUrl']}${Uri.encodeComponent(t['ref'])}'),
                    mode: LaunchMode.externalApplication),
          ),
      ],
    ];
  }
}

class _SkillRow extends StatelessWidget {
  const _SkillRow(this.k);
  final Json k;
  @override
  Widget build(BuildContext context) {
    final level = k['level'] as int, leaves = k['leaves'] as int;
    // Level L needs L(L+1)/2 tasks; show progress to the next one.
    final cur = level * (level + 1) ~/ 2, next = (level + 1) * (level + 2) ~/ 2;
    final p = level >= 10 ? 1.0 : (leaves - cur) / (next - cur);
    final color = hexColor(k['color']);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(child: Text(k['name'], style: const TextStyle(fontWeight: FontWeight.w600))),
          if (level >= 5) const Text('🍎 ', style: TextStyle(fontSize: 13)),
          Text('Lv $level', style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(value: p.clamp(0, 1), minHeight: 6, color: color, backgroundColor: Palette.paper),
        ),
        const SizedBox(height: 4),
        Text(
          level >= 10 ? '$leaves leaves · maxed' : '$leaves leaves · ${next - leaves} to Lv ${level + 1}',
          style: const TextStyle(color: Palette.muted, fontSize: 12),
        ),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.name, required this.state});
  final String name;
  final Json state;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: Palette.card.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Color(0x12000000), blurRadius: 8)],
        ),
        child: Text.rich(TextSpan(children: [
          TextSpan(text: name.split(' ').first, style: const TextStyle(fontWeight: FontWeight.w700)),
          TextSpan(text: '  Lv ${state['total']}', style: const TextStyle(color: Palette.muted)),
        ])),
      );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.label, this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: Palette.card.withValues(alpha: 0.85),
        shape: const CircleBorder(),
        elevation: 0,
        child: IconButton(icon: Icon(icon, size: 20), tooltip: label, onPressed: onTap),
      );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: Palette.paper, borderRadius: BorderRadius.circular(16)),
          child: Column(children: [
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            Text(label, style: const TextStyle(color: Palette.muted, fontSize: 12)),
          ]),
        ),
      );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text.toUpperCase(),
            style: const TextStyle(fontSize: 11, letterSpacing: 1.1, color: Palette.muted, fontWeight: FontWeight.w700)),
      );
}

class _Loading extends StatelessWidget {
  const _Loading();
  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
}

class _Error extends StatelessWidget {
  const _Error(this.error, {required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Column(children: [
          Text('$error', textAlign: TextAlign.center, style: const TextStyle(color: Palette.muted)),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ]),
      );
}

// ─── Settings ──────────────────────────────────────────────────────────

void showSettings(BuildContext context) => showModalBottomSheet(
      context: context,
      backgroundColor: Palette.card,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _Settings(),
    );

class _Settings extends ConsumerWidget {
  const _Settings();

  Future<void> _save(WidgetRef ref, BuildContext context, Json patch) async {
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
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(me['member']['name'], style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(ref.watch(workspaceProvider)!.origin, style: const TextStyle(color: Palette.muted)),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Plant my tree in the team garden'),
            subtitle: const Text('Teammates see your tree and this week’s growth. Never your habits.'),
            value: settings['inGarden'] == true,
            onChanged: (v) => _save(ref, context, {'inGarden': v}),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Public link'),
            subtitle: Text(me['publicUrl'] == null
                ? 'Set a profile handle on the website first.'
                : 'Anyone with the link sees your skills. Used by share cards.'),
            value: settings['isPublic'] == true,
            onChanged: me['publicUrl'] == null ? null : (v) => _save(ref, context, {'isPublic': v}),
          ),
          const _ReminderSwitch(),
          if (workspaces.length > 1) ...[
            const SizedBox(height: 8),
            const Text('Workspace', style: TextStyle(fontWeight: FontWeight.w700)),
            for (final w in workspaces)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(w['name']),
                trailing: w['id'] == current ? const Icon(Icons.check, color: Palette.leaf) : null,
                onTap: () async {
                  await Backstage.setCompanyId(w['id']);
                  ref.invalidate(meProvider);
                  ref.invalidate(gardenProvider);
                  if (context.mounted) Navigator.pop(context);
                },
              ),
          ],
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () {
              Navigator.pop(context);
              signOut(ref);
            },
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: const Text('Sign out'),
          ),
        ]),
      ),
    );
  }
}

class _ReminderSwitch extends StatefulWidget {
  const _ReminderSwitch();
  @override
  State<_ReminderSwitch> createState() => _ReminderSwitchState();
}

class _ReminderSwitchState extends State<_ReminderSwitch> {
  bool? _on;
  @override
  void initState() {
    super.initState();
    Reminders.enabled().then((v) => setState(() => _on = v));
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Tree reminders'),
        subtitle: const Text('A nudge only when your tree starts to dry out. Never while you’re active.'),
        value: _on ?? false,
        onChanged: _on == null
            ? null
            : (v) async {
                final granted = await Reminders.setEnabled(v);
                setState(() => _on = granted);
              },
      );
}
