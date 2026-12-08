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
/* 语言                                                                */
/* ------------------------------------------------------------------ */

/* 分工：
 *   界面外壳（按钮、字段名、图例、结局卡）的文字在这张表里，跟着前端走；
 *   游戏内的叙事文本（房间描述、事件、规则页）由后端 content / content_en
 *   两个模块给出，切换语言只要 POST /api/lang。
 * 为什么不把所有文字都塞进这里：叙事文本有几百条，且和规则判定绑在一起，
 * 搬到 JS 之后一旦改了 Prolog 的措辞就会两头不一致。
 *
 * 缺某个 key 时回退中文，再缺就原样显示 key —— 界面上宁可留个英文标签，
 * 也不要出现 undefined。 */
const STRINGS = {
  zh: {
    docTitle: '星烛档案馆：午夜失窃',
    h1: '星烛档案馆',
    sub: '取回天文台的星核，打开撤离闸门并逃出去。',
    undo: '回退',
    restart: '再来一局',
    rules_btn: '查看规则',
    lang_btn: 'English',
    legend_you: '你',
    legend_thief: '盗影',
    legend_warden: '守夜人',
    legend_ground: '地上的物品',
    legend_key: '钥匙',
    legend_hint: '点击相邻房间即可移动',
    panel_log: '记录',
    cmd_placeholder: '输入命令，例如 go n / take brass_key / unlock / escape / wait',
    submit: '执行',
    rules_title: '玩法规则',
    rules_sub: '玩家目标、两个对手的行为，以及道具的用法。',
    rules_loading: '载入中…',
    rules_error: '规则加载失败：',
    rules_backend_down: '（后端是否在运行？）',
    status: '状态',
    f_room: '位置',
    f_phase: '阶段',
    f_turn: '回合',
    f_gate: '闸门',
    f_mark: '标记',
    f_pack: '背包',
    f_ground: '地上',
    f_adv: '对手',
    f_warn: '预警',
    f_status: '局面',
    f_seed: '种子',
    f_planner: '规划器',
    planner_ok: '在线',
    planner_off: '未找到 — 对手退化为贪心走位',
    draft_warn: '下回合有穿堂风',
    empty: '空',
    sep: '、',
    you: '你',
    down: '（倒下）',
    core: '星核',
    key: '钥匙',
    echo_use: '引动残响',
    pick: '拾取',
    look: '查看',
    wait: '等待',
    use_oil: '用灯油',
    use_charm: '用护符',
    unlock: '开锁',
    escape: '撤离',
    ending_win: '你跨出了档案馆',
    ending_lose: '失败',
    ending_win_detail: '共 {turn} 回合，剩余灯火 {lantern}',
    ending_over: '游戏结束',
    new_game: '（新的一局开始）',
    seed_line: '种子 {seed} · {map}',
    undo_log: '（已回退一步，记录从这里重新开始）',
    draft_incoming: '◤ 下一回合有穿堂风；灯火将再降 1 点。',
    draft_over: '（穿堂风已过。）',
    connected: '（已连接。用下方按钮或输入命令开始。）',
    conn_fail: '无法连接后端：',
    lang_switched: '（已切换为中文。）'
  },
  en: {
    docTitle: 'The Star-Candle Archive: A Midnight Theft',
    h1: 'The Star-Candle Archive',
    sub: 'Take the star core from the observatory, open the evacuation gate, and get out.',
    undo: 'Undo',
    restart: 'New run',
    rules_btn: 'Rules',
    lang_btn: '中文',
    legend_you: 'You',
    legend_thief: 'Thief',
    legend_warden: 'Warden',
    legend_ground: 'Items on the floor',
    legend_key: 'Key',
    legend_hint: 'Click an adjacent room to move',
    panel_log: 'Log',
    cmd_placeholder: 'Type a command, e.g. go n / take brass_key / unlock / escape / wait',
    submit: 'Run',
    rules_title: 'Rules',
    rules_sub: 'Your objective, how the two opponents behave, and what each item does.',
    rules_loading: 'Loading...',
    rules_error: 'Could not load the rules: ',
    rules_backend_down: ' (is the backend running?)',
    status: 'Status',
    f_room: 'Room',
    f_phase: 'Phase',
    f_turn: 'Round',
    f_gate: 'Gate',
    f_mark: 'Mark',
    f_pack: 'Pack',
    f_ground: 'Floor',
    f_adv: 'Opponents',
    f_warn: 'Warning',
    f_status: 'Outcome',
    f_seed: 'Seed',
    f_planner: 'Planner',
    planner_ok: 'online',
    planner_off: 'not found — opponents fall back to greedy moves',
    draft_warn: 'A draught comes next round',
    empty: 'empty',
    sep: ', ',
    you: 'You',
    down: ' (down)',
    core: 'Star Core',
    key: 'Key',
    echo_use: 'Invoke echo',
    pick: 'Take ',
    look: 'Look',
    wait: 'Wait',
    use_oil: 'Use oil',
    use_charm: 'Use charm',
    unlock: 'Unlock',
    escape: 'Escape',
    ending_win: 'You stepped out of the archive',
    ending_lose: 'Defeat',
    ending_win_detail: '{turn} rounds, {lantern} lantern points left',
    ending_over: 'Game over',
    new_game: '(a new run begins)',
    seed_line: 'seed {seed} · {map}',
    undo_log: '(stepped back one move; the log restarts here)',
    draft_incoming: '◤ A draught comes next round; the lantern will drop another point.',
    draft_over: '(the draught has passed.)',
    connected: '(connected. Use the buttons below, or type a command.)',
    conn_fail: 'Cannot reach the backend: ',
    lang_switched: '(switched to English.)'
  }
};

/* 语言按钮上写的是「点下去会切到哪种语言」，不是当前语言：
 * 英文界面显示「中文」，中文界面显示「English」—— 写死 EN 等于什么都没说。 */
let lang = 'en';

/* 切语言时往日志里写的那一行：「已切换为中文」/「switched to English」。
 * 不能复用 lang_switched 一个 key：切过去之后语言已经变了，同一个 key
 * 会打出「switched to English」这种和事实相反的句子。 */
function switchedNotice(next) {
  return next === 'en' ? STRINGS.en.lang_switched : STRINGS.zh.lang_switched;
}

function t(key, vars) {
  const table = STRINGS[lang] || STRINGS.zh;
  let s = table[key];
  if (s == null) s = STRINGS.zh[key];
  if (s == null) return key;
  if (vars) for (const [k, v] of Object.entries(vars)) s = s.split('{' + k + '}').join(v);
  return s;
}

/* index.html 里带 data-i18n 的节点按 key 换文本；data-i18n-placeholder 换占位符。
 * 只替换文本节点，不碰 innerHTML —— 这些位置本来就只有纯文本。 */
function applyStaticText() {
  document.documentElement.lang = lang === 'zh' ? 'zh-CN' : 'en';
  document.title = t('docTitle');
  for (const node of document.querySelectorAll('[data-i18n]')) {
    node.textContent = t(node.dataset.i18n);
  }
  for (const node of document.querySelectorAll('[data-i18n-placeholder]')) {
    node.placeholder = t(node.dataset.i18nPlaceholder);
  }
}

/* 切换语言：后端改状态并回一张新快照，前端据此重绘。
 * rulesCache 必须清掉 —— 规则文字是后端按语言给的，不清会继续显示旧语言。 */
async function switchLang() {
  const next = lang === 'zh' ? 'en' : 'zh';
  try {
    const data = await api('/api/lang', { lang: next });
    // 后端拒绝（理论上不会发生，按钮只会送 zh/en）时不要把界面当地已经切了
    if (!data.ok) {
      addLog(data.output || t('conn_fail'), 'bad');
      return;
    }
    rulesCache = null;
    clearLog();
    if (data.state) await applyState(data.state);
    // 用 next 而不是当前的 t()：applyState 之后 lang 已经是新的了
    addLog(switchedNotice(next), 'meta');
    if (!$('rules-modal').hidden) renderRules();
  } catch (e) {
    addLog(t('conn_fail') + e.message, 'bad');
  }
}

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
      // 地图块以图例行收尾；中英两种界面都要认得，否则英文模式下会漏剥
      if (/@\s*=\s*(你|you)/i.test(line)) inMap = false;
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
    if (here) marks.push({ color: 'var(--player)', label: t('you') });
    for (const adv of state.adversaries) {
      if (adv.room === r.id) {
        // 盗影出局后不再行动，地图上把它画成一个灰点，和活着的对手区分开
        marks.push({
          color: adv.dead ? 'var(--dead)' : (adv.id === 'thief' ? 'var(--thief)' : 'var(--warden)'),
          label: adv.dead ? adv.title + t('down') : adv.title,
          dead: !!adv.dead
        });
      }
    }
    // 星核在被拾走之前，全图都能看到它在哪个房间
    if (state.coreRoom === r.id) {
      marks.push({ color: 'var(--core)', label: t('core'), core: true });
    }
    // 钥匙同样全程可见 —— 它和星核是胜利必需的两件东西
    if (state.keyRoom === r.id) {
      marks.push({ color: 'var(--key)', label: t('key'), core: true });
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
  const sep = t('sep');

  // 灯火条
  const cells = [];
  for (let i = 0; i < s.lanternMax; i++) {
    const on = i < s.lantern;
    const low = s.lantern <= 3 && on;
    cells.push(`<div class="cell${on ? (low ? ' low' : ' on') : ''}"></div>`);
  }

  const inv = s.inventory.length
    ? s.inventory.map(i => i.title).join(sep)
    : t('empty');

  const ground = s.ground.length
    ? s.ground.map(i => i.title).join(sep)
    : t('empty');

  const advs = s.adversaries
    .map(a => `${a.title}${a.dead ? t('down') : ''} ${a.roomTitle}`)
    .join(' · ');

  const carrierWarn = s.carrier === 'marked' ? ' warn' : '';
  const statusCls = s.status === 'won' ? ' good' : (s.status === 'lost' ? ' warn' : '');

  $('status').innerHTML = `
    <div class="panel-title">${t('status')}</div>
    <div class="lantern">
      <div class="bar">${cells.join('')}</div>
      <div class="num">${s.lantern} / ${s.lanternMax}</div>
    </div>
    <div class="fields">
      <div class="field"><span class="k">${t('f_room')}</span><span class="v">${s.roomTitle}</span></div>
      <div class="field"><span class="k">${t('f_phase')}</span><span class="v">${s.phaseTitle}</span></div>
      <div class="field"><span class="k">${t('f_turn')}</span><span class="v">${s.turn}</span></div>
      <div class="field"><span class="k">${t('f_gate')}</span><span class="v">${s.gateTitle}</span></div>
      <div class="field"><span class="k">${t('f_mark')}</span><span class="v${carrierWarn}">${s.carrierTitle}</span></div>
      <div class="field"><span class="k">${t('f_pack')}</span><span class="v">${inv} · ${s.weight}/${s.capacity}</span></div>
      <div class="field"><span class="k">${t('f_ground')}</span><span class="v">${ground}</span></div>
      <div class="field"><span class="k">${t('f_adv')}</span><span class="v">${advs}</span></div>
      ${s.draftIncoming
        ? `<div class="field"><span class="k">${t('f_warn')}</span><span class="v warn">${t('draft_warn')}</span></div>`
        : ''}
      <div class="field"><span class="k">${t('f_status')}</span><span class="v${statusCls}">${s.statusTitle}</span></div>
      <div class="field"><span class="k">${t('f_planner')}</span><span class="v${s.planner && s.planner.ok ? '' : ' warn'}" style="font-size:12px">${s.planner && s.planner.ok ? `${t('planner_ok')} · ${s.planner.source}` : t('planner_off')}</span></div>
      <div class="field"><span class="k">${t('f_seed')}</span><span class="v" style="color:#6b7280;font-size:12px">${s.seed} · ${s.map}</span></div>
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
      add(t('echo_use'), 'use core_echo', 'pick');
    } else {
      add(`${t('pick')}${item.title}`, `take ${item.id}`, 'pick');
    }
  }

  add(t('look'), 'look');
  add(t('wait'), 'wait');

  if (state.inventory.some(i => i.id === 'lamp_oil')) add(t('use_oil'), 'use lamp_oil');
  if (state.inventory.some(i => i.id === 'ward_charm')) add(t('use_charm'), 'use ward_charm');
  if (state.inventory.some(i => i.id === 'brass_key')) add(t('unlock'), 'unlock');
  if (state.room === 'gatehouse') add(t('escape'), 'escape');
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
    ? t('ending_win_detail', { turn: state.turn, lantern: state.lantern })
    : (state.loss ? state.loss.title : t('ending_over'));

  wrap.innerHTML = `
    <div class="card">
      <h2>${win ? t('ending_win') : t('ending_lose')}</h2>
      <p>${detail}</p>
      <button id="again">${t('restart')}</button>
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
    body.innerHTML = `<div class="rules-loading">${t('rules_loading')}</div>`;
    try {
      const data = await api('/api/rules');
      rulesCache = data.sections || [];
    } catch (e) {
      body.innerHTML = `<div class="rules-loading">${t('rules_error')}${e.message}${t('rules_backend_down')}</div>`;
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

/* 页头按钮：回退 / 再来一局 / 切换语言。
 * 回退的可用性完全由后端给（state.canUndo），前端不自己猜有没有历史。 */
function bindHeaderActions() {
  $('undo-btn').onclick = undoStep;
  $('restart-btn').onclick = resetGame;
  $('lang-btn').onclick = switchLang;
}

/* ------------------------------------------------------------------ */
/* 主流程                                                              */
/* ------------------------------------------------------------------ */

async function applyState(next) {
  state = next;
  // 语言以后端为准：页面刷新、切语言、重开一局都走这里，前端不另存一份
  if (next && next.lang) lang = next.lang;
  applyStaticText();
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
  addLog(t('new_game'));
  if (data.state) addLog(t('seed_line', { seed: data.state.seed, map: data.state.map }), 'meta');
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
  addLog(t('undo_log'), 'meta');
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
 * 约定：行内带标记字符 = 「需要你立刻知道的事」。
 *   ◤  中文：被缠住、盗影被震住、引动残响、穿堂风
 *   !  英文：同上（ASCII 感叹号，渲染时会被剥掉，玩家只看到橙色正文）
 * 后端不打样式、只打标记，颜色由 CSS 决定。
 *
 * 三个坑，改这段之前先看一眼：
 *   1. 判定必须用「包含」而不是「以…开头」：终端输出里标记前面还有事件前缀
 *      （`  × ◤ 盗影被震住…`），按行首匹配永远不成立。
 *   2. 英文标记一开始写的是 `<<`，而 `format/2` 的 `~w` 里 `<` 不特殊，
 *      真正的问题是它和 HTML 转义/正则都不友好，改成 `!`。
 *   3. 剥标记的正则要和判定同源，不能判定认 `!` 而剥的时候漏掉 ——
 *      否则日志里会留下一个孤零零的感叹号。
 */
const HILITE_MARKERS = ['◤', '!'];

function addOutput(text) {
  const cleaned = stripAsciiMap(text);
  if (!cleaned) return;
  for (const line of cleaned.split('\n')) {
    if (!line.trim()) continue;
    if (HILITE_MARKERS.some(m => line.includes(m))) {
      // 去掉事件前缀（× 或 ·）与标记字符，只留下正文
      const body = line
        .replace(/^\s*[×·›]\s*/, '')
        .replace(/^\s*(?:◤|!)\s*/, '')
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

  // 穿堂风走自己的红色样式（.entry.draft），比 alert 的橙色更重，
  // 所以这里用 'draft' 而不是 'alert'；文案里那个 ◤ 只是终端侧的同款记号，
  // addLog 直接塞 textContent，不经过 addOutput，所以不会被剥掉。
  if (incoming && !draftAnnounced) {
    addLog(t('draft_incoming'), 'draft');
  } else if (!incoming && draftAnnounced) {
    addLog(t('draft_over'), 'draft-over');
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
  applyStaticText();   // 先按默认语言铺一遍，别等 /api/state 回来才有字
  try {
    const data = await api('/api/state');
    await applyState(data.state);
    addLog(t('connected'));
  } catch (e) {
    addLog(t('conn_fail') + e.message, 'bad');
  }
})();
