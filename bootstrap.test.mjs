import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import test from "node:test";

const REPO_ROOT = path.resolve(import.meta.dirname);
const BOOTSTRAP_PATH = path.join(REPO_ROOT, "bootstrap");

function writeExecutable(filePath, content) {
  fs.mkdirSync(path.dirname(filePath), { recursive: true });
  fs.writeFileSync(filePath, content, { mode: 0o755 });
}

function makeFixtureRepo(rootDir, minVersion = "2026.12.0") {
  const repoDir = path.join(rootDir, "remote-nomos");
  fs.mkdirSync(path.join(repoDir, ".config", "mise"), { recursive: true });
  fs.writeFileSync(
    path.join(repoDir, ".config", "mise", "config.toml"),
    `min_version = "${minVersion}"\n`,
  );
  fs.writeFileSync(
    path.join(repoDir, ".config", "mise", "miserc.toml"),
    '[env_sets]\nhyperion = ["macos", "hyperion"]\namarna = ["linux", "amarna"]\n',
  );
  fs.symlinkSync(".config/mise/miserc.toml", path.join(repoDir, ".miserc.toml"));
  fs.writeFileSync(path.join(repoDir, "mise.toml"), `min_version = "${minVersion}"\n`);
  return repoDir;
}

function makeSandbox(t, options = {}) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "nomos-bootstrap-test-"));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));

  const home = path.join(root, "home");
  const bin = path.join(root, "bin");
  const state = path.join(root, "state");
  fs.mkdirSync(home, { recursive: true });
  fs.mkdirSync(bin, { recursive: true });
  fs.mkdirSync(state, { recursive: true });

  const logFile = path.join(state, "calls.log");
  const cltMarker = path.join(state, "clt-installed");
  const versionFile = path.join(state, "mise-version");
  fs.writeFileSync(versionFile, `${options.miseVersion ?? "2026.12.10"}\n`);

  const osName = options.os ?? "Linux";
  writeExecutable(
    path.join(bin, "uname"),
    `#!/bin/sh
if [ "$1" = "-s" ]; then
    printf '%s\\n' ${JSON.stringify(osName)}
    exit 0
fi
if [ "$1" = "-n" ]; then
    printf '%s\\n' ${JSON.stringify(options.hostname ?? "amarna")}
    exit 0
fi
exec /usr/bin/uname "$@"
`,
  );

  if (osName === "Darwin") {
    writeExecutable(
      path.join(bin, "scutil"),
      `#!/bin/sh
printf '%s\\n' ${JSON.stringify(options.hostname ?? "hyperion")}
`,
    );
    writeExecutable(
      path.join(bin, "xcode-select"),
      `#!/bin/sh
if [ -f ${JSON.stringify(cltMarker)} ]; then
    printf '/Library/Developer/CommandLineTools\\n'
    exit 0
fi
exit 2
`,
    );
    if (!options.missingClt) {
      fs.writeFileSync(cltMarker, "1\n");
    }
  }

  writeExecutable(
    path.join(bin, "git"),
    `#!/bin/sh
set -eu
printf 'git %s\\n' "$*" >> ${JSON.stringify(logFile)}
if [ ${JSON.stringify(osName)} = "Darwin" ] && [ ! -f ${JSON.stringify(cltMarker)} ]; then
    echo "xcode-select GUI stub invoked unexpectedly" >&2
    exit 1
fi
if [ "$1" = "--version" ]; then
    printf 'git version 2.49.0\\n'
    exit 0
fi
if [ "$1" = "clone" ]; then
    src="$2"
    dest="$3"
    cp -R "$src" "$dest"
    mkdir -p "$dest/.git"
    exit 0
fi
exit 0
`,
  );

  const dotStatusJson = JSON.stringify(options.dotStatus ?? { files: [] });
  const upgradeTo = options.selfUpdateTo ?? "";
  writeExecutable(
    path.join(bin, "mise"),
    `#!/bin/sh
set -eu
printf 'mise %s\\n' "$*" >> ${JSON.stringify(logFile)}
if [ "$1" = "--version" ]; then
    printf '%s test-arch\\n' "$(cat ${JSON.stringify(versionFile)})"
    exit 0
fi
if [ "$1" = "self-update" ]; then
    if [ -n ${JSON.stringify(upgradeTo)} ]; then
        printf '%s\\n' ${JSON.stringify(upgradeTo)} > ${JSON.stringify(versionFile)}
    fi
    exit 0
fi
if [ "$1" = "bootstrap" ] && [ "$2" = "macos" ] && [ "$3" = "command-line-tools" ] && [ "$4" = "apply" ]; then
    touch ${JSON.stringify(cltMarker)}
    exit 0
fi
if [ "$1" = "config" ] && [ "$2" = "get" ]; then
    exit 0
fi
if [ "$1" = "trust" ]; then
    exit 0
fi
if [ "$1" = "-E" ] && [ "$3" = "dot" ] && [ "$4" = "status" ]; then
    printf '%s\\n' ${JSON.stringify(dotStatusJson)}
    exit 0
fi
if [ "$1" = "-E" ] && [ "$3" = "bootstrap" ]; then
    exit 0
fi
exit 0
`,
  );

  const env = {
    HOME: home,
    PATH: `${bin}:/usr/bin:/bin`,
    TMPDIR: root,
  };
  return { root, home, bin, state, logFile, cltMarker, env };
}

function readCalls(logFile) {
  if (!fs.existsSync(logFile)) return [];
  return fs.readFileSync(logFile, "utf8").trim().split("\n").filter(Boolean);
}

test("macOS piped one-shot installs Xcode CLT via mise before cloning and adopting", (t) => {
  const sb = makeSandbox(t, { os: "Darwin", hostname: "hyperion", missingClt: true });
  const remoteRepo = makeFixtureRepo(sb.root);
  const targetDir = path.join(sb.home, "src", "nomos");

  const res = spawnSync("/bin/sh", ["-s", "--", "--repo", remoteRepo, "--dir", targetDir], {
    input: fs.readFileSync(BOOTSTRAP_PATH, "utf8"),
    env: sb.env,
    encoding: "utf8",
  });

  assert.equal(res.status, 0, res.stderr || res.stdout);
  const calls = readCalls(sb.logFile);
  const cltIdx = calls.indexOf("mise bootstrap macos command-line-tools apply");
  const cloneIdx = calls.findIndex((line) => line.startsWith("git clone "));
  const bootIdx = calls.indexOf("mise -E hyperion bootstrap --save-env");

  assert.ok(cltIdx >= 0, `expected CLT install call, got: ${calls.join("; ")}`);
  assert.ok(cloneIdx > cltIdx, `expected git clone after CLT install, got: ${calls.join("; ")}`);
  assert.ok(bootIdx > cloneIdx, `expected mise bootstrap after clone, got: ${calls.join("; ")}`);

  const miseLink = path.join(sb.home, ".config", "mise");
  assert.equal(fs.lstatSync(miseLink).isSymbolicLink(), true);
  assert.equal(fs.readlinkSync(miseLink), path.join(targetDir, ".config", "mise"));
});

test("backs up existing ~/.config/mise and blocking dotfiles on apply, previews cleanly on dry-run", (t) => {
  const sb = makeSandbox(t, {
    os: "Linux",
    hostname: "amarna",
    dotStatus: {
      files: [
        { target: "~/.config/bat/config", mode: "symlink", state: "differs" },
        { target: "~/.config/nvim", mode: "symlink", state: "differs" },
        { target: "~/.config/already-link", mode: "symlink", state: "differs" },
        { target: "~/.config/copied", mode: "copy", state: "differs" },
      ],
    },
  });

  const checkout = makeFixtureRepo(sb.root);
  fs.mkdirSync(path.join(sb.home, ".config", "mise"), { recursive: true });
  fs.writeFileSync(path.join(sb.home, ".config", "mise", "config.toml"), "# stock omarchy\n");
  fs.mkdirSync(path.join(sb.home, ".config", "bat"), { recursive: true });
  fs.writeFileSync(path.join(sb.home, ".config", "bat", "config"), "stock bat\n");
  fs.mkdirSync(path.join(sb.home, ".config", "nvim"), { recursive: true });
  fs.writeFileSync(path.join(sb.home, ".config", "nvim", "init.lua"), "-- stock nvim\n");
  fs.symlinkSync("/nonexistent", path.join(sb.home, ".config", "already-link"));
  fs.writeFileSync(path.join(sb.home, ".config", "copied"), "stock copy\n");

  const dry = spawnSync(
    "/bin/sh",
    [BOOTSTRAP_PATH, "--dry-run", "--dir", checkout, "--host", "amarna"],
    { env: sb.env, encoding: "utf8" },
  );
  assert.equal(dry.status, 0, dry.stderr || dry.stdout);
  assert.match(dry.stdout, /would back up and link:/);
  assert.match(dry.stdout, /would back up: .*\.config\/bat\/config/);
  assert.match(dry.stdout, /would back up: .*\.config\/nvim/);
  assert.doesNotMatch(dry.stdout, /already-link/);
  assert.doesNotMatch(dry.stdout, /copied/);
  assert.ok(
    readCalls(sb.logFile).includes("mise -E amarna bootstrap --dry-run --force-dotfiles"),
    "dry-run should pass --force-dotfiles after previewing backups",
  );
  assert.equal(
    fs.readFileSync(path.join(sb.home, ".config", "bat", "config"), "utf8"),
    "stock bat\n",
  );

  fs.rmSync(sb.logFile, { force: true });
  const apply = spawnSync("/bin/sh", [BOOTSTRAP_PATH, "--dir", checkout, "--host", "amarna"], {
    env: sb.env,
    encoding: "utf8",
  });
  assert.equal(apply.status, 0, apply.stderr || apply.stdout);

  const miseBackups = fs
    .readdirSync(path.join(sb.home, ".config"))
    .filter((n) => n.startsWith("mise.pre-nomos."));
  assert.equal(miseBackups.length, 1);
  assert.equal(
    fs.readFileSync(
      path.join(sb.home, ".config", miseBackups[0], "original", "config.toml"),
      "utf8",
    ),
    "# stock omarchy\n",
  );
  assert.equal(
    fs.readlinkSync(path.join(sb.home, ".config", "mise")),
    path.join(checkout, ".config", "mise"),
  );

  const batBackups = fs
    .readdirSync(path.join(sb.home, ".config", "bat"))
    .filter((n) => n.startsWith("config.pre-nomos."));
  assert.equal(batBackups.length, 1);
  assert.equal(
    fs.readFileSync(path.join(sb.home, ".config", "bat", batBackups[0], "original"), "utf8"),
    "stock bat\n",
  );

  const nvimBackups = fs
    .readdirSync(path.join(sb.home, ".config"))
    .filter((n) => n.startsWith("nvim.pre-nomos."));
  assert.equal(nvimBackups.length, 1);
  assert.equal(
    fs.readFileSync(
      path.join(sb.home, ".config", nvimBackups[0], "original", "init.lua"),
      "utf8",
    ),
    "-- stock nvim\n",
  );

  assert.equal(
    readCalls(sb.logFile).includes("mise -E amarna bootstrap --save-env"),
    true,
    "apply should not pass --force-dotfiles",
  );
});

test("--no-backup refuses existing ~/.config/mise without moving it", (t) => {
  const sb = makeSandbox(t, { os: "Linux", hostname: "amarna" });
  const checkout = makeFixtureRepo(sb.root);
  fs.mkdirSync(path.join(sb.home, ".config", "mise"), { recursive: true });
  fs.writeFileSync(path.join(sb.home, ".config", "mise", "config.toml"), "# existing\n");

  const res = spawnSync(
    "/bin/sh",
    [BOOTSTRAP_PATH, "--no-backup", "--dir", checkout, "--host", "amarna"],
    { env: sb.env, encoding: "utf8" },
  );
  assert.notEqual(res.status, 0);
  assert.match(res.stderr, /already exists and is not empty/);
  assert.equal(
    fs.readFileSync(path.join(sb.home, ".config", "mise", "config.toml"), "utf8"),
    "# existing\n",
  );
});

test("min_version guard rejects stale Linux system mise and self-updates on macOS", (t) => {
  const linuxSb = makeSandbox(t, { os: "Linux", hostname: "amarna", miseVersion: "2026.1.0" });
  const linuxCheckout = makeFixtureRepo(linuxSb.root, "2026.12.0");
  const linuxRes = spawnSync(
    "/bin/sh",
    [BOOTSTRAP_PATH, "--dir", linuxCheckout, "--host", "amarna"],
    { env: linuxSb.env, encoding: "utf8" },
  );
  assert.notEqual(linuxRes.status, 0);
  assert.match(linuxRes.stderr, /older than 2026\.12\.0.*omarchy update/);

  const macSb = makeSandbox(t, {
    os: "Darwin",
    hostname: "hyperion",
    miseVersion: "2026.1.0",
    selfUpdateTo: "2026.12.10",
  });
  const macCheckout = makeFixtureRepo(macSb.root, "2026.12.0");
  const macRes = spawnSync(
    "/bin/sh",
    [BOOTSTRAP_PATH, "--dir", macCheckout, "--host", "hyperion"],
    { env: macSb.env, encoding: "utf8" },
  );
  assert.equal(macRes.status, 0, macRes.stderr || macRes.stdout);
  assert.ok(readCalls(macSb.logFile).includes("mise self-update --yes"));
});

test("real mise --check succeeds in an isolated HOME before adoption", (t) => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "nomos-bootstrap-real-"));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const home = path.join(root, "home");
  fs.mkdirSync(path.join(home, ".config", "mise"), { recursive: true });
  fs.writeFileSync(path.join(home, ".config", "mise", "config.toml"), "# existing\n");

  const res = spawnSync(BOOTSTRAP_PATH, ["--check", "--host", "amarna"], {
    env: {
      ...process.env,
      HOME: home,
      MISE_CONFIG_DIR: path.join(home, ".config", "mise"),
      MISE_OFFLINE: "1",
      GIT_ALLOW_PROTOCOL: "file",
    },
    encoding: "utf8",
  });

  assert.equal(res.status, 0, res.stderr || res.stdout);
  assert.match(res.stdout, /ok: host amarna found/);
  assert.match(res.stdout, /would back up and link:/);
});
