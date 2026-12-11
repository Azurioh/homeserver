// homeserver — page de secours multi-machines (Cloudflare Worker)
//
// Côté machine (chemins /poll et /ack, exemptés d'Access) :
//   en-têtes  Authorization: Bearer <token de la machine>   X-Host: <nom de la machine>
//   Le Worker compare le SHA-256 du token avec la clé KV « host:<nom> » écrite par Terraform.
//
// Côté humain (page / et /api, protégées par Access + TRIGGER_SECRET) :
//   POST /api {secret, action, host}   action = status | restart-tailscale | restart-cloudflared | restart-all | reboot

const ACTIONS = ["restart-tailscale", "restart-cloudflared", "restart-all", "reboot"];
const HOST_RE = /^[a-z0-9-]{1,63}$/;
const enc = new TextEncoder();

function safeEqual(a, b) {
  if (!a || !b) return false;
  const x = enc.encode(a);
  const y = enc.encode(b);
  if (x.byteLength !== y.byteLength) return false;
  return crypto.subtle.timingSafeEqual(x, y);
}

async function sha256hex(s) {
  const d = await crypto.subtle.digest("SHA-256", enc.encode(s));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

function bearer(req) {
  const h = req.headers.get("Authorization") || "";
  return h.startsWith("Bearer ") ? h.slice(7) : "";
}

const json = (o, s = 200) =>
  new Response(JSON.stringify(o), {
    status: s,
    headers: { "content-type": "application/json", "cache-control": "no-store" },
  });

const text = (t, s = 200) => new Response(t, { status: s, headers: { "cache-control": "no-store" } });

// Renvoie le nom de la machine si le token est valide, sinon null.
async function machineAuth(req, env) {
  const host = (req.headers.get("X-Host") || "").toLowerCase();
  const token = bearer(req);
  if (!HOST_RE.test(host) || !token) return null;
  const rec = await env.TRIGGER_KV.get(`host:${host}`, "json");
  if (!rec || !rec.token_sha256) return null;
  return safeEqual(await sha256hex(token), rec.token_sha256) ? host : null;
}

async function listHosts(env) {
  const hosts = [];
  let cursor;
  do {
    const page = await env.TRIGGER_KV.list({ prefix: "host:", cursor });
    for (const k of page.keys) hosts.push(k.name.slice(5));
    cursor = page.list_complete ? undefined : page.cursor;
  } while (cursor);
  return hosts.sort();
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);

    // ----- Machines -----
    if (url.pathname === "/poll" && req.method === "GET") {
      const host = await machineAuth(req, env);
      if (!host) return text("unauthorized", 401);
      const p = await env.TRIGGER_KV.get(`pending:${host}`, "json");
      return text(p ? `${p.id} ${p.action}` : "");
    }

    if (url.pathname === "/ack" && req.method === "POST") {
      const host = await machineAuth(req, env);
      if (!host) return text("unauthorized", 401);
      const body = (await req.text()).slice(0, 500);
      const id = body.split(" ")[0];
      await env.TRIGGER_KV.put(`ack:${host}`, JSON.stringify({ text: body, at: new Date().toISOString() }));
      const p = await env.TRIGGER_KV.get(`pending:${host}`, "json");
      if (p && p.id === id) await env.TRIGGER_KV.delete(`pending:${host}`);
      return text("ok");
    }

    // ----- Humain -----
    if (url.pathname === "/api" && req.method === "POST") {
      let body;
      try {
        body = await req.json();
      } catch {
        return json({ error: "bad json" }, 400);
      }
      if (!safeEqual(body.secret || "", env.TRIGGER_SECRET)) return json({ error: "unauthorized" }, 401);

      if (body.action === "status") {
        const hosts = await listHosts(env);
        const state = await Promise.all(
          hosts.map(async (h) => ({
            host: h,
            pending: await env.TRIGGER_KV.get(`pending:${h}`, "json"),
            last_ack: await env.TRIGGER_KV.get(`ack:${h}`, "json"),
          })),
        );
        return json({ hosts: state });
      }

      const host = String(body.host || "").toLowerCase();
      if (!HOST_RE.test(host) || !(await env.TRIGGER_KV.get(`host:${host}`))) {
        return json({ error: "machine inconnue" }, 400);
      }
      if (!ACTIONS.includes(body.action)) return json({ error: "action inconnue" }, 400);

      const id = Date.now().toString(36) + Math.random().toString(36).slice(2, 8);
      const pending = { id, action: body.action, created: new Date().toISOString() };
      await env.TRIGGER_KV.put(`pending:${host}`, JSON.stringify(pending), { expirationTtl: 3600 });
      return json({ ok: true, host, pending });
    }

    if (url.pathname === "/" && req.method === "GET") {
      return new Response(PAGE, {
        headers: { "content-type": "text/html; charset=utf-8", "cache-control": "no-store" },
      });
    }

    return text("not found", 404);
  },
};

// Pas de « ${ » dans la page : elle est dans un template literal.
const PAGE = `<!doctype html><html lang="fr"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>homeserver – secours</title>
<style>
body{font-family:-apple-system,system-ui,sans-serif;max-width:440px;margin:24px auto;padding:0 16px;color:#111}
input,select,button{width:100%;font-size:17px;padding:12px;margin:6px 0;border-radius:10px;border:1px solid #ccc;box-sizing:border-box;background:#fff}
button{background:#f4f4f5}button.danger{background:#fee2e2;border-color:#fca5a5}
pre{background:#f4f4f5;padding:12px;border-radius:10px;white-space:pre-wrap;font-size:13px}
.hidden{display:none}
</style></head><body>
<h2>homeserver – secours</h2>
<input id="s" type="password" placeholder="Secret" autocomplete="current-password">
<button onclick="refresh()">Charger les machines</button>
<div id="ctrl" class="hidden">
  <select id="h"></select>
  <button onclick="go('restart-tailscale')">Relancer Tailscale</button>
  <button onclick="go('restart-cloudflared')">Relancer cloudflared</button>
  <button onclick="go('restart-all')">Relancer les deux</button>
  <button class="danger" onclick="if(confirm('Redémarrer ? Sans déverrouillage FileVault/LUKS sur place ou en réseau local, la machine restera bloquée au démarrage.'))go('reboot')">Redémarrer la machine</button>
  <button onclick="refresh()">Rafraîchir l'état</button>
</div>
<pre id="o">—</pre>
<script>
const $=function(i){return document.getElementById(i)};
async function api(action,host){
  const r=await fetch('/api',{method:'POST',headers:{'content-type':'application/json'},
    body:JSON.stringify({secret:$('s').value,action:action,host:host})});
  return r.json();
}
async function refresh(){
  $('o').textContent='…';
  try{
    const d=await api('status');
    if(d.error){$('o').textContent=d.error;return}
    const sel=$('h'),cur=sel.value;sel.innerHTML='';
    d.hosts.forEach(function(x){const o=document.createElement('option');o.value=o.textContent=x.host;sel.appendChild(o)});
    if(cur)sel.value=cur;
    $('ctrl').className='';
    $('o').textContent=JSON.stringify(d.hosts,null,2);
  }catch(e){$('o').textContent='Erreur : '+e}
}
async function go(a){
  $('o').textContent='…';
  try{$('o').textContent=JSON.stringify(await api(a,$('h').value),null,2)}
  catch(e){$('o').textContent='Erreur : '+e}
}
</script></body></html>`;
