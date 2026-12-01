export type Decision = { id: string; date: string; kind: string; decision: string; why: string; accountable: string; supersedes: string }

// What the ratify row shows: the session's log and its unratified calls.
export type RatifyView = {
  slug: string
  unratified: Decision[]
  // The decision text each unratified call replaces, by ID.
  replaced: Record<string, string>
}

declare module 'claude-code' {
  interface PluginState {
    'decisions': { ratifyView: Shaped<RatifyView | null> }
  }
}
