// bigpowers Cursor plugin — lifecycle phase detection and path heuristics.
// Copied from the omp extension (~/.omp/agent/extensions/bigpowers.ts) so the plugin runs without omp.
// Keep both copies in sync when the detection rules change.
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const HOME = homedir();
const PACKAGE_CANDIDATES = [
	join(HOME, ".pi", "agent", "git", "github.com", "davidschejtman", "bigpowers"),
	join(HOME, ".pi", "agent", "npm", "node_modules", "bigpowers"),
	join(HOME, "dev", "bigpowers"),
];

/** Installed bigpowers package (skills/ and hooks/pre-tool-use.sh). BIGPOWERS_HOME wins. */
export const PACKAGE_ROOT =
	process.env.BIGPOWERS_HOME ?? PACKAGE_CANDIDATES.find(d => existsSync(join(d, "skills"))) ?? PACKAGE_CANDIDATES[0];

export const PHASES = ["Discover", "Elaborate", "Plan", "Build", "Verify", "Release"] as const;
export type Phase = (typeof PHASES)[number];

// Skill → phase: mirrors bigpowers-mcp/src/lib/phase-map.ts.
const SKILL_PHASE: Record<string, Phase> = {
	"survey-context": "Discover", "research-first": "Discover", "search-skills": "Discover",
	"using-bigpowers": "Discover", "map-codebase": "Discover", "elaborate-spec": "Discover",
	"model-domain": "Elaborate", "define-language": "Elaborate", "grill-me": "Elaborate",
	"grill-with-docs": "Elaborate", "deepen-architecture": "Elaborate", "design-interface": "Elaborate",
	"define-success": "Elaborate",
	"scope-work": "Plan", "slice-tasks": "Plan", "plan-work": "Plan", "plan-release": "Plan",
	"plan-refactor": "Plan", "assess-impact": "Plan", "change-request": "Plan", "run-planning": "Plan",
	"seed-conventions": "Plan", "plan-tests": "Plan",
	"develop-tdd": "Build", "kickoff-branch": "Build", "execute-plan": "Build", "build-epic": "Build",
	"spike-prototype": "Build", "craft-skill": "Build", "quick-fix": "Build", "setup-environment": "Build",
	"wire-observability": "Build", "wire-ci": "Build", "publish-package": "Build", "align-grid": "Build",
	"orchestrate-project": "Build", "guard-git": "Build", "hook-commits": "Build", "deploy": "Build",
	"smoke-test": "Build", "validate-contracts": "Build",
	"verify-work": "Verify", "validate-fix": "Verify", "audit-code": "Verify", "enforce-first": "Verify",
	"run-evals": "Verify", "investigate-bug": "Verify", "diagnose-root": "Verify", "fix-bug": "Verify",
	"inspect-quality": "Verify", "request-review": "Verify", "respond-review": "Verify",
	"trace-requirement": "Verify", "gate-trace": "Verify", "security-review": "Verify",
	"release-branch": "Release", "commit-message": "Release",
};

const PLANNING_STEPS = ["survey-context", "scope-work", "research-first", "elaborate-spec", "plan-release", "slice-tasks"];

export interface Ref { id: string; title: string | null }
export interface Detection {
	phase: Phase | null;
	epic: Ref | null;
	story: Ref | null;
	detail: string[];
	nextSkill: string | null;
	source: string;
}

type Yaml = Record<string, any>;

function readYaml(path: string): Yaml | null {
	if (!existsSync(path)) return null;
	try {
		const data = Bun.YAML.parse(readFileSync(path, "utf8"));
		return data && typeof data === "object" ? (data as Yaml) : null;
	} catch {
		return null;
	}
}

function str(v: unknown): string | null {
	if (typeof v === "number") return String(v);
	return typeof v === "string" && v.trim() ? v.trim() : null;
}

/** epic_cycle.current_step is a number (build-epic, 1..8) or a skill name (session-state). */
function phaseOfStep(step: string | null): Phase {
	if (!step) return "Build";
	if (SKILL_PHASE[step]) return SKILL_PHASE[step];
	const n = Number(step);
	return Number.isInteger(n) && n >= 7 ? "Verify" : "Build";
}

function findEpicCapsule(specs: string, epicId: string): Yaml | null {
	try {
		const name = readdirSync(join(specs, "epics")).find(n => n === epicId || n.startsWith(`${epicId}-`));
		return name ? readYaml(join(specs, "epics", name, "epic.yaml")) : null;
	} catch {
		return null;
	}
}

/** Story status: execution-status.yaml stories.<id>.status (build-epic) or development_status.<id>. */
function storyStatuses(specs: string): Record<string, string> {
	const exec = readYaml(join(specs, "execution-status.yaml")) ?? {};
	const out: Record<string, string> = {};
	for (const [id, v] of Object.entries<any>(exec.development_status ?? {})) if (str(v)) out[id] = str(v)!;
	for (const [id, v] of Object.entries<any>(exec.stories ?? {})) {
		const s = str(v?.status) ?? str(v);
		if (s) out[id] = s;
	}
	return out;
}

function activeStoryId(specs: string, state: Yaml, epicId: string): string | null {
	const explicit = str(state.active_story_id) ?? str(state.active_story) ?? str(state.active?.story);
	if (explicit) return explicit;
	const statuses = storyStatuses(specs);
	return Object.keys(statuses).find(k => k.startsWith(`${epicId}s`) && statuses[k] === "in_progress") ?? null;
}

function detectWork(specs: string, state: Yaml): { epic: Ref | null; story: Ref | null } {
	const storyHint = str(state.active_story_id) ?? str(state.active_story);
	const epicId = str(state.active_epic_id) ?? str(state.active_epic) ?? str(state.active?.epic) ?? storyHint?.match(/^(e\d+)s\d+/i)?.[1] ?? null;
	if (!epicId) return { epic: null, story: null };
	const storyId = activeStoryId(specs, state, epicId);
	const capsule = findEpicCapsule(specs, epicId);
	const stories: Yaml[] = Array.isArray(capsule?.stories) ? capsule.stories : [];
	return {
		epic: { id: epicId, title: str(capsule?.title) },
		story: storyId ? { id: storyId, title: str(stories.find(s => s?.id === storyId)?.title) } : null,
	};
}

function flowPhase(state: Yaml, step: string | null): Phase | null {
	const flow = str(state.active_flow);
	if (flow === "build_epic" || flow === "execute") return phaseOfStep(step);
	return flow === "fix_bug" ? "Verify" : null;
}

/** project_cycle.current_phase (1–6) wins unless an active build/bug flow is further along. */
function cyclePhase(state: Yaml, fromFlow: Phase | null): Phase | null {
	const cp = Number(state.project_cycle?.current_phase);
	if (!Number.isInteger(cp) || cp < 1 || cp > PHASES.length) return null;
	const phase = PHASES[cp - 1];
	return !fromFlow || PHASES.indexOf(phase) >= PHASES.indexOf(fromFlow) ? phase : null;
}

function planningPhase(specs: string, base: Detection): Detection {
	const workflows = readYaml(join(specs, "planning-status.yaml"))?.workflows ?? {};
	const pending = PLANNING_STEPS.find(skill => workflows[skill]?.status === "pending");
	if (!pending) return { ...base, phase: "Plan", source: "planning-status.yaml (checklist complete)" };
	return { phase: SKILL_PHASE[pending], epic: null, story: null, detail: [pending], nextSkill: base.nextSkill ?? pending, source: "planning-status.yaml" };
}

function artifactPhase(specs: string, base: Detection): Detection {
	const hasScope = ["product", "requirements"].some(d => existsSync(join(specs, d, "SCOPE_LATEST.yaml")));
	if (!hasScope) return { ...base, phase: "Discover", source: "no SCOPE_LATEST.yaml" };
	const plan = readYaml(join(specs, "release-plan.yaml"));
	if (!plan) return { ...base, phase: "Elaborate", source: "SCOPE without release-plan.yaml" };
	const statuses = Object.values(storyStatuses(specs));
	if (statuses.length === 0 || statuses.some(s => s !== "done")) {
		return { ...base, phase: statuses.length ? "Build" : "Plan", source: "execution-status.yaml" };
	}
	return { ...base, phase: plan.release?.status === "released" ? "Release" : "Verify", source: "all stories done" };
}

function bugDetection(state: Yaml, base: Detection): Detection {
	const bug = str(state.active_bug_id) ?? str(state.active?.bug);
	const bugStep = str(state.bug_cycle?.current_step);
	return { ...base, detail: [bug ?? "bug", ...(bugStep ? [bugStep] : [])], phase: "Verify", source: "state.yaml active_flow=fix_bug" };
}

export function detectPhase(root: string): Detection {
	const specs = join(root, "specs");
	if (!existsSync(specs)) return { phase: null, epic: null, story: null, detail: ["no specs/"], nextSkill: "survey-context", source: "specs/ missing" };
	const state = readYaml(join(specs, "state.yaml")) ?? {};
	const step = str(state.epic_cycle?.current_step);
	const nextSkill = str(state.handoff?.next_skill) ?? str(state.epic_cycle?.next_skill);
	const detail = step ? [Number.isInteger(Number(step)) ? `step ${step}/8` : step] : [];
	const base: Detection = { ...detectWork(specs, state), detail, nextSkill, phase: null, source: "" };
	const flow = str(state.active_flow);
	const fromFlow = flowPhase(state, step);
	const fromCycle = cyclePhase(state, fromFlow);
	if (fromCycle) return { ...base, phase: fromCycle, source: "state.yaml project_cycle.current_phase" };
	if (flow === "fix_bug") return bugDetection(state, base);
	if (fromFlow) return { ...base, phase: fromFlow, source: `state.yaml active_flow=${flow}` };
	if (flow === "planning") return planningPhase(specs, base);
	if (nextSkill && SKILL_PHASE[nextSkill]) return { ...base, phase: SKILL_PHASE[nextSkill], source: `handoff.next_skill=${nextSkill}` };
	return artifactPhase(specs, base);
}

// ---------- skills and shell heuristics ----------

let skillNames: Set<string> | null = null;
function bigpowersSkills(): Set<string> {
	if (skillNames) return skillNames;
	try {
		const dir = join(PACKAGE_ROOT, "skills");
		skillNames = new Set(readdirSync(dir).filter(d => existsSync(join(dir, d, "SKILL.md"))));
	} catch {
		skillNames = new Set(Object.keys(SKILL_PHASE));
	}
	return skillNames;
}

/** bigpowers skills named as skill://<name> or …/skills/<name>/*.md in a text. */
export function skillsIn(text: string): string[] {
	const known = bigpowersSkills();
	const found = new Set<string>();
	for (const m of text.matchAll(/skill:\/\/([a-z0-9-]+)|\/skills\/([a-z0-9-]+)\/[^\s'"`]*\.md\b/g)) {
		const name = m[1] ?? m[2];
		if (known.has(name)) found.add(name);
	}
	return [...found];
}

/** A plain `cat|head|tail|less|bat|sed -n X` of one skill file, with nothing else in the command. */
export function skillReadIn(command: string): string[] {
	const m = /^\s*(?:cat|head|tail|less|bat|sed\s+-n\s+\S+)\s+(?:-\S+\s+)*["']?([^\s;&|<>()"']*\/skills\/[a-z0-9-]+\/[^\s;&|<>()"']*\.md)["']?\s*$/.exec(command);
	return m ? skillsIn(m[1]) : [];
}

/** Files a shell command writes (>, >>, tee, sed -i, perl -pi). Heuristic; /dev/* and "=…" excluded. */
export function shellWriteTargets(command: string): string[] {
	const out: string[] = [];
	const add = (p: string | undefined) => {
		const clean = p?.replace(/^["']|["']$/g, "");
		if (clean && /^[\w./~-]/.test(clean) && !clean.startsWith("/dev/")) out.push(clean);
	};
	for (const m of command.matchAll(/(?:^|[^<>&0-9-])>>?\|?\s*([^\s;&|<>()]+)/g)) add(m[1]);
	for (const m of command.matchAll(/\btee\s+(?:-a\s+)?([^\s;&|<>()]+)/g)) add(m[1]);
	for (const m of command.matchAll(/\b(?:sed\s+(?:-[a-zA-Z]*i\S*|--in-place\S*)|perl\s+-\S*i\S*)\s+(?:-e\s+)?(?:'[^']*'|"[^"]*"|\S+)\s+([^\s;&|<>()]+)/g)) add(m[1]);
	return out;
}
