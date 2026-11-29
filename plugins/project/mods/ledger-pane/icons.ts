// Row icons. Desktop, mobile and the editor draw the SVG; the terminal, which has no Svg element, draws the glyph.
// One mid-gray stroke reads on light and dark backgrounds; status icons carry their own color.
const svg = (body: string, color = '#8a8f98') =>
  `<svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="${color}" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">${body}</svg>`

export type IconName = 'file' | 'decision' | 'unratified' | 'question' | 'waiting' | 'working' | 'review' | 'done' | 'other' | 'sublead' | 'ledger'

export const ICONS: Record<IconName, { glyph: string; alt: string; svg: string }> = {
  file: { glyph: '▤', alt: 'File', svg: svg('<path d="M4 1.75h5l3 3v9.5H4z"/><path d="M9 1.75v3h3"/>') },
  decision: { glyph: '◆', alt: 'Decision', svg: svg('<path d="M8 2l6 6-6 6-6-6z"/>') },
  unratified: { glyph: '⚑', alt: 'Unratified', svg: svg('<path d="M3.5 14V2.5"/><path d="M3.5 3h8l-2 3 2 3h-8"/>', '#d29922') },
  question: { glyph: '?', alt: 'Open question', svg: svg('<circle cx="8" cy="8" r="6.25"/><path d="M6.2 6.2a1.9 1.9 0 1 1 2.6 1.75c-.5.2-.8.6-.8 1.1v.4"/><path d="M8 11.6v.1"/>') },
  waiting: { glyph: '●', alt: 'Waiting on you', svg: svg('<circle cx="8" cy="8" r="6.25"/><path d="M8 4.5V8l2.25 1.5"/>', '#d29922') },
  working: { glyph: '◐', alt: 'Working', svg: svg('<circle cx="8" cy="8" r="6.25"/><path d="M8 1.75a6.25 6.25 0 0 1 0 12.5z" fill="#3b82f6" stroke="none"/>', '#3b82f6') },
  review: { glyph: '◉', alt: 'Ready for review', svg: svg('<path d="M1.5 8s2.4-4.5 6.5-4.5S14.5 8 14.5 8 12.1 12.5 8 12.5 1.5 8 1.5 8z"/><circle cx="8" cy="8" r="1.75"/>', '#8b5cf6') },
  done: { glyph: '✓', alt: 'Done', svg: svg('<circle cx="8" cy="8" r="6.25"/><path d="M5.25 8.25l1.9 1.9 3.6-3.9"/>', '#22a06b') },
  other: { glyph: '○', alt: 'Other state', svg: svg('<circle cx="8" cy="8" r="6.25"/>') },
  sublead: { glyph: '⑂', alt: 'Sub-lead', svg: svg('<circle cx="4.5" cy="3.5" r="1.5"/><circle cx="4.5" cy="12.5" r="1.5"/><circle cx="11.5" cy="6" r="1.5"/><path d="M4.5 5v6M11.5 7.5c0 2.5-7 1.5-7 3.5"/>') },
  ledger: { glyph: '▣', alt: 'Ledger', svg: svg('<rect x="2.5" y="2" width="11" height="12" rx="1.5"/><path d="M5.5 5.5h5M5.5 8h5M5.5 10.5h3"/>') },
}

export const STATE_ICON: Record<string, IconName> = { waiting: 'waiting', running: 'working', '': 'working', review: 'review', done: 'done' }
