import 'server-only'

import { createClient, type SupabaseClient } from '@supabase/supabase-js'
import { config } from '@/lib/config'
import { isFeatureEnabledForCompany } from '@/lib/features/server'
import { notFound } from '@/lib/plugins/routes'
import {
  pluginFeatureKey,
  type PluginContext,
  type PluginServerModule
} from '@/lib/plugins/types'
import { createAdminClient } from '@/supabase/admin'
import { computeTree, dayKey, type DoneTask, type TreeState } from './compute'
import {
  AddHabitInput,
  CheckHabitInput,
  RemoveHabitInput,
  SettingsInput
} from './shared'

// Skill Tree: the server half of the phone app. Branches are derived from
// tasks a lead/admin marked Done (that move is the approval step, see
// supabase/dashboard/mutations.ts), grouped by their labels. Two surfaces:
//   actions  — the web panel, session-authenticated by invokePluginAction
//   routes   — the phone app, which sends its Supabase access token as a
//              Bearer header. Routes own their auth (PLUGINS.md).

type Who = {
  id: string
  companyId: string
  fullName: string
  slug: string | null
  avatarUrl: string | null
  timeZone: string
}

const LOOKBACK_DAYS = 120
const PAGE = 1000 // PostgREST's default max-rows

// Untyped on purpose: tree_* tables live outside the generated types.
const admin = () => createAdminClient() as unknown as SupabaseClient

// Pages past the server's row cap. Only for reads that can outgrow it
// (activity over the lookback window); everything else is team-sized.
async function fetchAll<T>(
  // Rows are cast, not inferred: the untyped client guesses embeds as arrays
  // where PostgREST returns many-to-one joins as single objects.
  page: (
    from: number,
    to: number
  ) => PromiseLike<{
    data: unknown[] | null
    error: { message: string } | null
  }>
): Promise<T[]> {
  const out: T[] = []
  for (let from = 0; ; from += PAGE) {
    const { data, error } = await page(from, from + PAGE - 1)
    if (error) throw new Error(error.message)
    out.push(...((data ?? []) as T[]))
    if (!data || data.length < PAGE) return out
  }
}

type MemberRow = {
  id: string
  company_id: string
  full_name: string
  slug: string | null
  avatar_url: string | null
  timezone: string | null
}

const MEMBER_COLS = 'id, company_id, full_name, slug, avatar_url, timezone'

function toWho(r: MemberRow): Who {
  return {
    id: r.id,
    companyId: r.company_id,
    fullName: r.full_name,
    slug: r.slug,
    avatarUrl: r.avatar_url,
    timeZone: r.timezone || config.timezone
  }
}

// One pass for any number of members of one company, so the garden costs
// the same handful of queries as a single tree.
async function loadStates(
  db: SupabaseClient,
  companyId: string,
  members: Who[],
  ownerId: string | null
): Promise<Map<string, TreeState>> {
  const ids = members.map((m) => m.id)
  const out = new Map<string, TreeState>()
  if (ids.length === 0) return out
  const since = new Date(Date.now() - LOOKBACK_DAYS * 86_400_000).toISOString()

  const [tasks, doneLogs, activity, checks, habits] = await Promise.all([
    fetchAll<{
      id: string
      title: string
      ref: string | null
      assignee_id: string
      updated_at: string
      task_labels: { labels: { name: string; color: string | null } | null }[]
    }>((a, b) =>
      db
        .from('tasks')
        .select(
          'id, title, ref, assignee_id, updated_at, task_labels(labels(name, color))'
        )
        .eq('company_id', companyId)
        .eq('status', 'done')
        .is('deleted_at', null)
        .in('assignee_id', ids)
        .order('id')
        .range(a, b)
    ),
    fetchAll<{ entity_id: string; created_at: string }>((a, b) =>
      db
        .from('activity_logs')
        .select('entity_id, created_at')
        .eq('company_id', companyId)
        .eq('action', 'task.status_changed')
        .eq('metadata->>to', 'done')
        .order('created_at', { ascending: false })
        .range(a, b)
    ),
    fetchAll<{ actor_id: string; created_at: string }>((a, b) =>
      db
        .from('activity_logs')
        .select('actor_id, created_at')
        .eq('company_id', companyId)
        .in('actor_id', ids)
        .gte('created_at', since)
        .order('created_at')
        .range(a, b)
    ),
    fetchAll<{ member_id: string; habit_id: string; day: string }>((a, b) =>
      db
        .from('tree_habit_checks')
        .select('member_id, habit_id, day')
        .eq('company_id', companyId)
        .in('member_id', ids)
        .gte('day', since.slice(0, 10))
        .order('day')
        .range(a, b)
    ),
    ownerId
      ? db
          .from('tree_habits')
          .select('id, name, color')
          .eq('company_id', companyId)
          .eq('member_id', ownerId)
          .is('archived_at', null)
          .order('created_at')
          .then((r) => {
            if (r.error) throw new Error(r.error.message)
            return (r.data ?? []) as {
              id: string
              name: string
              color: string
            }[]
          })
      : Promise.resolve([])
  ])

  // Latest "moved to Done" per task; rows arrive newest first.
  const doneAt = new Map<string, string>()
  for (const l of doneLogs)
    if (!doneAt.has(l.entity_id)) doneAt.set(l.entity_id, l.created_at)

  for (const who of members) {
    const done: DoneTask[] = tasks
      .filter((t) => t.assignee_id === who.id)
      .map((t) => ({
        id: t.id,
        title: t.title,
        ref: t.ref,
        // Tasks done before activity logging existed fall back to their
        // last edit, which is the best timestamp they have.
        doneAt: doneAt.get(t.id) ?? t.updated_at,
        skills: t.task_labels.flatMap((tl) => (tl.labels ? [tl.labels] : []))
      }))
    const myChecks = checks.filter((c) => c.member_id === who.id)
    const activeDays = new Set(myChecks.map((c) => c.day))
    for (const a of activity)
      if (a.actor_id === who.id)
        activeDays.add(dayKey(new Date(a.created_at), who.timeZone))

    out.set(
      who.id,
      computeTree({
        now: new Date(),
        timeZone: who.timeZone,
        done,
        activeDays: [...activeDays],
        habits:
          who.id === ownerId
            ? habits.map((h) => ({
                ...h,
                days: myChecks
                  .filter((c) => c.habit_id === h.id)
                  .map((c) => c.day)
              }))
            : undefined
      })
    )
  }
  return out
}

async function getSettings(db: SupabaseClient, who: Who) {
  const { data } = await db
    .from('tree_members')
    .select('in_garden, is_public')
    .eq('company_id', who.companyId)
    .eq('member_id', who.id)
    .maybeSingle()
  return {
    inGarden: data?.in_garden ?? false,
    isPublic: data?.is_public ?? false
  }
}

const publicView = (w: Who) => ({
  id: w.id,
  name: w.fullName,
  handle: w.slug,
  avatarUrl: w.avatarUrl
})

// ─── Operations shared by the web panel and the app ─────────────────────

async function mine(db: SupabaseClient, who: Who, origin: string) {
  const [states, settings] = await Promise.all([
    loadStates(db, who.companyId, [who], who.id),
    getSettings(db, who)
  ])
  return {
    member: publicView(who),
    settings,
    state: states.get(who.id)!,
    publicUrl: who.slug
      ? `${origin}/api/p/tree/u/${encodeURIComponent(who.slug)}`
      : null,
    // + task ref; DashboardShell opens the task slide-over from ?task=.
    taskUrl: `${origin}/dashboard?task=`
  }
}

async function garden(db: SupabaseClient, who: Who) {
  const { data: optedIn, error } = await db
    .from('tree_members')
    .select('member_id')
    .eq('company_id', who.companyId)
    .eq('in_garden', true)
  if (error) throw new Error(error.message)
  const ids = (optedIn ?? []).map((r) => r.member_id as string)
  if (ids.length === 0) return { trees: [] }
  const { data: rows } = await db
    .from('team_members')
    .select(MEMBER_COLS)
    .eq('company_id', who.companyId)
    .neq('activity_status', 'left')
    .in('id', ids)
  const members = ((rows ?? []) as MemberRow[]).map(toWho)
  const states = await loadStates(db, who.companyId, members, null)
  // Ordered by growth this week, but the app shows no rank numbers: the
  // judges were unanimous that total-level rankings make juniors quit.
  return {
    trees: members
      .map((m) => ({
        member: publicView(m),
        me: m.id === who.id,
        state: states.get(m.id)!
      }))
      .sort((a, b) => b.state.leavesThisWeek - a.state.leavesThisWeek)
  }
}

async function saveSettings(db: SupabaseClient, who: Who, payload: unknown) {
  const input = SettingsInput.parse(payload)
  const current = await getSettings(db, who)
  const next = { ...current, ...input }
  const { error } = await db.from('tree_members').upsert(
    {
      member_id: who.id,
      company_id: who.companyId,
      in_garden: next.inGarden,
      is_public: next.isPublic
    },
    { onConflict: 'member_id' }
  )
  if (error) throw new Error(error.message)
  return next
}

async function addHabit(db: SupabaseClient, who: Who, payload: unknown) {
  const input = AddHabitInput.parse(payload)
  const { count } = await db
    .from('tree_habits')
    .select('id', { count: 'exact', head: true })
    .eq('company_id', who.companyId)
    .eq('member_id', who.id)
    .is('archived_at', null)
  if ((count ?? 0) >= 8)
    throw new Error('Eight habits is the limit. Remove one first.')
  const { data, error } = await db
    .from('tree_habits')
    .insert({ company_id: who.companyId, member_id: who.id, ...input })
    .select('id')
    .single()
  if (error) throw new Error(error.message)
  return { id: data.id as string }
}

async function removeHabit(db: SupabaseClient, who: Who, payload: unknown) {
  const { habitId } = RemoveHabitInput.parse(payload)
  // Archived, not deleted: old checks still count toward past streaks.
  const { error } = await db
    .from('tree_habits')
    .update({ archived_at: new Date().toISOString() })
    .eq('id', habitId)
    .eq('company_id', who.companyId)
    .eq('member_id', who.id)
  if (error) throw new Error(error.message)
  return { ok: true }
}

async function checkHabit(db: SupabaseClient, who: Who, payload: unknown) {
  const input = CheckHabitInput.parse(payload)
  // Today or yesterday only (in the member's zone, with a day of slack for
  // a phone in another zone): no back-filling a month of flowers.
  const now = Date.now()
  const allowed = [-2, -1, 0, 1].map((d) =>
    dayKey(new Date(now + d * 86_400_000), who.timeZone)
  )
  if (!allowed.includes(input.day))
    throw new Error('You can only tick today or yesterday.')

  const { data: habit } = await db
    .from('tree_habits')
    .select('id')
    .eq('id', input.habitId)
    .eq('company_id', who.companyId)
    .eq('member_id', who.id)
    .maybeSingle()
  if (!habit) throw new Error('Habit not found.')

  const res = input.done
    ? await db
        .from('tree_habit_checks')
        .upsert(
          {
            habit_id: input.habitId,
            company_id: who.companyId,
            member_id: who.id,
            day: input.day
          },
          { onConflict: 'habit_id,day', ignoreDuplicates: true }
        )
    : await db
        .from('tree_habit_checks')
        .delete()
        .eq('habit_id', input.habitId)
        .eq('member_id', who.id)
        .eq('day', input.day)
  if (res.error) throw new Error(res.error.message)
  return { ok: true }
}

// ─── Web panel (session auth via invokePluginAction) ────────────────────

function whoFromCtx(ctx: PluginContext): Who {
  const m = ctx.member
  return {
    id: m.id,
    companyId: ctx.companyId,
    fullName: m.fullName,
    slug: m.slug,
    avatarUrl: m.avatarUrl,
    timeZone: m.timezone || config.timezone
  }
}

// ─── Phone app (Bearer auth) ─────────────────────────────────────────────

const json = (body: unknown, status = 200) => Response.json(body, { status })
const fail = (status: number, error: string, message: string) =>
  json({ error, message }, status)

let anon: SupabaseClient | undefined
const anonClient = () =>
  (anon ??= createClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    { auth: { persistSession: false, autoRefreshToken: false } }
  ))

function originOf(request: Request): string {
  const h = request.headers
  const host = h.get('x-forwarded-host') ?? h.get('host')
  if (!host) return config.appUrl
  return `${h.get('x-forwarded-proto') ?? 'https'}://${host}`
}

type Authed = {
  db: SupabaseClient
  who: Who
  workspaces: { id: string; name: string }[]
}

async function authenticate(request: Request): Promise<Authed | Response> {
  const token = /^Bearer\s+(.+)$/i.exec(
    request.headers.get('authorization') ?? ''
  )?.[1]
  if (!token) return fail(401, 'unauthorized', 'Sign in first.')
  const { data, error } = await anonClient().auth.getClaims(token)
  const sub = data?.claims?.sub
  if (error || typeof sub !== 'string')
    return fail(401, 'unauthorized', 'Your session expired. Sign in again.')

  const db = admin()
  const { data: rows, error: lookupError } = await db
    .from('team_members')
    // Named FK: team_members also reaches companies via owner_id.
    .select(
      `${MEMBER_COLS}, last_seen_at, created_at, companies!crew_member_company_id_fkey(name)`
    )
    .eq('user_id', sub)
    .neq('activity_status', 'left')
  if (lookupError) return fail(500, 'server_error', lookupError.message)
  const memberships = (rows ?? []) as unknown as (MemberRow & {
    last_seen_at: string | null
    created_at: string
    companies: { name: string } | null
  })[]
  if (memberships.length === 0)
    return fail(403, 'no_workspace', 'This account is not on a team here.')

  // Same rule as lib/dal.ts: an explicit workspace wins, otherwise the most
  // recently used membership.
  const wanted = request.headers.get('x-workspace')
  const row = wanted
    ? memberships.find((m) => m.company_id === wanted)
    : [...memberships].sort((a, b) =>
        (b.last_seen_at ?? b.created_at).localeCompare(
          a.last_seen_at ?? a.created_at
        )
      )[0]
  if (!row)
    return fail(403, 'no_workspace', 'You are not a member of that workspace.')
  if (
    !(await isFeatureEnabledForCompany(
      row.company_id,
      pluginFeatureKey('tree')
    ))
  ) {
    return fail(
      404,
      'tree_disabled',
      'Skill Tree is off for this workspace. An admin can turn it on in Marketplace.'
    )
  }
  return {
    db,
    who: toWho(row),
    workspaces: memberships.map((m) => ({
      id: m.company_id,
      name: m.companies?.name ?? 'Workspace'
    }))
  }
}

// Wraps an app route: authenticate, run, and turn thrown validation and
// business errors into a 400 the app can show as-is.
function appRoute(fn: (a: Authed, request: Request) => Promise<unknown>) {
  return async (request: Request) => {
    const a = await authenticate(request)
    if (a instanceof Response) return a
    try {
      return json(await fn(a, request))
    } catch (e) {
      const message = e instanceof Error ? e.message : 'Something went wrong.'
      // zod errors carry a JSON dump as message; keep app copy human.
      return fail(
        400,
        'bad_request',
        message.startsWith('[') ? 'That request was not valid.' : message
      )
    }
  }
}

const body = async (r: Request) => r.json().catch(() => ({}))

// Public: the app needs these to sign in before it has any token. Both are
// already public (they ship in every page of the website).
function appConfig(): Response {
  return json({
    name: config.appName,
    supabaseUrl: process.env.NEXT_PUBLIC_SUPABASE_URL,
    supabaseAnonKey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
    api: 1
  })
}

// Public tree: skills only, never habits, and only for members who opted in.
async function publicTree(request: Request): Promise<Response> {
  const handle = new URL(request.url).searchParams.get('handle')
  if (!handle) return notFound()
  const db = admin()
  const { data: row } = await db
    .from('team_members')
    .select(MEMBER_COLS)
    .eq('slug', handle)
    .neq('activity_status', 'left')
    .limit(1)
    .maybeSingle()
  if (!row) return notFound()
  const who = toWho(row as MemberRow)
  const [{ data: s }, enabled] = await Promise.all([
    db
      .from('tree_members')
      .select('is_public')
      .eq('member_id', who.id)
      .eq('company_id', who.companyId)
      .maybeSingle(),
    isFeatureEnabledForCompany(who.companyId, pluginFeatureKey('tree'))
  ])
  if (!enabled || !s?.is_public) return notFound()
  const states = await loadStates(db, who.companyId, [who], null)
  return json({ member: publicView(who), state: states.get(who.id) })
}

// /api/p/tree/u/<handle> — the link and QR code on share cards.
function publicPage(request: Request): Response {
  const url = new URL(request.url)
  const handle = decodeURIComponent(url.pathname.split('/').pop() ?? '')
  if (!handle) return notFound()
  return Response.redirect(
    new URL(
      `/tree/embed.html?u=${encodeURIComponent(handle)}`,
      originOf(request)
    ),
    302
  )
}

const treeServer: PluginServerModule = {
  actions: {
    mine: (ctx) => mine(ctx.admin, whoFromCtx(ctx), config.appUrl),
    garden: (ctx) => garden(ctx.admin, whoFromCtx(ctx)),
    saveSettings: (ctx, p) => saveSettings(ctx.admin, whoFromCtx(ctx), p)
  },
  routes: {
    config: { GET: appConfig },
    public: { GET: publicTree },
    'u/*': { GET: publicPage },
    me: {
      GET: appRoute(async ({ db, who, workspaces }, r) => ({
        ...(await mine(db, who, originOf(r))),
        workspace: workspaces.find((w) => w.id === who.companyId),
        workspaces
      }))
    },
    garden: { GET: appRoute(({ db, who }) => garden(db, who)) },
    settings: {
      POST: appRoute(async ({ db, who }, r) =>
        saveSettings(db, who, await body(r))
      )
    },
    habits: {
      POST: appRoute(async ({ db, who }, r) => addHabit(db, who, await body(r)))
    },
    'habits/remove': {
      POST: appRoute(async ({ db, who }, r) =>
        removeHabit(db, who, await body(r))
      )
    },
    'habits/check': {
      POST: appRoute(async ({ db, who }, r) =>
        checkHabit(db, who, await body(r))
      )
    }
  }
}

export default treeServer
