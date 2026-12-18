import { type ChildProcess, spawn } from "node:child_process";
import { homedir } from "node:os";
import { join } from "node:path";
import { AssistantMessageEventStream, streamSimple } from "@oh-my-pi/pi-ai";
import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

const provider = "muse-inference";
const modelId = "glimmer_1_5";
const host = "127.0.0.1";
const contextWindow = 500_000;

interface MuseServer {
  child: ChildProcess;
  ready: Promise<string>;
}

function startServer(executable: string): MuseServer {
  // The CLI rejects port 0. Ask the OS for a free port, then let Muse bind it.
  const listener = Bun.listen({ hostname: host, port: 0, socket: { data() {} } });
  const port = String(listener.port);
  listener.stop(true);

  const baseUrl = `http://${host}:${port}/v1`;
  const child = spawn(
    executable,
    ["serve", "--host", host, "--port", port, "--context", String(contextWindow), "--kv-storage", "q4_gs32_zpf16"],
    { cwd: homedir(), detached: true, stdio: ["ignore", "ignore", "pipe"] },
  );
  let stderr = "";
  const { promise, resolve, reject } = Promise.withResolvers<void>();
  const timer = setTimeout(() => reject(new Error("Muse Inference did not finish loading within 45 seconds.")), 45_000);
  child.once("error", reject);
  child.once("close", () => reject(new Error(`Muse Inference exited during startup.\n${stderr.trim()}`)));
  child.stderr.setEncoding("utf8");
  child.stderr.on("data", function onLog(chunk: string) {
    stderr = (stderr + chunk).slice(-4096);
    // Wait for our child, not just a listener on the port: the bind can race.
    if (stderr.includes("Application startup complete.")) {
      child.stderr.off("data", onLog);
      resolve();
    }
  });

  return {
    child,
    ready: promise.finally(() => clearTimeout(timer)).then(async () => {
      const response = await fetch(`${baseUrl}/models`, { signal: AbortSignal.timeout(5_000) });
      const models = response.ok ? (await response.json() as { data: { id: string }[] }).data : [];
      if (!models.some(model => model.id === modelId)) {
        throw new Error("Muse Inference is not serving Glimmer 1.5. Run `muse-inference pull glimmer`.");
      }
      return baseUrl;
    }),
  };
}

function waitForServer(ready: Promise<string>, signal?: AbortSignal) {
  if (!signal) return ready;
  signal.throwIfAborted();
  const { promise, reject } = Promise.withResolvers<never>();
  const abort = () => reject(signal.reason);
  signal.addEventListener("abort", abort, { once: true });
  return Promise.race([ready, promise]).finally(() => signal.removeEventListener("abort", abort));
}

export default function (pi: ExtensionAPI) {
  // Meta's launcher registers the same provider itself.
  if (process.env.MUSE_INFERENCE_OMP_MODEL || process.platform !== "darwin" || process.arch !== "arm64") return;
  const executable = Bun.which(join(homedir(), ".local", "bin", provider)) ?? Bun.which(provider);
  if (!executable) return;

  let server: MuseServer | undefined;
  function stopServer() {
    const child = server?.child;
    server = undefined;
    if (!child?.pid || child.exitCode !== null || child.signalCode !== null) return;
    try {
      // The server and its native model worker share this process group.
      process.kill(-child.pid, "SIGTERM");
    } catch (error) {
      if ((error as NodeJS.ErrnoException).code !== "ESRCH") throw error;
    }
  }
  const ensureServer = async () => {
    if (server?.child.exitCode === null && server.child.signalCode === null) return server.ready;
    const started = startServer(executable);
    server = started;
    try {
      return await started.ready;
    } catch (error) {
      if (server === started) stopServer();
      throw error;
    }
  };

  pi.on("session_start", (_event, ctx) => {
    if (ctx.models.current()?.provider === provider) {
      void ensureServer().catch(error => ctx.ui.notify(String(error), "error"));
    }
  });
  pi.on("session_shutdown", stopServer);

  pi.registerProvider(provider, {
    baseUrl: `http://${host}/v1`,
    apiKey: provider,
    api: "muse-inference-openai",
    streamSimple(model, context, options) {
      const output = new AssistantMessageEventStream();
      void (async () => {
        options?.signal?.throwIfAborted();
        const baseUrl = await waitForServer(ensureServer(), options?.signal);
        const headers = { ...options?.headers };
        if (options?.sessionId) headers.session_id = options.sessionId;
        const response = streamSimple({ ...model, baseUrl, api: "openai-completions" }, context, { ...options, headers });
        for await (const event of response) output.push(event);
        output.end(await response.result());
      })().catch(error => output.fail(error));
      return output;
    },
    models: [{
      id: modelId,
      name: "Muse Glimmer 1.5",
      reasoning: true,
      thinking: { mode: "effort", efforts: ["low", "medium", "high", "xhigh"], requiresEffort: true },
      input: ["text"],
      cost: { input: 0, output: 0, cacheRead: 0, cacheWrite: 0 },
      contextWindow,
      maxTokens: 32_768,
      compat: {
        supportsStore: false,
        supportsDeveloperRole: false,
        supportsReasoningEffort: true,
        supportsForcedToolChoice: false,
        maxTokensField: "max_tokens",
      },
    }],
  });
}
