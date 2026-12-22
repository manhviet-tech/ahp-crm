-- 19/12/2026: dùng một tài khoản chung cho cả nhóm (mật khẩu chung). Chỉ tài khoản có trong crm_members mới đọc/ghi được.
drop policy if exists cust_open on public.customers;
drop policy if exists logs_open on public.logs;
drop policy if exists team_open on public.team;
create policy cust_member on public.customers for all to authenticated using (public.crm_is_member()) with check (public.crm_is_member());
create policy logs_member on public.logs for all to authenticated using (public.crm_is_member()) with check (public.crm_is_member());
create policy team_member on public.team for all to authenticated using (public.crm_is_member()) with check (public.crm_is_member());
revoke execute on function public.crm_patch(text,text,jsonb) from anon;
create extension if not exists pg_net;
