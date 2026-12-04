import dynamic from 'next/dynamic'
import { Sprout } from 'lucide-react'
import type { PluginManifest } from '@/lib/plugins/types'

const tree: PluginManifest = {
  id: 'tree',
  name: 'Skill Tree',
  description: 'A 3D tree per person that grows from the work they ship.',
  longDescription:
    'Every label is a skill and every task a lead marks Done grows that ' +
    'branch. Leaves are tasks, fruit is mastery, grass is your streak, and ' +
    'the tree goes through autumn and winter when you stay away. Pairs with ' +
    'the Backstage phone app: private habit flowers, a team garden, and ' +
    'share cards with a QR link to your public tree.',
  version: '0.1.0',
  author: 'Backstage',
  group: 'Team',
  icon: Sprout,
  nav: { label: 'Skill Tree', hint: 'Your skills, grown from shipped work.' },
  Panel: dynamic(() => import('./Panel')),
  presets: ['team', 'full']
}

export default tree
