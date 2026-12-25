-- 24/12/2026: mỗi người một tài khoản. Quản lý (admin) làm được mọi việc; người tư vấn (member) xem tất cả, chỉ sửa khách của mình.
-- shared: tài khoản chung cũ, giữ quyền ghi trong lúc chuyển đổi. backup: chỉ đọc, dùng cho sao lưu hằng đêm.
alter table public.crm_members drop constraint if exists crm_members_role_check;
alter table public.crm_members add constraint crm_members_role_check check (role in ('admin','member','shared','backup'));
update public.crm_members set role = 'shared' where role = 'member' and team_id is null;
create unique index if not exists crm_members_team_uniq on public.crm_members(team_id);

-- Link đặt mật khẩu, dùng một lần. Chỉ lưu mã băm; client không đọc được bảng này.
create table public.crm_invites(
  email text primary key check (email = lower(email)),
  name text not null default '',
  role text not null default 'member' check (role in ('admin','member')),
  team_id text unique,
  user_id uuid references auth.users(id) on delete cascade,
  code_hash text not null unique,
  expires_at timestamptz not null,
  used_at timestamptz,
  created_at timestamptz not null default now()
);
comment on table public.crm_invites is 'Link đặt mật khẩu cho tài khoản CRM, dùng một lần. Chỉ hàm crm-admin đọc/ghi.';
alter table public.crm_invites enable row level security;
revoke all on public.crm_invites from anon, authenticated;

-- Vai trò của người đang đăng nhập; null nếu bị khóa hoặc người tư vấn đã ngừng hoạt động
create or replace function public.crm_role() returns text
language sql stable security definer set search_path = public as $$
  select m.role from public.crm_members m left join public.team t on t.id = m.team_id
  where m.user_id = auth.uid() and m.active
    and (m.team_id is null or (t.id is not null and coalesce(t.data->>'active', 'true') <> 'false'))
$$;
-- Tên trong nhóm tư vấn, trùng với trường owner của khách
create or replace function public.crm_name() returns text
language sql stable security definer set search_path = public as $$
  select nullif(t.data->>'name', '') from public.crm_members m join public.team t on t.id = m.team_id
  where m.user_id = auth.uid()
$$;
create or replace function public.crm_is_member() returns boolean
language sql stable security definer set search_path = public as $$ select public.crm_role() is not null $$;
create or replace function public.crm_is_admin() returns boolean
language sql stable security definer set search_path = public as $$ select coalesce(public.crm_role() = 'admin', false) $$;
create or replace function public.crm_user_id(mail text) returns uuid
language sql stable security definer set search_path = public as $$ select id from auth.users where lower(email) = lower(mail) $$;

revoke all on function public.crm_role(), public.crm_name(), public.crm_user_id(text) from public, anon, authenticated;
grant execute on function public.crm_role(), public.crm_name() to authenticated;
grant execute on function public.crm_user_id(text) to service_role;

drop policy if exists cust_member on public.customers;
drop policy if exists logs_member on public.logs;
drop policy if exists team_member on public.team;

create policy cust_read on public.customers for select to authenticated using ((select public.crm_role()) is not null);
create policy cust_insert on public.customers for insert to authenticated with check (
  (select public.crm_role()) in ('admin','shared')
  or ((select public.crm_role()) = 'member' and data->>'owner' = (select public.crm_name())));
create policy cust_update on public.customers for update to authenticated using (
  (select public.crm_role()) in ('admin','shared')
  or ((select public.crm_role()) = 'member' and data->>'owner' = (select public.crm_name())))
with check (
  (select public.crm_role()) in ('admin','shared')
  or ((select public.crm_role()) = 'member' and data->>'owner' = (select public.crm_name())));
create policy cust_delete on public.customers for delete to authenticated using ((select public.crm_role()) = 'admin');

create policy logs_read on public.logs for select to authenticated using ((select public.crm_role()) is not null);
create policy logs_insert on public.logs for insert to authenticated with check (
  (select public.crm_role()) in ('admin','shared')
  or ((select public.crm_role()) = 'member' and data->>'by' = (select public.crm_name())
      and exists (select 1 from public.customers c where c.id = logs.data->>'cid' and c.data->>'owner' = (select public.crm_name()))));
create policy logs_update on public.logs for update to authenticated
  using ((select public.crm_role()) in ('admin','shared')) with check ((select public.crm_role()) in ('admin','shared'));
-- Nút "Hoàn tác" cần xóa lượt vừa ghi; ngoài quản lý, chỉ xóa được trong 1 giờ
create policy logs_delete on public.logs for delete to authenticated using (
  (select public.crm_role()) = 'admin'
  or (updated_at > now() - interval '1 hour' and ((select public.crm_role()) = 'shared'
      or ((select public.crm_role()) = 'member' and data->>'by' = (select public.crm_name())))));

create policy team_read on public.team for select to authenticated using ((select public.crm_role()) is not null);
create policy team_insert on public.team for insert to authenticated with check ((select public.crm_role()) in ('admin','shared'));
create policy team_update on public.team for update to authenticated
  using ((select public.crm_role()) in ('admin','shared')) with check ((select public.crm_role()) in ('admin','shared'));
create policy team_delete on public.team for delete to authenticated using ((select public.crm_role()) = 'admin');
