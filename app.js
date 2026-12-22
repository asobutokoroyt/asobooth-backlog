import { SUPABASE_URL, SUPABASE_ANON_KEY } from "./config.js?v=20261222-1353";

const VERSION = "20261222-1353";

const $ = (s) => document.querySelector(s);
if (document.querySelector("#ver")) document.querySelector("#ver").textContent = `版 ${VERSION}`;
const main = $("#main");
const dlg = $("#dlg");
dlg.addEventListener("close", () => { dlg.oninput = dlg.onchange = dlg.oncancel = null; });
const esc = (v) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const ST = { requested: "承認待ち", todo: "未着手", in_progress: "進行中", review: "確認待ち", done: "完了", on_hold: "保留", rejected: "見送り" };
const PR = { high: "高", mid: "中", low: "低" };
const st = { sb: null, me: null, members: [], assignees: [], boards: [], board: null, issues: [], canceled: [], approvals: [], progress: [], tab: "list" };

const today = () => { const d = new Date(); d.setHours(0, 0, 0, 0); return d; };
const toDate = (s) => (s ? new Date(s + "T00:00:00") : null);
const daysLeft = (s) => (s ? Math.round((toDate(s) - today()) / 864e5) : null);
const name = (id) => st.members.find((m) => m.id === id)?.display_name || "";
const label = (s) => (s === "done" && st.board?.slug === "production" ? "公開済み" : ST[s]);
const isAdmin = () => st.me?.role === "admin";
const fg = (hex) => { const n = parseInt(hex.slice(1), 16); return ((n >> 16) * 299 + ((n >> 8) & 255) * 587 + (n & 255) * 114) / 1000 > 150 ? "#222" : "#fff"; };
const chip = (n, c) => `<span class="chip" style="background:${esc(c)};color:${fg(c)}">${esc(n)}</span>`;
const chips = (i) => i.assign_all ? chip("全員", "#444444") : st.assignees.filter((a) => i.assignee_ids?.includes(a.id)).map((a) => chip(a.name, a.color)).join("") || "";
const edge = (i) => i.assign_all ? "#444444" : st.assignees.find((a) => i.assignee_ids?.includes(a.id))?.color || "#c9cce0";
const assigneeText = (i) => i.assign_all ? "全員" : st.assignees.filter((a) => i.assignee_ids?.includes(a.id)).map((a) => a.name).join("・");
// 担当者ごとのステータス。記録が無い人は「未着手」
const PG = ["todo", "in_progress", "review", "done", "on_hold"];
const people = (i) => st.assignees.filter((a) => (i.assign_all ? a.active : i.assignee_ids?.includes(a.id)));
const prog = (i, a) => st.progress.find((p) => p.issue_id === i.id && p.assignee_id === a.id);
const progSt = (i, a) => prog(i, a)?.status || "todo";
const hasProg = (i) => !["requested", "rejected"].includes(i.status) && people(i).length > 0;
const doneCount = (i) => { const p = people(i), n = p.filter((a) => progSt(i, a) === "done").length; return `<span class="cnt ${n === p.length ? "all" : ""}">完了 ${n}/${p.length}人</span>`; };
const progChips = (i) => !hasProg(i) ? chips(i) : `${doneCount(i)}${people(i).map((a) => `<span class="pp ${progSt(i, a)}">${chip(a.name, a.color)}${progSt(i, a) === "done" ? "✓" : ""}${ST[progSt(i, a)]}</span>`).join("")}`;
function picker(ids = [], all = false) {
  return `<div class="picks"><label class="pick"><input type="checkbox" value="all" ${all ? "checked" : ""}>${chip("全員", "#444444")}</label>${st.assignees.filter((a) => a.active || ids.includes(a.id)).map((a) =>
    `<label class="pick"><input type="checkbox" value="${a.id}" ${ids.includes(a.id) ? "checked" : ""}>${chip(a.name, a.color)}</label>`).join("")}</div>`;
}
function readPicker(root) {
  const v = [...root.querySelectorAll(".picks input:checked")].map((x) => x.value);
  return v.includes("all") ? { assign_all: true, assignee_ids: [] } : { assign_all: false, assignee_ids: v.map(Number) };
}
const statuses = () => (st.board?.requires_approval ? Object.keys(ST) : Object.keys(ST).filter((s) => s !== "requested"));

function msg(html) { main.innerHTML = `<div class="msg">${html}</div>`; }

async function start() {
  if (!SUPABASE_URL || !SUPABASE_ANON_KEY) return msg("<h2>設定待ち</h2><p>config.js に Supabase の URL と anon キーがまだ入っていません。</p>");
  const { createClient } = await import("https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2/+esm");
  st.sb = createClient(SUPABASE_URL, SUPABASE_ANON_KEY);
  const { data: { session } } = await st.sb.auth.getSession();
  if (!session) return showLogin();
  const email = session.user.email?.toLowerCase();
  const { data: me } = await st.sb.from("members").select("*").eq("email", email).eq("active", true).maybeSingle();
  if (!me) return showRequest(session.user);
  st.me = me;
  $("#who").innerHTML = `${me.role === "admin" ? `<button id="reqs" hidden></button> <button id="asg">担当者の色</button> ` : ""}${esc(me.display_name)} <button id="out">ログアウト</button>`;
  $("#out").onclick = logout;
  if (me.role === "admin") $("#asg").onclick = editAssignees;
  if (me.role === "admin") loadRequests();
  const [{ data: members }, { data: boards }] = await Promise.all([
    st.sb.from("members").select("id,display_name,role,active").eq("active", true).order("display_name"),
    st.sb.from("boards").select("*").order("id"),
    loadAssignees(),
  ]);
  st.members = members || [];
  st.boards = boards || [];
  st.board = st.boards.find((b) => b.slug === localStorage.getItem("board")) || st.boards[0];
  $("#tabs").hidden = false;
  $("#tabs").onclick = (e) => { const t = e.target.dataset.tab; if (t) { st.tab = t; render(); } };
  renderBoards();
  await load();
}

function showLogin() {
  msg(`<h2>ログイン</h2><p>許可されたGoogleアカウントで入ってね。</p><button class="pri" id="in">Googleでログイン</button>`);
  $("#in").onclick = () => st.sb.auth.signInWithOAuth({ provider: "google", options: { redirectTo: location.origin + location.pathname } });
}

async function logout() { await st.sb.auth.signOut(); location.reload(); }

async function loadAssignees() {
  st.assignees = (await st.sb.from("assignees").select("*").order("sort_order").order("id")).data || [];
}

function editAssignees() {
  dlg.innerHTML = `<h2>担当者の名前と色</h2>${st.assignees.map((a) => `<div class="row" data-a="${a.id}">
    <input class="n" value="${esc(a.name)}" maxlength="20" size="10"><input class="c" type="color" value="${esc(a.color)}">
    <label><input class="v" type="checkbox" ${a.active ? "checked" : ""}>使う</label>${chip(a.name, a.color)}</div>`).join("")}
    <div class="row"><input id="nn" placeholder="新しい担当者" maxlength="20" size="10"><input id="nc" type="color" value="#888888"><button id="nadd">追加</button></div>
    <div class="row"><button class="pri" id="asave">保存</button><button id="cl">閉じる</button></div>`;
  $("#cl").onclick = () => dlg.close();
  $("#nadd").onclick = async () => {
    if (!$("#nn").value.trim()) return;
    const { error } = await st.sb.from("assignees").insert({ name: $("#nn").value.trim(), color: $("#nc").value, sort_order: st.assignees.length + 1 });
    if (error) return alert("追加できませんでした: " + error.message);
    await loadAssignees(); editAssignees();
  };
  $("#asave").onclick = async () => {
    for (const r of dlg.querySelectorAll("[data-a]")) {
      const { error } = await st.sb.from("assignees").update({ name: r.querySelector(".n").value.trim(), color: r.querySelector(".c").value, active: r.querySelector(".v").checked }).eq("id", Number(r.dataset.a));
      if (error) return alert("保存できませんでした: " + error.message);
    }
    await loadAssignees(); dlg.close(); render();
  };
  if (!dlg.open) dlg.showModal();
}

async function showRequest(user) {
  const email = user.email?.toLowerCase();
  const { data: r } = await st.sb.from("access_requests").select("*").eq("email", email).maybeSingle();
  const out = `<p><button id="out">ログアウト</button></p>`;
  if (r?.status === "pending") {
    msg(`<h2>リクエスト中</h2><p>${esc(email)} でアクセスをリクエストしました。管理者が承認すると使えるようになります。</p>${out}`);
    return ($("#out").onclick = logout);
  }
  const again = !r ? "" : r.status === "rejected" ? "<p>前のリクエストは見送りになりました。もう一度出せます。</p>" : "<p>今はメンバーから外れています。もう一度リクエストできます。</p>";
  msg(`<h2>アクセスをリクエスト</h2><p>${esc(email)} はまだメンバーではありません。</p>${again}
    <form id="rq" style="display:grid;gap:10px;text-align:left">
    <label>表示名<input name="display_name" required maxlength="40" value="${esc(r?.display_name || user.user_metadata?.full_name || "")}"></label>
    <label>ひとこと(任意)<textarea name="message" rows="3" maxlength="300">${esc(r?.message || "")}</textarea></label>
    <button class="pri">アクセスをリクエスト</button></form>${out}`);
  $("#out").onclick = logout;
  $("#rq").onsubmit = async (e) => {
    e.preventDefault();
    const f = Object.fromEntries(new FormData(e.target));
    const { error } = r
      ? await st.sb.from("access_requests").update({ ...f, status: "pending", decided_at: null, decided_by: null }).eq("id", r.id)
      : await st.sb.from("access_requests").insert(f);
    if (error) return alert("リクエストできませんでした: " + error.message);
    showRequest(user);
  };
}

async function loadRequests() {
  const { data } = await st.sb.from("access_requests").select("*").eq("status", "pending").order("created_at");
  const list = data || [];
  const b = $("#reqs");
  b.hidden = !list.length;
  b.textContent = `参加リクエスト ${list.length}件`;
  b.onclick = () => {
    dlg.innerHTML = `<h2>参加リクエスト</h2>${list.map((r) => `<div class="card" style="cursor:default"><div><b>${esc(r.display_name)}</b> ${esc(r.email)}</div>
      <div class="meta">${new Date(r.created_at).toLocaleString("ja-JP")}</div>${r.message ? `<p class="body">${esc(r.message)}</p>` : ""}
      <div class="row"><button class="pri" data-ok="${r.id}">承認</button><button data-ng="${r.id}">見送り</button></div></div>`).join("") || "<p>承認待ちはありません。</p>"}
      <div class="row"><button id="cl">閉じる</button></div>`;
    const act = async (fn, id) => {
      const { error } = await st.sb.rpc(fn, { p_id: Number(id) });
      if (error) return alert("できませんでした: " + error.message);
      st.members = (await st.sb.from("members").select("id,display_name,role,active").eq("active", true).order("display_name")).data || st.members;
      await loadRequests();
      $("#reqs").hidden ? dlg.close() : $("#reqs").onclick();
    };
    dlg.querySelectorAll("[data-ok]").forEach((x) => (x.onclick = () => act("approve_access_request", x.dataset.ok)));
    dlg.querySelectorAll("[data-ng]").forEach((x) => (x.onclick = () => act("reject_access_request", x.dataset.ng)));
    $("#cl").onclick = () => dlg.close();
    if (!dlg.open) dlg.showModal();
  };
}

const THEME = {
  homework: { ic: "📒", sub: "システム担当の宿題ノート ・ 誰が・いつまでに" },
  production: { ic: "🎬", sub: "制作スタジオ ・ 要望 → 承認 → 制作 → 公開" },
};

function renderBoards() {
  const t = THEME[st.board?.slug] || { ic: "📋", sub: "" };
  document.body.dataset.board = st.board?.slug || "";
  const bn = $("#banner");
  if (bn) {
    bn.hidden = !st.board;
    bn.innerHTML = st.board ? `<span class="ic">${t.ic}</span><div><b>${esc(st.board.name)}</b><small>${esc(t.sub)}</small></div>` : "";
  }
  $("#boards").innerHTML = st.boards.map((b) => `<button data-b="${b.id}" class="${b.id === st.board?.id ? "on" : ""}">${esc(b.name)}</button>`).join(" ");
  $("#boards").onclick = async (e) => {
    const id = Number(e.target.dataset.b);
    if (!id) return;
    st.board = st.boards.find((b) => b.id === id);
    localStorage.setItem("board", st.board.slug);
    renderBoards();
    await load();
  };
}

async function load() {
  if (!st.board) return msg("ボードがありません。schema.sql を流したか確認してね。");
  const { data, error } = await st.sb.from("issues").select("*").eq("board_id", st.board.id).order("due_date", { nullsFirst: false }).order("id");
  if (error) return msg(`読み込みに失敗しました: ${esc(error.message)}`);
  st.issues = (data || []).filter((i) => !i.canceled_at);
  st.canceled = (data || []).filter((i) => i.canceled_at);
  const ids = st.issues.map((i) => i.id);
  st.approvals = ids.length ? (await st.sb.from("approvals").select("*").in("issue_id", ids)).data || [] : [];
  if (ids.length) {
    const p = await st.sb.from("assignee_progress").select("*").in("issue_id", ids);
    if (p.error) return msg(`読み込みに失敗しました: ${esc(p.error.message)}`);
    st.progress = p.data || [];
  } else st.progress = [];
  render();
}

function render() {
  document.querySelectorAll("#tabs button").forEach((b) => b.classList.toggle("on", b.dataset.tab === st.tab));
  ({ new: renderNew, list: renderList, gantt: renderGantt })[st.tab]();
}

function renderNew() {
  const hw = st.board.slug === "homework";
  main.innerHTML = `<form class="f" id="nf">
    <h2>${esc(st.board.name)}にイシューを立てる</h2>
    <label>タイトル<input name="title" required maxlength="120" placeholder="${hw ? "〇〇の宿題" : "作ってほしいもの"}"></label>
    <label>内容<textarea name="body" rows="5"></textarea></label>
    <div><div class="meta">担当者(複数えらべる)</div>${picker()}</div>
    <div class="row"><label>期限<input type="date" name="due_date" ${hw ? "required" : ""}></label>
    <label>優先度<select name="priority"><option value="mid">中</option><option value="high">高</option><option value="low">低</option></select></label>
    <label>企画名(任意)<input name="kikaku_name" maxlength="100" placeholder="例: 画像福笑い"></label></div>
    ${st.board.requires_approval ? "<p>出したあと、秋雨さんとしのさんの承認で動き出します。</p>" : ""}
    <button class="pri">立てる</button></form>`;
  let sending = false; // 2回押しても1件しか立たないように
  $("#nf").onsubmit = async (e) => {
    e.preventDefault();
    if (sending) return;
    const f = Object.fromEntries(new FormData(e.target));
    f.kikaku_name = f.kikaku_name?.trim() || null;
    if (!f.due_date) f.due_date = null;
    const a = readPicker(e.target);
    if (!a.assign_all && !a.assignee_ids.length) return alert("担当者を1人以上えらんでね");
    const b = e.target.querySelector("button.pri");
    sending = b.disabled = true;
    b.textContent = "立てています…";
    let error;
    try {
      ({ error } = await st.sb.from("issues").insert({ ...f, ...a, board_id: st.board.id, requester_id: st.me.id }));
    } catch (x) { error = x; }
    if (error) {
      sending = b.disabled = false;
      b.textContent = "立てる";
      return alert("立てられませんでした: " + error.message);
    }
    st.tab = "list";
    await load();
  };
}

function dueBadge(i) {
  const d = daysLeft(i.due_date);
  if (d === null || ["done", "rejected"].includes(i.status)) return i.due_date ? `期限 ${i.due_date}` : "";
  return `<span class="${d <= 1 ? "late" : ""}">期限 ${i.due_date}(${d < 0 ? `${-d}日過ぎ` : d === 0 ? "今日" : `残り${d}日`})</span>`;
}

function approvalMarks(i) {
  if (!st.board.requires_approval) return "";
  return st.members.filter((m) => m.role === "admin").map((m) => {
    const a = st.approvals.find((x) => x.issue_id === i.id && x.approver_id === m.id);
    return `${esc(m.display_name)}${a ? (a.decision === "approve" ? "✅" : "❌") : "⬜"}`;
  }).join(" ");
}

function renderList() {
  const mine = localStorage.getItem("mine") === "1";
  const myIds = st.assignees.filter((a) => a.member_id === st.me.id).map((a) => a.id);
  const list = st.issues.filter((i) => !mine || i.requester_id === st.me.id || i.assign_all || i.assignee_ids?.some((x) => myIds.includes(x)));
  main.innerHTML = `<div class="row"><label style="display:flex;gap:6px;align-items:center"><input type="checkbox" id="mine" ${mine ? "checked" : ""}>自分のだけ</label>${isAdmin() && st.canceled.length ? `<button id="cxl">取り消したタスク ${st.canceled.length}件</button>` : ""}</div>
    <div class="cols">${statuses().map((s) => `<div class="col"><h3><span>${label(s)}</span><span>${list.filter((i) => i.status === s).length}</span></h3>
    ${list.filter((i) => i.status === s).map((i) => `<div class="card" data-id="${i.id}" style="border-left-color:${esc(edge(i))}"><div>${esc(i.title)}</div>
    <div class="meta">${progChips(i)}${dueBadge(i)}<span>${PR[i.priority]}</span>${i.kikaku_name ? `<span>${esc(i.kikaku_name)}</span>` : ""}</div>
    <div class="meta">${approvalMarks(i)}</div></div>`).join("")}</div>`).join("")}</div>`;
  $("#mine").onchange = (e) => { localStorage.setItem("mine", e.target.checked ? "1" : "0"); renderList(); };
  if ($("#cxl")) $("#cxl").onclick = showCanceled;
  main.querySelectorAll(".card").forEach((c) => (c.onclick = () => openDetail(Number(c.dataset.id))));
}

// 取り消し・元に戻す。日時と名前、できる人かどうかはDB側で決める(010)
async function setCanceled(id, on) {
  const { data, error } = await st.sb.from("issues").update({ canceled_at: on ? new Date().toISOString() : null }).eq("id", id).select("id");
  if (error || !data?.length) { alert("できませんでした: " + (error?.message || "書き込めませんでした")); return false; }
  await load();
  return true;
}

function showCanceled() {
  dlg.innerHTML = `<h2>取り消したタスク</h2>${st.canceled.map((i) => `<div class="card"><div><b>${esc(i.title)}</b></div>
    <div class="meta">${chips(i)}<span>${label(i.status)}</span><span>取り消し ${esc(i.canceled_by)} ${new Date(i.canceled_at).toLocaleString("ja-JP")}</span></div>
    <div class="row"><button data-back="${i.id}">元に戻す</button></div></div>`).join("") || "<p>ありません。</p>"}
    <div class="row"><button id="cl">閉じる</button></div>`;
  dlg.querySelectorAll("[data-back]").forEach((b) => (b.onclick = async () => {
    b.disabled = true;
    if (await setCanceled(Number(b.dataset.back), false)) showCanceled(); else b.disabled = false;
  }));
  $("#cl").onclick = () => dlg.close();
  if (!dlg.open) dlg.showModal();
}

function renderGantt() {
  const live = st.issues.filter((i) => i.status !== "rejected");
  const items = live.filter((i) => i.due_date).sort((a, b) => a.due_date.localeCompare(b.due_date) || a.id - b.id);
  const nodue = live.filter((i) => !i.due_date).sort((a, b) => a.created_at.localeCompare(b.created_at) || a.id - b.id);
  if (!items.length && !nodue.length) return (main.innerHTML = `<div class="msg">イシューがまだありません。</div>`);
  const W = 28;
  const t0 = today();
  const made = (i) => toDate(i.created_at.slice(0, 10));
  const from = new Date(Math.min(t0 - 3 * 864e5, ...items.map((i) => Math.min(made(i), toDate(i.due_date))), ...nodue.map((i) => Math.min(made(i), t0))));
  const to = new Date(Math.max(t0.getTime() + 14 * 864e5, ...items.map((i) => toDate(i.due_date))));
  const days = Math.round((to - from) / 864e5) + 1;
  const x = (d) => Math.round((d - from) / 864e5) * W;
  let head = "";
  for (let k = 0; k < days; k++) {
    const d = new Date(from.getTime() + k * 864e5);
    if (d.getDate() === 1 || k === 0 || d.getDay() === 1) head += `<span class="gday" style="left:${k * W}px">${d.getMonth() + 1}/${d.getDate()}</span>`;
  }
  const line = `<div class="gtoday" style="left:${x(t0)}px"></div>`;
  const lab = (i) => `<div class="glabel" data-id="${i.id}" title="${esc(i.title)} / ${esc(assigneeText(i))}">${esc(i.title)} ${hasProg(i) ? doneCount(i) : ""} ${chips(i)}</div>`;
  const rowDue = (i) => {
    const s = Math.min(made(i), toDate(i.due_date)), e = toDate(i.due_date);
    const cls = i.status === "done" ? "done" : daysLeft(i.due_date) < 0 ? "late" : "";
    return `<div class="grow">${lab(i)}<div class="gtrack" style="width:${days * W}px">${line}<div class="gbar ${cls}" data-id="${i.id}" title="期限 ${esc(i.due_date)} / ${esc(label(i.status))}" style="left:${x(s)}px;width:${x(e) - x(s) + W}px"></div><div class="gdue" style="left:${x(e) + W - 6}px">◆</div></div></div>`;
  };
  const rowNo = (i) => {
    const s = Math.min(made(i), t0);
    return `<div class="grow nodue">${lab(i)}<div class="gtrack" style="width:${days * W}px">${line}<div class="gbar open ${i.status === "done" ? "done" : ""}" data-id="${i.id}" title="期限なし / ${esc(label(i.status))}" style="left:${x(s)}px;width:${x(t0) - x(s) + W}px"></div><span class="gnodue" data-id="${i.id}" style="left:${x(t0) + W + 4}px">期限なし</span></div></div>`;
  };
  main.innerHTML = `<div class="gantt"><div class="grow"><div class="glabel"><b>イシュー / 担当</b></div><div class="gtrack" style="width:${days * W}px">${head}${line}</div></div>
    ${items.map(rowDue).join("")}
    ${nodue.length ? `<div class="grow gsep"><div class="glabel">期限なし(${nodue.length}件)</div><div class="gtrack" style="width:${days * W}px"></div></div>${nodue.map(rowNo).join("")}` : ""}</div>`;
  main.querySelectorAll(".gantt [data-id]").forEach((b) => (b.onclick = () => openDetail(Number(b.dataset.id))));
}

// 詳細の入力欄の今の値。書き込みのあと画面を作り直しても、書きかけを消さないために使う
const FIELDS = ["#mv", "#du", "#dl", "#du2", "#cm"];
function readFields() {
  const v = Object.fromEntries(FIELDS.map((s) => [s, $(s)?.value]));
  v.pg = Object.fromEntries([...dlg.querySelectorAll(".pg")].map((x) => [x.dataset.as, x.value]));
  v.picks = [...dlg.querySelectorAll("#asw input:checked")].map((x) => x.value);
  return v;
}

async function openDetail(id, keep = null, note = "") {
  const i = st.issues.find((x) => x.id === id);
  const [c, d, h] = await Promise.all([
    st.sb.from("comments").select("*").eq("issue_id", id).order("created_at"),
    st.sb.from("deliverables").select("*").eq("issue_id", id).order("created_at"),
    st.sb.from("status_history").select("*").eq("issue_id", id).order("changed_at"),
  ]);
  const canMove = isAdmin() || !["requested", "rejected"].includes(i.status);
  const moveTo = statuses().filter((s) => isAdmin() || !["requested", "rejected"].includes(s));
  const who = (x) => (x.author_kind === "human" ? name(x.author_id) : x.author_kind === "claude" ? "Claude" : "ChatGPT");
  dlg.innerHTML = `<h2>${esc(i.title)}</h2>
    <div class="meta"><span>${label(i.status)}</span><span>担当 ${chips(i)}</span>${i.kikaku_name ? `<span>企画 ${esc(i.kikaku_name)}</span>` : ""}<span>出した人 ${esc(name(i.requester_id) || i.created_by)}</span>${dueBadge(i)}</div>
    <p class="body">${esc(i.body)}</p>
    <div class="row">${approvalMarks(i)}</div>
    ${isAdmin() && i.status === "requested" ? `<div class="row"><button class="pri" data-a="approve">承認</button><button data-a="reject">見送り</button></div>` : ""}
    ${hasProg(i) ? `<h3>担当者ごとのステータス ${doneCount(i)}</h3><div class="pgs">${people(i).map((a) => `<label class="pgr">${chip(a.name, a.color)}
      <select class="pg" data-as="${a.id}" aria-label="${esc(a.name)}のステータス">${PG.map((s) => `<option value="${s}" ${s === progSt(i, a) ? "selected" : ""}>${ST[s]}</option>`).join("")}</select>
      <small>${prog(i, a) ? `${esc(prog(i, a).updated_by)} ${new Date(prog(i, a).updated_at).toLocaleString("ja-JP", { month: "numeric", day: "numeric", hour: "2-digit", minute: "2-digit" })}` : ""}</small></label>`).join("")}</div>` : ""}
    ${canMove ? `<h3>イシュー全体</h3><div class="row">ステータス <select id="mv">${moveTo.map((s) => `<option value="${s}" ${s === i.status ? "selected" : ""}>${label(s)}</option>`).join("")}</select>
      期限 <input type="date" id="du" value="${i.due_date || ""}"></div><div class="row" id="asw">担当 ${picker(i.assignee_ids || [], i.assign_all)}</div>` : ""}
    <h3>制作物</h3>${(d.data || []).map((x) => `<div><a href="${esc(x.url)}" target="_blank" rel="noopener">${esc(x.label)}</a></div>`).join("") || "<div class=meta>まだありません</div>"}
    <div class="row"><input id="dl" placeholder="名前"><input id="du2" placeholder="https://..." type="url"><button id="dadd">追加</button></div>
    <h3>スレッド</h3><div class="thread">${(c.data || []).map((x) => `<p><b>${esc(who(x))} ${new Date(x.created_at).toLocaleString("ja-JP")}</b><br>${esc(x.body)}</p>`).join("") || "<div class=meta>まだありません</div>"}</div>
    <div class="row"><textarea id="cm" rows="2" style="flex:1"></textarea><button class="pri" id="cadd">書く</button></div>
    <details><summary>変更の記録</summary>${(h.data || []).map((x) => `<div class="meta">${new Date(x.changed_at).toLocaleString("ja-JP")} ${esc(x.changed_by)}: ${label(x.from_status) || "-"} → ${label(x.to_status)}</div>`).join("")}</details>
    ${isAdmin() || (i.requester_id && i.requester_id === st.me.id) ? `<div class="row"><button class="danger" id="del">このタスクを取り消す</button></div>` : ""}
    <div class="foot"><span id="note" role="status">${esc(note)}</span><button id="cl">閉じる</button>${canMove ? `<button class="pri" id="sv">保存</button>` : ""}</div>`;
  const base = canMove ? readFields() : null;
  if (keep) {
    for (const s of FIELDS) if (keep[s] !== undefined && $(s)) $(s).value = keep[s];
    for (const [a, s] of Object.entries(keep.pg || {})) { const x = dlg.querySelector(`.pg[data-as="${a}"]`); if (x) x.value = s; }
    if (keep.picks) dlg.querySelectorAll("#asw input").forEach((x) => (x.checked = keep.picks.includes(x.value)));
  }
  // 保存ボタンで書き込む項目のうち、開いたときから変わったものだけ
  const changes = () => {
    if (!canMove) return {};
    const now = readFields(), f = {};
    if (now["#mv"] !== base["#mv"]) f.status = now["#mv"];
    if (now["#du"] !== base["#du"]) f.due_date = now["#du"] || null;
    if (String(now.picks) !== String(base.picks)) Object.assign(f, readPicker($("#asw")));
    return f;
  };
  // 担当から外した人の分は送らない
  const pgChanges = () => {
    if (!canMove) return [];
    const now = readFields(), a = readPicker($("#asw"));
    return Object.entries(now.pg).filter(([k, s]) => s !== base.pg[k] && (a.assign_all || a.assignee_ids.includes(Number(k))))
      .map(([k, s]) => ({ issue_id: id, assignee_id: Number(k), status: s }));
  };
  const dirty = () => Object.keys(changes()).length > 0 || pgChanges().length > 0;
  const showDirty = () => { if (dirty()) $("#note").textContent = "まだ保存していません"; else if ($("#note").textContent !== note) $("#note").textContent = ""; };
  dlg.oninput = dlg.onchange = showDirty;
  showDirty();
  const close = () => { if (!dirty() || confirm("保存していない変更があります。保存しないで閉じますか?")) dlg.close(); };
  dlg.oncancel = (e) => { if (e.target === dlg) { e.preventDefault(); close(); } };
  // clear: 書き込みが済んだので空・最新に戻す欄。ほかの書きかけは残す
  let busy = false; // 2回押しで二重に書き込まないように
  const run = async (p, clear, done = "") => {
    if (busy) return;
    busy = true;
    let error;
    try { ({ error } = await p); } finally { busy = false; }
    if (error) return alert("できませんでした: " + error.message);
    const k = readFields();
    for (const s of clear) delete k[s];
    if (canMove && !dirty()) for (const s of ["#mv", "#du", "picks", "pg"]) delete k[s];
    await load();
    await openDetail(id, k, done);
  };
  dlg.querySelectorAll("[data-a]").forEach((b) => (b.onclick = () => run(st.sb.from("approvals").upsert({ issue_id: id, approver_id: st.me.id, decision: b.dataset.a }), ["#mv"])));
  if (canMove) $("#sv").onclick = async () => {
    const a = readPicker($("#asw")), f = changes(), pg = pgChanges();
    if (!a.assign_all && !a.assignee_ids.length) return alert("担当者を1人以上えらんでね");
    if (!Object.keys(f).length && !pg.length) return ($("#note").textContent = "変更はありません");
    $("#sv").disabled = true;
    try {
      const write = async () => {
        if (pg.length) { const r = await st.sb.from("assignee_progress").upsert(pg); if (r.error) return r; }
        if (!Object.keys(f).length) return {};
        const r = await st.sb.from("issues").update(f).eq("id", id).select("id");
        return r.error || r.data?.length ? r : { error: { message: "書き込めませんでした(権限がないか、消えたイシューです)" } };
      };
      await run(write(), ["#mv", "#du", "picks", "pg"], "保存しました");
    } finally { if ($("#sv")) $("#sv").disabled = false; }
  };
  $("#dadd").onclick = () => $("#dl").value && $("#du2").value && run(st.sb.from("deliverables").insert({ issue_id: id, label: $("#dl").value, url: $("#du2").value }), ["#dl", "#du2"]);
  $("#cadd").onclick = () => $("#cm").value.trim() && run(st.sb.from("comments").insert({ issue_id: id, author_id: st.me.id, body: $("#cm").value.trim() }), ["#cm"]);
  if ($("#del")) $("#del").onclick = async () => {
    if (!confirm(`「${i.title}」を取り消しますか?\n一覧とガントから消え、期限の通知も止まります。管理者なら元に戻せます。`)) return;
    $("#del").disabled = true;
    if (await setCanceled(id, true)) dlg.close(); else $("#del").disabled = false;
  };
  $("#cl").onclick = close;
  if (!dlg.open) dlg.showModal();
}

start().catch((e) => msg(`エラー: ${esc(e.message)}`));
