begin;
-- Permitir que únicamente el propietario edite el objetivo o elimine la meta.
-- La eliminación en cascada de miembros y movimientos está definida en schema.sql.
revoke update on public.goals from authenticated;
grant update(target) on public.goals to authenticated;
grant delete on public.goals to authenticated;
drop policy if exists goals_update_owner on public.goals;
create policy goals_update_owner on public.goals for update to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));
drop policy if exists goals_delete_owner on public.goals;
create policy goals_delete_owner on public.goals for delete to authenticated
  using (owner_id = (select auth.uid()));
commit;
