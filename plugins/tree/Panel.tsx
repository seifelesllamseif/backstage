'use client'

import { useEffect, useRef, useState } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { toast } from 'sonner'

import { Button } from '@/components/ui/button'
import { invokePluginAction } from '@/app/(workspace)/dashboard/plugin-actions'
import type { TreeState } from './compute'

type Mine = {
  member: { id: string; name: string; handle: string | null }
  settings: { inGarden: boolean; isPublic: boolean }
  state: TreeState
  publicUrl: string | null
}
type Garden = {
  trees: {
    member: { id: string; name: string }
    me: boolean
    state: TreeState
  }[]
}

async function call<T>(action: string, payload?: unknown): Promise<T> {
  const result = await invokePluginAction('tree', action, payload)
  if ('error' in result) throw new Error(result.error)
  return result.data as T
}

// The renderer is plain JS shared with the phone app (public/tree/), so the
// panel hosts it in an iframe and drives it with postMessage.
function TreeFrame({
  fn,
  args
}: {
  fn: 'setTree' | 'setGarden'
  args: unknown[]
}) {
  const ref = useRef<HTMLIFrameElement>(null)
  const [ready, setReady] = useState(false)
  useEffect(() => {
    const onMsg = (e: MessageEvent) => {
      if (
        e.source === ref.current?.contentWindow &&
        e.data?.backstageTree?.type === 'ready'
      )
        setReady(true)
    }
    window.addEventListener('message', onMsg)
    return () => window.removeEventListener('message', onMsg)
  }, [])
  const payload = JSON.stringify(args)
  useEffect(() => {
    if (ready)
      ref.current?.contentWindow?.postMessage(
        { backstageTreeCall: { fn, args: JSON.parse(payload) } },
        '*'
      )
  }, [ready, fn, payload])
  return (
    <iframe
      ref={ref}
      src="/tree/embed.html"
      title="Skill tree"
      className="h-[460px] w-full rounded-xl border-0"
    />
  )
}

const SEASON = (s: TreeState) =>
  s.daysAway >= 13
    ? 'Winter. Ship one task to bring spring back.'
    : s.daysAway >= 7
      ? 'Leaves are falling.'
      : s.daysAway >= 4
        ? 'Autumn. Leaves are turning.'
        : s.daysAway >= 2
          ? 'Thirsty. The grass is drying.'
          : 'Healthy.'

export default function TreePanel() {
  const qc = useQueryClient()
  const [tab, setTab] = useState<'mine' | 'garden'>('mine')
  const mine = useQuery({
    queryKey: ['plugin:tree', 'mine'],
    queryFn: () => call<Mine>('mine')
  })
  const garden = useQuery({
    queryKey: ['plugin:tree', 'garden'],
    queryFn: () => call<Garden>('garden'),
    enabled: tab === 'garden'
  })

  async function toggle(key: 'inGarden' | 'isPublic', value: boolean) {
    try {
      await call('saveSettings', { [key]: value })
      await qc.invalidateQueries({ queryKey: ['plugin:tree'] })
    } catch (e) {
      toast.error(e instanceof Error ? e.message : 'Could not save.')
    }
  }

  const m = mine.data
  return (
    <div className="mx-auto flex w-full max-w-3xl flex-col gap-4 p-4 sm:p-6">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-lg font-semibold">Skill Tree</h2>
          <p className="text-muted-foreground text-sm">
            Every label is a branch. Tasks a lead marks Done grow it.
          </p>
        </div>
        <div className="bg-muted flex rounded-lg p-0.5 text-sm">
          {(['mine', 'garden'] as const).map((t) => (
            <button
              key={t}
              onClick={() => setTab(t)}
              className={`rounded-md px-3 py-1 ${tab === t ? 'bg-background shadow-sm' : 'text-muted-foreground'}`}
            >
              {t === 'mine' ? 'My tree' : 'Team garden'}
            </button>
          ))}
        </div>
      </div>

      {tab === 'mine' && m && (
        <>
          <TreeFrame
            fn="setTree"
            args={[m.state, { seed: m.member.id, plant: false }]}
          />
          <div className="grid gap-3 sm:grid-cols-3">
            <Stat label="Level" value={m.state.total} />
            <Stat label="Streak" value={`${m.state.streak} days`} />
            <Stat
              label="This week"
              value={`+${m.state.leavesThisWeek} leaves`}
            />
          </div>
          <p className="text-muted-foreground text-sm">{SEASON(m.state)}</p>
          {m.state.skills.length === 0 && (
            <p className="rounded-lg border border-dashed p-4 text-sm">
              No branches yet. Add labels like “Design” or “Frontend” to your
              tasks; each one a lead marks Done grows that branch.
            </p>
          )}
          <div className="flex flex-col gap-2 rounded-lg border p-4 text-sm">
            <label className="flex items-center justify-between gap-3">
              Show my tree in the team garden
              <input
                type="checkbox"
                checked={m.settings.inGarden}
                onChange={(e) => toggle('inGarden', e.target.checked)}
              />
            </label>
            <label className="flex items-center justify-between gap-3">
              Public link (skills only, never habits)
              <input
                type="checkbox"
                checked={m.settings.isPublic}
                onChange={(e) => toggle('isPublic', e.target.checked)}
              />
            </label>
            {m.settings.isPublic && m.publicUrl && (
              <div className="flex items-center gap-2">
                <code className="bg-muted truncate rounded px-2 py-1 text-xs">
                  {m.publicUrl}
                </code>
                <Copy value={m.publicUrl} />
              </div>
            )}
            {m.settings.isPublic && !m.publicUrl && (
              <p className="text-muted-foreground">
                Set a profile handle to get a public link.
              </p>
            )}
          </div>
          <div className="rounded-lg border p-4 text-sm">
            <b>Get the phone app.</b>{' '}
            <span className="text-muted-foreground">
              Habit flowers, the garden and share cards live there. Sign in with
              this address:
            </span>
            <div className="mt-2 flex items-center gap-2">
              <code className="bg-muted rounded px-2 py-1 text-xs">
                {typeof window === 'undefined' ? '' : window.location.origin}
              </code>
              {typeof window !== 'undefined' && (
                <Copy value={window.location.origin} />
              )}
            </div>
          </div>
        </>
      )}

      {tab === 'garden' &&
        garden.data &&
        (garden.data.trees.length === 0 ? (
          <p className="text-muted-foreground rounded-lg border border-dashed py-16 text-center text-sm">
            Nobody has planted in the garden yet. Turn on “Show my tree in the
            team garden” to be first.
          </p>
        ) : (
          <TreeFrame
            fn="setGarden"
            args={[
              garden.data.trees.map((t) => ({
                id: t.member.id,
                name: t.member.name,
                me: t.me,
                state: t.state
              }))
            ]}
          />
        ))}

      {(mine.isLoading || (tab === 'garden' && garden.isLoading)) && (
        <div className="text-muted-foreground py-16 text-center text-sm">
          Loading…
        </div>
      )}
      {mine.error && (
        <div className="text-sm text-red-600">
          {mine.error.message}{' '}
          <Button variant="link" onClick={() => mine.refetch()}>
            Retry
          </Button>
        </div>
      )}
    </div>
  )
}

function Stat({ label, value }: { label: string; value: string | number }) {
  return (
    <div className="rounded-lg border p-3">
      <div className="text-muted-foreground text-xs">{label}</div>
      <div className="text-lg font-semibold">{value}</div>
    </div>
  )
}

function Copy({ value }: { value: string }) {
  return (
    <Button
      size="sm"
      variant="outline"
      onClick={() =>
        navigator.clipboard.writeText(value).then(() => toast.success('Copied'))
      }
    >
      Copy
    </Button>
  )
}
