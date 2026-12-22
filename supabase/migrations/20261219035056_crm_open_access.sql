-- Theo quyết định 19/12/2026: không đăng nhập, ai có link trang đều đọc/ghi được
drop policy if exists cust_all on public.customers;
drop policy if exists logs_all on public.logs;
drop policy if exists team_read on public.team;
drop policy if exists team_write on public.team;
drop policy if exists team_update on public.team;
drop policy if exists team_delete on public.team;
create policy cust_open on public.customers for all to anon, authenticated using (true) with check (true);
create policy logs_open on public.logs for all to anon, authenticated using (true) with check (true);
create policy team_open on public.team for all to anon, authenticated using (true) with check (true);
grant execute on function public.crm_patch(text,text,jsonb) to anon;
delete from public.crm_settings where key = 'bootstrap_code';
