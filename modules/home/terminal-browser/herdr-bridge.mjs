#!/usr/bin/env node
// Unix-socket backend implementing terminal-browser's TERMINAL_BROWSER_TERMINAL_SOCKET
// protocol (v1) for Herdr.app 0.1.x (herdr-app + herdr-core).
import { execFile } from "node:child_process";
import fs from "node:fs";
import net from "node:net";
import os from "node:os";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { promisify } from "node:util";

const execFileAsync = promisify(execFile);

const FRAME_HEADER = 9;
const FRAME_DATA = 0;
const FRAME_CLOSE = 2;
const MAX_FRAME_BYTES = 16 << 20;
const TIMEOUT_MS = 5_000;

const SPLIT_PLAN = {
  right: { native: "right", swap: null },
  left: { native: "right", swap: "left" },
  down: { native: "down", swap: null },
  up: { native: "down", swap: "up" },
};

const METHODS = ["getCurrentPane", "split", "listPanes", "sendText", "pasteKey", "focusPane"];

// --- Pure helpers ---

export function encodeFrame(channel, kind, payload) {
  const body = Buffer.isBuffer(payload) ? payload : Buffer.from(payload, "utf8");
  const header = Buffer.alloc(FRAME_HEADER);
  header.writeUInt32LE(channel, 0);
  header.writeUInt8(kind, 4);
  header.writeUInt32LE(body.length, 5);
  return Buffer.concat([header, body]);
}

export function decodeFrames(buffer) {
  const frames = [];
  let offset = 0;
  while (buffer.length - offset >= FRAME_HEADER) {
    const channel = buffer.readUInt32LE(offset);
    const kind = buffer.readUInt8(offset + 4);
    const len = buffer.readUInt32LE(offset + 5);
    if (len > MAX_FRAME_BYTES) throw new Error(`herdr-core frame exceeds limit (${len} bytes)`);
    if (buffer.length - offset < FRAME_HEADER + len) break;
    frames.push({ channel, kind, payload: buffer.subarray(offset + FRAME_HEADER, offset + FRAME_HEADER + len) });
    offset += FRAME_HEADER + len;
  }
  return { frames, rest: buffer.subarray(offset) };
}

export function bracketedPaste(text) {
  return `\x1b[200~${text.replaceAll("\x1b[201~", "")}\x1b[201~`;
}

export function parsePsTable(output) {
  const byPid = new Map();
  const argsByTty = new Map();
  for (const raw of output.split("\n")) {
    const match = raw.trim().match(/^(\d+)\s+(\d+)\s+(\S+)\s+(.*)$/);
    if (!match) continue;
    const pid = Number(match[1]);
    const ppid = Number(match[2]);
    const tty = !match[3].startsWith("?") ? `/dev/${match[3]}` : null;
    const args = match[4].trim();
    byPid.set(pid, { pid, ppid, tty, args });
    if (tty && args) {
      const list = argsByTty.get(tty);
      if (list) list.push(args);
      else argsByTty.set(tty, [args]);
    }
  }
  return { byPid, argsByTty };
}

export function joinPanes(herdrLs, hcTerminals, psTable) {
  const byAddr = new Map((hcTerminals ?? []).filter((t) => t?.address).map((t) => [t.address, t]));
  const panes = [];
  for (const space of herdrLs?.spaces ?? []) {
    // Only local spaces share host PIDs/TTYs with a local terminal-browser instance.
    if (space?.machine != null) continue;
    for (const tab of space.tabs ?? []) {
      for (const entry of tab.terminals ?? []) {
        if (!entry?.pane || !entry?.terminal) continue;
        const term = byAddr.get(entry.terminal) ?? null;
        const pid = typeof term?.pid === "number" ? term.pid : null;
        const tty = pid !== null ? (psTable.byPid.get(pid)?.tty ?? null) : null;
        const fg = Array.isArray(term?.foreground?.argv) ? term.foreground.argv.filter(Boolean).join(" ") : "";
        const ttyArgs = tty ? (psTable.argsByTty.get(tty) ?? []).join("\n") : "";
        panes.push({
          id: entry.pane,
          tab: tab.id,
          terminal: entry.terminal,
          pid,
          cols: term?.cols ?? 80,
          rows: term?.rows ?? 24,
          tty,
          command: [fg, ttyArgs, entry.app ?? ""].filter(Boolean).join("\n") || null,
        });
      }
    }
  }
  return panes;
}

export function findCurrentPane(panes, psByPid, tty, callerPid) {
  const direct = tty ? panes.find((p) => p.tty === tty) : null;
  if (direct) return { id: direct.id, tab: direct.tab };
  if (typeof callerPid !== "number" || !Number.isInteger(callerPid) || callerPid <= 1) return null;

  const byPid = new Map(panes.filter((p) => p.pid !== null).map((p) => [p.pid, p]));
  const byTty = new Map(panes.filter((p) => p.tty !== null).map((p) => [p.tty, p]));
  const seen = new Set();
  for (let pid = callerPid, hop = 0; hop < 64 && pid > 1 && !seen.has(pid); hop++) {
    seen.add(pid);
    const hit = byPid.get(pid) ?? (psByPid.get(pid)?.tty ? byTty.get(psByPid.get(pid).tty) : null);
    if (hit) return { id: hit.id, tab: hit.tab };
    pid = psByPid.get(pid)?.ppid ?? 0;
  }
  return null;
}

export function buildSplitArgv(command, cwd) {
  if (!Array.isArray(command) || command.length === 0) {
    throw new Error("split requires a non-empty command argv array");
  }
  // Login zsh loads Home Manager session vars (including TERMINAL_BROWSER_TERMINAL_SOCKET);
  // exec replaces zsh so quitting the browser closes the split pane cleanly.
  return [
    "/bin/zsh",
    "-lc",
    '[ -n "$1" ] && cd -- "$1" 2>/dev/null; shift; exec "$@"',
    "terminal-browser-split",
    typeof cwd === "string" ? cwd : "",
    ...command.map(String),
  ];
}

// --- herdr-core & herdr-app I/O ---

function stateHome(env = process.env) {
  return env.XDG_STATE_HOME && path.isAbsolute(env.XDG_STATE_HOME)
    ? env.XDG_STATE_HOME
    : path.join(env.HOME || os.homedir(), ".local", "state");
}

function connectHc(socketPath, label, onConnect, onData) {
  return new Promise((resolve, reject) => {
    const conn = net.connect(socketPath);
    const done = (err, value) => {
      clearTimeout(timer);
      if (err) {
        conn.destroy();
        reject(err);
      } else {
        resolve(value);
      }
    };
    const timer = setTimeout(() => done(new Error(`herdr-core ${label} timed out`)), TIMEOUT_MS);
    conn.on("error", (err) => done(err));
    conn.on("connect", () => onConnect(conn));
    conn.on("data", (chunk) => {
      try {
        onData(conn, chunk, done);
      } catch (err) {
        done(err);
      }
    });
  });
}

export function hcRpc(socketPath, method, params = {}) {
  let buf = "";
  return connectHc(
    socketPath,
    method,
    (conn) => conn.write(`${JSON.stringify({ jsonrpc: "2.0", id: 1, method, params })}\n`),
    (conn, chunk, done) => {
      buf += chunk.toString("utf8");
      const nl = buf.indexOf("\n");
      if (nl < 0) return;
      conn.destroy();
      const reply = JSON.parse(buf.slice(0, nl));
      if (reply.error) done(new Error(reply.error.message || `herdr-core ${method} failed`));
      else done(null, reply.result);
    },
  );
}

export function hcWriteTerminalBytes(socketPath, terminal, cols, rows, bytes) {
  let phase = "hello";
  let buf = Buffer.alloc(0);
  return connectHc(
    socketPath,
    `attach ${terminal}`,
    (conn) => conn.write(`${JSON.stringify({ jsonrpc: "2.0", id: 1, method: "hello", params: { framed: true, generation: 1 } })}\n`),
    (conn, chunk, done) => {
      buf = Buffer.concat([buf, chunk]);
      if (phase === "hello") {
        const nl = buf.indexOf(0x0a);
        if (nl < 0) return;
        const hello = JSON.parse(buf.subarray(0, nl).toString("utf8"));
        if (hello.error) return done(new Error(hello.error.message || "herdr-core hello failed"));
        buf = buf.subarray(nl + 1);
        phase = "attach";
        conn.write(
          encodeFrame(0, FRAME_DATA, JSON.stringify({ jsonrpc: "2.0", id: 2, method: "terminal.attach", params: { terminal, cols, rows, resumed: true } })),
        );
      }
      if (phase !== "attach") return;
      const { frames, rest } = decodeFrames(buf);
      buf = rest;
      for (const frame of frames) {
        if (frame.channel !== 0 || frame.kind !== FRAME_DATA) continue;
        const reply = JSON.parse(frame.payload.toString("utf8"));
        if (reply.id !== 2) continue;
        if (reply.error) return done(new Error(reply.error.message || "terminal.attach failed"));
        const ch = reply.result?.channel;
        if (typeof ch !== "number") return done(new Error("terminal.attach returned no stream channel"));
        phase = "done";
        conn.end(Buffer.concat([encodeFrame(ch, FRAME_DATA, bytes), encodeFrame(ch, FRAME_CLOSE, Buffer.alloc(0))]), () => done(null));
        return;
      }
    },
  );
}

function createSystemDeps(env = process.env) {
  const herdrAppBin = env.HERDR_APP_BIN || "herdr-app";
  const hcSocket = env.HC_TERMINAL_SOCKET || path.join(stateHome(env), "herdr-core", "default", "default.sock");
  const run = async (bin, args) => (await execFileAsync(bin, args, { env, timeout: TIMEOUT_MS, maxBuffer: 8 << 20 })).stdout;

  return {
    herdrLs: async () => JSON.parse(await run(herdrAppBin, ["ls"])),
    herdrDo: async (cmd, params) => {
      const out = (await run(herdrAppBin, ["do", cmd, JSON.stringify(params)])).trim();
      return out ? JSON.parse(out) : {};
    },
    hcList: async () => (await hcRpc(hcSocket, "terminal.list", {}))?.terminals ?? [],
    hcWrite: (terminal, cols, rows, bytes) => hcWriteTerminalBytes(hcSocket, terminal, cols, rows, bytes),
    readPs: () => run("ps", ["-axo", "pid=,ppid=,tty=,args="]),
  };
}

// --- Socket protocol dispatcher ---

export function createDispatcher(deps) {
  async function loadPanes(withPs) {
    const [herdrLs, hcTerminals, psOut] = await Promise.all([
      deps.herdrLs(),
      deps.hcList(),
      withPs ? deps.readPs() : Promise.resolve(""),
    ]);
    const psTable = parsePsTable(psOut);
    return { panes: joinPanes(herdrLs, hcTerminals, psTable), psTable };
  }

  async function requirePane(paneId) {
    const { panes } = await loadPanes(false);
    const found = panes.find((p) => p.id === paneId);
    if (!found) throw new Error(`unknown herdr pane: ${paneId}`);
    return found;
  }

  const handlers = {
    hello: async () => ({ name: "herdr-app", methods: METHODS }),

    getCurrentPane: async (params, caller) => {
      const { panes, psTable } = await loadPanes(true);
      return { pane: findCurrentPane(panes, psTable.byPid, params.tty ?? null, caller?.pid ?? null) };
    },

    listPanes: async () => ({
      panes: (await loadPanes(true)).panes.map(({ id, tab, tty, command }) => ({ id, tab, tty, command })),
    }),

    split: async (params, caller) => {
      if (typeof params.from?.id !== "string" || !params.from.id) throw new Error("split requires from.id");
      const plan = SPLIT_PLAN[params.direction];
      if (!plan) throw new Error(`unsupported split direction: ${String(params.direction)}`);
      const created = await deps.herdrDo("pane.split", {
        pane: params.from.id,
        direction: plan.native,
        argv: buildSplitArgv(params.command, caller?.cwd),
      });
      if (plan.swap && created?.pane) {
        await deps.herdrDo("pane.swap", { pane: created.pane, direction: plan.swap });
      }
      return {};
    },

    sendText: async (params) => {
      const text = typeof params.text === "string" ? params.text : "";
      if (text === "") return {};
      const pane = await requirePane(params.pane);
      await deps.hcWrite(pane.terminal, pane.cols, pane.rows, Buffer.from(bracketedPaste(text), "utf8"));
      return {};
    },

    pasteKey: async (params) => {
      const pane = await requirePane(params.pane);
      await deps.herdrDo("terminal.send_key", { terminal: pane.terminal, keys: "ctrl-v" });
      return {};
    },

    focusPane: async (params) => {
      if (typeof params.pane !== "string" || !params.pane) throw new Error("focusPane requires pane");
      await deps.herdrDo("pane.focus", { pane: params.pane });
      return {};
    },
  };

  return async function handleLine(line) {
    let req;
    try {
      req = JSON.parse(line);
    } catch {
      return { id: "", error: { message: "request is not valid json" } };
    }
    const id = typeof req?.id === "string" ? req.id : "";
    const method = handlers[req?.method];
    if (!method) return { id, error: { message: `unknown method ${String(req?.method)}` } };
    try {
      return { id, result: await method(req.params ?? {}, req.caller ?? {}) };
    } catch (err) {
      return { id, error: { message: err instanceof Error ? err.message : String(err) } };
    }
  };
}

export function createBridgeServer(deps = createSystemDeps()) {
  const handleLine = createDispatcher(deps);
  return net.createServer((conn) => {
    let buf = "";
    let handled = false;
    conn.setEncoding("utf8");
    conn.on("error", () => {});
    conn.on("data", async (chunk) => {
      if (handled) return;
      buf += chunk;
      const nl = buf.indexOf("\n");
      if (nl < 0) return;
      handled = true;
      conn.end(`${JSON.stringify(await handleLine(buf.slice(0, nl)))}\n`);
    });
  });
}

function main() {
  const socketPath =
    process.argv[2] ||
    process.env.TERMINAL_BROWSER_TERMINAL_SOCKET ||
    path.join(stateHome(), "herdr-app", "terminal-browser.sock");
  fs.mkdirSync(path.dirname(socketPath), { recursive: true });
  const existing = fs.lstatSync(socketPath, { throwIfNoEntry: false });
  if (existing) {
    if (!existing.isSocket()) {
      process.stderr.write(`herdr-bridge: refusing to replace non-socket at ${socketPath}\n`);
      process.exit(1);
    }
    fs.rmSync(socketPath);
  }
  const server = createBridgeServer();
  server.listen(socketPath, () => {
    fs.chmodSync(socketPath, 0o600);
    process.stderr.write(`herdr-bridge: listening on ${socketPath}\n`);
  });
  const shutdown = () => server.close(() => { fs.rmSync(socketPath, { force: true }); process.exit(0); });
  process.on("SIGINT", shutdown);
  process.on("SIGTERM", shutdown);
}

if (process.argv[1] && import.meta.url === pathToFileURL(fs.realpathSync(process.argv[1])).href) {
  main();
}
