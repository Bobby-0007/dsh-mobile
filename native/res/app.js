/* DSH · 设备内 agent 前端 */
(function () {
  'use strict';
  var N = window.native;
  var $ = function (s) { return document.querySelector(s); };
  var DEF = {
    wda: 'http://127.0.0.1:8100',
    base: 'http://111.170.151.50:18800/v1',
    key: 'sk-WdMVYOz5iw_qPvXI_wx6AvZgZmrqYgQOI87cmgWAU_ZKz98aXLuh4Mjo4w',
    model: 'deepseek-v4.1-flash',
    steps: 20
  };
  var cfg = Object.assign({}, DEF);
  var sid = null;
  var busy = false;

  /* ---------- config ---------- */
  async function loadCfg() {
    try {
      var v = await N('defaults.get', { key: 'cfg' });
      if (v && typeof v === 'object') cfg = Object.assign({}, DEF, v);
      if (!cfg.key || !String(cfg.key).trim()) cfg.key = DEF.key;
    } catch (e) {}
    $('#cfgWda').value = cfg.wda;
    $('#cfgBase').value = cfg.base;
    $('#cfgKey').value = cfg.key;
    $('#cfgModel').value = cfg.model;
    $('#cfgSteps').value = cfg.steps;
  }
  async function saveCfg() {
    cfg = {
      wda: $('#cfgWda').value.trim() || DEF.wda,
      base: $('#cfgBase').value.trim(),
      key: $('#cfgKey').value.trim(),
      model: $('#cfgModel').value.trim() || DEF.model,
      steps: parseInt($('#cfgSteps').value, 10) || DEF.steps
    };
    await N('defaults.set', { key: 'cfg', value: cfg });
    sid = null;
    toast('已保存');
  }

  /* ---------- nav ---------- */
  function movePill(btn) {
    var pill = $('#navPill');
    var r = btn.getBoundingClientRect(), pr = btn.parentElement.getBoundingClientRect();
    pill.style.width = r.width + 'px';
    pill.style.transform = 'translateX(' + (r.left - pr.left - 4) + 'px)';
  }
  document.querySelectorAll('.nav-btn').forEach(function (b) {
    b.addEventListener('click', function () {
      document.querySelectorAll('.nav-btn').forEach(function (x) { x.classList.remove('active'); });
      b.classList.add('active');
      movePill(b);
      document.querySelectorAll('.view').forEach(function (v) { v.classList.remove('active'); });
      $('#view-' + b.dataset.tab).classList.add('active');
    });
  });

  /* ---------- toast / glow ---------- */
  var glowTimer = null;
  function glow(text) {
    $('#glowText').textContent = text || '正在操作';
    $('#glow').classList.add('show');
  }
  function unglow() { $('#glow').classList.remove('show'); }
  function toast(t) { glow(t); clearTimeout(glowTimer); glowTimer = setTimeout(unglow, 1400); }

  /* ---------- chat ui ---------- */
  function addMsg(role, text) {
    var em = $('#empty'); if (em) em.style.display = 'none';
    var d = document.createElement('div');
    d.className = 'msg ' + role;
    var b = document.createElement('div');
    b.className = 'bubble';
    b.textContent = text;
    d.appendChild(b);
    $('#msgs').appendChild(d);
    scrollBottom();
    return d;
  }
  function addNode(node) {
    var em = $('#empty'); if (em) em.style.display = 'none';
    $('#msgs').appendChild(node);
    scrollBottom();
    return node;
  }
  function scrollBottom() {
    var m = $('#msgs');
    requestAnimationFrame(function () { m.scrollTop = m.scrollHeight; });
  }

  /* ---------- http / wda ---------- */
  async function http(o) { return await N('http', o); }

  async function httpRetry(o, tries) {
    tries = tries || 3;
    var last = null;
    for (var i = 0; i < tries; i++) {
      try { return await http(o); }
      catch (e) {
        last = e;
        await new Promise(function (r) { setTimeout(r, 500 * (i + 1)); });
      }
    }
    throw last || new Error('http failed');
  }

  async function wda(path, method, body, timeout) {
    var r = await http({
      url: cfg.wda + path,
      method: method || 'GET',
      headers: { 'Content-Type': 'application/json' },
      body: body ? JSON.stringify(body) : null,
      timeout: timeout || 90
    });
    var txt = r.text || '';
    if (r.status >= 400) throw new Error('WDA ' + r.status + ' ' + txt.slice(0, 160));
    if (!txt) return {};
    try { return JSON.parse(txt); } catch (e) { return { raw: txt }; }
  }

  async function status() {
    var s = await wda('/status', 'GET', null, 8);
    return s.value || s;
  }

  async function ensureSession(force) {
    if (sid && !force) return sid;
    var s = await wda('/session', 'POST', { capabilities: {} }, 20);
    var v = s.value || s;
    sid = v.sessionId || v.sessionID || (v.sessionId === undefined && v.capabilities ? null : null);
    if (!sid) throw new Error('无法建立 WDA session');
    return sid;
  }

  async function call(path, method, body, retry) {
    try {
      await ensureSession();
      var r = await wda('/session/' + sid + path, method, body);
      return r.value;
    } catch (e) {
      if (retry !== false && /session|does not exist|404/i.test(e.message)) {
        sid = null; await ensureSession(true);
        var r2 = await wda('/session/' + sid + path, method, body);
        return r2.value;
      }
      throw e;
    }
  }

  /* ---------- screenshot ---------- */
  async function shotB64(quality) {
    var v = await call('/screenshot', 'GET');
    var b64 = typeof v === 'string' ? v : (v && v.screenshot) || '';
    return b64;
  }
  function downscale(b64, maxW, q) {
    return new Promise(function (res, rej) {
      var img = new Image();
      img.onload = function () {
        var sc = Math.min(1, maxW / img.width);
        var c = document.createElement('canvas');
        c.width = Math.round(img.width * sc);
        c.height = Math.round(img.height * sc);
        c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
        res({ url: c.toDataURL('image/jpeg', q || 0.62), w: img.width, h: img.height, cw: c.width, ch: c.height });
      };
      img.onerror = function () { rej(new Error('截图解码失败')); };
      img.src = 'data:image/png;base64,' + b64;
    });
  }

  /* ---------- actions ---------- */
  function mkActions(x, y) {
    return {
      actions: [{
        type: 'pointer', id: 'finger1', parameters: { pointerType: 'touch' },
        actions: [
          { type: 'pointerMove', duration: 0, x: x, y: y },
          { type: 'pointerDown', button: 0 },
          { type: 'pause', duration: 80 + Math.floor(Math.random() * 60) },
          { type: 'pointerUp', button: 0 }
        ]
      }]
    };
  }
  function mkSwipe(x1, y1, x2, y2, ms) {
    var n = 8, acts = [{ type: 'pointerMove', duration: 0, x: x1, y: y1 }, { type: 'pointerDown', button: 0 }];
    for (var i = 1; i <= n; i++) {
      var t = i / n;
      var x = Math.round(x1 + (x2 - x1) * t + (Math.random() * 3 - 1.5));
      var y = Math.round(y1 + (y2 - y1) * t + (Math.random() * 3 - 1.5));
      acts.push({ type: 'pointerMove', duration: Math.round((ms || 400) / n), x: x, y: y });
    }
    acts.push({ type: 'pointerUp', button: 0 });
    return { actions: [{ type: 'pointer', id: 'finger1', parameters: { pointerType: 'touch' }, actions: acts }] };
  }

  async function doType(text) {
    var v = await call('/element/active', 'GET', null, false).catch(function () { return null; });
    var eid = v && (v.ELEMENT || v['element-6066-11e4-a52e-4f735466cecf']);
    if (!eid) throw new Error('没有聚焦的输入框');
    var arr = Array.from(text);
    await call('/element/' + eid + '/value', 'POST', { text: text, value: arr }, false);
  }

  async function runAction(a, size) {
    var W = size.width, H = size.height;
    switch (a.action) {
      case 'tap':
        await call('/actions', 'POST', mkActions(Math.round(a.x), Math.round(a.y)), false);
        break;
      case 'swipe':
        await call('/actions', 'POST', mkSwipe(a.x1, a.y1, a.x2, a.y2, a.ms || 400), false);
        break;
      case 'type':
        await doType(a.text || '');
        break;
      case 'key':
        if ((a.name || 'return') === 'return') { await doType('\n'); }
        else if (a.name === 'home') { await call('/actions', 'POST', mkSwipe(W / 2, H - 6, W / 2, H * 0.45, 260), false); }
        break;
      case 'home':
        await call('/actions', 'POST', mkSwipe(W / 2, H - 6, W / 2, H * 0.45, 260), false);
        break;
      case 'launch':
        await call('/wda/apps/launch', 'POST', { bundleId: a.bundle }, false);
        break;
      case 'wait':
        await new Promise(function (r) { setTimeout(r, Math.min(4000, a.ms || 800)); });
        break;
      default:
        break;
    }
  }

  /* ---------- llm ---------- */
  function sysPrompt(W, H) {
    return [
      '你是一个操作 iPad 的智能体。你会看到当前屏幕截图（逻辑点坐标系 ' + W + 'x' + H + '）。',
      '每次只输出一个 JSON 动作，不要输出任何解释、不要用代码块包裹。',
      '可用动作：',
      '{"action":"tap","x":数字,"y":数字}',
      '{"action":"swipe","x1":,"y1":,"x2":,"y2":,"ms":400}',
      '{"action":"type","text":"字符串"}   （需先点进输入框）',
      '{"action":"key","name":"return"} / {"action":"home"}',
      '{"action":"launch","bundle":"com.apple.Preferences"}',
      '{"action":"wait","ms":800}',
      '{"action":"reply","text":"直接回复用户的话"}   （纯聊天、询问、无需操作屏幕时用这个）',
      '{"action":"done","result":"完成说明"}',
      '坐标必须是截图对应的逻辑点坐标。判断任务已完成时立刻输出 done。',
      '如果用户只是打招呼、闲聊、提问而不需要动屏幕，第一步就直接输出 reply，不要乱点。'
    ].join('\n');
  }

  async function llm(messages) {
    var r = await httpRetry({
      url: cfg.base.replace(/\/$/, '') + '/chat/completions',
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'Authorization': 'Bearer ' + cfg.key },
      body: JSON.stringify({ model: cfg.model, messages: messages, temperature: 0.2, max_tokens: 512 }),
      timeout: 120
    }, 4);
    if (r.status >= 400) throw new Error('模型 ' + r.status + ' ' + (r.text || '').slice(0, 200));
    var j = JSON.parse(r.text);
    var c = j.choices && j.choices[0] && j.choices[0].message && j.choices[0].message.content;
    return (c || '').trim();
  }

  function pickJson(s) {
    var i = s.indexOf('{'), depth = 0;
    for (var k = i; k < s.length; k++) {
      if (s[k] === '{') depth++;
      else if (s[k] === '}') { depth--; if (depth === 0) { try { return JSON.parse(s.slice(i, k + 1)); } catch (e) { return null; } } }
    }
    return null;
  }

  /* ---------- agent loop ---------- */
  async function runTask(goal) {
    if (busy) return;
    busy = true;
    $('#send').disabled = true;
    addMsg('user', goal);

    var trace = document.createElement('div');
    trace.className = 'msg assistant';
    var steps = document.createElement('div');
    steps.className = 'steps';
    trace.appendChild(steps);
    addNode(trace);

    try {
      var st = await status();
      if (!st || !st.ready) throw new Error('WDA 未就绪（先手动打开 WebDriverAgent）');
      var sizeV = await call('/window/size', 'GET').catch(function () { return null; });
      var W = sizeV && sizeV.width ? Math.round(sizeV.width) : 1366;
      var H = sizeV && sizeV.height ? Math.round(sizeV.height) : 1024;

      var messages = [{ role: 'system', content: sysPrompt(W, H) }];
      var maxSteps = cfg.steps || 20;
      var finished = null;

      for (var i = 1; i <= maxSteps; i++) {
        glow('第 ' + i + ' 步 · 看屏幕');
        var raw = await shotB64();
        var img = await downscale(raw, 1024, 0.6);
        messages.push({
          role: 'user',
          content: [
            { type: 'text', text: '任务：' + goal + '\n第 ' + i + ' 步，这是当前屏幕。给出下一个动作 JSON。' },
            { type: 'image_url', image_url: { url: img.url } }
          ]
        });

        glow('第 ' + i + ' 步 · 思考');
        var out = await llm(messages);
        messages.push({ role: 'assistant', content: out });
        var act = pickJson(out);
        if (!act) { steps.innerHTML += '<div>看不懂模型输出，重试</div>'; continue; }

        var line = document.createElement('div');
        line.textContent = (i + '. ' + (act.action || '?') +
          (act.action === 'tap' ? ' (' + Math.round(act.x) + ',' + Math.round(act.y) + ')' : '') +
          (act.text ? ' 「' + act.text + '」' : '') +
          (act.bundle ? ' ' + act.bundle : '') +
          (act.result ? ' → ' + act.result : ''));
        if (act.action === 'reply') { finished = act.text || act.result || ''; break; }
        steps.appendChild(line);
        scrollBottom();

        if (act.action === 'done') { finished = act.result || '完成'; break; }
        glow('第 ' + i + ' 步 · 执行');
        await runAction(act, { width: W, height: H });
        await new Promise(function (r) { setTimeout(r, 550); });
      }

      if (!steps.children.length && trace.parentNode) trace.parentNode.removeChild(trace);
      unglow();
      if (finished) addMsg('assistant', finished);
      else addMsg('assistant', '达到步数上限，先停在这里。');
    } catch (e) {
      unglow();
      addMsg('assistant', '出错了：' + (e && e.message ? e.message : e));
    } finally {
      busy = false;
      $('#send').disabled = false;
    }
  }

  /* ---------- composer ---------- */
  function submit() {
    var t = $('#input').value.trim();
    if (!t || busy) return;
    $('#input').value = '';
    $('#input').style.height = 'auto';
    runTask(t);
  }
  $('#send').addEventListener('click', submit);
  $('#input').addEventListener('keydown', function (e) {
    if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); submit(); }
  });
  $('#input').addEventListener('input', function () {
    this.style.height = 'auto';
    this.style.height = Math.min(120, this.scrollHeight) + 'px';
  });
  document.querySelectorAll('.chip').forEach(function (c) {
    c.addEventListener('click', function () { $('#input').value = c.dataset.go; submit(); });
  });

  /* ---------- settings actions ---------- */
  $('#save').addEventListener('click', saveCfg);
  $('#btnStatus').addEventListener('click', async function () {
    var el = $('#wdaStatus');
    el.textContent = '检测中…';
    try {
      cfg.wda = $('#cfgWda').value.trim() || DEF.wda;
      sid = null;
      var s = await status();
      el.textContent = 'ready=' + s.ready + ' · ' + (s.build ? 'build ' + s.build.version : '') + ' · ' + (s.os ? s.os.name + ' ' + s.os.version : '');
    } catch (e) { el.textContent = '连不上：' + e.message; }
  });
  $('#btnFiles').addEventListener('click', async function () {
    var box = $('#fileList');
    box.innerHTML = '';
    try {
      var list = await N('fs.list', { path: '' });
      if (!Array.isArray(list)) throw new Error(list && list.error || '读取失败');
      if (!list.length) { box.innerHTML = '<div><span>（空）</span><span></span></div>'; return; }
      list.forEach(function (f) {
        var d = document.createElement('div');
        d.innerHTML = '<span></span><span></span>';
        d.children[0].textContent = f.name;
        d.children[1].textContent = f.dir ? 'dir' : (Math.round(f.size / 1024) + 'K');
        box.appendChild(d);
      });
    } catch (e) { box.textContent = e.message; }
  });
  $('#webGo').addEventListener('click', function () {
    var u = $('#webUrl').value.trim();
    if (!u) return;
    if (!/^https?:\/\//i.test(u)) u = 'https://' + u;
    N('openurl', { url: u });
  });

  /* ---------- boot ---------- */
  (async function boot() {
    await loadCfg();
    try {
      var inf = await N('info', {});
      $('#devInfo').textContent = (inf.name || '') + ' · ' + (inf.model || '') + '\n' + (inf.system || '') + '\n' + (inf.docs || '');
    } catch (e) { $('#devInfo').textContent = '读取失败'; }
    var act = document.querySelector('.nav-btn.active');
    if (act) movePill(act);
    window.addEventListener('resize', function () {
      var a = document.querySelector('.nav-btn.active');
      if (a) movePill(a);
    });
  })();
})();
