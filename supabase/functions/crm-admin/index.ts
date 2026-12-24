// Tài khoản CRM: đặt mật khẩu qua link dùng một lần; quản lý xem danh sách tài khoản và tạo link mới.
// Chạy với verify_jwt = false vì người mới chưa đăng nhập; việc của quản lý tự kiểm tra phiên bên dưới.
import { createClient } from "npm:@supabase/supabase-js@2.45.4";

const URL_ = Deno.env.get("SUPABASE_URL")!;
const db = createClient(URL_, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false, autoRefreshToken: false } });
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const DAYS = 7;
class Fail extends Error {}
// Lỗi dự kiến trả về 200 kèm trường error, để trang đọc được câu báo lỗi
const reply = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { ...CORS, "Content-Type": "application/json" } });
const ok = <T>(r: { data: T; error: { message: string } | null }) => { if (r.error) throw new Error(r.error.message); return r.data; };
const sha = async (s: string) => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s))), (b) => b.toString(16).padStart(2, "0")).join("");
const newCode = () => Array.from(crypto.getRandomValues(new Uint8Array(24)), (b) => b.toString(16).padStart(2, "0")).join("");
const BAD = "Link này không đúng, đã dùng hoặc đã hết hạn. Nhờ quản lý tạo link mới.";

async function requireAdmin(req: Request) {
  const token = (req.headers.get("Authorization") || "").replace(/^Bearer /i, "");
  const { data } = await db.auth.getUser(token);
  if (!data?.user) throw new Fail("Cần đăng nhập lại.");
  const m = ok(await db.from("crm_members").select("role,active,team_id").eq("user_id", data.user.id).maybeSingle());
  const off = m?.team_id ? ok(await db.from("team").select("data").eq("id", m.team_id).maybeSingle())?.data?.active === false : false;
  if (!m || !m.active || m.role !== "admin" || off) throw new Fail("Chỉ quản lý làm được việc này.");
}

async function open(code: unknown) {
  if (typeof code !== "string" || !/^[0-9a-f]{48}$/.test(code)) throw new Fail(BAD);
  const inv = ok(await db.from("crm_invites").select("*").eq("code_hash", await sha(code)).is("used_at", null).gt("expires_at", new Date().toISOString()).maybeSingle());
  if (!inv) throw new Fail(BAD);
  return inv;
}

async function activate(code: unknown, password: unknown) {
  if (typeof password !== "string" || password.length < 8 || password.length > 72) throw new Fail("Mật khẩu cần từ 8 đến 72 ký tự.");
  const inv = await open(code);
  // Giữ chỗ trước, để hai lần bấm cùng lúc không dùng chung một link
  const got = ok(await db.from("crm_invites").update({ used_at: new Date().toISOString() }).eq("email", inv.email).eq("code_hash", inv.code_hash).is("used_at", null).select("email"));
  if (!got?.length) throw new Fail(BAD);
  try {
    const attrs = { email: inv.email, password, email_confirm: true };
    let id = inv.user_id ?? ok(await db.rpc("crm_user_id", { mail: inv.email }));
    const r = id ? await db.auth.admin.updateUserById(id, attrs) : await db.auth.admin.createUser(attrs);
    if (r.error) throw /password/i.test(r.error.message) ? new Fail("Mật khẩu này quá yếu, hãy chọn mật khẩu khác.") : new Error(r.error.message);
    id = r.data.user!.id;
    ok(await db.from("crm_members").upsert({ user_id: id, email: inv.email, name: inv.name, role: inv.role, team_id: inv.team_id, active: true }));
  } catch (e) {
    await db.from("crm_invites").update({ used_at: null }).eq("email", inv.email).eq("code_hash", inv.code_hash);
    throw e;
  }
  return { email: inv.email };
}

async function list() {
  const members = ok(await db.from("crm_members").select("user_id,email,name,role,team_id,active").in("role", ["admin", "member"]));
  const invites = ok(await db.from("crm_invites").select("email,name,role,team_id,user_id,expires_at").is("used_at", null));
  const now = new Date().toISOString();
  const has = new Set(members!.map((m) => m.user_id));
  return {
    accounts: [
      ...members!.map((m) => ({ email: m.email, name: m.name, role: m.role, team_id: m.team_id, ready: true })),
      ...invites!.filter((i) => !i.user_id || !has.has(i.user_id)).map((i) => ({ email: i.email, name: i.name, role: i.role, team_id: i.team_id, ready: false, expired: i.expires_at <= now })),
    ],
  };
}

// Link mới cho tài khoản đã có (theo email), hoặc tạo tài khoản cho một người trong nhóm (theo team_id)
async function link(b: { email?: unknown; team_id?: unknown }) {
  const col = typeof b.team_id === "string" && b.team_id ? "team_id" : "email";
  const val = String(b[col] || "");
  if (!val) throw new Fail("Thiếu người cần tạo link.");
  const m = ok(await db.from("crm_members").select("user_id,email,name,role,team_id,active").eq(col, val).in("role", ["admin", "member"]).maybeSingle());
  if (m && !m.active) throw new Fail("Tài khoản này đang bị khóa.");
  const old = m ?? ok(await db.from("crm_invites").select("user_id,email,name,role,team_id").eq(col, val).is("used_at", null).maybeSingle());
  const teamId = old?.team_id ?? (col === "team_id" ? val : null);
  const t = teamId ? ok(await db.from("team").select("data").eq("id", teamId).maybeSingle())?.data : null;
  if (teamId && !t) throw new Fail("Không tìm thấy người này trong nhóm.");
  if (t?.active === false) throw new Fail("Người này đang ngừng hoạt động.");
  // Email ghi ở thẻ thành viên được ưu tiên, nên sửa email sai chỉ cần sửa ở đó rồi tạo link mới
  const email = String(t?.email || old?.email || "").trim().toLowerCase();
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) throw new Fail("Thẻ thành viên chưa có email đúng. Bấm Sửa để điền email rồi thử lại.");
  const clash = ok(await db.from("crm_members").select("user_id").eq("email", email).maybeSingle());
  if (clash && clash.user_id !== old?.user_id) throw new Fail("Email này đã thuộc tài khoản khác.");
  const other = ok(await db.from("crm_invites").select("team_id").eq("email", email).is("used_at", null).maybeSingle());
  if (other && other.team_id !== teamId) throw new Fail("Email này đã thuộc tài khoản khác.");
  if (teamId) ok(await db.from("crm_invites").delete().eq("team_id", teamId));
  const code = newCode();
  ok(await db.from("crm_invites").upsert({
    email, name: t?.name || old?.name || "", role: old?.role || "member", team_id: teamId, user_id: old?.user_id ?? null,
    code_hash: await sha(code), used_at: null, expires_at: new Date(Date.now() + DAYS * 864e5).toISOString(),
  }));
  return { code, email, days: DAYS };
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: CORS });
  try {
    if (req.method !== "POST") return reply({ error: "Chỉ nhận POST." }, 405);
    const b = await req.json().catch(() => ({}));
    if (b.action === "info") { const i = await open(b.code); return reply({ email: i.email, name: i.name }); }
    if (b.action === "activate") return reply(await activate(b.code, b.password));
    if (b.action === "list") { await requireAdmin(req); return reply(await list()); }
    if (b.action === "link") { await requireAdmin(req); return reply(await link(b)); }
    return reply({ error: "Không rõ yêu cầu." }, 400);
  } catch (e) {
    if (e instanceof Fail) return reply({ error: e.message });
    console.error(e);
    return reply({ error: "Máy chủ gặp lỗi. Thử lại sau ít phút." }, 500);
  }
});
