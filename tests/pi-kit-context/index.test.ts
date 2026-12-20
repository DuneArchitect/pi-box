import { afterEach, beforeEach, describe, test } from "node:test";
import assert from "node:assert/strict";
import { chmodSync, mkdirSync, mkdtempSync, rmSync, symlinkSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import piKitContext from "../../extensions/pi-kit-context/index.ts";

type Handler = (event: any, ctx?: unknown) => unknown;

const asRoot = process.getuid?.() === 0 && "file permissions do not restrict root";

let root: string;
let home: string;
let kitContextDir: string;
let agentDir: string;
let handlers: Map<string, Handler>;
let savedEnv: Record<string, string | undefined>;
let notifications: [string, string | undefined][];

function write(path: string, content: string): void {
  mkdirSync(dirname(path), { recursive: true });
  writeFileSync(path, content);
}

function kitContext(group: "workload" | "mixins", kit: string, content: string): void {
  write(join(kitContextDir, group, `${kit}.md`), content);
}

function override(kit: string, content: string): void {
  write(join(agentDir, "pi-kit-context", `${kit}.md`), content);
}

function loadExtension(): void {
  handlers = new Map();
  piKitContext({ on: (name: string, handler: Handler) => handlers.set(name, handler) } as any);
}

async function startSession(hasUI = true): Promise<void> {
  notifications = [];
  const ctx = { hasUI, ui: { notify: (message: string, type?: string) => notifications.push([message, type]) } };
  await handlers.get("session_start")!({ type: "session_start", reason: "startup" }, ctx);
}

async function appendedSystemPrompt(existing: string): Promise<string> {
  const event = { type: "before_agent_start", systemPromptOptions: { appendSystemPrompt: existing } };
  await handlers.get("before_agent_start")!(event);
  return event.systemPromptOptions.appendSystemPrompt;
}

async function load(): Promise<string> {
  await startSession();
  return appendedSystemPrompt("");
}

beforeEach(() => {
  root = mkdtempSync(join(tmpdir(), "pi-kit-context-"));
  home = join(root, "home");
  kitContextDir = join(root, "kit-context");
  agentDir = join(root, "agent");
  savedEnv = {
    HOME: process.env.HOME,
    PI_KIT_CONTEXT_DIR: process.env.PI_KIT_CONTEXT_DIR,
    PI_CODING_AGENT_DIR: process.env.PI_CODING_AGENT_DIR,
  };
  process.env.HOME = home;
  process.env.PI_KIT_CONTEXT_DIR = kitContextDir;
  process.env.PI_CODING_AGENT_DIR = agentDir;
  loadExtension();
});

afterEach(() => {
  for (const [name, value] of Object.entries(savedEnv)) {
    if (value === undefined) delete process.env[name];
    else process.env[name] = value;
  }
  rmSync(root, { recursive: true, force: true });
});

describe("loading Kit context", () => {
  test("workload Kit context comes before mixin Kit context", async () => {
    kitContext("mixins", "github-mixin", "## GitHub\n");
    kitContext("workload", "pi", "## Pi\n");

    assert.equal(await load(), "## Pi\n\n## GitHub");
  });

  test("mixin Kit context is ordered by file name", async () => {
    kitContext("workload", "pi", "## Pi\n");
    kitContext("mixins", "vim-mixin", "## Vim\n");
    kitContext("mixins", "github-mixin", "## GitHub\n");

    assert.equal(await load(), "## Pi\n\n## GitHub\n\n## Vim");
  });

  test("Kit contexts are joined by one blank line with no added headings", async () => {
    kitContext("workload", "pi", "## Pi\n\nRuns Pi.\n");
    kitContext("mixins", "github-mixin", "## GitHub\n\n- Uses gh.\n");

    assert.equal(await load(), "## Pi\n\nRuns Pi.\n\n## GitHub\n\n- Uses gh.");
  });

  test("an empty Kit context file is skipped", async () => {
    kitContext("workload", "pi", "## Pi\n");
    kitContext("mixins", "creds-opencode", "\n  \n");
    kitContext("mixins", "github-mixin", "## GitHub\n");

    assert.equal(await load(), "## Pi\n\n## GitHub");
  });

  test("a Kit context override replaces that kit's Kit context in its position", async () => {
    kitContext("workload", "pi", "## Pi\n");
    kitContext("mixins", "github-mixin", "## GitHub\n");
    kitContext("mixins", "vim-mixin", "## Vim\n");
    override("github-mixin", "## My GitHub\n");

    assert.equal(await load(), "## Pi\n\n## My GitHub\n\n## Vim");
  });

  test("an empty Kit context override turns that Kit context off", async () => {
    kitContext("workload", "pi", "## Pi\n");
    kitContext("mixins", "github-mixin", "## GitHub\n");
    override("github-mixin", "");

    assert.equal(await load(), "## Pi");
  });

  test("a Kit context override for a kit not in the sandbox is ignored", async () => {
    kitContext("workload", "pi", "## Pi\n");
    override("vim-mixin", "## My Vim\n");

    assert.equal(await load(), "## Pi");
  });

  test("a missing Kit context directory gives no Kit context", async () => {
    override("pi", "## My Pi\n");

    assert.equal(await load(), "");
    assert.deepEqual(notifications, []);
  });

  test("a missing overrides directory leaves Kit context unchanged", async () => {
    kitContext("workload", "pi", "## Pi\n");
    kitContext("mixins", "github-mixin", "## GitHub\n");

    assert.equal(await load(), "## Pi\n\n## GitHub");
    assert.deepEqual(notifications, []);
  });

  test("an unreadable Kit context override falls back to the kit's Kit context, with a warning", async () => {
    kitContext("workload", "pi", "## Pi\n");
    kitContext("mixins", "github-mixin", "## GitHub\n");
    mkdirSync(join(agentDir, "pi-kit-context", "github-mixin.md"), { recursive: true });

    assert.equal(await load(), "## Pi\n\n## GitHub");
    assert.equal(notifications.length, 1);
    assert.match(notifications[0][0], /\bEISDIR\b/);
  });

  test("a Kit context override symlink with a missing target falls back to the kit's Kit context, with a warning", async () => {
    kitContext("workload", "pi", "## Pi\n");
    mkdirSync(join(agentDir, "pi-kit-context"), { recursive: true });
    symlinkSync(join(root, "not-mounted", "pi.md"), join(agentDir, "pi-kit-context", "pi.md"));

    assert.equal(await load(), "## Pi");
    assert.equal(notifications.length, 1);
    assert.match(notifications[0][0], /\bENOENT\b/);
  });

  test("an unreadable Kit context file is skipped, with a warning", { skip: asRoot }, async () => {
    kitContext("workload", "pi", "## Pi\n");
    kitContext("mixins", "github-mixin", "## GitHub\n");
    chmodSync(join(kitContextDir, "mixins", "github-mixin.md"), 0o000);

    assert.equal(await load(), "## Pi");
    assert.equal(notifications.length, 1);
    assert.match(notifications[0][0], /\bEACCES\b/);
  });

  test("an unreadable Kit context directory is skipped, with a warning", { skip: asRoot }, async () => {
    kitContext("workload", "pi", "## Pi\n");
    kitContext("mixins", "github-mixin", "## GitHub\n");
    const mixinsDir = join(kitContextDir, "mixins");
    chmodSync(mixinsDir, 0o000);

    const loaded = await load();
    chmodSync(mixinsDir, 0o755);

    assert.equal(loaded, "## Pi");
    assert.equal(notifications.length, 1);
    assert.match(notifications[0][0], /\bEACCES\b/);
  });

  test("non-.md files are ignored", async () => {
    kitContext("workload", "pi", "## Pi\n");
    write(join(kitContextDir, "mixins", "github-mixin.txt"), "## GitHub\n");
    mkdirSync(join(kitContextDir, "mixins", "vim-mixin.md"), { recursive: true });

    assert.equal(await load(), "## Pi");
  });
});

describe("finding Kit context overrides in the Pi agent directory", () => {
  beforeEach(() => {
    kitContext("workload", "pi", "## Pi\n");
  });

  test("PI_CODING_AGENT_DIR under ~/ is expanded", async () => {
    process.env.PI_CODING_AGENT_DIR = "~/profiles/work";
    agentDir = join(home, "profiles", "work");
    override("pi", "## My Pi\n");

    assert.equal(await load(), "## My Pi");
  });

  test("PI_CODING_AGENT_DIR of ~ is the home directory", async () => {
    process.env.PI_CODING_AGENT_DIR = "~";
    agentDir = home;
    override("pi", "## My Pi\n");

    assert.equal(await load(), "## My Pi");
  });

  test("defaults to ~/.pi/agent", async () => {
    delete process.env.PI_CODING_AGENT_DIR;
    agentDir = join(home, ".pi", "agent");
    override("pi", "## My Pi\n");

    assert.equal(await load(), "## My Pi");
  });
});

describe("prompt placement", () => {
  test("Kit context goes ahead of the existing appendSystemPrompt", async () => {
    kitContext("workload", "pi", "## Pi\n");
    kitContext("mixins", "github-mixin", "## GitHub\n");
    await startSession();

    assert.equal(await appendedSystemPrompt("My APPEND_SYSTEM.md"), "## Pi\n\n## GitHub\n\nMy APPEND_SYSTEM.md");
  });

  test("with no APPEND_SYSTEM.md, appendSystemPrompt becomes only Kit context", async () => {
    kitContext("workload", "pi", "## Pi\n");
    await startSession();

    assert.equal(await appendedSystemPrompt(""), "## Pi");
  });

  test("with no Kit context, appendSystemPrompt is unchanged", async () => {
    await startSession();

    assert.equal(await appendedSystemPrompt("My APPEND_SYSTEM.md"), "My APPEND_SYSTEM.md");
  });

  test("Kit context is reread on session_start", async () => {
    kitContext("workload", "pi", "## Pi\n");
    await startSession();
    assert.equal(await appendedSystemPrompt(""), "## Pi");

    override("pi", "## My Pi\n");
    await handlers.get("session_start")!({ type: "session_start", reason: "reload" });

    assert.equal(await appendedSystemPrompt(""), "## My Pi");
  });

  test("an unreadable Kit context override is shown as a Pi warning", async () => {
    kitContext("workload", "pi", "## Pi\n");
    mkdirSync(join(agentDir, "pi-kit-context", "pi.md"), { recursive: true });
    await startSession(true);

    assert.equal(notifications.length, 1);
    assert.match(notifications[0][0], /\bEISDIR\b/);
    assert.equal(notifications[0][1], "warning");
    assert.equal(await appendedSystemPrompt(""), "## Pi");
  });

  test("without a Pi UI, an unreadable Kit context override is written to stderr", async (t) => {
    const consoleError = t.mock.method(console, "error", () => {});
    kitContext("workload", "pi", "## Pi\n");
    mkdirSync(join(agentDir, "pi-kit-context", "pi.md"), { recursive: true });
    await startSession(false);

    assert.deepEqual(notifications, []);
    assert.equal(consoleError.mock.callCount(), 1);
    assert.match(consoleError.mock.calls[0].arguments[0], /\bEISDIR\b/);
  });
});
