#!/usr/bin/env node
// Print a compact digest of recent user prompts and shell commands across
// omp, Claude Code, Codex, and Antigravity session stores.
// Usage: digest.mjs [days=7]
import { existsSync, readFileSync, readdirSync, statSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

const days = Number(process.argv[2] ?? 7);
if (!(days > 0)) throw new Error(`days must be a positive number, got ${process.argv[2]}`);
const since = Date.now() - days * 86_400_000;
const home = homedir();
const prompts = []; // [ms, harness, project, text]
const commands = new Map(); // "harness\thead" -> count

const lines = (file) =>
  readFileSync(file, "utf8").split("\n").flatMap((l) => {
    try { return l ? [JSON.parse(l)] : []; } catch { return []; }
  });
const recent = (dir, depth, ext = ".jsonl") => {
  if (!existsSync(dir)) return [];
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const p = join(dir, e.name);
    if (e.isDirectory()) return depth > 1 ? recent(p, depth - 1, ext) : [];
    return e.name.endsWith(ext) && statSync(p).mtimeMs >= since ? [p] : [];
  });
};
const project = (cwd) => (cwd ? basename(cwd) : "?");
const prompt = (ms, harness, cwd, text) => {
  text = text?.replace(/\s+/g, " ").trim();
  if (ms >= since && text) prompts.push([ms, harness, project(cwd), text.slice(0, 300)]);
};
// Count the leading command of each step on a shell line's first line. Pipe
// tails, heredoc bodies, shell keywords, and file utilities say little about
// workflows.
const SKIP = /^(awk|cat|cd|cut|date|do|done|echo|else|fi|find|for|grep|head|if|jq|ls|mkdir|nl|printf|rg|rm|sed|set|sleep|sort|tail|test|then|tr|uniq|wc|while)$/;
const shell = (harness, cmd) => {
  if (Array.isArray(cmd)) cmd = cmd.at(-1);
  for (const step of String(cmd ?? "").split("\n")[0].split(/&&|\|\||;/)) {
    const words = step.split("|")[0].trim().split(/\s+/).filter((w) => !/^\w+=/.test(w));
    if (!words[0] || SKIP.test(words[0]) || !/^[\w.~\/-]+$/.test(words[0])) continue;
    const head = words.slice(0, words[1] && /^[a-z][\w:-]*$/.test(words[1]) ? 2 : 1).join(" ");
    const key = `${harness}\t${head}`;
    commands.set(key, (commands.get(key) ?? 0) + 1);
  }
};
const text = (content) =>
  typeof content === "string" ? content
    : (content ?? []).filter((b) => b.type === "text").map((b) => b.text).join(" ");

// omp: top-level sessions only; nested directories hold subagent transcripts.
for (const file of recent(join(home, ".omp/agent/sessions"), 2)) {
  let cwd;
  for (const e of lines(file)) {
    if (e.type === "session") cwd = e.cwd;
    if (e.type !== "message") continue;
    const { role, content } = e.message;
    if (role === "user") prompt(Date.parse(e.timestamp), "omp", cwd, text(content));
    if (role === "assistant") for (const b of content ?? [])
      if (b.type === "toolCall" && b.name === "bash") shell("omp", b.arguments?.command);
  }
}

// Claude Code: top-level transcripts only; subagents live in subdirectories.
for (const file of recent(join(home, ".claude/projects"), 2)) {
  for (const e of lines(file)) {
    if (e.isSidechain || e.isMeta) continue;
    const content = e.message?.content;
    if (e.type === "user") {
      let t = text(content);
      const cmd = t.match(/<command-name>(.*?)<\/command-name>[\s\S]*?<command-args>([\s\S]*?)<\/command-args>/);
      if (cmd) t = `${cmd[1]} ${cmd[2]}`;
      else if (t.startsWith("<")) continue; // command output, caveats, and other injected text
      prompt(Date.parse(e.timestamp), "claude", e.cwd, t);
    }
    if (e.type === "assistant") for (const b of Array.isArray(content) ? content : [])
      if (b.type === "tool_use" && b.name === "Bash") shell("claude", b.input?.command);
  }
}

// Codex: rollout files under sessions/YYYY/MM/DD.
for (const file of recent(join(home, ".codex/sessions"), 4)) {
  let cwd;
  for (const { timestamp, type, payload: p } of lines(file)) {
    if (type === "session_meta") cwd = p.cwd;
    if (type === "event_msg" && p.type === "user_message") prompt(Date.parse(timestamp), "codex", cwd, p.message);
    if (type === "response_item" && p.type === "function_call" && /shell|exec/.test(p.name)) {
      try { const a = JSON.parse(p.arguments); shell("codex", a.command ?? a.cmd); } catch {}
    }
  }
}

// Antigravity: conversation steps are opaque protobuf, so read prompt history only.
const agy = join(home, ".gemini/antigravity-cli/history.jsonl");
if (existsSync(agy)) for (const e of lines(agy)) prompt(e.timestamp, "agy", e.workspace, e.display);

prompts.sort((a, b) => a[0] - b[0]);
const day = (ms) => new Date(ms).toISOString().slice(0, 10);
const seen = new Map(); // repeated prompts print once, with a count
for (const [ms, h, proj, t] of prompts) {
  const k = `${h} ${proj} ${t}`;
  seen.set(k, { first: seen.get(k)?.first ?? day(ms), n: (seen.get(k)?.n ?? 0) + 1 });
}
const byHarness = prompts.reduce((m, p) => ({ ...m, [p[1]]: (m[p[1]] ?? 0) + 1 }), {});
console.log(`# window ${day(since)}..${day(Date.now())}; prompts ${JSON.stringify(byHarness)}`);
console.log("# prompts: first-date harness project [xN] text");
for (const [k, { first, n }] of seen) console.log(`${first} ${n > 1 ? k.replace(/^(\S+ \S+) /, `$1 x${n} `) : k}`);
console.log("# top shell commands: count harness head");
for (const [k, n] of [...commands].sort((a, b) => b[1] - a[1]).slice(0, 40)) console.log(`${n} ${k.replace("\t", " ")}`);
