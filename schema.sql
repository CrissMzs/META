begin;
create table public.profiles(id uuid primary key references auth.users(id) on delete cascade, username text not null unique check(username ~ '^[a-z0-9_]{3,32}$'));
create table public.goals(id uuid primary key default gen_random_uuid(),owner_id uuid not null references public.profiles(id),title text not null check(length(trim(title)) between 1 and 100),target numeric(12,2) not null check(target>0),created_at timestamptz not null default now());
create table public.goal_members(goal_id uuid references public.goals(id) on delete cascade,user_id uuid references public.profiles(id),primary key(goal_id,user_id));
create table public.contributions(id uuid primary key default gen_random_uuid(),goal_id uuid not null references public.goals(id) on delete cascade,user_id uuid not null references public.profiles(id),amount numeric(12,2) not null check(amount>0),created_at timestamptz not null default now());
create index on public.goals(owner_id);create index on public.goal_members(user_id);create index on public.contributions(goal_id);create index on public.contributions(user_id);
create schema metas_private;
revoke all on schema metas_private from public,anon,authenticated;
grant usage on schema metas_private to authenticated;
create function metas_private.can_access(g uuid) returns boolean language sql stable security definer set search_path='' as $$ select auth.uid() is not null and exists(select 1 from public.goals x where x.id=g and (x.owner_id=auth.uid() or exists(select 1 from public.goal_members m where m.goal_id=g and m.user_id=auth.uid()))) $$;
create function metas_private.is_owner(g uuid) returns boolean language sql stable security definer set search_path='' as $$ select auth.uid() is not null and exists(select 1 from public.goals x where x.id=g and x.owner_id=auth.uid()) $$;
create function metas_private.is_user() returns boolean language sql stable security definer set search_path='' as $$ select auth.uid() is not null and exists(select 1 from public.profiles where id=auth.uid()) $$;
revoke all on all functions in schema metas_private from public,anon,authenticated;
grant execute on all functions in schema metas_private to authenticated;
alter table public.profiles enable row level security;alter table public.goals enable row level security;alter table public.goal_members enable row level security;alter table public.contributions enable row level security;
revoke all on public.profiles,public.goals,public.goal_members,public.contributions from public,anon,authenticated;
grant select on public.profiles,public.goals,public.goal_members,public.contributions to authenticated;
grant insert(owner_id,title,target) on public.goals to authenticated;
grant insert(goal_id,user_id) on public.goal_members to authenticated;
grant insert(goal_id,user_id,amount) on public.contributions to authenticated;
create policy profiles_list on public.profiles for select to authenticated using(metas_private.is_user());
create policy goals_read on public.goals for select to authenticated using(owner_id=(select auth.uid()) or metas_private.can_access(id));
create policy goals_insert on public.goals for insert to authenticated with check(owner_id=(select auth.uid()) and metas_private.is_user());
create policy members_read on public.goal_members for select to authenticated using(metas_private.can_access(goal_id));
create policy members_add on public.goal_members for insert to authenticated with check(metas_private.is_owner(goal_id) and user_id<>(select auth.uid()));
create policy contributions_read on public.contributions for select to authenticated using(metas_private.can_access(goal_id));
create policy contributions_add on public.contributions for insert to authenticated with check(user_id=(select auth.uid()) and metas_private.can_access(goal_id));
create function public.create_goal(p_title text,p_target numeric,p_members uuid[] default '{}') returns uuid language plpgsql security invoker set search_path='' as $$ declare gid uuid; begin insert into public.goals(owner_id,title,target) values(auth.uid(),trim(p_title),p_target) returning id into gid; insert into public.goal_members(goal_id,user_id) select gid,x from (select distinct unnest(coalesce(p_members,'{}'::uuid[])) x) t where x<>auth.uid(); return gid; end; $$;
revoke all on function public.create_goal(text,numeric,uuid[]) from public,anon;
grant execute on function public.create_goal(text,numeric,uuid[]) to authenticated;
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
-- Crear usuarios confirmados en Authentication > Users, desactivar el registro público y después ejecutar:
-- insert into public.profiles(id,username) select id,split_part(email,'@',1) from auth.users where email in ('crissmzs@metas.example.com','naomi@metas.example.com') on conflict(id) do nothing;
