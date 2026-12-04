import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef Json = Map<String, dynamic>;

/// A self-hosted Backstage the app is connected to. Every team runs its own
/// copy, so the app learns where Supabase lives from the website itself
/// (/api/p/tree/config) instead of shipping with one baked in.
class Workspace {
  const Workspace({required this.origin, required this.name, required this.supabaseUrl, required this.anonKey});
  final String origin;
  final String name;
  final String supabaseUrl;
  final String anonKey;

  Json toJson() => {'origin': origin, 'name': name, 'supabaseUrl': supabaseUrl, 'anonKey': anonKey};
  static Workspace fromJson(Json j) =>
      Workspace(origin: j['origin'], name: j['name'], supabaseUrl: j['supabaseUrl'], anonKey: j['anonKey']);
}

class ApiError implements Exception {
  ApiError(this.status, this.code, this.message);
  final int status;
  final String code;
  final String message;
  @override
  String toString() => message;
}

const _kWorkspace = 'workspace';
const _kCompany = 'companyId';

/// "myteam.vercel.app" → "https://myteam.vercel.app". Plain http only for
/// local development hosts.
String normalizeOrigin(String input) {
  var s = input.trim();
  if (s.isEmpty) throw ApiError(0, 'bad_url', 'Enter your Backstage address.');
  if (!s.contains('://')) {
    final local = RegExp(r'^(localhost|127\.0\.0\.1|10\.0\.2\.2|192\.168\.)').hasMatch(s);
    s = '${local ? 'http' : 'https'}://$s';
  }
  final uri = Uri.tryParse(s);
  if (uri == null || uri.host.isEmpty) throw ApiError(0, 'bad_url', 'That does not look like a web address.');
  return uri.replace(path: '', query: null, fragment: null).toString().replaceAll(RegExp(r'/$'), '');
}

class Backstage {
  static Future<Workspace?> restore() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_kWorkspace);
    if (raw == null) return null;
    final ws = Workspace.fromJson(jsonDecode(raw));
    await Supabase.initialize(url: ws.supabaseUrl, publishableKey: ws.anonKey);
    return ws;
  }

  static Future<Workspace> connect(String input) async {
    final origin = normalizeOrigin(input);
    final http.Response res;
    try {
      res = await http.get(Uri.parse('$origin/api/p/tree/config')).timeout(const Duration(seconds: 12));
    } catch (_) {
      throw ApiError(0, 'unreachable', "Couldn't reach $origin. Check the address and your connection.");
    }
    if (res.statusCode == 404) {
      throw ApiError(
        404,
        'no_tree',
        'That Backstage is running an older version without Grove. Ask an admin to update it.',
      );
    }
    final Json body;
    try {
      body = jsonDecode(res.body);
    } catch (_) {
      throw ApiError(res.statusCode, 'not_backstage', "That address isn't a Backstage workspace.");
    }
    if (body['api'] != 1 || body['supabaseUrl'] == null) {
      throw ApiError(res.statusCode, 'not_backstage', "That address isn't a Backstage workspace.");
    }
    final ws = Workspace(
      origin: origin,
      name: body['name'] ?? 'Backstage',
      supabaseUrl: body['supabaseUrl'],
      anonKey: body['supabaseAnonKey'],
    );
    await Supabase.initialize(url: ws.supabaseUrl, publishableKey: ws.anonKey);
    (await SharedPreferences.getInstance()).setString(_kWorkspace, jsonEncode(ws.toJson()));
    return ws;
  }

  static Future<void> forget() async {
    try {
      await Supabase.instance.client.auth.signOut();
      await Supabase.instance.dispose();
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.clear();
  }

  static Future<String?> companyId() async => (await SharedPreferences.getInstance()).getString(_kCompany);
  static Future<void> setCompanyId(String id) async => (await SharedPreferences.getInstance()).setString(_kCompany, id);

  static Future<Json> call(Workspace ws, String method, String path, [Object? body]) async {
    final session = Supabase.instance.client.auth.currentSession;
    if (session == null) throw ApiError(401, 'unauthorized', 'Sign in first.');
    final company = await companyId();
    final headers = {
      'authorization': 'Bearer ${session.accessToken}',
      'content-type': 'application/json',
      if (company != null) 'x-workspace': company,
    };
    final uri = Uri.parse('${ws.origin}/api/p/tree/$path');
    final http.Response res;
    try {
      res = method == 'GET'
          ? await http.get(uri, headers: headers).timeout(const Duration(seconds: 20))
          : await http.post(uri, headers: headers, body: jsonEncode(body ?? {})).timeout(const Duration(seconds: 20));
    } catch (_) {
      throw ApiError(0, 'offline', "You're offline. Pull down to try again.");
    }
    Json json;
    try {
      json = jsonDecode(res.body);
    } catch (_) {
      throw ApiError(res.statusCode, 'server_error', 'The server sent something unexpected (${res.statusCode}).');
    }
    if (res.statusCode >= 400) {
      throw ApiError(res.statusCode, json['error'] ?? 'error', json['message'] ?? 'Something went wrong.');
    }
    return json;
  }
}

/// The connected workspace (null = show the connect screen).
class WorkspaceNotifier extends Notifier<Workspace?> {
  WorkspaceNotifier(this.initial);
  final Workspace? initial;
  @override
  Workspace? build() => initial;
  void set(Workspace? ws) => state = ws;
}

final workspaceProvider = NotifierProvider<WorkspaceNotifier, Workspace?>(() => WorkspaceNotifier(null));

final authProvider = StreamProvider<Session?>((ref) {
  final ws = ref.watch(workspaceProvider);
  if (ws == null) return Stream.value(null);
  // Emits the restored session first, then every sign-in/out/refresh.
  return Supabase.instance.client.auth.onAuthStateChange.map((e) => e.session);
});

/// Call the tree API for the connected workspace.
Future<Json> api(Workspace? ws, String method, String path, [Object? body]) {
  if (ws == null) throw ApiError(0, 'no_workspace', 'Connect to a workspace first.');
  return Backstage.call(ws, method, path, body);
}

final meProvider = FutureProvider<Json>((ref) {
  ref.watch(authProvider);
  return api(ref.read(workspaceProvider), 'GET', 'me');
});

final gardenProvider = FutureProvider<Json>((ref) {
  ref.watch(authProvider);
  return api(ref.read(workspaceProvider), 'GET', 'garden');
});

/// The hosted Grove that "Start growing" signs strangers up on. Set at build
/// time (--dart-define=GROVE_HOST=https://…); empty hides the button, so a
/// build without it is the team-only app it always was.
const kGroveHost = String.fromEnvironment('GROVE_HOST');

/// First launch with no team: anonymous sign-in, a personal workspace, and
/// the chosen goals as the first branches. The workspace is only handed to
/// the app once everything exists, so Home never sees a half-made account.
Future<Workspace> startGrowing(String name, List<String> goals) async {
  final ws = await Backstage.connect(kGroveHost);
  final auth = Supabase.instance.client.auth;
  if (auth.currentSession == null) await auth.signInAnonymously();
  final started = await Backstage.call(ws, 'POST', 'start', {'name': name});
  await Backstage.setCompanyId(started['companyId']);
  for (final g in goals) {
    try {
      await Backstage.call(ws, 'POST', 'goals', {'name': g});
    } on ApiError catch (_) {} // a retry after a dropped connection: already there
  }
  return ws;
}

bool get isAnonymous => Supabase.instance.client.auth.currentUser?.isAnonymous ?? false;
