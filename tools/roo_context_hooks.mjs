#!/usr/bin/env node
// Адаптер хуков context-mode для Roo Code LTS.
// Вызывается патчем dist/extension.js: node roo_context_hooks.mjs pre|post
// JSON payload в stdin: { toolName, toolArgs, cwd, sessionId, text? }.
// Отвечает одной JSON-строкой: {action:"allow"|"deny"|"replace", reason?, text?}.
// Ошибки хука — fail-open (allow), чтобы не ломать работу агента.

import { spawnSync } from "node:child_process";

const HOOK =
  process.env.ROO_CONTEXT_MODE_HOOK ||
  "G:\\programs\\npm-global\\node_modules\\context-mode\\hook.mjs";
const NODE = process.env.ROO_CONTEXT_MODE_NODE || process.execPath;

function readStdin() {
  return new Promise((resolve) => {
    let data = "";
    process.stdin.setEncoding("utf8");
    process.stdin.on("data", (chunk) => (data += chunk));
    process.stdin.on("end", () => resolve(data));
    process.stdin.on("error", () => resolve(data));
  });
}

function runHook(agent, payload, cwd) {
  const r = spawnSync(NODE, [HOOK, "--agent", agent], {
    input: JSON.stringify(payload),
    encoding: "utf8",
    timeout: 4000,
    windowsHide: true,
    cwd: cwd || process.cwd(),
    env: { ...process.env, CLAUDE_PROJECT_DIR: cwd || process.cwd() },
  });
  if (!r || r.status !== 0 || !r.stdout) return null;
  const line = r.stdout.trim().split("\n").pop();
  try {
    return JSON.parse(line);
  } catch {
    return null;
  }
}

function textOf(value) {
  if (typeof value === "string") return value;
  if (Array.isArray(value)) {
    return value
      .map((b) => (b && typeof b.text === "string" ? b.text : ""))
      .filter(Boolean)
      .join("\n");
  }
  if (value && typeof value === "object") {
    if (typeof value.stdout === "string" || typeof value.stderr === "string") {
      const out = typeof value.stdout === "string" ? value.stdout : "";
      const err = typeof value.stderr === "string" ? value.stderr : "";
      return err === "" ? out : out === "" ? err : out + "\n" + err;
    }
    if (value.file && typeof value.file.content === "string") {
      return value.file.content;
    }
    if (typeof value.text === "string") return value.text;
  }
  return null;
}

// Подсказка context-mode приходит с именами инструментов Claude/VS Code;
// в Roo MCP-тулы называются mcp--context-mode--ctx_*. Приводим имена.
function forRoo(text) {
  return String(text)
    .replaceAll("mcp__plugin_context-mode_context-mode__ctx_", "mcp--context-mode--ctx_")
    .replaceAll("mcp__context-mode__ctx_", "mcp--context-mode--ctx_")
    .replaceAll("mcp_context-mode_ctx_", "mcp--context-mode--ctx_");
}

function pre(toolName, args, cwd, sessionId) {
  let hookTool = null;
  let hookArgs = null;
  if (toolName === "execute_command") {
    if (typeof args.command !== "string" || args.command === "") return null;
    hookTool = "bash";
    hookArgs = { command: args.command, cwd };
  } else if (toolName === "read_file") {
    if (typeof args.path !== "string" || args.path === "") return null;
    hookTool = "read_file";
    hookArgs = { filePath: args.path, path: args.path };
    if (typeof args.offset === "number") hookArgs.offset = args.offset;
    if (typeof args.limit === "number") hookArgs.limit = args.limit;
  } else {
    return null;
  }
  const res = runHook(
    "vscode",
    {
      hookEventName: "PreToolUse",
      sessionId: sessionId || "",
      cwd,
      toolName: hookTool,
      toolArgs: hookArgs,
    },
    cwd
  );
  const out = res && res.hookSpecificOutput;
  if (out && out.permissionDecision === "deny") {
    return { action: "deny", reason: forRoo(out.permissionDecisionReason || "denied by context-mode") };
  }
  return null;
}

function post(toolName, args, cwd, sessionId, text) {
  let hookTool = null;
  let hookInput = null;
  if (toolName === "execute_command") {
    hookTool = "Bash";
    hookInput = { command: typeof args.command === "string" ? args.command : "" };
  } else if (toolName === "read_file") {
    hookTool = "Read";
    hookInput = { file_path: typeof args.path === "string" ? args.path : "" };
    if (typeof args.offset === "number") hookInput.offset = args.offset;
    if (typeof args.limit === "number") hookInput.limit = args.limit;
  } else {
    return null;
  }
  const res = runHook(
    "claude-code",
    {
      hook_event_name: "PostToolUse",
      session_id: sessionId || "",
      cwd,
      tool_name: hookTool,
      tool_input: hookInput,
      tool_response: text,
    },
    cwd
  );
  const out = res && res.hookSpecificOutput;
  if (!out || out.updatedToolOutput === undefined) return null;
  const replaced = textOf(out.updatedToolOutput);
  if (replaced === null || replaced === text) return null;
  return { action: "replace", text: forRoo(replaced) };
}

const mode = process.argv[2] || "pre";
const raw = await readStdin();
let result = { action: "allow" };
try {
  const payload = JSON.parse(raw || "{}");
  const cwd = typeof payload.cwd === "string" && payload.cwd ? payload.cwd : process.cwd();
  const toolName = typeof payload.toolName === "string" ? payload.toolName : "";
  const args =
    payload.toolArgs && typeof payload.toolArgs === "object" ? payload.toolArgs : {};
  const sessionId = typeof payload.sessionId === "string" ? payload.sessionId : "";
  let r = null;
  if (mode === "pre") r = pre(toolName, args, cwd, sessionId);
  else if (mode === "post") r = post(toolName, args, cwd, sessionId, String(payload.text ?? ""));
  if (r) result = r;
} catch {
  result = { action: "allow" };
}
process.stdout.write(JSON.stringify(result) + "\n");
