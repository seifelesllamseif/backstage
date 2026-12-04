// Pure tree maths: rows in, TreeState out. No IO, so it is unit-tested
// directly (compute.test.ts) and shared by the app API and the web panel.

export type DoneTask = {
  id: string
  title: string
  ref: string | null
  doneAt: string
  skills: { name: string; color: string | null }[]
}

export type HabitInput = {
  id: string
  name: string
  color: string
  // Local day keys (YYYY-MM-DD) the habit was done.
  days: string[]
}

export type TreeInput = {
  now: Date
  timeZone: string
  done: DoneTask[]
  // Local day keys with any activity: anything logged on the board, or a
  // habit check. Drives the grass (streak) and the seasons (days away).
  activeDays: string[]
  // Owner only. Omitted for garden and public views.
  habits?: HabitInput[]
}

export type SkillState = {
  name: string
  color: string
  level: number
  leaves: number
}

export type TreeState = {
  total: number
  skills: SkillState[]
  // Done tasks with no label: they fill the crown instead of a branch.
  general: number
  leavesThisWeek: number
  // Leaves per day this week, Monday first: the app's week chart.
  week: number[]
  streak: number
  daysAway: number
  flowers?: {
    id: string
    name: string
    color: string
    count: number
    today: boolean
  }[]
  recent?: {
    id: string
    title: string
    ref: string | null
    doneAt: string
    skill: string | null
  }[]
}

const MAX_BRANCHES = 7
export const PALETTE = [
  '#e8577a',
  '#f2a93b',
  '#5b7fe0',
  '#9b6fd6',
  '#3fb6a8',
  '#e0794f',
  '#6aa84f'
]

// Triangular curve: 1 task = lv1, 3 = lv2, 6 = lv3, 10 = lv4, 15 = lv5 ...
// Each level costs one more task than the last; capped at 10 (55 tasks).
export function levelFor(leaves: number): number {
  return Math.min(10, Math.floor((Math.sqrt(8 * leaves + 1) - 1) / 2))
}

export function dayKey(date: Date, timeZone: string): string {
  try {
    return new Intl.DateTimeFormat('en-CA', {
      timeZone,
      year: 'numeric',
      month: '2-digit',
      day: '2-digit'
    }).format(date)
  } catch {
    return date.toISOString().slice(0, 10)
  }
}

function addDays(key: string, n: number): string {
  const d = new Date(key + 'T00:00:00Z')
  d.setUTCDate(d.getUTCDate() + n)
  return d.toISOString().slice(0, 10)
}

function daysBetween(a: string, b: string): number {
  return Math.round(
    (Date.parse(b + 'T00:00:00Z') - Date.parse(a + 'T00:00:00Z')) / 86_400_000
  )
}

// Weeks start Monday; habit flowers and "+leaves this week" reset then.
export function weekStart(today: string): string {
  const wd = new Date(today + 'T00:00:00Z').getUTCDay()
  return addDays(today, -((wd + 6) % 7))
}

export function computeTree(input: TreeInput): TreeState {
  const today = dayKey(input.now, input.timeZone)
  const monday = weekStart(today)

  const bySkill = new Map<string, SkillState>()
  let general = 0
  let leavesThisWeek = 0
  const week = [0, 0, 0, 0, 0, 0, 0]
  for (const t of input.done) {
    const day = daysBetween(monday, dayKey(new Date(t.doneAt), input.timeZone))
    if (day >= 0) leavesThisWeek++
    if (day >= 0 && day < 7) week[day]++
    if (t.skills.length === 0) general++
    // A task labelled Design + Frontend grows both branches: it was both.
    for (const s of t.skills) {
      const cur = bySkill.get(s.name) ?? {
        name: s.name,
        color: s.color ?? PALETTE[bySkill.size % PALETTE.length],
        level: 0,
        leaves: 0
      }
      cur.leaves++
      bySkill.set(s.name, cur)
    }
  }
  const skills = [...bySkill.values()]
    .sort((a, b) => b.leaves - a.leaves || a.name.localeCompare(b.name))
    .slice(0, MAX_BRANCHES)
    .map((s) => ({ ...s, level: levelFor(s.leaves) }))

  // Grass: consecutive active days. Today not done yet doesn't break it —
  // the streak only ends once a whole day passes with nothing.
  const active = new Set(input.activeDays)
  let streak = 0
  let day = active.has(today) ? today : addDays(today, -1)
  while (active.has(day)) {
    streak++
    day = addDays(day, -1)
  }

  // Seasons: days since the last active day. Nothing at all yet = a new
  // tree, which should look healthy, not like winter.
  const last = input.activeDays
    .filter((d) => d <= today)
    .sort()
    .at(-1)
  const daysAway = last ? daysBetween(last, today) : 0

  const state: TreeState = {
    total: skills.reduce((n, s) => n + s.level, 0) + levelFor(general),
    skills,
    general,
    leavesThisWeek,
    week,
    streak,
    daysAway
  }

  if (input.habits) {
    state.flowers = input.habits.map((h) => ({
      id: h.id,
      name: h.name,
      color: h.color,
      count: h.days.filter((d) => d >= monday && d <= today).length,
      today: h.days.includes(today)
    }))
    state.recent = [...input.done]
      .sort((a, b) => b.doneAt.localeCompare(a.doneAt))
      .slice(0, 20)
      .map((t) => ({
        id: t.id,
        title: t.title,
        ref: t.ref,
        doneAt: t.doneAt,
        skill: t.skills[0]?.name ?? null
      }))
  }
  return state
}
