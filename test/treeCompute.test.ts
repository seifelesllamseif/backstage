import { describe, expect, it } from 'vitest'
import { computeTree, levelFor, weekStart } from '@/plugins/tree/compute'

// 2026-12-04 is a Friday.
const now = new Date('2026-12-04T15:00:00Z')
const task = (doneAt: string, ...skills: string[]) => ({
  id: doneAt + skills.join(),
  title: 't',
  ref: null,
  doneAt,
  skills: skills.map((name) => ({ name, color: null }))
})

describe('tree compute', () => {
  it('levels follow the triangular curve and cap at 10', () => {
    expect([0, 1, 2, 3, 5, 6, 10, 15, 999].map(levelFor)).toEqual([
      0, 1, 1, 2, 2, 3, 4, 5, 10
    ])
  })

  it('weeks start on Monday', () => {
    expect(weekStart('2026-12-04')).toBe('2026-11-30')
    expect(weekStart('2026-11-30')).toBe('2026-11-30')
    expect(weekStart('2026-12-06')).toBe('2026-11-30')
  })

  it('grows branches per label and counts this week', () => {
    const s = computeTree({
      now,
      timeZone: 'UTC',
      activeDays: [],
      done: [
        task('2026-12-01T10:00:00Z', 'Design'),
        task('2026-12-02T10:00:00Z', 'Design', 'Frontend'),
        task('2026-11-20T10:00:00Z', 'Design'),
        task('2026-11-20T10:00:00Z')
      ]
    })
    expect(s.skills.map((x) => [x.name, x.leaves])).toEqual([
      ['Design', 3],
      ['Frontend', 1]
    ])
    expect(s.skills[0].level).toBe(2)
    expect(s.general).toBe(1)
    expect(s.leavesThisWeek).toBe(2)
    expect(s.week).toEqual([0, 1, 1, 0, 0, 0, 0])
    expect(s.total).toBe(2 + 1 + 1)
  })

  it('streak survives a not-yet-active today, seasons count days away', () => {
    const s = computeTree({
      now,
      timeZone: 'UTC',
      done: [],
      activeDays: ['2026-12-03', '2026-12-02', '2026-11-30']
    })
    expect(s.streak).toBe(2)
    expect(s.daysAway).toBe(1)

    const away = computeTree({
      now,
      timeZone: 'UTC',
      done: [],
      activeDays: ['2026-11-24']
    })
    expect(away.streak).toBe(0)
    expect(away.daysAway).toBe(10)

    expect(
      computeTree({ now, timeZone: 'UTC', done: [], activeDays: [] }).daysAway
    ).toBe(0)
  })

  it('flowers count only this week, and only for the owner', () => {
    const habits = [
      {
        id: 'h',
        name: 'Gym',
        color: '#f00',
        days: ['2026-11-29', '2026-12-01', '2026-12-04']
      }
    ]
    const s = computeTree({
      now,
      timeZone: 'UTC',
      done: [],
      activeDays: [],
      habits
    })
    expect(s.flowers).toEqual([
      { id: 'h', name: 'Gym', color: '#f00', count: 2, today: true }
    ])
    expect(
      computeTree({ now, timeZone: 'UTC', done: [], activeDays: [] }).flowers
    ).toBeUndefined()
  })

  it('uses the member time zone for day boundaries', () => {
    // 23:30 UTC on Sunday is already Monday in Tokyo: a new week.
    const s = computeTree({
      now: new Date('2026-11-29T23:30:00Z'),
      timeZone: 'Asia/Tokyo',
      activeDays: [],
      done: [task('2026-11-29T20:00:00Z', 'Design')]
    })
    expect(s.leavesThisWeek).toBe(1)
  })
})
