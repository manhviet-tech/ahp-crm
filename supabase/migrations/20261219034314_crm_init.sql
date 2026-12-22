-- Tài khoản được phép dùng CRM (chỉ hàm quản trị chạy bằng service role mới ghi được)
create table public.crm_members(
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  name text not null default '',
  role text not null default 'member' check (role in ('admin','member')),
  team_id text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);
comment on table public.crm_members is 'Tài khoản đăng nhập CRM: quản lý (admin) hoặc người tư vấn (member), gắn với một người trong bảng team.';

create table public.crm_settings(key text primary key, value text);
comment on table public.crm_settings is 'Cấu hình nội bộ (mã thiết lập lần đầu). Không cấp quyền cho client.';

create or replace function public.crm_is_member() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.crm_members where user_id = auth.uid() and active)
$$;
create or replace function public.crm_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from public.crm_members where user_id = auth.uid() and active and role = 'admin')
$$;

-- Ba bộ dữ liệu giữ nguyên cấu trúc của trang: mỗi dòng = một bản ghi JSON
create table public.customers(id text primary key, data jsonb not null default '{}'::jsonb, updated_at timestamptz not null default now());
create table public.logs(id text primary key, data jsonb not null default '{}'::jsonb, updated_at timestamptz not null default now());
create table public.team(id text primary key, data jsonb not null default '{}'::jsonb, updated_at timestamptz not null default now());
comment on table public.customers is 'Doanh nghiệp khách hàng (trường trong data: name, prov, sector, contact, phone, status, owner, hist...).';
comment on table public.logs is 'Lượt liên hệ và lượt phân công (data: cid, date, ch, res, note, by, at).';
comment on table public.team is 'Người tư vấn (data: name, role, phone, email, active, note).';

alter table public.crm_members enable row level security;
alter table public.crm_settings enable row level security;
alter table public.customers enable row level security;
alter table public.logs enable row level security;
alter table public.team enable row level security;

create policy members_read on public.crm_members for select to authenticated using (user_id = auth.uid() or public.crm_is_admin());

create policy cust_all on public.customers for all to authenticated using (public.crm_is_member()) with check (public.crm_is_member());
create policy logs_all on public.logs for all to authenticated using (public.crm_is_member()) with check (public.crm_is_member());
create policy team_read on public.team for select to authenticated using (public.crm_is_member());
create policy team_write on public.team for insert to authenticated with check (public.crm_is_admin());
create policy team_update on public.team for update to authenticated using (public.crm_is_admin()) with check (public.crm_is_admin());
create policy team_delete on public.team for delete to authenticated using (public.crm_is_admin());

-- Gộp trường vào bản ghi ở phía máy chủ, để hai người sửa hai trường khác nhau không đè nhau
create or replace function public.crm_patch(tbl text, doc_id text, patch jsonb) returns jsonb
language plpgsql security invoker set search_path = public as $$
declare r jsonb;
begin
  if tbl not in ('customers','logs','team') then raise exception 'bang_khong_hop_le'; end if;
  execute format('update public.%I set data = data || $1, updated_at = now() where id = $2 returning data', tbl)
    using patch, doc_id into r;
  if r is null then raise exception 'khong_tim_thay_hoac_khong_co_quyen'; end if;
  return r;
end $$;

revoke all on function public.crm_patch(text,text,jsonb) from public, anon;
grant execute on function public.crm_patch(text,text,jsonb) to authenticated;
revoke all on function public.crm_is_member() from anon;
revoke all on function public.crm_is_admin() from anon;

alter publication supabase_realtime add table public.customers, public.logs, public.team;
