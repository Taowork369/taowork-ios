#!/usr/bin/env node
// Tao work AI 远程调试客户端（零依赖，Node >= 18）
//
// 线上中继只放行固定 action 白名单，diagnostics 在其中且 params 原样透传。
// 因此所有调试子命令统一走：POST /v1/call  body { action: "diagnostics", params: { debug: <sub>, ... } }
// 鉴权走 query（Bearer header 会被公网网关剥掉），token 从 server.js 读取，绝不入库。

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
// tools/ 在 taowork_flutter/ 下，工作区根目录是其上一级。
const WORKSPACE = path.resolve(__dirname, '..', '..');

const RELAY = process.env.TAOWORK_RELAY_BASE || 'https://taowork-control-relay.app.workbuddy.host';
const SHARE = process.env.TAOWORK_SHARE_CODE || 'TQNQIFRW6R';

function resolveToken() {
  if (process.env.TAOWORK_TOKEN) return process.env.TAOWORK_TOKEN;
  const serverJs = path.join(WORKSPACE, 'taowork_relay_v2', 'server.js');
  try {
    const src = fs.readFileSync(serverJs, 'utf8');
    const m = src.match(/RELAY_TOKEN\s*=\s*['"]([^'"]+)['"]/);
    if (m && m[1]) return m[1];
  } catch (_) { /* fall through */ }
  console.error('无法读取中继 token：请设置 TAOWORK_TOKEN 或确认 taowork_relay_v2/server.js 存在');
  process.exit(3);
}
const TOKEN = resolveToken();

function authQuery(extra = {}) {
  const p = new URLSearchParams({ sharecode: SHARE, token: TOKEN });
  for (const [k, v] of Object.entries(extra)) p.set(k, String(v));
  return p.toString();
}

function out(obj) { console.log(JSON.stringify(obj, null, 2)); }
function fail(msg, code = 1) { console.error(msg); process.exit(code); }

/** 基础调用：POST /v1/call?sharecode&token&wait */
async function call(action, params = {}, wait = 20) {
  const url = `${RELAY}/v1/call?${authQuery({ wait })}`;
  let resp, body;
  try {
    resp = await fetch(url, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ action, params }),
      signal: AbortSignal.timeout((wait + 10) * 1000),
    });
    body = await resp.json();
  } catch (e) {
    fail(`网络错误：${e.message}`, 3);
  }
  if (!resp.ok) {
    fail(`中继 HTTP ${resp.status}：${body?.message || body?.error || JSON.stringify(body)}`, 1);
  }
  if (body?.state === 'pending') {
    fail('App 不在前台/离线：请打开 Tao work 并保持前台亮屏后重试', 2);
  }
  if (body?.ok === false) {
    fail(`执行失败：${body.message || ''} ${body.data?.error || ''}`.trim(), 1);
  }
  return body;
}

/** 调试子命令：diagnostics + params.debug */
async function debug(sub, extra = {}, wait = 20) {
  const params = { debug: sub, ...extra };
  const body = await call('diagnostics', params, wait);
  const data = body?.data || {};
  if (data.error) {
    fail(`debug ${sub} 失败：${data.error} ${data.message || ''}`.trim(), 1);
  }
  return data;
}

function parseFlags(argv) {
  const flags = {};
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (!a.startsWith('--')) continue;
    const key = a.slice(2);
    if (key === 'exact' || key === 'clear') { flags[key] = true; continue; }
    const next = argv[i + 1];
    if (next === undefined || next.startsWith('--')) { flags[key] = true; continue; }
    flags[key] = next; i++;
  }
  return flags;
}

async function device() {
  const url = `${RELAY}/v1/device?${authQuery()}`;
  let resp, body;
  try {
    resp = await fetch(url, { signal: AbortSignal.timeout(15000) });
    body = await resp.json();
  } catch (e) { fail(`网络错误：${e.message}`, 3); }
  if (!resp.ok) fail(`中继 HTTP ${resp.status}：${JSON.stringify(body)}`, 1);
  out({ online: body.online, lastSeenAgoMs: body.lastSeenAgoMs, pendingCommands: body.pendingCommands });
}

async function waitOnline(timeoutSec = 300) {
  const deadline = Date.now() + timeoutSec * 1000;
  let last = null;
  while (Date.now() < deadline) {
    try {
      const url = `${RELAY}/v1/device?${authQuery()}`;
      const resp = await fetch(url, { signal: AbortSignal.timeout(10000) });
      const body = await resp.json();
      last = body;
      if (body.online) {
        out({ online: true, lastSeenAgoMs: body.lastSeenAgoMs });
        return;
      }
    } catch (_) { /* retry */ }
    await new Promise((r) => setTimeout(r, 3000));
  }
  fail(`等待设备上线超时（${timeoutSec}s）：最后状态 ${JSON.stringify(last)}`, 2);
}

function shotPath() {
  const d = new Date();
  const p = (n) => String(n).padStart(2, '0');
  const stamp = `${d.getFullYear()}${p(d.getMonth() + 1)}${p(d.getDate())}-${p(d.getHours())}${p(d.getMinutes())}${p(d.getSeconds())}`;
  const dir = path.join(WORKSPACE, 'ai-debug', 'shots');
  fs.mkdirSync(dir, { recursive: true });
  return path.join(dir, `shot-${stamp}.jpg`);
}

async function cmdShot(f) {
  const params = {};
  if (f.scale !== undefined) params.scale = Number(f.scale);
  if (f.quality !== undefined) params.quality = Number(f.quality);
  if (f.crop) params.crop = String(f.crop).split(',').map(Number);
  if (f.budget !== undefined) params.budget = Number(f.budget);
  const data = await debug('screenshot', params, 25);
  const b64 = data.base64;
  if (!b64) fail(`截图未返回 base64：${JSON.stringify({ ...data, base64: undefined })}`, 1);
  const buf = Buffer.from(b64, 'base64');
  const dest = f.out || shotPath();
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.writeFileSync(dest, buf);
  out({
    path: dest,
    format: data.format,
    width: data.width,
    height: data.height,
    bytes: buf.length,
    b64Chars: b64.length,
    scaleUsed: data.scaleUsed,
    qualityUsed: data.qualityUsed,
    orientation: data.orientation,
    window: data.window,
  });
}

async function cmdUi(f) {
  const data = await debug('ui', { max: f.max !== undefined ? Number(f.max) : 80 });
  if (data.error) fail(`ui 失败：${data.error}`, 1);
  console.log('route:', JSON.stringify(data.route));
  console.log('screen:', JSON.stringify(data.screen));
  console.log('counts:', JSON.stringify(data.counts), 'truncated:', data.truncated);
  console.log('--- elements ---');
  for (const [i, el] of (data.elements || []).entries()) {
    const fr = (el.frame || []).map((v) => Math.round(v)).join(',');
    console.log(`[${i}] ${el.src} ${el.type} id="${el.id || ''}" label="${el.label || ''}" ${fr} enabled=${el.enabled}`);
  }
  console.log('--- hookIds ---');
  console.log((data.hookIds || []).join(', '));
}

async function cmdTap(f) {
  if (!f.id && !f.label) fail('请提供 --id 或 --label', 1);
  const params = {};
  if (f.id) params.id = f.id;
  if (f.label) params.label = f.label;
  if (f.exact) params.exact = true;
  if (f.index !== undefined) params.index = Number(f.index);
  const data = await debug('tap', params);
  out(data);
}

async function cmdExec(f) {
  if (!f.action) fail('请提供 --action', 1);
  let params = {};
  if (f.params) {
    try { params = JSON.parse(f.params); } catch (e) { fail(`--params 不是合法 JSON：${e.message}`, 1); }
  }
  const data = await debug('exec', { action: f.action, params });
  out(data);
}

async function cmdRaw(f) {
  if (!f.action) fail('请提供 --action', 1);
  let params = {};
  if (f.params) {
    try { params = JSON.parse(f.params); } catch (e) { fail(`--params 不是合法 JSON：${e.message}`, 1); }
  }
  const body = await call(f.action, params, f.wait !== undefined ? Number(f.wait) : 20);
  out(body);
}

const HELP = `
Tao work AI 远程调试客户端
用法：node tools/ai_debug.mjs <命令> [参数]

命令：
  device                          查看设备在线状态 {online,lastSeenAgoMs,pendingCommands}
  wait-online [--timeout 300]     等待 App 上线（每 3s 轮询）
  ping                            心跳测试
  raw --action A [--params JSON]  直接调用白名单 action
  exec --action A [--params JSON] 透传调用任意 XiaoDouCommand action
  shot [--scale .35] [--quality .5] [--crop x,y,w,h] [--out file.jpg]
                                  真机截图，base64 解码落盘
  ui [--max 80]                   列出 UI 元素与 hook
  tap (--id ID | --label TEXT) [--exact] [--index 0]
                                  点击控件（hook / uikit / ax）
  logs [--tail 50]                读取环形日志 + 挂起 + 上次会话
  crash [--clear]                 读取/清除崩溃记录
  perf                            性能与状态快照
  note --text "..."               写入一条注释日志
  help                            本帮助

所有调试指令走 diagnostics + params.debug；鉴权走 query token。
`;

async function main() {
  const [cmd, ...rest] = process.argv.slice(2);
  const f = parseFlags(rest);
  switch (cmd) {
    case 'device': return device();
    case 'wait-online': return waitOnline(f.timeout !== undefined ? Number(f.timeout) : 300);
    case 'ping': return out(await call('ping', {}));
    case 'raw': return cmdRaw(f);
    case 'exec': return cmdExec(f);
    case 'shot': return cmdShot(f);
    case 'ui': return cmdUi(f);
    case 'tap': return cmdTap(f);
    case 'logs': return out(await debug('logs', { tail: f.tail !== undefined ? Number(f.tail) : 50 }));
    case 'crash': return out(await debug('crash', f.clear ? { clear: true } : {}));
    case 'perf': return out(await debug('perf', {}));
    case 'note': {
      if (!f.text) fail('请提供 --text', 1);
      return out(await debug('note', { text: f.text }));
    }
    case 'help':
    case undefined: console.log(HELP); return;
    default: fail(`未知命令：${cmd}\n${HELP}`, 1);
  }
}

main().catch((e) => fail(`未捕获错误：${e.stack || e.message}`, 3));
