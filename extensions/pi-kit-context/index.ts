import { lstatSync, readdirSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const DEFAULT_KIT_CONTEXT_DIR = "/home/agent/.local/share/pi-kit-context";
const OVERRIDES_DIR_NAME = "pi-kit-context";

type WarnLog = (message: string) => void;

function resolveKitContextDir(): string {
  return process.env.PI_KIT_CONTEXT_DIR || DEFAULT_KIT_CONTEXT_DIR;
}

function resolveAgentDir(): string {
  const dir = process.env.PI_CODING_AGENT_DIR;
  // default Pi agent directory is ~/.pi/agent
  if (!dir) return join(homedir(), ".pi", "agent");
  // Replace tilde with full path
  if (dir === "~") return homedir();
  if (dir?.startsWith("~/")) return join(homedir(), dir.slice(2));
  return dir;
}

function errorCode(error: unknown): string {
  return (error as { code?: string }).code ?? String(error);
}

function isMissing(code: string): boolean {
  return code === "ENOENT";
}

function markdownFiles(dir: string, warn: WarnLog): string[] {
  try {
    return readdirSync(dir, { withFileTypes: true })
      .filter((entry) => entry.isFile() && entry.name.endsWith(".md"))
      .map((entry) => entry.name)
      .sort();
  } catch (error) {
    const code = errorCode(error);
    // ignore a missing entry, otherwise warn with error
    if (!isMissing(code)) warn(`cannot list Kit context in ${dir} (${code}); skipping it`);
    return [];
  }
}

function readText(path: string, onUnreadable: (code: string) => void): string | undefined {
  try {
    return readFileSync(path, "utf8");
  } catch (error) {
    const code = errorCode(error);
    const isBrokenSymlink = isMissing(code) && lstatSync(path, { throwIfNoEntry: false }) !== undefined;
    if (!isMissing(code) || isBrokenSymlink) onUnreadable(code);
    return undefined;
  }
}

function trimWhitespace(text: string): string {
  return text.replace(/^(?:[ \t]*\r?\n)+/, "").trimEnd();
}

function loadKitContext(warn: WarnLog): string {
  const kitContextDir = resolveKitContextDir();
  const overridesDir = join(resolveAgentDir(), OVERRIDES_DIR_NAME);
  const blocks: string[] = [];

  for (const group of ["workload", "mixins"]) {
    const contextDir = join(kitContextDir, group);
    for (const kitName of markdownFiles(contextDir, warn)) {
      const overridePath = join(overridesDir, kitName);
      const kitPath = join(contextDir, kitName);
      let text = readText(overridePath, (code) => {
        warn(`cannot read Kit context override ${overridePath} (${code}): default Kit context remains active.`);
      });
      // No override found (including empty files)
      if (text === undefined) {
        text = readText(kitPath, (code) => {
          warn(`cannot read Kit context ${kitPath} (${code}): skipping`);
        }) ?? "";
      }
      const block = trimWhitespace(text);
      if (block) blocks.push(block);
    }
  }
  return blocks.join("\n\n");
}

export default function (pi: ExtensionAPI) {
  let kitContext = "";

  // session_start also fires on /reload: edits to Kit context overrides apply immediately
  pi.on("session_start", async (_event, ctx) => {
    const logWarning: WarnLog = (message) => {
      if (ctx.hasUI) ctx.ui.notify(`pi-kit-context: ${message}`, "warning");
      else console.error(`pi-kit-context: ${message}`);
    };
    kitContext = loadKitContext(logWarning);
  });

  pi.on("before_agent_start", async (event) => {
    // kitContext loaded on session_start
    if (!kitContext) return;
    const options = event.systemPromptOptions;
    // APPEND_SYSTEM.md becomes options.appendSystemPrompt
    // joins kitContext with the appendSystemPrompt, dropping empty values
    options.appendSystemPrompt = [kitContext, options.appendSystemPrompt]
      .filter((part) => part)
      .join("\n\n");
  });
}
