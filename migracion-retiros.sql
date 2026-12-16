begin;
-- Retiradas de ahorro: se conservan las aportaciones existentes.
alter table public.contributions add column if not exists concept text;
alter table public.contributions drop constraint if exists contributions_amount_check;
alter table public.contributions drop constraint if exists contributions_movement_check;
alter table public.contributions add constraint contributions_movement_check check (
  (amount > 0 and concept is null)
  or (amount < 0 and concept is not null and length(trim(concept)) between 1 and 160 and concept ~ '[^[:space:]]')
);
-- Las inserciones directas siguen siendo exclusivamente aportaciones.
alter policy contributions_add on public.contributions to authenticated
  with check (user_id = (select auth.uid()) and metas_private.can_access(goal_id)
    and amount > 0 and concept is null);

-- La operación privilegiada queda en el esquema privado. Comprueba identidad,
-- acceso y saldo en una única transacción y serializa retiros de la misma meta.
create or replace function metas_private.withdraw_from_goal(p_goal uuid, p_amount numeric, p_concept text)
returns uuid language plpgsql volatile security definer set search_path='' as $$
declare
  uid uuid := auth.uid();
  balance numeric;
  movement_id uuid;
begin
  if uid is null or not metas_private.is_user() or not metas_private.can_access(p_goal) then
    raise exception 'No tienes acceso a esta meta.' using errcode='42501';
  end if;
  if p_amount is null or p_amount <= 0 or p_amount > 999999999.99 or p_amount <> round(p_amount, 2) then
    raise exception 'Introduce una cantidad válida.' using errcode='22023';
  end if;
  if p_concept is null or length(trim(p_concept)) not between 1 and 160 or p_concept !~ '[^[:space:]]' then
    raise exception 'Introduce un concepto válido.' using errcode='22023';
  end if;
  perform 1 from public.goals where id=p_goal for no key update;
  if not found then
    raise exception 'No tienes acceso a esta meta.' using errcode='42501';
  end if;
  select coalesce(sum(amount),0) into balance from public.contributions where goal_id=p_goal;
  if p_amount > balance then
    raise exception 'La cantidad supera el saldo disponible.' using errcode='22023';
  end if;
  insert into public.contributions(goal_id,user_id,amount,concept)
    values(p_goal,uid,-p_amount,trim(p_concept)) returning id into movement_id;
  return movement_id;
end;
$$;
revoke all on function metas_private.withdraw_from_goal(uuid,numeric,text) from public,anon,authenticated;
grant execute on function metas_private.withdraw_from_goal(uuid,numeric,text) to authenticated;

create or replace function public.withdraw_from_goal(p_goal uuid, p_amount numeric, p_concept text)
returns uuid language sql volatile security invoker set search_path='' as $$
  select metas_private.withdraw_from_goal(p_goal,p_amount,p_concept);
$$;
revoke all on function public.withdraw_from_goal(uuid,numeric,text) from public,anon,authenticated;
grant execute on function public.withdraw_from_goal(uuid,numeric,text) to authenticated;
commit;
