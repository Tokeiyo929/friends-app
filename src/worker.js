// 朋友展示应用 - Cloudflare Worker（网页 + API 一体）
// 数据：与 contacts-app 共用 Neon Postgres 的 friends 表（微信导入的非亲人好友）
import { neon } from "@neondatabase/serverless";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, PATCH, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, X-Pin",
};

const json = (data, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...CORS },
  });

function html(body) {
  return new Response(body, {
    headers: { "Content-Type": "text/html; charset=utf-8" },
  });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });

    if (typeof env.DATABASE_URL !== "string" || !env.DATABASE_URL) {
      return json({ error: "DATABASE_URL missing" }, 500);
    }
    if (typeof env.CONTACTS_PIN !== "string" || !env.CONTACTS_PIN) {
      return json({ error: "CONTACTS_PIN missing" }, 500);
    }

    // ---------- 登录 ----------
    if (url.pathname === "/api/login" && request.method === "POST") {
      const { pin } = await request.json().catch(() => ({}));
      if (pin === env.CONTACTS_PIN) return json({ ok: true });
      return json({ error: "PIN 错误" }, 401);
    }

    // ---------- API 鉴权 ----------
    if (url.pathname.startsWith("/api/")) {
      const pin = request.headers.get("X-Pin");
      if (pin !== env.CONTACTS_PIN) return json({ error: "未登录" }, 401);
      const sql = neon(env.DATABASE_URL);

      try {
        if (url.pathname === "/api/friends" && request.method === "GET") {
          const rows = await sql`
            SELECT id, wxid, wechat_id, remark, nickname, phone, country, province, city,
                   prefix, signature, description, avatar_url, tags, notes, starred,
                   added_at, updated_at
            FROM friends ORDER BY id`;
          return json({ friends: rows });
        }

        const idMatch = url.pathname.match(/^\/api\/friends\/(\d+)$/);
        if (idMatch && request.method === "GET") {
          const rows = await sql`SELECT * FROM friends WHERE id = ${Number(idMatch[1])}`;
          if (!rows.length) return json({ error: "不存在" }, 404);
          return json({ friend: rows[0] });
        }

        if (idMatch && request.method === "PATCH") {
          const b = await request.json();
          const id = Number(idMatch[1]);
          const params = [];
          const sets = [];
          const push = (col, val) => { params.push(val); sets.push(`${col} = $${params.length}`); };
          if (typeof b.remark === "string") push("remark", b.remark);
          if (typeof b.phone === "string") push("phone", b.phone);
          if (typeof b.notes === "string") push("notes", b.notes);
          if (typeof b.starred === "boolean") push("starred", b.starred);
          if (!sets.length) return json({ error: "无可更新字段" }, 400);
          sets.push("updated_at = now()");
          params.push(id);
          const rows = await sql.query(
            `UPDATE friends SET ${sets.join(", ")} WHERE id = $${params.length} RETURNING *`, params);
          if (!rows.length) return json({ error: "不存在" }, 404);
          return json({ ok: true, friend: rows[0] });
        }

        if (idMatch && request.method === "DELETE") {
          const id = Number(idMatch[1]);
          const rows = await sql`DELETE FROM friends WHERE id = ${id} RETURNING id`;
          if (!rows.length) return json({ error: "不存在" }, 404);
          return json({ ok: true });
        }

        return json({ error: "not found" }, 404);
      } catch (e) {
        return json({ error: String(e.message || e) }, 500);
      }
    }

    // ---------- 静态页面 ----------
    if (url.pathname === "/" || url.pathname === "/index.html") return html(PAGE);
    return new Response("Not found", { status: 404 });
  },
};

// ==================== 前端页面 ====================
const PAGE = `<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover, user-scalable=no">
<title>朋友</title>
<style>
  * { box-sizing: border-box; margin: 0; padding: 0; }
  body { background:#f2f3f5; color:#1a1a1a; font-family:-apple-system,'PingFang SC','Microsoft YaHei',sans-serif; }
  #login { padding:60px 24px; text-align:center; }
  #login h1 { font-size:22px; margin-bottom:8px; }
  #login p { color:#8a8f99; font-size:13px; margin-bottom:24px; }
  #pin { width:100%; max-width:280px; padding:13px 14px; font-size:16px; border:1px solid #ddd; border-radius:12px; text-align:center; }
  #login button { width:100%; max-width:280px; margin-top:14px; padding:13px; font-size:16px; color:#fff; background:#3478f6; border:none; border-radius:12px; }
  .main { max-width:640px; margin:0 auto; padding:20px 16px 60px; }
  .hero { display:flex; align-items:center; justify-content:space-between; padding:0 4px 14px; }
  .hero h1 { font-size:22px; }
  .hero span { color:#8a8f99; font-size:13px; }
  .search { width:100%; padding:12px 14px; font-size:15px; border:none; border-radius:14px; background:#e4e5e8; margin-bottom:14px; }
  .list { background:#fff; border-radius:20px; overflow:hidden; }
  .row { display:flex; align-items:center; gap:12px; padding:12px 16px; border-bottom:1px solid #f0f0f0; cursor:pointer; }
  .row:last-child { border-bottom:none; }
  .avatar { width:42px; height:42px; border-radius:10px; color:#fff; display:flex; align-items:center; justify-content:center; font-size:17px; flex:none; overflow:hidden; }
  .avatar img { width:100%; height:100%; object-fit:cover; }
  .info { flex:1; min-width:0; }
  .name { font-size:16px; }
  .sub { color:#8a8f99; font-size:12.5px; margin-top:2px; overflow:hidden; text-overflow:ellipsis; white-space:nowrap; }
  .meta { color:#8a8f99; font-size:13px; padding:30px; text-align:center; }
  .card { background:#fff; border-radius:20px; padding:18px 16px; margin-top:12px; }
  .frow { display:flex; align-items:flex-start; gap:10px; padding:9px 0; border-bottom:1px solid #f5f5f5; }
  .frow label { width:64px; color:#8a8f99; font-size:13.5px; flex:none; padding-top:2px; }
  .frow .val { flex:1; font-size:14.5px; word-break:break-all; white-space:pre-wrap; }
  .mini { border:none; background:#eef3ff; color:#3478f6; font-size:12px; padding:5px 10px; border-radius:8px; flex:none; }
  .actions { display:flex; gap:10px; margin-top:12px; }
  .btn { flex:1; padding:12px; text-align:center; color:#fff; background:#3478f6; border:none; border-radius:12px; font-size:15px; text-decoration:none; }
  .btn.gray { background:#e9eaee; color:#1a1a1a; }
  .btn.red { background:#ff3b30; }
</style>
</head>
<body>
<div id="login" style="display:none">
  <h1>朋友</h1>
  <p>请输入访问密码</p>
  <input id="pin" type="password" inputmode="numeric" placeholder="····">
  <button onclick="doLogin()">进入</button>
</div>
<div class="main" id="main" style="display:none">
  <div class="hero"><h1>朋友 <span id="cnt"></span></h1><button class="mini" style="padding:8px 14px" onclick="logout()">退出</button></div>
  <input class="search" id="search" placeholder="搜索 备注 / 昵称 / 微信号 / 手机号" oninput="renderList()">
  <div class="list" id="list"></div>
  <div id="detail" style="display:none"></div>
</div>
<script>
var PIN = localStorage.getItem('friends_pin') || '';
var ALL = [];
var CUR = null;
function api(path, opts) {
  opts = opts || {};
  opts.headers = Object.assign({ 'X-Pin': localStorage.getItem('friends_pin') || '' }, opts.headers || {});
  if (opts.body) opts.headers['Content-Type'] = 'application/json';
  return fetch(path, opts).then(function(r){
    if (r.status === 401) { logout(); throw new Error('unauthorized'); }
    return r.json();
  }).then(function(j){ if (j && j.error) throw new Error(j.error); return j; });
}
function showLogin() { document.getElementById('login').style.display='block'; document.getElementById('main').style.display='none'; }
function showMain() { document.getElementById('login').style.display='none'; document.getElementById('main').style.display='block'; load(); }
function doLogin() {
  var p = document.getElementById('pin').value.trim();
  if (!p) return;
  fetch('/api/login', {method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify({pin:p})})
    .then(function(r){ return r.json(); })
    .then(function(j){ if (j.ok) { localStorage.setItem('friends_pin', p); showMain(); } else alert(j.error || 'PIN 错误'); });
}
function logout() { localStorage.removeItem('friends_pin'); location.reload(); }
document.getElementById('pin').addEventListener('keydown', function(e){ if(e.key==='Enter') doLogin(); });

function load() {
  api('/api/friends').then(function(j){
    ALL = j.friends || [];
    document.getElementById('cnt').textContent = ALL.length ? '· ' + ALL.length : '';
    renderList();
  }).catch(function(e){ if(e.message!=='unauthorized') alert('加载失败: '+e.message); });
}
function displayName(c) { return c.remark || c.nickname || c.wechat_id || c.wxid || '(未命名)'; }
function subLine(c) {
  var s = c.remark ? c.nickname : (c.nickname && c.wechat_id ? '微信号: ' + c.wechat_id : (c.wechat_id || c.wxid));
  if (c.phone) s = (s ? s + ' · ' : '') + c.phone;
  return s || '';
}
var COLORS = ['#5aac44','#f5a623','#4a90d9','#e5437a','#9b59b6','#00b8a9','#f0662d','#5c7cfa'];
function colorFor(id) { return COLORS[(id * 7) % COLORS.length]; }
function avatarHtml(c, big) {
  var initial = displayName(c).replace(/[^\\u4e00-\\u9fa5a-zA-Z0-9]/g,'').charAt(0).toUpperCase() || '#';
  var img = c.avatar_url ? '<img src="' + c.avatar_url + '" onerror="this.remove()">' : '';
  var size = big ? 'width:64px;height:64px;font-size:26px;border-radius:16px;' : '';
  return '<div class="avatar" style="background:' + colorFor(c.id) + ';' + size + '">' + img + initial + '</div>';
}
function esc(s) { return String(s == null ? '' : s).replace(/[&<>"']/g, function(m){ return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[m]; }); }
function renderList() {
  var q = document.getElementById('search').value.trim().toLowerCase();
  var rows = ALL.filter(function(c){
    if (!q) return true;
    return [c.remark,c.nickname,c.wechat_id,c.wxid,c.phone].join(' ').toLowerCase().indexOf(q) >= 0;
  });
  rows.sort(function(a,b){ return displayName(a).localeCompare(displayName(b), 'zh-Hans-CN'); });
  var html = '';
  for (var i = 0; i < rows.length; i++) {
    var c = rows[i];
    html += '<div class="row" onclick="openDetail(' + c.id + ')">' + avatarHtml(c)
      + '<div class="info"><div class="name">' + esc(displayName(c)) + '</div>'
      + '<div class="sub">' + esc(subLine(c)) + '</div></div></div>';
  }
  document.getElementById('list').innerHTML = html || '<div class="meta">没有匹配的好友</div>';
}
var PROVINCE_ZH = { Fujian:'福建', Guangdong:'广东', Jiangxi:'江西', Shanghai:'上海', Zhejiang:'浙江', Jiangsu:'江苏', Beijing:'北京', Hunan:'湖南', Hubei:'湖北', Henan:'河南', Sichuan:'四川', Shandong:'山东', Anhui:'安徽', Hebei:'河北' };
var CITY_ZH = { Fuzhou:'福州', Huizhou:'惠州', Shenzhen:'深圳', Nanchang:'南昌', Yichun:'宜春', Xiamen:'厦门', Quanzhou:'泉州', Beijing:'北京', Shanghai:'上海', Guangzhou:'广州', Hangzhou:'杭州', Wuhan:'武汉', Chengdu:'成都', Changsha:'长沙', Jiujiang:'九江', "Ji'an":'吉安' };
function regionText(c) {
  var pv = PROVINCE_ZH[c.province] || c.province || '';
  var ct = CITY_ZH[c.city] || c.city || '';
  var parts = [pv, ct].filter(function(v,i,a){ return v && a.indexOf(v) === i; });
  return parts.join(' · ') || (c.country || '');
}
function openDetail(id) {
  CUR = ALL.find(function(c){ return c.id === id; });
  if (!CUR) return;
  var c = CUR;
  var region = regionText(c);
  var added = c.added_at ? new Date(c.added_at).toLocaleDateString('zh-CN') : '';
  document.getElementById('detail').innerHTML =
    '<div class="card"><div style="display:flex;align-items:center;gap:14px">' + avatarHtml(c, true)
    + '<div><div style="font-size:19px;font-weight:600">' + esc(displayName(c)) + '</div>'
    + (c.nickname && c.remark ? '<div style="color:#8a8f99;font-size:13px;margin-top:3px">昵称: ' + esc(c.nickname) + '</div>' : '') + '</div></div></div>'
    + (c.phone ? '<div class="card"><div class="frow"><label>手机号</label><div class="val">' + esc(c.phone) + '</div><button class="mini" onclick="copyField(\\'phone\\')">复制</button></div></div>'
      + '<div class="actions"><a class="btn" href="tel:' + esc(c.phone) + '">📞 打电话</a>'
      + '<a class="btn" style="background:#34c759" href="sms:' + esc(c.phone) + '">💬 发短信</a></div>' : '')
    + '<div class="card">'
    + (c.wechat_id ? frow('微信号', 'wechat_id') : '')
    + frow('wxid', 'wxid')
    + (region ? frowText('地区', region) : '')
    + (added ? frowText('加好友', added) : '')
    + (c.description ? frowText('描述', c.description) : '')
    + '</div>'
    + '<div class="actions"><button class="btn gray" onclick="closeDetail()">返回</button></div><div style="height:20px"></div>';
  document.getElementById('detail').style.display = 'block';
  document.getElementById('list').style.display = 'none';
  window.scrollTo(0,0);
}
function frow(label, field) {
  var val = CUR ? CUR[field] : '';
  return '<div class="frow"><label>' + label + '</label><div class="val">' + esc(val)
    + '</div><button class="mini" onclick="copyField(\\'' + field + '\\')">复制</button></div>';
}
function frowText(label, val) {
  return '<div class="frow"><label>' + label + '</label><div class="val">' + esc(val) + '</div></div>';
}
function closeDetail() {
  document.getElementById('detail').style.display = 'none';
  document.getElementById('list').style.display = 'block';
  CUR = null;
}
function copyField(field) { if (CUR) copyText(String(CUR[field] == null ? '' : CUR[field])); }
function copyText(t) {
  if (navigator.clipboard) navigator.clipboard.writeText(t).then(function(){}, function(){});
  else { var i = document.createElement('input'); i.value = t; document.body.appendChild(i); i.select(); document.execCommand('copy'); i.remove(); }
}
if (PIN) showMain(); else showLogin();
</script>
</body>
</html>`;
