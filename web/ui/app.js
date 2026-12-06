/*  app.js -- 星烛档案馆 Web 界面逻辑。负责人：丁。
 *
 *  职责划分：所有规则都在 Prolog 里，前端只做三件事 ——
 *    1. 把 /api/state 返回的快照画成 SVG 地图与状态面板；
 *    2. 把玩家的命令原样 POST 给 /api/command；
 *    3. 把返回的文本追加到日志。
 *  前端不做任何状态推导，避免出现「界面显示的和 Prolog 认为的不一致」。
 */

const SVG_NS = 'http://www.w3.org/2000/svg';
const ROOM_W = 140;
const ROOM_H = 70;

const $ = id => document.getElementById(id);
const el = (tag, attrs = {}, text) => {
  const node = document.createElementNS(SVG_NS, tag);
  for (const [k, v] of Object.entries(attrs)) node.setAttribute(k, v);
  if (text != null) node.textContent = text;
  return node;
};

let state = null;

/* ------------------------------------------------------------------ */
/* 通信                                                                */
/* ------------------------------------------------------------------ */

async function api(path, body) {
  const opts = body
    ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) }
    : { method: 'GET' };
  // no-store：否则浏览器会缓存 /api/state，重开一局后还显示上一局的种子
  const res = await fetch(path, { ...opts, cache: 'no-store' });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return res.json();
}

/* ------------------------------------------------------------------ */
/* 日志                                                                */
/* ------------------------------------------------------------------ */

/**
 * 去掉文本里的 ASCII 地图块。
 * 浏览器里已经有 SVG 版地图，日志再贴一遍字符画只会淹没事件文本。
 * 块以「+-----+」这类边框行开始，以「@ = 你」结束，见 ui:show_map/0。
 */
function stripAsciiMap(text) {
  if (!text) return '';
  const out = [];
  let inMap = false;
  for (const line of text.split('\n')) {
    if (!inMap && /^\s*\+\-{5,}\+/.test(line)) { inMap = true; continue; }
    if (inMap) {
      if (/@\s*=\s*你/.test(line)) inMap = false;
      continue;
    }
    out.push(line);
  }
  return out.join('\n').replace(/\n{3,}/g, '\n\n').trim();
}

function addLog(text, kind) {
  if (!text) return;
  const box = $('log-body');
  const div = document.createElement('div');
  div.className = 'entry' + (kind ? ' ' + kind : '');
  div.textContent = text;
  box.appendChild(div);
  box.scrollTop = box.scrollHeight;
}

function clearLog() {
  $('log-body').innerHTML = '';
}

/* ------------------------------------------------------------------ */
/* 地图                                                                */
/* ------------------------------------------------------------------ */

function roomById(id) {
  return state.rooms.find(r => r.id === id);
}

function centre(r) {
  return [r.x + ROOM_W / 2, r.y + ROOM_H / 2];
}

function renderMap() {
  const svg = $('map');
  svg.innerHTML = '';
  // 画布大小由后端按当前模板给出：不同模板的图宽高不同
  svg.setAttribute('viewBox', `0 0 ${state.canvasW} ${state.canvasH}`);

  // 1. 先画连线，房间方块后画会盖住线头，看起来正好接在边框上
  for (const [a, b] of state.links) {
    const ra = roomById(a), rb = roomById(b);
    if (!ra || !rb) continue;
    const [x1, y1] = centre(ra), [x2, y2] = centre(rb);
    svg.appendChild(el('line', {
      x1, y1, x2, y2,
      stroke: '#3a404c', 'stroke-width': 2
    }));
  }

  // 2. 房间
  for (const r of state.rooms) {
    const here = r.id === state.room;
    const reachable = state.exits.some(e => e.to === r.id);

    const g = el('g', { class: 'room' });

    g.appendChild(el('rect', {
      x: r.x, y: r.y, width: ROOM_W, height: ROOM_H, rx: 9,
      fill: here ? '#1f2a22' : '#1b1f27',
      stroke: here ? 'var(--player)' : (reachable ? '#4a5262' : '#2c313b'),
      'stroke-width': here ? 2.5 : 1.5
    }));

    g.appendChild(el('text', {
      x: r.x + ROOM_W / 2,
      y: r.y + ROOM_H / 2 - 4,
      'text-anchor': 'middle',
      'dominant-baseline': 'middle',
      fill: here ? 'var(--player)' : '#d7d9de',
      'font-size': 16,
      'font-weight': here ? 600 : 400
    }, r.title));

    // 房间底部的标记行：玩家 / 对手 / 物品
    const marks = [];
    if (here) marks.push({ color: 'var(--player)', label: '你' });
    for (const adv of state.adversaries) {
      if (adv.room === r.id) {
        // 盗影出局后不再行动，地图上把它画成一个灰点，和活着的对手区分开
        marks.push({
          color: adv.dead ? 'var(--dead)' : (adv.id === 'thief' ? 'var(--thief)' : 'var(--warden)'),
          label: adv.dead ? adv.title + '（倒下）' : adv.title,
          dead: !!adv.dead
        });
      }
    }
    // 星核在被拾走之前，全图都能看到它在哪个房间
    if (state.coreRoom === r.id) {
      marks.push({ color: 'var(--core)', label: '星核', core: true });
    }
    // 黄铜钥匙同样全程可见 —— 它和星核是胜利必需的两件东西
    if (state.keyRoom === r.id) {
      marks.push({ color: 'var(--key)', label: '钥匙', core: true });
    }
    if (here) {
      for (const item of state.ground) {
        // 星核与钥匙已经有专属标记，别重复画
        if (item.id === 'star_core' || item.id === 'brass_key') continue;
        marks.push({ color: 'var(--core)', label: item.title });
      }
    }

    const step = 46;
    const startX = r.x + ROOM_W / 2 - (marks.length - 1) * step / 2;
    marks.forEach((m, i) => {
      const cx = startX + i * step;
      const cy = r.y + ROOM_H - 13;
      if (m.core) {
        // 星核画成菱形，和普通物品的圆点区分开
        g.appendChild(el('rect', {
          x: cx - 4, y: cy - 8, width: 8, height: 8,
          transform: `rotate(45 ${cx} ${cy - 4})`,
          fill: m.color
        }));
      } else if (m.dead) {
        // 出局的盗影：灰色实心点（比活着的对手大一圈，方便一眼看见）
        g.appendChild(el('circle', { cx, cy: cy - 4, r: 4.5, fill: m.color }));
      } else {
        g.appendChild(el('circle', { cx, cy: cy - 4, r: 3.5, fill: m.color }));
      }
      g.appendChild(el('text', {
        x: cx, y: cy + 8,
        'text-anchor': 'middle',
        fill: m.color,
        'font-size': 10
      }, m.label));
    });

    // 可走的房间才显示手型并可点
    const exit = state.exits.find(e => e.to === r.id);
    if (exit) {
      g.style.cursor = 'pointer';
      g.addEventListener('click', () => runCommand('go ' + exit.dir));
    }

    svg.appendChild(g);
  }
}

/* ------------------------------------------------------------------ */
/* 状态面板                                                            */
/* ------------------------------------------------------------------ */

function renderStatus() {
  const s = state;

  // 灯火条
  const cells = [];
  for (let i = 0; i < s.lanternMax; i++) {
    const on = i < s.lantern;
    const low = s.lantern <= 3 && on;
    cells.push(`<div class="cell${on ? (low ? ' low' : ' on') : ''}"></div>`);
  }

  const inv = s.inventory.length
    ? s.inventory.map(i => i.title).join('、')
    : '空';

  const ground = s.ground.length
    ? s.ground.map(i => i.title).join('、')
    : '空';

  const advs = s.adversaries
    .map(a => `${a.title}${a.dead ? '（倒下）' : ''} ${a.roomTitle}`)
    .join(' · ');

  const carrierWarn = s.carrier === 'marked' ? ' warn' : '';
  const statusCls = s.status === 'won' ? ' good' : (s.status === 'lost' ? ' warn' : '');

  $('status').innerHTML = `
    <div class="panel-title">状态</div>
    <div class="lantern">
      <div class="bar">${cells.join('')}</div>
      <div class="num">${s.lantern} / ${s.lanternMax}</div>
    </div>
    <div class="fields">
      <div class="field"><span class="k">位置</span><span class="v">${s.roomTitle}</span></div>
      <div class="field"><span class="k">阶段</span><span class="v">${s.phaseTitle}</span></div>
      <div class="field"><span class="k">回合</span><span class="v">${s.turn}</span></div>
      <div class="field"><span class="k">闸门</span><span class="v">${s.gateTitle}</span></div>
      <div class="field"><span class="k">标记</span><span class="v${carrierWarn}">${s.carrierTitle}</span></div>
      <div class="field"><span class="k">背包</span><span class="v">${inv} · ${s.weight}/${s.capacity}</span></div>
      <div class="field"><span class="k">地上</span><span class="v">${ground}</span></div>
      <div class="field"><span class="k">对手</span><span class="v">${advs}</span></div>
      ${s.draftIncoming
        ? '<div class="field"><span class="k">预警</span><span class="v warn">下回合有穿堂风</span></div>'
        : ''}
      <div class="field"><span class="k">局面</span><span class="v${statusCls}">${s.statusTitle}</span></div>
      <div class="field"><span class="k">种子</span><span class="v" style="color:#6b7280;font-size:12px">${s.seed} · ${s.map}</span></div>
    </div>
  `;
}

/* ------------------------------------------------------------------ */
/* 快捷按钮                                                            */
/* ------------------------------------------------------------------ */

function renderQuick() {
  const box = $('quick');
  box.innerHTML = '';

  const add = (label, cmd, cls) => {
    const b = document.createElement('button');
    b.textContent = label;
    b.className = cls || '';
    b.onclick = () => runCommand(cmd);
    if (state.status !== 'running') b.disabled = true;
    box.appendChild(b);
  };

  // 方向：只显示当前房间真的有的出口
  for (const e of state.exits) {
    add(`${e.dirTitle} ${e.title}`, `go ${e.dir}`, 'dir');
  }

  // 地上物品一键拾取；星核残响是即用道具，站在旁边直接引动，不进背包
  for (const item of state.ground) {
    if (item.id === 'core_echo') {
      add('引动残响', 'use core_echo', 'pick');
    } else {
      add(`拾取${item.title}`, `take ${item.id}`, 'pick');
    }
  }

  add('查看', 'look');
  add('等待', 'wait');

  if (state.inventory.some(i => i.id === 'lamp_oil')) add('用灯油', 'use lamp_oil');
  if (state.inventory.some(i => i.id === 'ward_charm')) add('用护符', 'use ward_charm');
  if (state.inventory.some(i => i.id === 'brass_key')) add('开锁', 'unlock');
  if (state.room === 'gatehouse') add('撤离', 'escape');
}

/* ------------------------------------------------------------------ */
/* 结局                                                                */
/* ------------------------------------------------------------------ */

function checkEnding() {
  const old = document.querySelector('.ending');
  if (old) old.remove();
  if (state.status === 'running') return;

  const win = state.status === 'won';
  const wrap = document.createElement('div');
  wrap.className = 'ending ' + (win ? 'win' : 'lose');

  const detail = win
    ? `共 ${state.turn} 回合，剩余灯火 ${state.lantern}`
    : (state.loss ? state.loss.title : '游戏结束');

  wrap.innerHTML = `
    <div class="card">
      <h2>${win ? '你跨出了档案馆' : '失败'}</h2>
      <p>${detail}</p>
      <button id="again">再来一局</button>
    </div>
  `;
  document.body.appendChild(wrap);
  $('again').onclick = resetGame;
}

/* ------------------------------------------------------------------ */
/* 规则弹层                                                            */
/* ------------------------------------------------------------------ */

/* 规则内容由 /api/rules 提供（源头是 content:rule_section/4），
 * 抓一次就缓存 —— 这些文字在一局里不会变，没必要每次打开都请求。
 * 万一后端挂了，弹层里显示错误而不是空白，玩家至少知道发生了什么。 */
let rulesCache = null;

async function renderRules() {
  const body = $('rules-body');

  if (!rulesCache) {
    body.innerHTML = '<div class="rules-loading">载入中…</div>';
    try {
      const data = await api('/api/rules');
      rulesCache = data.sections || [];
    } catch (e) {
      body.innerHTML = `<div class="rules-loading">规则加载失败：${e.message}（后端是否在运行？）</div>`;
      return;
    }
  }

  body.innerHTML = rulesCache.map(sec => {
    const items = sec.items.map(it => {
      // 前后端都走 textContent 语义：这里只转义，不把内容当 HTML 解析
      const label = it.label ? `<b>${esc(it.label)}</b>` : '';
      return `<li>${label}${esc(it.text)}</li>`;
    }).join('');
    return `
      <section class="rules-section sec-${sec.key}">
        <h3>${esc(sec.title)}</h3>
        <p class="tagline">${esc(sec.tagline)}</p>
        <ul>${items}</ul>
      </section>`;
  }).join('');
}

function esc(s) {
  return String(s == null ? '' : s)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;');
}

function openRules() {
  $('rules-modal').hidden = false;
  $('rules-body').scrollTop = 0;
  renderRules();
}

function closeRules() {
  $('rules-modal').hidden = true;
}

function bindRules() {
  $('rules-btn').onclick = openRules;
  $('rules-close').onclick = closeRules;
  // 点遮罩空白处也关掉，但点卡片内部不关
  $('rules-modal').addEventListener('click', ev => {
    if (ev.target === $('rules-modal')) closeRules();
  });
  document.addEventListener('keydown', ev => {
    if (ev.key === 'Escape' && !$('rules-modal').hidden) closeRules();
  });
}

/* 页头两个演示按钮：回退 / 再来一局。
 * 回退的可用性完全由后端给（state.canUndo），前端不自己猜有没有历史。 */
function bindHeaderActions() {
  $('undo-btn').onclick = undoStep;
  $('restart-btn').onclick = resetGame;
}

/* ------------------------------------------------------------------ */
/* 主流程                                                              */
/* ------------------------------------------------------------------ */

async function applyState(next) {
  state = next;
  renderMap();
  renderStatus();
  renderQuick();
  renderHeaderButtons();
  checkEnding();
  announceDraft();
}

/* 回退按钮的启用状态跟着后端走：没有历史就禁用，避免点了没反应。 */
function renderHeaderButtons() {
  const btn = $('undo-btn');
  if (btn) btn.disabled = !state || !state.canUndo;
}

async function resetGame() {
  clearLog();
  draftAnnounced = false;
  const data = await api('/api/reset', {});
  addLog('（新的一局开始）');
  if (data.state) addLog(`种子 ${data.state.seed} · ${data.state.map}`, 'meta');
  await applyState(data.state);
}

/* 回退一步（演示用）。
 *
 * 日志不能只删最后几行 —— 回退后局面整体回到了上一步，
 * 逐行撤销日志几乎必错（一次操作会产出多行）。所以整段清空，
 * 只留一行说明，让玩家知道记录是从这里重新开始的。 */
async function undoStep() {
  if (!state || !state.canUndo) return;
  const data = await api('/api/undo', {});
  clearLog();
  draftAnnounced = false;
  addLog('（已回退一步，记录从这里重新开始）', 'meta');
  if (data.state) await applyState(data.state);
}

async function runCommand(cmd) {
  if (!state || state.status !== 'running') return;
  addLog(`archive> ${cmd}`, 'cmd');

  const data = await api('/api/command', { cmd });
  if (data.output) addOutput(data.output);
  if (data.state) await applyState(data.state);
}

/**
 * 把后端返回的一段输出写进记录，逐行判断是否该高亮。
 *
 * 约定：含 ◤ 的行是「需要你立刻知道的事」——被缠住、盗影被震住。
 * 这些不在 Prolog 侧染色（后端不该管显示），而是打一个可见的标记字符，
 * 由前端负责样式。
 *
 * 注意判定用的是「包含」而不是「以…开头」：终端输出里 ◤ 前面还有事件前缀
 * （`  × ◤ 盗影被震住…`），按行首匹配会永远不成立 —— 之前那版就是这么失效的。
 * 标记字符本身会在渲染时去掉，玩家看不到它。
 */
function addOutput(text) {
  const cleaned = stripAsciiMap(text);
  if (!cleaned) return;
  for (const line of cleaned.split('\n')) {
    if (!line.trim()) continue;
    if (line.includes('◤')) {
      // 去掉事件前缀（× 或 ·）与标记字符，只留下正文
      const body = line
        .replace(/^\s*[×·›]\s*/, '')
        .replace(/^\s*◤\s*/, '')
        .trim();
      addLog(body, 'alert');
    } else {
      addLog(line, null);
    }
  }
}

/* 穿堂风预告。
 *
 * 后端提前一回合决定「下一回合吹不吹」，这里只在**状态变化的那一刻**往记录里
 * 写一行红色提示 —— 不能每回合都写，否则日志会被同一条提示刷满。
 * 开头那句「下回合」之所以成立，是因为判定发生在玩家行动结算之后、对手行动之前。
 */
let draftAnnounced = false;

function announceDraft() {
  if (!state) return;
  const incoming = !!state.draftIncoming;

  if (incoming && !draftAnnounced) {
    addLog('◤ 下一回合有穿堂风；灯火将再降 1 点。', 'draft');
  } else if (!incoming && draftAnnounced) {
    addLog('（穿堂风已过。）', 'draft-over');
  }
  draftAnnounced = incoming;
}

function bindForm() {
  const form = $('cmd-form');
  const input = $('cmd');
  form.onsubmit = async ev => {
    ev.preventDefault();
    const cmd = input.value.trim();
    if (!cmd) return;
    input.value = '';
    await runCommand(cmd);
  };
  // ↑↓ 取回历史命令
  const history = [];
  let idx = -1;
  input.addEventListener('keydown', ev => {
    if (ev.key === 'ArrowUp' && history.length) {
      idx = Math.max(0, idx < 0 ? history.length - 1 : idx - 1);
      input.value = history[idx];
      ev.preventDefault();
    } else if (ev.key === 'ArrowDown' && history.length) {
      if (idx >= 0 && idx < history.length - 1) {
        idx++;
        input.value = history[idx];
      } else {
        idx = -1;
        input.value = '';
      }
      ev.preventDefault();
    }
  });
  form.addEventListener('submit', () => {
    if (input.value.trim()) history.push(input.value.trim());
  });
}

(async function init() {
  bindForm();
  bindRules();
  bindHeaderActions();
  try {
    const data = await api('/api/state');
    addLog('（已连接。用下方按钮或输入命令开始。）');
    await applyState(data.state);
  } catch (e) {
    addLog('无法连接后端：' + e.message, 'bad');
  }
})();
