import { readFileSync, writeFileSync, existsSync, mkdirSync } from 'node:fs';
import { dirname } from 'node:path';
import yaml from 'js-yaml';
import { log } from './logging.js';
const STATE_PATH = 'specs/state.yaml';

// Load state.yaml, set `handoff`, dump it back. A real parse keeps every other
// top-level key and any handoff keys this skill does not own (open_decisions…);
// a state file that does not parse is left untouched rather than rewritten.
export function writeGrillMeHandoff(ctx = {}, statePath = STATE_PATH) {
  try {
    const d = dirname(statePath); if (!existsSync(d)) mkdirSync(d, { recursive: true });
    const state = existsSync(statePath) ? (yaml.load(readFileSync(statePath, 'utf8')) ?? {}) : {};
    if (typeof state !== 'object' || Array.isArray(state)) throw new Error(`${statePath} is not a YAML mapping`);
    const prev = state.handoff && typeof state.handoff === 'object' ? state.handoff : {};
    const handoff = {
      ...prev,
      last_step_completed: `extract-design completed. DESIGN_LATEST.md written with ${ctx.tokenCount || '?'} tokens, ${ctx.componentCount || '?'} components. ${ctx.uncertainCount || 0} uncertain decisions flagged.`,
      required_reading: ['specs/tech-architecture/DESIGN_LATEST.md'],
      next_skill: 'grill-me',
    };
    const uncertain = ctx.uncertainDecisions || [];
    if (uncertain.length) handoff.uncertain_decisions = uncertain;
    else delete handoff.uncertain_decisions;
    state.handoff = handoff;
    writeFileSync(statePath, yaml.dump(state, { lineWidth: -1 }), 'utf8');
    log.info('handoff-written', { nextSkill: 'grill-me' });
  } catch (e) { log.warn('handoff-failed', { error: e.message }); }
}
