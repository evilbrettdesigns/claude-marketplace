import { atom, read, update } from 'claude-code'
import type { EngineInterface as Engine, Register } from 'claude-code'

import { CHALLENGE, RATIFY, boundSlug, challengePrompt, mayWrite, memoryPrompt, notePrompt, ratifyView, readAnswer, reviewQuestion, unratifiedLabel } from './model'
import type { Decision, RatifyView } from '../../types'

const view = atom({ plugin: 'decisions', key: 'ratifyView' } as const, null as RatifyView | null, { shape: 'ratify-1' })

// One row above the prompt, only while the session's log has unratified calls: the count and two buttons.
export const register: Register = on => {
  on('ui.render', { component: 'AbovePrompt' }, async ($, e, next) => {
    const current = await read($, view)
    if (!current || current.unratified.length === 0 || e.props.hasSurvey) return next(e)
    const { Box, Button, Text } = $.ui.resolve(e)
    const rest = await next(e)

    return (
      <Box flexDirection="column" paddingX={1}>
        <Box justifyContent="space-between" gap={16} alignItems="center">
          <Box gap={2} alignItems="center" flexShrink={1} minWidth={0}>
            <Text size="caption" bold dimColor>DECISIONS</Text>
            <Text size="caption">{current.slug}</Text>
          </Box>
          <Box gap={1} alignItems="center" flexShrink={0}>
            <Text size="caption" dimColor>{unratifiedLabel(current.unratified.length)}</Text>
            <Button key="decisions:ratify-all" label="✓ All" variant="primary" onPress={() => ratifyAll($, current)} />
            <Button key="decisions:review" label="Review" onPress={() => review($, current)} />
          </Box>
        </Box>
        {rest}
      </Box>
    )
  })
}

// The same rule as decisions_root in bin/decisions.sh. Whether the shared files are writable decides the
// project log, so inside a project the CLI itself answers (`mode`) rather than a second copy of its checks.
async function root($: Engine): Promise<string> {
  const custom = await $.env.get('DECISIONS_ROOT')
  if (custom) return custom
  if (await inProject($)) return `${(await $.env.get('DECISIONS_PROJECT_FILES')) || '/mnt/project-files'}/decisions`

  return `${await $.env.get('HOME')}/.claude/decisions`
}

async function inProject($: Engine): Promise<boolean> {
  if ((await $.env.get('CLAUDE_CODE_PROJECTS_SESSION')) !== '1' || (await $.env.get('DECISIONS_IN_PROJECTS')) === '0') return false
  const env = await $.process.hookEnv()
  const out = await $.process.run(['bash', `${env.CLAUDE_PLUGIN_ROOT}/bin/decisions.sh`, 'mode'], { env }).catch(() => undefined)

  return out?.exitCode === 0 && out.stdout.trim() === 'project'
}

export async function refresh($: Engine): Promise<void> {
  const sid = await $.session.id()
  const dir = await root($)
  const sessions: Record<string, string> = {}
  for (const entry of await $.fs.list(dir).catch(() => [])) {
    if (entry.kind !== 'dir') continue
    const text = await $.fs.read(`${dir}/${entry.name}/sessions`).catch(() => undefined)
    if (text !== undefined) sessions[entry.name] = text
  }
  const slug = boundSlug(sessions, sid)
  let next: RatifyView | null = null
  if (slug && mayWrite(await $.fs.read(`${dir}/${slug}/writers`).catch(() => undefined), sid)) {
    next = ratifyView(slug, await $.fs.read(`${dir}/${slug}/decisions.jsonl`).catch(() => ''))
  }
  await update($, view, () => next)
}

// Runs `decisions.sh ratify` as this session, by the name git knows the person by, and toasts the outcome.
async function ratifyOne($: Engine, slug: string, d: Decision): Promise<boolean> {
  const env = await $.process.hookEnv()
  const cli = `${env.CLAUDE_PLUGIN_ROOT}/bin/decisions.sh`
  const who = (await $.process.run(['git', 'config', 'user.name']).catch(() => undefined))?.stdout.trim() || 'user'
  const out = await $.process.run(['bash', cli, 'ratify', slug, d.id, '--by', who], { env }).catch(err => ({ exitCode: 1, stdout: '', stderr: String(err) }))
  $.ui.toast(out.exitCode === 0 ? `Ratified ${d.id} by ${who}.` : `Could not ratify ${d.id}: ${out.stderr.trim() || out.stdout.trim()}`)

  return out.exitCode === 0
}

// Inside a project, threads see the decisions through the coordinator's decisions.md memory file, so a
// ratification from the row asks Claude to rewrite it, as /decisions:ratify does.
async function afterRatify($: Engine, ids: string[]): Promise<void> {
  if (ids.length > 0 && (await inProject($))) await $.prompt.submit({ text: memoryPrompt(ids) })
}

async function ratifyAll($: Engine, v: RatifyView): Promise<void> {
  const done: string[] = []
  for (const d of v.unratified) if (await ratifyOne($, v.slug, d)) done.push(d.id)
  await afterRatify($, done)
  await refresh($)
}

let reviewing = false

// Walks the unratified calls one AskUserQuestion at a time. The dialog's own Skip button (no answer, or a
// dismissed dialog) leaves that call unratified and moves on; nothing reaches Claude for it.
// Challenge or a typed note hands that call to Claude and ends the review, so the conversation can take it up.
async function review($: Engine, v: RatifyView): Promise<void> {
  if (reviewing) return
  reviewing = true
  const done: string[] = []
  try {
    for (const [i, d] of v.unratified.entries()) {
      let answer: string | undefined
      try {
        answer = await $.ui.ask(reviewQuestion(d, v.replaced[d.supersedes], i, v.unratified.length), { header: d.id, options: [RATIFY, CHALLENGE] })
      } catch {
        answer = undefined
      }
      const a = readAnswer(answer)
      if (a.kind === 'ratify' && (await ratifyOne($, v.slug, d))) done.push(d.id)
      if (a.kind === 'challenge' || a.kind === 'note') {
        // One turn for Claude: the call to take up, plus the memory refresh for any ratified before it.
        const text = a.kind === 'challenge' ? challengePrompt(d) : notePrompt(d, a.text)
        const memory = done.length > 0 && (await inProject($)) ? `\n\n${memoryPrompt(done)}` : ''
        done.length = 0
        await $.prompt.submit({ text: text + memory })
        break
      }
    }
  } finally {
    reviewing = false
    await afterRatify($, done).catch(() => undefined)
    await refresh($)
  }
}
