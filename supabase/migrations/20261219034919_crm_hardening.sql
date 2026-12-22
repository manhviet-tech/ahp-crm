revoke execute on function public.crm_is_member() from public, anon;
revoke execute on function public.crm_is_admin() from public, anon;
grant execute on function public.crm_is_member() to authenticated;
grant execute on function public.crm_is_admin() to authenticated;
drop extension if exists pg_net;
