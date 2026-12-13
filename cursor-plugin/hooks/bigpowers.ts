// bigpowers Cursor plugin — hook entry point for every registered event.
//
// Toggle per project (state in ~/.cursor/bigpowers-state.json, independent of omp):
//   type "/bigpowers on|off|status" in the Agents chat (the prompt is intercepted, never sent), or
//   run `bun <plugin>/hooks/bigpowers.ts on|off|status [dir]` in a terminal.
// Windows with no folder open are always off.
//
// When on: phase/epic/story context, "skill first" gate, phase gate, branch gate, the package's
// hooks/pre-tool-use.sh for git and files, and a state.yaml follow-up on stop.
import { appendFileSync, existsSync, mkdirSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { basename, dirname, isAbsolute, join, relative, resolve, sep } from "node:path";
import { detectPhase, PACKAGE_ROOT, PHASES, shellWriteTargets, skillReadIn, skillsIn, type Detection } from "./phase.ts";

const STORE = join(homedir(), ".cursor", "bigpowers-state.json");
const RUN_DIR = join(tmpdir(), "cursor-bigpowers");
const HOOK = join(PACKAGE_ROOT, "hooks", "pre-tool-use.sh");
const SKILLS_DIR = join(PACKAGE_ROOT, "skills");
const ROOT_DOCS = new Set(["CLAUDE.md", "AGENTS.md", "CONVENTIONS.md"]);
const STATE_FOLLOWUP =
	"[bigpowers] Incomplete rite: this prompt changed code but did not update specs/state.yaml. Read the session-state skill and update specs/state.yaml (handoff.last_step_completed, handoff.next_skill, epic_cycle/bug_cycle, active_epic_id/active_story_id, project_cycle.current_phase) and specs/execution-status.yaml. Change nothing else.";

type Json = Record<string, any>;
interface Repo { top: string; main: string }
interface Turn { skills: string[]; codeChanged: boolean; stateTouched: boolean }
interface Target { rel: string; top: string }

// ---------- git / project ----------

function git(dir: string, args: string[]): string | null {
	const r = Bun.spawnSync(["git", "-C", dir, ...args], { stdout: "pipe", stderr: "ignore" });
	return r.exitCode === 0 ? r.stdout.toString().trim() : null;
}

function repoOf(dir: string): Repo | null {
	const out = git(dir, ["rev-parse", "--path-format=absolute", "--show-toplevel", "--git-common-dir"]);
	if (!out) return null;
	const [top, common] = out.split("\n");
	return { top, main: basename(common) === ".git" ? dirname(common) : top };
}

function projectOf(dir: string): Repo {
	const real = realpathSync(dir);
	return repoOf(real) ?? { top: real, main: real };
}

/** Workspace root of the session; null in a window with no folder open. */
function projectFor(input: Json): Repo | null {
	const dir = input.workspace_roots?.[0];
	return dir ? projectOf(dir) : null;
}

function existingDir(p: string): string {
	let d = dirname(p);
	while (!existsSync(d) && dirname(d) !== d) d = dirname(d);
	return d;
}

/** Path relative to the worktree that holds it, when that worktree belongs to the project. */
function projectRel(path: string, project: Repo): Target | null {
	const dir = existingDir(path);
	const abs = join(realpathSync(dir), relative(dir, path));
	const repo = repoOf(dir);
	const top = repo ? (repo.main === project.main ? repo.top : null) : project.top;
	if (!top) return null;
	const rel = relative(top, abs);
	return rel.startsWith("..") || isAbsolute(rel) ? null : { rel, top };
}

const isSpecs = (rel: string) => rel === "specs" || rel.startsWith(`specs${sep}`);

// ---------- persistent toggle ----------

function loadStore(): Record<string, boolean> {
	try {
		return JSON.parse(readFileSync(STORE, "utf8")).projects ?? {};
	} catch {
		return {};
	}
}

function setEnabled(project: Repo, on: boolean): void {
	const projects = loadStore();
	if (on) projects[project.main] = true;
	else delete projects[project.main];
	mkdirSync(dirname(STORE), { recursive: true });
	writeFileSync(STORE, `${JSON.stringify({ projects }, null, 2)}\n`);
}

const isOn = (project: Repo | null): project is Repo => project !== null && loadStore()[project.main] === true;

// ---------- conversation log ----------
// Append-only, one event per line, so concurrent hooks never overwrite each other.
// "skill <name>" lasts for the conversation; "code|state <generation>" for one prompt.

const logPath = (input: Json) => join(RUN_DIR, `${input.conversation_id ?? "default"}.log`);

function record(input: Json, kind: "skill" | "code" | "state", values: string[]): void {
	if (values.length === 0) return;
	mkdirSync(RUN_DIR, { recursive: true });
	appendFileSync(logPath(input), values.map(v => `${kind} ${v}\n`).join(""));
}

function loadTurn(input: Json): Turn {
	let lines: string[] = [];
	try {
		lines = readFileSync(logPath(input), "utf8").split("\n");
	} catch {}
	const gen = input.generation_id ?? "";
	return {
		skills: lines.filter(l => l.startsWith("skill ")).map(l => l.slice(6)),
		codeChanged: lines.includes(`code ${gen}`),
		stateTouched: lines.includes(`state ${gen}`),
	};
}

// ---------- prompt context ----------

function phaseLine(det: Detection): string {
	const phase = det.phase ? `${det.phase} (${PHASES.indexOf(det.phase) + 1}/6)` : "not initialized";
	const parts = [det.epic && `epic ${det.epic.id}${det.epic.title ? ` ${det.epic.title}` : ""}`,
		det.story && `story ${det.story.id}${det.story.title ? ` ${det.story.title}` : ""}`, ...det.detail].filter(Boolean);
	return `Detected lifecycle phase: ${phase} — ${det.source}.${parts.length ? ` Active: ${parts.join(" · ")}.` : ""}`;
}

function bigpowersBlock(project: Repo): string {
	const det = detectPhase(project.top);
	return [
		'<bigpowers mode="on">',
		`Project root: ${project.top}. ${phaseLine(det)}`,
		`Bigpowers skills live in ${SKILLS_DIR}/<name>/SKILL.md. Next skill per specs: ${det.nextSkill ?? "survey-context"}.`,
		"1. Skill first: read the SKILL.md of the bigpowers skill that owns this prompt before acting, and keep following the skills you already read in this conversation. Until one is read in this conversation, Write/Delete inside the project and Shell are blocked.",
		"2. Phase gates: Discover → Elaborate → Plan → Build → Verify → Release. Before Build only specs/ (and root CLAUDE.md, AGENTS.md, CONVENTIONS.md) may change; advance via specs/state.yaml project_cycle.current_phase.",
		"3. From Build on, code outside specs/ changes only on a feature branch (kickoff-branch), never on main/master.",
		"4. After every step update specs/state.yaml (session-state skill) and specs/execution-status.yaml.",
		"5. Commits: Conventional Commits, subject ≤ 72 chars, no Co-authored-by. Hook blocks are final.",
		"</bigpowers>",
	].join("\n");
}

function statusText(project: Repo): string {
	if (!isOn(project)) return `bigpowers OFF em ${project.main}`;
	return `bigpowers ON em ${project.main}\n${phaseLine(detectPhase(project.top))}`;
}

// ---------- event handlers ----------

function toggleCommand(prompt: string, project: Repo | null): Json | null {
	const m = /^\/bigpowers(?:\s+(on|off|status))?\s*$/i.exec(prompt.trim());
	if (!m) return null;
	if (!project) return { continue: false, user_message: "bigpowers: no project folder is open in this window — open a project first." };
	const arg = (m[1] ?? "status").toLowerCase();
	if (arg !== "status") setEnabled(project, arg === "on");
	return { continue: false, user_message: statusText(project) };
}

function onSubmit(input: Json): Json {
	const project = projectFor(input);
	const toggled = toggleCommand(input.prompt ?? "", project);
	if (toggled) return toggled;
	if (!isOn(project)) return { continue: true };
	record(input, "skill", skillsIn(input.prompt ?? ""));
	return { continue: true, additional_context: bigpowersBlock(project) };
}

function onSessionStart(input: Json): Json {
	const project = projectFor(input);
	return isOn(project) ? { additional_context: bigpowersBlock(project) } : {};
}

/** Files a Write/Delete or a Shell command will change. */
function writeTargets(input: Json): string[] {
	const ti = input.tool_input ?? {};
	if (input.tool_name === "Shell") return shellWriteTargets(ti.command ?? "");
	return ti.file_path ? [ti.file_path] : [];
}

function toolCwd(input: Json, project: Repo): string {
	return input.tool_input?.cwd || input.tool_input?.working_directory || input.cwd || project.top;
}

function projectTargets(input: Json, project: Repo): Target[] {
	const cwd = toolCwd(input, project);
	return writeTargets(input).map(p => projectRel(resolve(cwd, p), project)).filter((t): t is Target => t !== null);
}

function onPostTool(input: Json): Json {
	const project = projectFor(input);
	if (!isOn(project)) return {};
	const ti = input.tool_input ?? {};
	if (input.tool_name === "Read") record(input, "skill", skillsIn(ti.file_path ?? ""));
	if (input.tool_name === "Shell") record(input, "skill", skillReadIn(ti.command ?? ""));
	const rels = projectTargets(input, project).map(t => t.rel);
	const gen = [input.generation_id ?? ""];
	if (rels.includes(join("specs", "state.yaml"))) record(input, "state", gen);
	if (rels.some(r => !isSpecs(r))) record(input, "code", gen);
	return {};
}

const deny = (reason: string): Json => ({ permission: "deny", user_message: reason, agent_message: reason });

async function runPackageHook(payload: Json, cwd: string): Promise<string | null> {
	if (!existsSync(HOOK)) return null;
	const proc = Bun.spawn(["bash", HOOK], {
		cwd, stdin: new TextEncoder().encode(JSON.stringify({ ...payload, cwd })),
		stdout: "ignore", stderr: "pipe", env: { ...process.env, GIT_GUARDRAILS_MODE: "claude" },
	});
	const [code, err] = await Promise.all([proc.exited, new Response(proc.stderr).text()]);
	return code === 0 ? null : `[bigpowers] ${err.trim() || `hook blocked the call (exit ${code}).`}`;
}

function gateTarget(t: Target, det: Detection): string | null {
	if (isSpecs(t.rel) || ROOT_DOCS.has(t.rel)) return null;
	if (det.phase === null || PHASES.indexOf(det.phase) < PHASES.indexOf("Build")) {
		return `[bigpowers] Phase ${det.phase ?? "not started"}: change to "${t.rel}" blocked. Before Build only specs/ (and ${[...ROOT_DOCS].join(", ")}) may change. Finish Plan and advance specs/state.yaml, or type /bigpowers off.`;
	}
	const branch = git(t.top, ["symbolic-ref", "--short", "-q", "HEAD"]);
	if (branch !== "main" && branch !== "master") return null;
	return `[bigpowers] "${t.rel}" blocked: ${t.top} is on '${branch}'. Code changes only on a feature branch — use the kickoff-branch skill.`;
}

function skillGate(input: Json, targets: Target[]): string | null {
	const shell = input.tool_name === "Shell";
	if (loadTurn(input).skills.length > 0 || skillReadIn(input.tool_input?.command ?? "").length > 0) return null;
	if (!shell && targets.length === 0) return null;
	return `[bigpowers] No bigpowers skill read in this conversation — ${input.tool_name} blocked. Read ${SKILLS_DIR}/<skill>/SKILL.md first (unsure → survey-context), then retry.`;
}

async function fileAndGitGates(input: Json, project: Repo, targets: Target[]): Promise<string | null> {
	const det = detectPhase(project.top);
	const shell = input.tool_name === "Shell";
	for (const t of targets) {
		const reason = gateTarget(t, det) ?? (shell ? null : await runPackageHook({ file_path: t.rel }, t.top));
		if (reason) return reason;
	}
	const command: string = input.tool_input?.command ?? "";
	return shell && /\bgit\b/.test(command) ? runPackageHook({ command }, toolCwd(input, project)) : null;
}

async function onPreTool(input: Json): Promise<Json> {
	const project = projectFor(input);
	if (!isOn(project)) return { permission: "allow" };
	const targets = projectTargets(input, project);
	const reason = skillGate(input, targets) ?? (await fileAndGitGates(input, project, targets));
	return reason ? deny(reason) : { permission: "allow" };
}

function onStop(input: Json): Json {
	const project = projectFor(input);
	const turn = loadTurn(input);
	const due = isOn(project) && input.status === "completed" && input.loop_count === 0 && turn.codeChanged && !turn.stateTouched;
	return due ? { followup_message: STATE_FOLLOWUP } : {};
}

// ---------- entry ----------

const HANDLERS: Record<string, (input: Json) => Json | Promise<Json>> = {
	beforeSubmitPrompt: onSubmit,
	sessionStart: onSessionStart,
	preToolUse: onPreTool,
	postToolUse: onPostTool,
	stop: onStop,
};

function cli([arg, dir = process.cwd()]: string[]): void {
	const project = projectOf(resolve(dir));
	if (arg === "on" || arg === "off") setEnabled(project, arg === "on");
	else if (arg !== "status") throw new Error(`usage: bigpowers.ts on|off|status [dir] (got "${arg}")`);
	console.log(statusText(project));
}

async function main(): Promise<void> {
	if (process.argv.length > 2) return cli(process.argv.slice(2));
	const input = JSON.parse((await Bun.stdin.text()) || "{}") as Json;
	const handler = HANDLERS[input.hook_event_name];
	process.stdout.write(`${JSON.stringify(handler ? await handler(input) : {})}\n`);
}

await main();
