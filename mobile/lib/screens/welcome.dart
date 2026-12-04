import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../backstage.dart';
import '../theme.dart';
import '../widgets/tree_view.dart';

// A made-up tree that plants itself behind the sign-in forms, so the first
// thing anyone sees is the thing they're signing up to grow.
const _demo = {
  'total': 12,
  'general': 2,
  'leavesThisWeek': 3,
  'streak': 14,
  'daysAway': 0,
  'skills': [
    {'name': 'Design', 'color': '#f2a93b', 'level': 5},
    {'name': 'Frontend', 'color': '#e8577a', 'level': 4},
    {'name': 'Writing', 'color': '#3fb6a8', 'level': 2},
  ],
  'flowers': [
    {'id': 'a', 'name': 'Gym', 'color': '#ff7a9c', 'count': 3},
    {'id': 'b', 'name': 'Read', 'color': '#ffd84d', 'count': 4},
  ],
};

class _Hero extends StatefulWidget {
  const _Hero({required this.title, required this.subtitle, required this.child});
  final String title;
  final String subtitle;
  final Widget child;
  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  final tree = TreeController();
  @override
  void initState() {
    super.initState();
    tree.setTree(Map<String, dynamic>.from(_demo), plant: true, seed: 'welcome');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: true,
      // The card takes what it needs, up to two thirds (scrolling past that,
      // e.g. with the keyboard up); the tree gets the rest.
      body: LayoutBuilder(
        builder: (context, box) => Column(
          children: [
            Expanded(
              child: OverSky(
                tree: tree,
                builder: (_, _) => TreeView(controller: tree),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: box.maxHeight * 0.66),
              child: Container(
                decoration: const BoxDecoration(
                  color: Palette.card,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(38)),
                  boxShadow: [BoxShadow(color: Color(0x1A15241B), blurRadius: 32, offset: Offset(0, -6))],
                ),
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(24, 28, 24, 16 + MediaQuery.of(context).padding.bottom),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(widget.title, style: largeTitle.copyWith(fontSize: 30)),
                      const SizedBox(height: 8),
                      Text(widget.subtitle, style: body),
                      const SizedBox(height: 20),
                      widget.child,
                    ],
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

class ConnectScreen extends ConsumerStatefulWidget {
  const ConnectScreen({super.key});
  @override
  ConsumerState<ConnectScreen> createState() => _ConnectScreenState();
}

class _ConnectScreenState extends ConsumerState<ConnectScreen> {
  final _url = TextEditingController();
  String? _error;
  bool _busy = false;
  // Hosted builds open on "Start growing"; the team-URL form is one tap away.
  bool _team = kGroveHost.isEmpty;
  bool _naming = false;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ws = await Backstage.connect(_url.text);
      ref.read(workspaceProvider.notifier).set(ws);
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_team) {
      if (_naming) return _Plant(onBack: () => setState(() => _naming = false));
      return _Hero(
        title: 'Grow your 2027',
        subtitle:
            'Every goal grows a branch, every step a leaf. Skip a week and it turns to autumn and waits for you. It never dies.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            BigButton(label: 'Start growing', onTap: () => setState(() => _naming = true)),
            TextButton(onPressed: () => setState(() => _team = true), child: const Text('I have a team workspace')),
          ],
        ),
      );
    }
    return _Hero(
      title: 'Grow what you ship',
      subtitle: 'Every task your team marks Done grows a branch. Connect to your team’s Backstage to plant yours.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => _go(),
            style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 17),
            decoration: InputDecoration(
              hintText: 'yourteam.vercel.app',
              prefixIcon: const Icon(CupertinoIcons.globe),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          BigButton(label: 'Continue', busy: _busy, onTap: _go),
          if (kGroveHost.isNotEmpty)
            TextButton(onPressed: () => setState(() => _team = false), child: const Text('Grow on my own instead')),
        ],
      ),
    );
  }
}

const _suggested = ['Gym', 'Reading', 'Spanish', 'Coding', 'Guitar', 'Running', 'Drawing', 'Meditation', 'Writing'];

/// Name plus up to three goals, then the seed drops. Under a minute.
class _Plant extends ConsumerStatefulWidget {
  const _Plant({required this.onBack});
  final VoidCallback onBack;
  @override
  ConsumerState<_Plant> createState() => _PlantState();
}

class _PlantState extends ConsumerState<_Plant> {
  final _name = TextEditingController();
  final _own = TextEditingController();
  final _picked = <String>[];
  final _extra = <String>[];
  String? _error;
  bool _busy = false;

  void _toggle(String g) => setState(() {
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus(); // reveal the Plant button
    if (_picked.contains(g)) {
      _picked.remove(g);
    } else if (_picked.length < 3) {
      _picked.add(g);
    }
  });

  void _addOwn() {
    final g = _own.text.trim();
    if (g.isEmpty || g.length > 40) return;
    _own.clear();
    if (!_extra.contains(g) && !_suggested.contains(g)) setState(() => _extra.add(g));
    if (!_picked.contains(g)) _toggle(g);
  }

  Future<void> _go() async {
    if (_name.text.trim().isEmpty) return setState(() => _error = 'What should your tree call you?');
    if (_picked.isEmpty) return setState(() => _error = 'Pick at least one thing to grow.');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final ws = await startGrowing(_name.text.trim(), _picked);
      ref.read(workspaceProvider.notifier).set(ws);
    } on ApiError catch (e) {
      setState(() => _error = e.message);
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _Hero(
      title: 'What are you growing?',
      subtitle: 'Pick up to three. Each one becomes a branch.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 17),
            decoration: const InputDecoration(
              hintText: 'Your first name',
              prefixIcon: Icon(CupertinoIcons.person_fill),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final g in [..._suggested, ..._extra])
                ChoiceChip(
                  label: Text(g),
                  selected: _picked.contains(g),
                  onSelected: (_) => _toggle(g),
                  showCheckmark: false,
                  selectedColor: Palette.leaf,
                  labelStyle: TextStyle(
                    color: _picked.contains(g) ? Colors.white : Palette.ink,
                    fontWeight: FontWeight.w600,
                  ),
                  side: BorderSide.none,
                  backgroundColor: Palette.bg,
                  shape: const StadiumBorder(),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _own,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _addOwn(),
            style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 16),
            decoration: InputDecoration(
              hintText: 'Something else',
              prefixIcon: const Icon(CupertinoIcons.plus),
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          const SizedBox(height: 16),
          BigButton(label: 'Plant my tree', busy: _busy, onTap: _go),
          TextButton(onPressed: widget.onBack, child: const Text('Back')),
        ],
      ),
    );
  }
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _busy = false;

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await Supabase.instance.client.auth.signInWithPassword(email: _email.text.trim(), password: _password.text);
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = "Couldn't sign in. Check your connection.");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ws = ref.watch(workspaceProvider)!;
    return _Hero(
      title: 'Sign in',
      subtitle: 'Use your ${ws.name} account at ${Uri.parse(ws.origin).host}.',
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              autocorrect: false,
              textInputAction: TextInputAction.next,
              style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 17),
              decoration: const InputDecoration(hintText: 'Email', prefixIcon: Icon(CupertinoIcons.at)),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _password,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _go(),
              style: const TextStyle(fontWeight: FontWeight.w500, fontSize: 17),
              decoration: InputDecoration(
                hintText: 'Password',
                prefixIcon: const Icon(CupertinoIcons.lock_fill),
                errorText: _error,
                errorMaxLines: 3,
              ),
            ),
            const SizedBox(height: 16),
            BigButton(label: 'Sign in', busy: _busy, onTap: _go),
            TextButton(
              onPressed: () async {
                await Backstage.forget();
                ref.read(workspaceProvider.notifier).set(null);
              },
              child: const Text('Use a different workspace'),
            ),
          ],
        ),
      ),
    );
  }
}
