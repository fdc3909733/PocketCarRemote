#!/usr/bin/env node
/**
 * 口袋遥控 · 云端中转服务（零依赖，Node 18+）
 *
 * iPhone 端 → 这里 → 常开的安卓机（口袋车控）
 *
 * 协议：
 *   POST /cmd?action=lock|unlock|climate|find   iPhone 下发指令
 *   GET  /pending                               安卓端取走待执行指令
 *   POST /report                                安卓端回传车况 { locked, battery, rangeKm, cabinTemp, message }
 *   GET  /status                                iPhone 读取最近车况
 *
 * 启动：node server.js
 * 建议加一层鉴权（下面 TOKEN 常量），手机端在 URL 里带上 ?token=xxx
 */

const http = require('http');
const { URL } = require('url');

const PORT = process.env.PORT || 8787;
const TOKEN = process.env.TOKEN || '';          // 留空则不校验
const CMD_TTL_MS = 90 * 1000;                   // 指令 90 秒内有效

let pending = [];        // [{ action, at }]
let snapshot = { message: '尚未收到安卓端回传' };
let lastCmdAt = 0;

function json(res, code, obj) {
  const body = JSON.stringify(obj);
  res.writeHead(code, {
    'Content-Type': 'application/json; charset=utf-8',
    'Content-Length': Buffer.byteLength(body)
  });
  res.end(body);
}

function authorized(url) {
  if (!TOKEN) return true;
  return url.searchParams.get('token') === TOKEN;
}

const server = http.createServer((req, res) => {
  const url = new URL(req.url, `http://${req.headers.host || 'localhost'}`);
  const path = url.pathname.replace(/\/+$/, '');

  if (!authorized(url)) return json(res, 401, { ok: false, message: 'token 不正确' });

  // iPhone 下发
  if (path === '/cmd' && req.method === 'POST') {
    const action = url.searchParams.get('action');
    if (!['lock', 'unlock', 'climate', 'find'].includes(action)) {
      return json(res, 400, { ok: false, message: '未知动作' });
    }
    // 同一动作 5 秒内去重，避免连点
    const now = Date.now();
    pending = pending.filter(item => now - item.at < CMD_TTL_MS);
    const dup = pending.find(item => item.action === action);
    if (dup) {
      return json(res, 200, { ok: true, message: '指令已在下发队列中', snapshot });
    }
    pending.push({ action, at: now });
    lastCmdAt = now;
    console.log(`[cmd] ${action}  队列长度=${pending.length}`);
    return json(res, 200, { ok: true, message: '已下发，等待安卓端执行', snapshot });
  }

  // 安卓端取指令
  if (path === '/pending' && req.method === 'GET') {
    const now = Date.now();
    pending = pending.filter(item => now - item.at < CMD_TTL_MS);
    const queue = pending.splice(0, pending.length);
    return json(res, 200, { ok: true, commands: queue });
  }

  // 安卓端回传车况
  if (path === '/report' && req.method === 'POST') {
    let raw = '';
    req.on('data', chunk => { raw += chunk; if (raw.length > 65536) req.destroy(); });
    req.on('end', () => {
      try {
        const data = JSON.parse(raw || '{}');
        snapshot = {
          locked: typeof data.locked === 'boolean' ? data.locked : snapshot.locked,
          battery: Number.isFinite(data.battery) ? data.battery : snapshot.battery,
          rangeKm: Number.isFinite(data.rangeKm) ? data.rangeKm : snapshot.rangeKm,
          cabinTemp: Number.isFinite(data.cabinTemp) ? data.cabinTemp : snapshot.cabinTemp,
          updatedAt: new Date().toISOString(),
          message: typeof data.message === 'string' ? data.message : snapshot.message
        };
        console.log('[report]', JSON.stringify(snapshot));
        json(res, 200, { ok: true });
      } catch (e) {
        json(res, 400, { ok: false, message: 'JSON 解析失败' });
      }
    });
    return;
  }

  // iPhone 读车况
  if (path === '/status' && req.method === 'GET') {
    const since = Date.now() - lastCmdAt;
    const msg = since < 3000 && lastCmdAt ? '指令已发出，等待车辆响应' : snapshot.message;
    return json(res, 200, Object.assign({}, snapshot, { message: msg }));
  }

  if (path === '/' || path === '/health') {
    return json(res, 200, { ok: true, service: 'pocket-car-remote-relay', pending: pending.length });
  }

  json(res, 404, { ok: false, message: 'not found' });
});

server.listen(PORT, () => {
  console.log(`中转服务已启动: http://0.0.0.0:${PORT}  (token ${TOKEN ? '已启用' : '未启用'})`);
});
