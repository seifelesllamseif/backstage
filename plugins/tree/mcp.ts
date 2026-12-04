import 'server-only'

import { z } from 'zod'
import type { McpServer } from '@modelcontextprotocol/server'
import type { SupabaseClient } from '@supabase/supabase-js'
import { config } from '@/lib/config'
import { getCurrentTeamMember } from '@/lib/dal'
import { isFeatureEnabledForCompany } from '@/lib/features/server'
import { pluginFeatureKey } from '@/lib/plugins/types'
import { createAdminClient } from '@/supabase/admin'
import { dayKey } from './compute'
import {
  addGoal,
  addHabit,
  checkHabit,
  logStep,
  removeGoal,
  undoStep,
  garden,
  mine,
  removeHabit,
  saveSettings,
  whoFromMember
} from './server'
import { HABIT_COLORS } from './shared'

// Grove over MCP: the same four operations the phone app calls, on the
// workspace's existing MCP endpoint and OAuth. An assistant can read the
// tree, tick and manage habits, look at the garden and flip the two privacy
// switches. Task-driven growth needs no tool here: completing a task with
// update_task is what grows a branch.

export const GROVE_INSTRUCTIONS = `Grove (when installed) is this member's habit tree. Branches are skills grown from their Done tasks (by label) and from goals they log steps against, private habits are flowers, the streak is grass, and days away turn the tree to autumn then winter (it never dies). When the user says they did a habit ("went to the gym", "read today"), call grove_habit with action "check" - pass the habit's name if you don't have its id. When they made progress on something they're getting better at ("did 30 minutes of Spanish", "shipped the landing page"), call grove_goal with action "step", the goal's name and a short note; add the goal first if it doesn't exist yet. Call grove_get_tree to answer "how is my tree / streak / week". Habits are private to the member; grove_settings can make the tree public or put it in the team garden, so only change those when asked.`

async function grove() {
  const member = await getCurrentTeamMember()
  if (!member) throw new Error('Not a member of this workspace.')
  if (
    !(await isFeatureEnabledForCompany(
      member.companyId,
      pluginFeatureKey('tree')
    ))
  )
    throw new Error(
      'Grove is not installed in this workspace. An admin can turn it on in Marketplace.'
    )
  return {
    db: createAdminClient() as unknown as SupabaseClient,
    who: whoFromMember(member)
  }
}

const json = (value: unknown) => ({
  content: [{ type: 'text' as const, text: JSON.stringify(value) }]
})

export function registerTreeTools(server: McpServer) {
  server.registerTool(
    'grove_get_tree',
    {
      title: 'Get my Grove tree',
      description:
        "The member's tree: level, streak, days away, season, leaves per day this week, skills (branches) with levels, recent leaves, and habits with their ids and whether each is done today. Also the privacy settings and the public share URL.",
      inputSchema: z.object({}),
      annotations: { readOnlyHint: true }
    },
    async () => {
      const { db, who } = await grove()
      return json(await mine(db, who, config.appUrl))
    }
  )

  server.registerTool(
    'grove_get_garden',
    {
      title: 'Get the team garden',
      description:
        "Every teammate who opted into the garden, with their tree and growth this week, ordered by growth. Never includes anyone's habits.",
      inputSchema: z.object({}),
      annotations: { readOnlyHint: true }
    },
    async () => {
      const { db, who } = await grove()
      return json(await garden(db, who))
    }
  )

  server.registerTool(
    'grove_habit',
    {
      title: 'Add, tick or remove a habit',
      description:
        'check / uncheck ticks a habit for today (or yesterday via day). add creates one (max 8; colour optional). remove archives it. Identify the habit by habitId or by its name.',
      inputSchema: z.object({
        action: z.enum(['check', 'uncheck', 'add', 'remove']),
        habitId: z.string().uuid().optional(),
        name: z
          .string()
          .trim()
          .min(1)
          .max(40)
          .optional()
          .describe(
            'New habit name for add; otherwise matched case-insensitively'
          ),
        color: z.enum(HABIT_COLORS).optional(),
        day: z
          .string()
          .regex(/^\d{4}-\d{2}-\d{2}$/)
          .optional()
          .describe(
            "YYYY-MM-DD, today or yesterday. Defaults to today in the member's timezone"
          )
      })
    },
    async (args) => {
      const { db, who } = await grove()
      const { state } = await mine(db, who, config.appUrl)
      const habits = state.flowers ?? []

      if (args.action === 'add') {
        if (!args.name) throw new Error('add needs a name.')
        const used = new Set(habits.map((h) => h.color))
        const color =
          args.color ??
          HABIT_COLORS.find((c) => !used.has(c)) ??
          HABIT_COLORS[0]
        return json(await addHabit(db, who, { name: args.name, color }))
      }

      const habit = args.habitId
        ? habits.find((h) => h.id === args.habitId)
        : habits.find((h) => h.name.toLowerCase() === args.name?.toLowerCase())
      if (!habit)
        throw new Error(
          `No habit matches. The member's habits are: ${habits.map((h) => h.name).join(', ') || 'none yet'}.`
        )
      if (args.action === 'remove')
        return json(await removeHabit(db, who, { habitId: habit.id }))
      return json(
        await checkHabit(db, who, {
          habitId: habit.id,
          day: args.day ?? dayKey(new Date(), who.timeZone),
          done: args.action === 'check'
        })
      )
    }
  )

  server.registerTool(
    'grove_goal',
    {
      title: 'Grow a goal branch',
      description:
        'step logs one step on a goal (one leaf on its branch), with an optional short note. add creates a goal (max 7). remove archives it and its branch. undo deletes a step by stepId. Identify the goal by goalId or by its name.',
      inputSchema: z.object({
        action: z.enum(['step', 'add', 'remove', 'undo']),
        goalId: z.string().uuid().optional(),
        name: z
          .string()
          .trim()
          .min(1)
          .max(40)
          .optional()
          .describe(
            'New goal name for add; otherwise matched case-insensitively'
          ),
        note: z
          .string()
          .trim()
          .max(140)
          .optional()
          .describe('What the step was, for step'),
        stepId: z
          .string()
          .uuid()
          .optional()
          .describe('For undo: the id step returned')
      })
    },
    async (args) => {
      const { db, who } = await grove()
      if (args.action === 'add') {
        if (!args.name) throw new Error('add needs a name.')
        return json(await addGoal(db, who, { name: args.name }))
      }
      if (args.action === 'undo') {
        if (!args.stepId)
          throw new Error('undo needs the stepId that step returned.')
        return json(await undoStep(db, who, { stepId: args.stepId }))
      }
      const { goals } = await mine(db, who, config.appUrl)
      const goal = args.goalId
        ? goals.find((g) => g.id === args.goalId)
        : goals.find((g) => g.name.toLowerCase() === args.name?.toLowerCase())
      if (!goal)
        throw new Error(
          `No goal matches. The member's goals are: ${goals.map((g) => g.name).join(', ') || 'none yet'}. Add it first.`
        )
      if (args.action === 'remove')
        return json(await removeGoal(db, who, { goalId: goal.id }))
      return json(await logStep(db, who, { goalId: goal.id, note: args.note }))
    }
  )

  server.registerTool(
    'grove_settings',
    {
      title: 'Grove privacy settings',
      description:
        'inGarden shows the tree (never habits) to teammates in the garden; isPublic makes the share URL work for anyone. Pass only what changes; returns the new settings.',
      inputSchema: z.object({
        inGarden: z.boolean().optional(),
        isPublic: z.boolean().optional()
      })
    },
    async (args) => {
      const { db, who } = await grove()
      return json(await saveSettings(db, who, args))
    }
  )
}
