import { z } from 'zod'

export const HABIT_COLORS = [
  '#ff7a9c',
  '#ffd84d',
  '#9db8ff',
  '#fbfbfb',
  '#c79bff',
  '#7fe0c2'
] as const

const Day = z.string().regex(/^\d{4}-\d{2}-\d{2}$/)

export const AddHabitInput = z.object({
  name: z.string().trim().min(1).max(40),
  color: z.enum(HABIT_COLORS)
})

export const RemoveHabitInput = z.object({ habitId: z.string().uuid() })

export const CheckHabitInput = z.object({
  habitId: z.string().uuid(),
  day: Day,
  done: z.boolean()
})

export const SettingsInput = z.object({
  inGarden: z.boolean().optional(),
  isPublic: z.boolean().optional()
})
