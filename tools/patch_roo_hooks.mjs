#!/usr/bin/env node
// Патчер хуков context-mode для Roo Code LTS.
//   node tools/patch_roo_hooks.mjs            — применить (с бэкапом)
//   node tools/patch_roo_hooks.mjs --remove   — откатить
//   node tools/patch_roo_hooks.mjs --status   — показать состояние
// Адаптер копируется в ~/.roo/roo_context_hooks.mjs (глобально, любая рабочая область).

import { readdirSync, readFileSync, writeFileSync, existsSync, copyFileSync, mkdirSync } from "node:fs";
import { join, dirname } from "node:path";
import { homedir } from "node:os";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const MARKER = "/*ROO_CONTEXT_MODE_HOOKS*/";
const BACKUP_SUFFIX = ".bak-context-mode";
const THIS_DIR = dirname(fileURLToPath(import.meta.url));
const ADAPTER_SRC = join(THIS_DIR, "roo_context_hooks.mjs");
const GLOBAL_DIR = join(homedir(), ".roo");
const ADAPTER_DST = join(GLOBAL_DIR, "roo_context_hooks.mjs");

function findExtension() {
  const root = join(homedir(), ".vscode", "extensions");
  if (!existsSync(root)) return null;
  const dirs = readdirSync(root)
    .filter((n) => n.startsWith("ai-henryalps.roo-code-lts-"))
    .sort()
    .reverse();
  for (const d of dirs) {
    const file = join(root, d, "dist", "extension.js");
    if (existsSync(file)) return file;
  }
  return null;
}

function helperCode() {
  const node = process.execPath.replace(/\\/g, "\\\\");
  const adapter = ADAPTER_DST.replace(/\\/g, "\\\\");
  return `${MARKER}
var __rooCMNode="${node}",__rooCMAdapter="${adapter}";
function __rooCMCall(__mode,__payload){try{const __cp=require("child_process");const __r=__cp.spawnSync(__rooCMNode,[__rooCMAdapter,__mode],{input:JSON.stringify(__payload),encoding:"utf8",timeout:4000,windowsHide:true,env:process.env});if(!__r||__r.status!==0||!__r.stdout)return null;const __line=__r.stdout.trim().split("\\n").pop();return JSON.parse(__line)}catch(__e){return null}}
`;
}

function patch() {
  const file = findExtension();
  if (!file) {
    console.error("Roo Code LTS extension not found");
    process.exit(1);
  }
  const backup = file + BACKUP_SUFFIX;
  const src = readFileSync(file, "utf8");
  if (src.includes(MARKER)) {
    console.log("already patched:", file);
    return 0;
  }
  if (!existsSync(backup)) writeFileSync(backup, src, "utf8");

  const anchor = "await this.execute(o,e,a)}};var cdi=rt(ldi()),ddi=rt(require(\"crypto\"));";
  if (!src.includes(anchor)) {
    console.error("anchor not found in extension.js (version changed?)");
    return 1;
  }
  // 1) helper after "use strict";
  const strict = '"use strict";';
  let out = src.replace(strict, strict + helperCode());
  // 2) wrap handle()
  const wrapped =
    `let __cmTool=this.name;if(__cmTool==="execute_command"||__cmTool==="read_file"){` +
    `let __cmCwd=(e&&e.cwd)||process.cwd(),__cmSid=(e&&e.taskId)||"";` +
    `let __cmPre=__rooCMCall("pre",{toolName:__cmTool,toolArgs:o,cwd:__cmCwd,sessionId:__cmSid});` +
    `if(__cmPre&&__cmPre.action==="deny"){let __cmR=String(__cmPre.reason||"denied");await a.pushToolResult(__cmR.indexOf("context-mode:")===0?__cmR:"context-mode: "+__cmR);return}` +
    `let __cmOrig=a.pushToolResult,__cmDone=false;` +
    `if(typeof __cmOrig==="function"){a={...a,pushToolResult:(__t)=>{if(!__cmDone){__cmDone=true;` +
    `let __txt=typeof __t==="string"?__t:(Array.isArray(__t)?__t.map(__x=>(__x&&typeof __x.text==="string")?__x.text:"").join("\\n"):(__t&&typeof __t==="object"&&typeof __t.text==="string"?__t.text:JSON.stringify(__t)));` +
    `let __cmPost=__rooCMCall("post",{toolName:__cmTool,toolArgs:o,cwd:__cmCwd,sessionId:__cmSid,text:__txt});` +
    `if(__cmPost&&__cmPost.action==="replace"&&typeof __cmPost.text==="string")__t=__cmPost.text}` +
    `return __cmOrig(__t)}}}` +
    `}await this.execute(o,e,a)}};var cdi=rt(ldi()),ddi=rt(require("crypto"));`;
  if (!out.includes(anchor)) {
    console.error("anchor missing after helper injection");
    return 1;
  }
  out = out.replace(anchor, wrapped);

  // syntax check before replacing
  const tmp = file + ".patchtest.cjs";
  writeFileSync(tmp, out, "utf8");
  const chk = spawnSync(process.execPath, ["--check", tmp], { encoding: "utf8" });
  if (chk.status !== 0) {
    console.error("patched bundle syntax check failed:", chk.stderr);
    try { writeFileSync(file, src, "utf8"); } catch {}
    return 1;
  }
  writeFileSync(file, out, "utf8");
  // copy adapter globally
  mkdirSync(GLOBAL_DIR, { recursive: true });
  copyFileSync(ADAPTER_SRC, ADAPTER_DST);
  console.log("patched:", file);
  console.log("adapter:", ADAPTER_DST);
  return 0;
}

function remove() {
  const file = findExtension();
  if (!file) {
    console.error("Roo Code LTS extension not found");
    return 1;
  }
  const backup = file + BACKUP_SUFFIX;
  if (!existsSync(backup)) {
    console.error("backup not found:", backup);
    return 1;
  }
  copyFileSync(backup, file);
  console.log("restored:", file);
  return 0;
}

function status() {
  const file = findExtension();
  if (!file) {
    console.log("extension: not found");
    return 1;
  }
  const src = readFileSync(file, "utf8");
  console.log("extension:", file);
  console.log("patched:", src.includes(MARKER));
  console.log("backup:", existsSync(file + BACKUP_SUFFIX));
  console.log("adapter:", existsSync(ADAPTER_DST));
  return 0;
}

const args = process.argv.slice(2);
let code;
if (args.includes("--remove")) code = remove();
else if (args.includes("--status")) code = status();
else code = patch();
process.exit(code || 0);
