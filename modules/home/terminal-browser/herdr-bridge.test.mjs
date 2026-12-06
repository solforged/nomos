import assert from "node:assert/strict";
import fs from "node:fs";
import net from "node:net";
import os from "node:os";
import path from "node:path";
import test from "node:test";

import {
  bracketedPaste,
  buildSplitArgv,
  createBridgeServer,
  decodeFrames,
  encodeFrame,
  findCurrentPane,
  hcWriteTerminalBytes,
  joinPanes,
  parsePsTable,
} from "./herdr-bridge.mjs";

const SAMPLE_HERDR_LS = {
  spaces: [
    {
      id: "sp-local",
      name: "nomos",
      machine: null,
      tabs: [
        {
          id: "tb-1",
          terminals: [
            { terminal: "t1", pane: "p-agent", app: "claude-code" },
            { terminal: "t2", pane: "p-browser", app: null },
          ],
        },
      ],
    },
    {
      id: "sp-remote",
      name: "amarna",
      machine: "amarna",
      tabs: [
        {
          id: "tb-remote",
          terminals: [{ terminal: "amarna/t9", pane: "amarna/p9", app: "codex" }],
        },
      ],
    },
  ],
};

const SAMPLE_HC_TERMINALS = [
  { address: "t1", pid: 1000, cols: 120, rows: 40, foreground: { argv: ["claude"] } },
  { address: "t2", pid: 2000, cols: 100, rows: 40, foreground: { argv: ["terminal-browser", "open"] } },
];

const SAMPLE_PS = [
  "1000 1 ttys001 /bin/zsh -l",
  "1001 1000 ttys001 claude",
  "1002 1001 ttys009 /bin/sh -c terminal-browser open --split right",
  "2000 1 ttys002 /bin/zsh -l",
  "2001 2000 ttys002 terminal-browser open",
].join("\n");

function sendSocketRequest(socketPath, request) {
  return new Promise((resolve, reject) => {
    const conn = net.connect(socketPath);
    let buffer = "";
    conn.setEncoding("utf8");
    conn.on("error", reject);
    conn.on("data", (chunk) => {
      buffer += chunk;
      const nl = buffer.indexOf("\n");
      if (nl < 0) return;
      conn.destroy();
      resolve(JSON.parse(buffer.slice(0, nl)));
    });
    conn.on("connect", () => conn.write(`${JSON.stringify(request)}\n`));
  });
}

test("getCurrentPane resolves direct tty and nested-pty ancestor pids", () => {
  const psTable = parsePsTable(SAMPLE_PS);
  const panes = joinPanes(SAMPLE_HERDR_LS, SAMPLE_HC_TERMINALS, psTable);

  assert.equal(panes.length, 2, "excludes remote machine spaces");
  assert.deepEqual(findCurrentPane(panes, psTable.byPid, "/dev/ttys002", 99999), {
    id: "p-browser",
    tab: "tb-1",
  });
  // Caller lives in nested PTY ttys009 (pid 1002 -> 1001 -> 1000 on ttys001).
  assert.deepEqual(findCurrentPane(panes, psTable.byPid, "/dev/ttys009", 1002), {
    id: "p-agent",
    tab: "tb-1",
  });
  assert.equal(findCurrentPane(panes, psTable.byPid, "/dev/ttys099", 99999), null);
});

test("bracketedPaste strips embedded terminator sequences", () => {
  assert.equal(bracketedPaste("hi\x1b[201~evil"), "\x1b[200~hievil\x1b[201~");
});

test("buildSplitArgv wraps command with login zsh and cwd", () => {
  const argv = buildSplitArgv(["terminal-browser", "open", "localhost:3000"], "/tmp/work dir");
  assert.equal(argv[0], "/bin/zsh");
  assert.equal(argv[1], "-lc");
  assert.equal(argv[4], "/tmp/work dir");
  assert.deepEqual(argv.slice(5), ["terminal-browser", "open", "localhost:3000"]);
});

test("bridge server handles full socket protocol end-to-end", async (t) => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "hb-"));
  const socketPath = path.join(tmpDir, "b.sock");
  t.after(() => fs.rmSync(tmpDir, { recursive: true, force: true }));

  const calls = [];
  const server = createBridgeServer({
    async herdrLs() {
      return SAMPLE_HERDR_LS;
    },
    async herdrDo(command, params) {
      calls.push({ kind: "do", command, params });
      if (command === "pane.split") return { pane: "p-new", terminal: "t3" };
      return {};
    },
    async hcList() {
      return SAMPLE_HC_TERMINALS;
    },
    async hcWrite(terminal, cols, rows, bytes) {
      calls.push({ kind: "write", terminal, cols, rows, text: bytes.toString("utf8") });
    },
    async readPs() {
      return SAMPLE_PS;
    },
  });

  await new Promise((resolve) => server.listen(socketPath, resolve));
  t.after(() => new Promise((resolve) => server.close(resolve)));

  const hello = await sendSocketRequest(socketPath, {
    id: "1",
    method: "hello",
    params: { protocol: 1 },
  });
  assert.equal(hello.id, "1");
  assert.equal(hello.result.name, "herdr-app");
  assert.deepEqual(hello.result.methods, [
    "getCurrentPane",
    "split",
    "listPanes",
    "sendText",
    "pasteKey",
    "focusPane",
  ]);

  const current = await sendSocketRequest(socketPath, {
    id: "2",
    method: "getCurrentPane",
    params: { tty: "/dev/ttys009", cwd: "/Users/admin/src/nomos" },
    caller: { pid: 1002, cwd: "/Users/admin/src/nomos" },
  });
  assert.deepEqual(current.result, { pane: { id: "p-agent", tab: "tb-1" } });

  const listed = await sendSocketRequest(socketPath, {
    id: "3",
    method: "listPanes",
    params: { tty: null },
  });
  assert.equal(listed.result.panes.length, 2);
  assert.equal(listed.result.panes[0].tty, "/dev/ttys001");
  assert.match(listed.result.panes[0].command, /claude/);

  const splitLeft = await sendSocketRequest(socketPath, {
    id: "4",
    method: "split",
    params: {
      from: { id: "p-agent", tab: "tb-1" },
      direction: "left",
      command: ["terminal-browser", "open", "http://localhost:3000"],
      size: 0.4,
    },
    caller: { pid: 1002, cwd: "/Users/admin/src/nomos" },
  });
  assert.deepEqual(splitLeft.result, {});
  assert.equal(calls[0].command, "pane.split");
  assert.equal(calls[0].params.direction, "right");
  assert.equal(calls[0].params.pane, "p-agent");
  assert.equal(calls[1].command, "pane.swap");
  assert.deepEqual(calls[1].params, { pane: "p-new", direction: "left" });

  await sendSocketRequest(socketPath, {
    id: "5",
    method: "sendText",
    params: { pane: "p-agent", text: "button.submit\n\n" },
  });
  assert.deepEqual(calls[2], {
    kind: "write",
    terminal: "t1",
    cols: 120,
    rows: 40,
    text: "\x1b[200~button.submit\n\n\x1b[201~",
  });

  await sendSocketRequest(socketPath, {
    id: "6",
    method: "pasteKey",
    params: { pane: "p-agent" },
  });
  assert.deepEqual(calls[3], {
    kind: "do",
    command: "terminal.send_key",
    params: { terminal: "t1", keys: "ctrl-v" },
  });

  await sendSocketRequest(socketPath, {
    id: "7",
    method: "focusPane",
    params: { pane: "p-agent" },
  });
  assert.deepEqual(calls[4], {
    kind: "do",
    command: "pane.focus",
    params: { pane: "p-agent" },
  });

  const unknown = await sendSocketRequest(socketPath, {
    id: "8",
    method: "neighbor",
    params: {},
  });
  assert.match(unknown.error.message, /unknown method/);
});

test("hcWriteTerminalBytes speaks herdr-core framed attach protocol", async (t) => {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), "hc-"));
  const hcSocket = path.join(tmpDir, "hc.sock");
  t.after(() => fs.rmSync(tmpDir, { recursive: true, force: true }));

  const received = [];
  let onServerEnd;
  const serverEnded = new Promise((resolve) => {
    onServerEnd = resolve;
  });
  const mockCore = net.createServer((conn) => {
    let phase = "hello";
    let buffer = Buffer.alloc(0);
    conn.on("end", () => onServerEnd());
    conn.on("data", (chunk) => {
      buffer = Buffer.concat([buffer, chunk]);
      if (phase === "hello") {
        const nl = buffer.indexOf(0x0a);
        if (nl < 0) return;
        const req = JSON.parse(buffer.subarray(0, nl).toString("utf8"));
        assert.equal(req.method, "hello");
        assert.equal(req.params.framed, true);
        buffer = buffer.subarray(nl + 1);
        phase = "framed";
        conn.write(`${JSON.stringify({ jsonrpc: "2.0", id: req.id, result: { framed: true } })}\n`);
      }
      if (phase === "framed") {
        const { frames, rest } = decodeFrames(buffer);
        buffer = rest;
        for (const frame of frames) {
          if (frame.channel === 0 && frame.kind === 0) {
            const req = JSON.parse(frame.payload.toString("utf8"));
            assert.equal(req.method, "terminal.attach");
            assert.equal(req.params.terminal, "t1");
            assert.equal(req.params.resumed, true);
            conn.write(
              encodeFrame(0, 0, JSON.stringify({ jsonrpc: "2.0", id: req.id, result: { channel: 7 } })),
            );
          } else {
            received.push({ channel: frame.channel, kind: frame.kind, data: frame.payload.toString("utf8") });
          }
        }
      }
    });
  });

  await new Promise((resolve) => mockCore.listen(hcSocket, resolve));
  t.after(() => new Promise((resolve) => mockCore.close(resolve)));

  await hcWriteTerminalBytes(hcSocket, "t1", 120, 40, Buffer.from("\x1b[200~hello\x1b[201~", "utf8"));
  await serverEnded;
  assert.deepEqual(received, [
    { channel: 7, kind: 0, data: "\x1b[200~hello\x1b[201~" },
    { channel: 7, kind: 2, data: "" },
  ]);
});
