alter table public.companies
  add column status text not null default 'active'
    check (status in ('active', 'suspended', 'deactivated'));

create table public.platform_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  account_status text not null
    check (account_status in ('pending_verification', 'active', 'inactive', 'suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.platform_permissions (
  id uuid primary key default gen_random_uuid(),
  permission_key text not null unique,
  description text not null
);

create table public.platform_roles (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 2 and 80),
  system_key text unique,
  scope text not null check (scope in ('platform', 'company')),
  company_id uuid references public.companies(id) on delete cascade,
  description text not null default '',
  icon text not null default 'shield'
    check (icon in ('shield', 'building', 'users', 'chart', 'settings', 'sparkles', 'briefcase', 'key')),
  color text not null default '#A1A1AA'
    check (color ~ '^#[0-9A-Fa-f]{6}$'),
  is_system boolean not null default false,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (scope <> 'platform' or company_id is null),
  check (not is_system or system_key is not null)
);

create unique index platform_roles_platform_name_idx
  on public.platform_roles (lower(name))
  where scope = 'platform';

create unique index platform_roles_company_name_idx
  on public.platform_roles (company_id, lower(name))
  where scope = 'company' and company_id is not null;

create table public.platform_role_permissions (
  role_id uuid not null references public.platform_roles(id) on delete cascade,
  permission_id uuid not null references public.platform_permissions(id) on delete cascade,
  primary key (role_id, permission_id)
);

create table public.user_role_assignments (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  role_id uuid not null references public.platform_roles(id) on delete restrict,
  company_id uuid references public.companies(id) on delete cascade,
  assigned_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create unique index user_role_assignments_platform_idx
  on public.user_role_assignments (user_id, role_id)
  where company_id is null;

create unique index user_role_assignments_company_idx
  on public.user_role_assignments (user_id, role_id, company_id)
  where company_id is not null;

create table public.admin_invitations (
  id uuid primary key default gen_random_uuid(),
  email text not null check (char_length(btrim(email)) between 3 and 320),
  role_id uuid not null references public.platform_roles(id) on delete restrict,
  company_id uuid references public.companies(id) on delete cascade,
  invited_by uuid not null references auth.users(id),
  status text not null default 'pending'
    check (status in ('pending', 'accepted', 'revoked', 'expired')),
  expires_at timestamptz not null default now() + interval '7 days',
  accepted_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);

create unique index admin_invitations_pending_idx
  on public.admin_invitations (lower(email), role_id, coalesce(company_id, '00000000-0000-0000-0000-000000000000'::uuid))
  where status = 'pending';

create table public.admin_activity_logs (
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid references auth.users(id) on delete set null,
  action text not null,
  target_user_id uuid references auth.users(id) on delete set null,
  company_id uuid references public.companies(id) on delete set null,
  role_id uuid references public.platform_roles(id) on delete set null,
  invitation_id uuid references public.admin_invitations(id) on delete set null,
  previous_values jsonb,
  updated_values jsonb,
  created_at timestamptz not null default now()
);

create index admin_activity_logs_created_idx on public.admin_activity_logs (created_at desc);
create index admin_activity_logs_company_idx on public.admin_activity_logs (company_id, created_at desc);

create table public.super_admin_bootstrap (
  email text primary key,
  consumed_at timestamptz
);

insert into public.super_admin_bootstrap (email)
values ('parthapathak789@gmail.com');

insert into public.platform_permissions (permission_key, description) values
  ('view_company_information', 'View company profiles and membership information'),
  ('view_platform_statistics', 'View platform-wide statistics'),
  ('manage_companies', 'Edit, activate, suspend, or deactivate companies'),
  ('manage_users', 'View and manage platform user accounts'),
  ('invite_members', 'Invite company members'),
  ('remove_members', 'Remove company members'),
  ('create_custom_roles', 'Create and manage custom roles'),
  ('assign_roles', 'Assign and revoke roles'),
  ('manage_billing_settings', 'Manage billing settings'),
  ('view_analytics', 'View company and platform analytics'),
  ('manage_platform_settings', 'Change platform configuration'),
  ('access_admin_dashboard', 'Access the administration dashboard'),
  ('view_activity_logs', 'View administrative activity logs')
on conflict (permission_key) do nothing;

insert into public.platform_roles (name, system_key, scope, description, icon, color, is_system)
values
  ('Super Admin', 'super_admin', 'platform', 'Full platform administration access', 'shield', '#CBB98E', true),
  ('Platform Administrator', 'platform_administrator', 'platform', 'Delegated platform administration access', 'settings', '#A1A1AA', true),
  ('Company Owner', 'company_owner', 'company', 'Owner permissions within a company', 'building', '#CBB98E', true),
  ('Company Administrator', 'company_administrator', 'company', 'Company administration permissions', 'users', '#A1A1AA', true),
  ('Manager', 'company_manager', 'company', 'Company operations and analytics access', 'chart', '#83B9A2', true),
  ('Moderator', 'company_moderator', 'company', 'Company member moderation access', 'users', '#A1A1AA', true),
  ('Member', 'company_member', 'company', 'Standard company workspace access', 'briefcase', '#A1A1AA', true)
on conflict (system_key) do nothing;

insert into public.platform_role_permissions (role_id, permission_id)
select r.id, p.id
from public.platform_roles r cross join public.platform_permissions p
where r.system_key = 'super_admin'
on conflict do nothing;

insert into public.platform_role_permissions (role_id, permission_id)
select r.id, p.id
from public.platform_roles r
join public.platform_permissions p on p.permission_key in (
  'view_platform_statistics',
  'view_company_information',
  'manage_companies',
  'manage_users',
  'invite_members',
  'remove_members',
  'create_custom_roles',
  'assign_roles',
  'view_analytics',
  'access_admin_dashboard',
  'view_activity_logs'
)
where r.system_key = 'platform_administrator'
on conflict do nothing;

insert into public.platform_role_permissions (role_id, permission_id)
select r.id, p.id
from public.platform_roles r
join public.platform_permissions p on p.permission_key in (
  'view_company_information',
  'manage_companies',
  'invite_members',
  'remove_members',
  'view_analytics'
)
where r.system_key = 'company_owner'
on conflict do nothing;

insert into public.platform_role_permissions (role_id, permission_id)
select r.id, p.id
from public.platform_roles r
join public.platform_permissions p on p.permission_key in (
  'view_company_information',
  'invite_members',
  'remove_members',
  'view_analytics'
)
where r.system_key = 'company_administrator'
on conflict do nothing;

insert into public.platform_role_permissions (role_id, permission_id)
select r.id, p.id
from public.platform_roles r
join public.platform_permissions p on p.permission_key in (
  'view_company_information',
  'view_analytics'
)
where r.system_key in ('company_manager', 'company_moderator', 'company_member')
on conflict do nothing;

insert into public.platform_users (user_id, full_name, account_status, created_at)
select
  u.id,
  nullif(btrim(coalesce(u.raw_user_meta_data ->> 'full_name', '')), ''),
  case when u.email_confirmed_at is not null then 'active' else 'pending_verification' end,
  u.created_at
from auth.users u
on conflict (user_id) do nothing;

create function public.is_super_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.user_role_assignments a
    join public.platform_roles r on r.id = a.role_id and r.system_key = 'super_admin'
    join public.platform_users u on u.user_id = a.user_id and u.account_status = 'active'
    where a.user_id = (select auth.uid()) and a.company_id is null
  );
$$;

create function public.has_platform_permission(
  p_permission_key text,
  p_company_id uuid default null
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.platform_users pu
    join public.user_role_assignments a on a.user_id = pu.user_id
    join public.platform_roles r on r.id = a.role_id
    join public.platform_role_permissions rp on rp.role_id = r.id
    join public.platform_permissions p on p.id = rp.permission_id
    where pu.user_id = (select auth.uid())
      and pu.account_status = 'active'
      and p.permission_key = p_permission_key
      and (
        (p_company_id is null and a.company_id is null and r.scope = 'platform')
        or (
          p_company_id is not null
          and (
            a.company_id = p_company_id
            or (a.company_id is null and r.scope = 'platform')
          )
        )
        and (
          a.company_id is null
          or exists (
            select 1 from public.company_members active_member
            where active_member.company_id = a.company_id
              and active_member.user_id = a.user_id
              and active_member.status = 'active'
          )
        )
      )
      and (
        p_company_id is null
        or exists (
          select 1 from public.companies c
          where c.id = p_company_id and c.status = 'active'
        )
      )
  ) or (
    p_company_id is not null
    and exists (
      select 1
      from public.platform_users pu
      join public.company_members m on m.user_id = pu.user_id
      join public.platform_roles r
        on r.system_key = case m.role
          when 'owner' then 'company_owner'
          when 'admin' then 'company_administrator'
          else 'company_member'
        end
      join public.platform_role_permissions rp on rp.role_id = r.id
      join public.platform_permissions p on p.id = rp.permission_id
      join public.companies c on c.id = m.company_id and c.status = 'active'
      where pu.user_id = (select auth.uid())
        and pu.account_status = 'active'
        and m.company_id = p_company_id
        and m.status = 'active'
        and p.permission_key = p_permission_key
    )
  );
$$;

create function public.has_user_company_admin(p_user_id uuid, p_company_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.company_members m
    join public.platform_users u on u.user_id = m.user_id and u.account_status = 'active'
    where m.user_id = p_user_id
      and m.company_id = p_company_id
      and m.status = 'active'
      and m.role in ('owner', 'admin')
  ) or exists (
    select 1
    from public.user_role_assignments a
    join public.platform_users u on u.user_id = a.user_id and u.account_status = 'active'
    join public.platform_role_permissions rp on rp.role_id = a.role_id
    join public.platform_permissions p on p.id = rp.permission_id
    join public.company_members m on m.user_id = a.user_id
      and m.company_id = a.company_id and m.status = 'active'
    where a.user_id = p_user_id
      and a.company_id = p_company_id
      and p.permission_key = 'manage_companies'
  );
$$;

create or replace function public.is_company_member(p_company_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.company_members m
    join public.platform_users u on u.user_id = m.user_id and u.account_status = 'active'
    join public.companies c on c.id = m.company_id and c.status = 'active'
    where m.company_id = p_company_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
  ) or public.has_platform_permission('view_company_information', p_company_id);
$$;

create or replace function public.is_company_admin(p_company_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select public.has_platform_permission('manage_companies', p_company_id)
    or exists (
      select 1
      from public.company_members m
      join public.platform_users u on u.user_id = m.user_id and u.account_status = 'active'
      join public.companies c on c.id = m.company_id and c.status = 'active'
      where m.company_id = p_company_id
        and m.user_id = (select auth.uid())
        and m.status = 'active'
        and m.role in ('owner', 'admin')
    );
$$;

create function public.current_access_context()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  current_user_id uuid := auth.uid();
  permission_list jsonb;
  role_list jsonb;
begin
  if current_user_id is null then
    raise exception 'Authentication is required' using errcode = '42501';
  end if;

  select coalesce(jsonb_agg(distinct p.permission_key), '[]'::jsonb)
  into permission_list
  from public.user_role_assignments a
  join public.platform_roles r on r.id = a.role_id and r.scope = 'platform'
  join public.platform_role_permissions rp on rp.role_id = r.id
  join public.platform_permissions p on p.id = rp.permission_id
  join public.platform_users u on u.user_id = a.user_id and u.account_status = 'active'
  where a.user_id = current_user_id and a.company_id is null;

  select coalesce(jsonb_agg(distinct r.name), '[]'::jsonb)
  into role_list
  from public.user_role_assignments a
  join public.platform_roles r on r.id = a.role_id
  where a.user_id = current_user_id;

  return jsonb_build_object(
    'user_id', current_user_id,
    'full_name', (select full_name from public.platform_users where user_id = current_user_id),
    'account_status', (select account_status from public.platform_users where user_id = current_user_id),
    'is_super_admin', public.is_super_admin(),
    'can_access_admin_dashboard', public.has_platform_permission('access_admin_dashboard'),
    'permissions', permission_list,
    'roles', role_list
  );
end;
$$;

create function public.admin_write_activity(
  p_action text,
  p_target_user_id uuid default null,
  p_company_id uuid default null,
  p_role_id uuid default null,
  p_invitation_id uuid default null,
  p_previous_values jsonb default null,
  p_updated_values jsonb default null
)
returns void
language sql
security definer
set search_path = public, pg_temp
as $$
  insert into public.admin_activity_logs (
    actor_user_id, action, target_user_id, company_id, role_id,
    invitation_id, previous_values, updated_values
  )
  values (
    (select auth.uid()), p_action, p_target_user_id, p_company_id, p_role_id,
    p_invitation_id, p_previous_values, p_updated_values
  );
$$;

create function public.admin_overview()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.has_platform_permission('view_platform_statistics') then
    raise exception 'Platform statistics permission is required' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'companies_total', (select count(*) from public.companies),
    'companies_active', (select count(*) from public.companies where status = 'active'),
    'companies_suspended', (select count(*) from public.companies where status = 'suspended'),
    'users_total', (select count(*) from auth.users),
    'members_active', (
      select count(*) from public.company_members m
      join public.platform_users u on u.user_id = m.user_id and u.account_status = 'active'
      where m.status = 'active'
    ),
    'company_administrators', (
      select count(distinct member_rows.user_id)
      from (
        select m.user_id, m.company_id
        from public.company_members m
        where m.status = 'active' and m.role in ('owner', 'admin')
        union
        select a.user_id, a.company_id
        from public.user_role_assignments a
        join public.platform_role_permissions rp on rp.role_id = a.role_id
        join public.platform_permissions p on p.id = rp.permission_id
        where a.company_id is not null and p.permission_key = 'manage_companies'
      ) member_rows
      join public.platform_users u on u.user_id = member_rows.user_id and u.account_status = 'active'
    ),
    'super_administrators', (
      select count(distinct a.user_id)
      from public.user_role_assignments a
      join public.platform_roles r on r.id = a.role_id and r.system_key = 'super_admin'
      join public.platform_users u on u.user_id = a.user_id and u.account_status = 'active'
      where a.company_id is null
    ),
    'accounts_active', (select count(*) from public.platform_users where account_status = 'active'),
    'accounts_inactive', (select count(*) from public.platform_users where account_status in ('inactive', 'suspended')),
    'companies_recent', coalesce((
      select jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'status', c.status, 'created_at', c.created_at)
        order by c.created_at desc)
      from (select * from public.companies order by created_at desc limit 8) c
    ), '[]'::jsonb),
    'users_recent', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', u.id,
        'email', u.email,
        'full_name', pu.full_name,
        'account_status', pu.account_status,
        'created_at', u.created_at
      ) order by u.created_at desc)
      from (select * from auth.users order by created_at desc limit 8) u
      join public.platform_users pu on pu.user_id = u.id
    ), '[]'::jsonb)
  );
end;
$$;

create function public.admin_list_companies(p_query text default null, p_status text default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  result jsonb;
begin
  if not public.has_platform_permission('view_company_information') then
    raise exception 'Company information permission is required' using errcode = '42501';
  end if;

  select coalesce(jsonb_agg(to_jsonb(company_rows) order by company_rows.created_at desc), '[]'::jsonb)
  into result
  from (
    select
      c.id, c.name, c.industry, c.business_model, c.status, c.created_at,
      count(m.user_id) filter (where m.status = 'active') as members_count,
      count(distinct m.user_id) filter (
        where m.status = 'active' and public.has_user_company_admin(m.user_id, c.id)
      ) as administrators_count
    from public.companies c
    left join public.company_members m on m.company_id = c.id
    where (p_query is null or c.name ilike '%' || btrim(p_query) || '%')
      and (p_status is null or c.status = p_status)
    group by c.id
  ) company_rows;

  return result;
end;
$$;

create function public.admin_company_detail(p_company_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  company_record public.companies;
  members jsonb;
  activity jsonb;
begin
  if not public.has_platform_permission('view_company_information') then
    raise exception 'Company information permission is required' using errcode = '42501';
  end if;

  select * into company_record from public.companies where id = p_company_id;
  if not found then
    raise exception 'Company not found' using errcode = 'P0002';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id', u.id,
    'email', u.email,
    'full_name', pu.full_name,
    'company_role', m.role,
    'status', m.status,
    'joined_at', m.joined_at
  ) order by m.joined_at), '[]'::jsonb)
  into members
  from public.company_members m
  join auth.users u on u.id = m.user_id
  join public.platform_users pu on pu.user_id = u.id
  where m.company_id = p_company_id;

  activity := '[]'::jsonb;
  if public.has_platform_permission('view_activity_logs') then
    select coalesce(jsonb_agg(jsonb_build_object(
    'id', l.id, 'action', l.action, 'actor_email', actor.email,
    'created_at', l.created_at, 'previous_values', l.previous_values, 'updated_values', l.updated_values
    ) order by l.created_at desc), '[]'::jsonb)
    into activity
    from (
      select * from public.admin_activity_logs where company_id = p_company_id order by created_at desc limit 25
    ) l
    left join auth.users actor on actor.id = l.actor_user_id;
  end if;

  return jsonb_build_object(
    'company', to_jsonb(company_record),
    'members', members,
    'activity', activity
  );
end;
$$;

create function public.admin_list_users(
  p_query text default null,
  p_company_id uuid default null,
  p_role text default null
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  result jsonb;
begin
  if not public.has_platform_permission('manage_users') then
    raise exception 'User management permission is required' using errcode = '42501';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', u.id,
    'email', u.email,
    'full_name', pu.full_name,
    'account_status', pu.account_status,
    'created_at', u.created_at,
    'last_sign_in_at', u.last_sign_in_at,
    'companies', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', c.id, 'name', c.name, 'role', m.role, 'status', m.status
      ) order by c.name)
      from public.company_members m
      join public.companies c on c.id = m.company_id
      where m.user_id = u.id
    ), '[]'::jsonb),
    'roles', coalesce((
      select jsonb_agg(jsonb_build_object(
        'assignment_id', a.id, 'role_id', r.id, 'name', r.name,
        'company_id', a.company_id, 'company_name', c.name
      ) order by r.name)
      from public.user_role_assignments a
      join public.platform_roles r on r.id = a.role_id
      left join public.companies c on c.id = a.company_id
      where a.user_id = u.id
    ), '[]'::jsonb)
  ) order by u.created_at desc), '[]'::jsonb)
  into result
  from auth.users u
  join public.platform_users pu on pu.user_id = u.id
  where (
      p_query is null
      or u.email ilike '%' || btrim(p_query) || '%'
      or coalesce(pu.full_name, '') ilike '%' || btrim(p_query) || '%'
    )
    and (
      p_company_id is null
      or exists (select 1 from public.company_members m where m.user_id = u.id and m.company_id = p_company_id)
    )
    and (
      p_role is null
      or exists (
        select 1 from public.company_members m
        where m.user_id = u.id and lower(m.role) = lower(p_role)
      )
      or exists (
        select 1 from public.user_role_assignments a
        join public.platform_roles r on r.id = a.role_id
        where a.user_id = u.id and lower(r.name) = lower(p_role)
      )
    );

  return result;
end;
$$;

create function public.admin_list_administrators()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  result jsonb;
begin
  if not public.has_platform_permission('assign_roles') then
    raise exception 'Role assignment permission is required' using errcode = '42501';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'user_id', u.id,
    'email', u.email,
    'full_name', pu.full_name,
    'account_status', pu.account_status,
    'roles', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'assignment_id', a.id,
        'role_id', r.id,
        'role_name', r.name,
        'role_scope', r.scope,
        'company_id', a.company_id,
        'company_name', c.name
      ) order by r.name), '[]'::jsonb)
      from public.user_role_assignments a
      join public.platform_roles r on r.id = a.role_id
      left join public.companies c on c.id = a.company_id
      where a.user_id = u.id
    )
  ) order by u.email), '[]'::jsonb)
  into result
  from auth.users u
  join public.platform_users pu on pu.user_id = u.id
  where exists (select 1 from public.user_role_assignments a where a.user_id = u.id);

  return result;
end;
$$;

create function public.admin_list_roles()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  result jsonb;
begin
  if not public.has_platform_permission('create_custom_roles')
     and not public.has_platform_permission('assign_roles') then
    raise exception 'Role management permission is required' using errcode = '42501';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', r.id, 'name', r.name, 'system_key', r.system_key, 'scope', r.scope,
    'company_id', r.company_id, 'description', r.description, 'icon', r.icon,
    'color', r.color, 'is_system', r.is_system,
    'permission_keys', coalesce((
      select jsonb_agg(p.permission_key order by p.permission_key)
      from public.platform_role_permissions rp
      join public.platform_permissions p on p.id = rp.permission_id
      where rp.role_id = r.id
    ), '[]'::jsonb)
  ) order by r.scope, r.name), '[]'::jsonb)
  into result
  from public.platform_roles r
  where (
      r.scope = 'platform'
      and (
        public.has_platform_permission('create_custom_roles')
        or public.has_platform_permission('assign_roles')
      )
    )
    or (
      r.scope = 'company'
      and (
        public.has_platform_permission('create_custom_roles', r.company_id)
        or public.has_platform_permission('assign_roles', r.company_id)
      )
    );

  return result;
end;
$$;

create function public.admin_list_permissions()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.has_platform_permission('create_custom_roles') then
    raise exception 'Role management permission is required' using errcode = '42501';
  end if;

  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'key', permission_key, 'description', description
    ) order by permission_key), '[]'::jsonb)
    from public.platform_permissions
  );
end;
$$;

create function public.admin_list_activity(p_limit integer default 100, p_company_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  result jsonb;
begin
  if not public.has_platform_permission('view_activity_logs') then
    raise exception 'Activity log permission is required' using errcode = '42501';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', l.id,
    'action', l.action,
    'actor_user_id', l.actor_user_id,
    'actor_email', actor.email,
    'target_user_id', l.target_user_id,
    'target_email', target.email,
    'company_id', l.company_id,
    'company_name', c.name,
    'role_id', l.role_id,
    'previous_values', l.previous_values,
    'updated_values', l.updated_values,
    'created_at', l.created_at
  ) order by l.created_at desc), '[]'::jsonb)
  into result
  from (
    select * from public.admin_activity_logs
    where p_company_id is null or company_id = p_company_id
    order by created_at desc
    limit greatest(1, least(coalesce(p_limit, 100), 200))
  ) l
  left join auth.users actor on actor.id = l.actor_user_id
  left join auth.users target on target.id = l.target_user_id
  left join public.companies c on c.id = l.company_id;

  return result;
end;
$$;

create function public.admin_find_user(p_email text)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  found_user auth.users;
begin
  if not public.has_platform_permission('assign_roles') then
    raise exception 'Role assignment permission is required' using errcode = '42501';
  end if;

  select * into found_user
  from auth.users
  where lower(email) = lower(btrim(p_email))
  limit 1;

  if not found then
    return null;
  end if;

  return jsonb_build_object(
    'id', found_user.id,
    'email', found_user.email,
    'email_verified', found_user.email_confirmed_at is not null,
    'full_name', (select full_name from public.platform_users where user_id = found_user.id),
    'account_status', (select account_status from public.platform_users where user_id = found_user.id)
  );
end;
$$;

create function public.admin_set_company_status(p_company_id uuid, p_status text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  previous_row public.companies;
  updated_row public.companies;
begin
  if not public.has_platform_permission('manage_companies') then
    raise exception 'Company management permission is required' using errcode = '42501';
  end if;
  if p_status not in ('active', 'suspended', 'deactivated') then
    raise exception 'Invalid company status';
  end if;

  select * into previous_row from public.companies where id = p_company_id for update;
  if not found then raise exception 'Company not found' using errcode = 'P0002'; end if;
  update public.companies set status = p_status where id = p_company_id returning * into updated_row;

  perform public.admin_write_activity(
    'company_status_changed', null, p_company_id, null, null,
    jsonb_build_object('status', previous_row.status),
    jsonb_build_object('status', updated_row.status)
  );
  return to_jsonb(updated_row);
end;
$$;

create function public.admin_update_company(
  p_company_id uuid,
  p_name text,
  p_industry text,
  p_business_model text
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  previous_row public.companies;
  updated_row public.companies;
begin
  if not public.has_platform_permission('manage_companies') then
    raise exception 'Company management permission is required' using errcode = '42501';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 1 and 120 then
    raise exception 'Company name must be between 1 and 120 characters';
  end if;
  if p_industry not in ('SaaS', 'E-commerce', 'D2C', 'FinTech')
     or p_business_model not in ('Subscription', 'Freemium', 'Marketplace', 'Direct-to-Consumer') then
    raise exception 'Invalid industry or business model';
  end if;

  select * into previous_row from public.companies where id = p_company_id for update;
  if not found then raise exception 'Company not found' using errcode = 'P0002'; end if;
  update public.companies
  set name = btrim(p_name), industry = p_industry, business_model = p_business_model
  where id = p_company_id
  returning * into updated_row;

  perform public.admin_write_activity(
    'company_updated', null, p_company_id, null, null,
    jsonb_build_object('name', previous_row.name, 'industry', previous_row.industry, 'business_model', previous_row.business_model),
    jsonb_build_object('name', updated_row.name, 'industry', updated_row.industry, 'business_model', updated_row.business_model)
  );
  return to_jsonb(updated_row);
end;
$$;

create function public.admin_set_user_status(p_user_id uuid, p_status text)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  previous_status text;
begin
  if not public.has_platform_permission('manage_users') then
    raise exception 'User management permission is required' using errcode = '42501';
  end if;
  if p_status not in ('active', 'inactive', 'suspended') then
    raise exception 'Invalid account status';
  end if;
  if p_user_id = auth.uid() then
    raise exception 'You cannot change your own account status';
  end if;

  select account_status into previous_status
  from public.platform_users where user_id = p_user_id for update;
  if not found then raise exception 'User not found' using errcode = 'P0002'; end if;

  if previous_status = 'active' and p_status <> 'active' and exists (
    select 1 from public.user_role_assignments a
    join public.platform_roles r on r.id = a.role_id and r.system_key = 'super_admin'
    where a.user_id = p_user_id and a.company_id is null
  ) and (
    select count(*) from public.user_role_assignments a
    join public.platform_roles r on r.id = a.role_id and r.system_key = 'super_admin'
    join public.platform_users u on u.user_id = a.user_id and u.account_status = 'active'
    where a.company_id is null
  ) <= 1 then
    raise exception 'The last active Super Admin cannot be deactivated';
  end if;

  update public.platform_users set account_status = p_status, updated_at = now()
  where user_id = p_user_id;
  perform public.admin_write_activity(
    'user_status_changed', p_user_id, null, null, null,
    jsonb_build_object('account_status', previous_status),
    jsonb_build_object('account_status', p_status)
  );
  return jsonb_build_object('user_id', p_user_id, 'account_status', p_status);
end;
$$;

create function public.admin_create_role(
  p_name text,
  p_scope text,
  p_company_id uuid,
  p_description text,
  p_icon text,
  p_color text,
  p_permission_keys text[]
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  new_role public.platform_roles;
  requested_count integer;
  known_count integer;
begin
  if not public.has_platform_permission('create_custom_roles', p_company_id) then
    raise exception 'Custom role permission is required' using errcode = '42501';
  end if;
  if p_scope not in ('platform', 'company')
     or (p_scope = 'platform' and p_company_id is not null)
     or (p_scope = 'company' and p_company_id is null) then
    raise exception 'Choose a valid role scope';
  end if;
  if p_name is null or char_length(btrim(p_name)) not between 2 and 80 then
    raise exception 'Role name must be between 2 and 80 characters';
  end if;
  if coalesce(cardinality(p_permission_keys), 0) = 0 then
    raise exception 'Select at least one permission';
  end if;
  if p_icon not in ('shield', 'building', 'users', 'chart', 'settings', 'sparkles', 'briefcase', 'key')
     or p_color !~ '^#[0-9A-Fa-f]{6}$' then
    raise exception 'Invalid role appearance';
  end if;

  select count(distinct requested.permission_key), count(distinct p.permission_key)
  into requested_count, known_count
  from unnest(p_permission_keys) as requested(permission_key)
  left join public.platform_permissions p on p.permission_key = requested.permission_key;
  if requested_count <> known_count then raise exception 'Unknown permission selected'; end if;

  if not public.is_super_admin() and exists (
    select 1 from unnest(p_permission_keys) as requested(permission_key)
    where not public.has_platform_permission(requested.permission_key, p_company_id)
  ) then
    raise exception 'You cannot create a role with permissions you do not have';
  end if;

  insert into public.platform_roles (name, scope, company_id, description, icon, color, created_by)
  values (btrim(p_name), p_scope, p_company_id, coalesce(p_description, ''), p_icon, p_color, auth.uid())
  returning * into new_role;

  insert into public.platform_role_permissions (role_id, permission_id)
  select new_role.id, p.id
  from public.platform_permissions p
  where p.permission_key = any(p_permission_keys);

  perform public.admin_write_activity(
    'role_created', null, p_company_id, new_role.id, null, null,
    jsonb_build_object('name', new_role.name, 'scope', new_role.scope, 'permissions', p_permission_keys)
  );
  return to_jsonb(new_role);
end;
$$;

create function public.admin_update_role(
  p_role_id uuid,
  p_name text,
  p_description text,
  p_icon text,
  p_color text,
  p_permission_keys text[]
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  previous_role public.platform_roles;
  updated_role public.platform_roles;
  previous_permissions text[];
  requested_count integer;
  known_count integer;
begin
  select * into previous_role from public.platform_roles where id = p_role_id for update;
  if not found then raise exception 'Role not found' using errcode = 'P0002'; end if;
  if previous_role.is_system then raise exception 'System roles cannot be edited'; end if;
  if not public.has_platform_permission('create_custom_roles', previous_role.company_id) then
    raise exception 'Custom role permission is required' using errcode = '42501';
  end if;
  select coalesce(array_agg(p.permission_key order by p.permission_key), '{}'::text[])
  into previous_permissions
  from public.platform_role_permissions rp
  join public.platform_permissions p on p.id = rp.permission_id
  where rp.role_id = p_role_id;
  if p_name is null or char_length(btrim(p_name)) not between 2 and 80
     or p_icon not in ('shield', 'building', 'users', 'chart', 'settings', 'sparkles', 'briefcase', 'key')
     or p_color !~ '^#[0-9A-Fa-f]{6}$'
     or coalesce(cardinality(p_permission_keys), 0) = 0 then
    raise exception 'Invalid role settings';
  end if;

  select count(distinct requested.permission_key), count(distinct p.permission_key)
  into requested_count, known_count
  from unnest(p_permission_keys) as requested(permission_key)
  left join public.platform_permissions p on p.permission_key = requested.permission_key;
  if requested_count <> known_count then raise exception 'Unknown permission selected'; end if;
  if not public.is_super_admin() and exists (
    select 1 from unnest(p_permission_keys) as requested(permission_key)
    where not public.has_platform_permission(requested.permission_key, previous_role.company_id)
  ) then
    raise exception 'You cannot grant permissions you do not have';
  end if;

  update public.platform_roles
  set name = btrim(p_name), description = coalesce(p_description, ''),
      icon = p_icon, color = p_color, updated_at = now()
  where id = p_role_id
  returning * into updated_role;

  delete from public.platform_role_permissions where role_id = p_role_id;
  insert into public.platform_role_permissions (role_id, permission_id)
  select p_role_id, p.id from public.platform_permissions p
  where p.permission_key = any(p_permission_keys);

  perform public.admin_write_activity(
    'role_updated', null, previous_role.company_id, p_role_id, null,
    jsonb_build_object('name', previous_role.name, 'description', previous_role.description, 'icon', previous_role.icon, 'color', previous_role.color, 'permissions', previous_permissions),
    jsonb_build_object('name', updated_role.name, 'description', updated_role.description, 'icon', updated_role.icon, 'color', updated_role.color, 'permissions', p_permission_keys)
  );
  return to_jsonb(updated_role);
end;
$$;

create function public.admin_delete_role(p_role_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  old_role public.platform_roles;
begin
  select * into old_role from public.platform_roles where id = p_role_id for update;
  if not found then raise exception 'Role not found' using errcode = 'P0002'; end if;
  if old_role.is_system then raise exception 'System roles cannot be deleted'; end if;
  if not public.has_platform_permission('create_custom_roles', old_role.company_id) then
    raise exception 'Custom role permission is required' using errcode = '42501';
  end if;
  if exists (select 1 from public.user_role_assignments where role_id = p_role_id)
     or exists (select 1 from public.admin_invitations where role_id = p_role_id and status = 'pending') then
    raise exception 'Revoke role assignments and invitations before deleting this role';
  end if;

  perform public.admin_write_activity(
    'role_deleted', null, old_role.company_id, old_role.id, null,
    jsonb_build_object('name', old_role.name, 'scope', old_role.scope), null
  );
  delete from public.platform_roles where id = p_role_id;
end;
$$;

create function public.admin_assign_role(p_email text, p_role_id uuid, p_company_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  target_user auth.users;
  target_role public.platform_roles;
  assignment public.user_role_assignments;
begin
  select * into target_role from public.platform_roles where id = p_role_id;
  if not found then raise exception 'Role not found' using errcode = 'P0002'; end if;
  if not public.has_platform_permission('assign_roles', p_company_id) then
    raise exception 'Role assignment permission is required' using errcode = '42501';
  end if;
  if target_role.scope = 'platform' and p_company_id is not null then
    raise exception 'Platform roles cannot be company-scoped';
  end if;
  if target_role.scope = 'company' and p_company_id is null then
    raise exception 'Company roles require a company scope';
  end if;
  if target_role.company_id is not null and target_role.company_id <> p_company_id then
    raise exception 'Role is not available for this company';
  end if;
  if target_role.system_key = 'company_owner' then
    raise exception 'Company ownership must be transferred through an ownership workflow';
  end if;
  if target_role.system_key = 'super_admin' and not public.is_super_admin() then
    raise exception 'Only an existing Super Admin can assign Super Admin access' using errcode = '42501';
  end if;
  if not public.is_super_admin() and exists (
    select 1
    from public.platform_role_permissions rp
    join public.platform_permissions p on p.id = rp.permission_id
    where rp.role_id = target_role.id
      and not public.has_platform_permission(p.permission_key, p_company_id)
  ) then
    raise exception 'You cannot assign a role with permissions you do not have' using errcode = '42501';
  end if;

  select * into target_user
  from auth.users
  where lower(email) = lower(btrim(p_email))
  limit 1;
  if not found then raise exception 'user_not_found' using errcode = 'P0002'; end if;
  if target_user.email_confirmed_at is null then
    raise exception 'The account email must be verified before roles can be assigned';
  end if;
  if not exists (
    select 1 from public.platform_users
    where user_id = target_user.id and account_status = 'active'
  ) then
    raise exception 'Only active accounts can receive roles';
  end if;

  if p_company_id is not null then
    insert into public.company_members (company_id, user_id, role, status)
    values (p_company_id, target_user.id, 'member', 'active')
    on conflict (company_id, user_id) do update
    set status = 'active',
        role = case
          when public.company_members.role in ('owner', 'admin') then public.company_members.role
          else 'member'
        end;
  end if;

  insert into public.user_role_assignments (user_id, role_id, company_id, assigned_by)
  values (target_user.id, target_role.id, p_company_id, auth.uid())
  on conflict do nothing
  returning * into assignment;

  if assignment.id is null then
    select * into assignment from public.user_role_assignments
    where user_id = target_user.id and role_id = target_role.id
      and company_id is not distinct from p_company_id;
  else
    perform public.admin_write_activity(
      'role_assigned', target_user.id, p_company_id, target_role.id, null, null,
      jsonb_build_object('role', target_role.name, 'email', target_user.email, 'company_id', p_company_id)
    );
  end if;

  return jsonb_build_object(
    'assignment_id', assignment.id,
    'user_id', target_user.id,
    'email', target_user.email,
    'role_id', target_role.id,
    'role_name', target_role.name,
    'company_id', p_company_id
  );
end;
$$;

create function public.admin_revoke_role(p_assignment_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  old_assignment public.user_role_assignments;
  old_role public.platform_roles;
  target_email text;
begin
  select * into old_assignment from public.user_role_assignments where id = p_assignment_id for update;
  if not found then raise exception 'Role assignment not found' using errcode = 'P0002'; end if;
  select * into old_role from public.platform_roles where id = old_assignment.role_id;
  if not public.has_platform_permission('assign_roles', old_assignment.company_id) then
    raise exception 'Role assignment permission is required' using errcode = '42501';
  end if;
  if old_role.system_key = 'super_admin' and not public.is_super_admin() then
    raise exception 'Only a Super Admin can revoke Super Admin access' using errcode = '42501';
  end if;
  if old_role.system_key = 'super_admin' and (
    select count(*) from public.user_role_assignments a
    join public.platform_users u on u.user_id = a.user_id and u.account_status = 'active'
    where a.role_id = old_role.id and a.company_id is null
  ) <= 1 then
    raise exception 'The last active Super Admin cannot be removed';
  end if;

  select email into target_email from auth.users where id = old_assignment.user_id;
  perform public.admin_write_activity(
    'role_revoked', old_assignment.user_id, old_assignment.company_id,
    old_role.id, null,
    jsonb_build_object('role', old_role.name, 'email', target_email, 'company_id', old_assignment.company_id),
    null
  );
  delete from public.user_role_assignments where id = p_assignment_id;
end;
$$;

create function public.admin_create_invitation(p_email text, p_role_id uuid, p_company_id uuid default null)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  target_role public.platform_roles;
  invitation public.admin_invitations;
begin
  select * into target_role from public.platform_roles where id = p_role_id;
  if not found then raise exception 'Role not found' using errcode = 'P0002'; end if;
  if not public.has_platform_permission('assign_roles', p_company_id) then
    raise exception 'Role assignment permission is required' using errcode = '42501';
  end if;
  if target_role.scope = 'platform' and p_company_id is not null
     or target_role.scope = 'company' and p_company_id is null
     or (target_role.system_key = 'super_admin' and not public.is_super_admin()) then
    raise exception 'Invalid invitation role or scope';
  end if;
  if target_role.company_id is not null and target_role.company_id <> p_company_id then
    raise exception 'Role is not available for this company';
  end if;
  if not public.is_super_admin() and exists (
    select 1
    from public.platform_role_permissions rp
    join public.platform_permissions p on p.id = rp.permission_id
    where rp.role_id = target_role.id
      and not public.has_platform_permission(p.permission_key, p_company_id)
  ) then
    raise exception 'You cannot invite a role with permissions you do not have' using errcode = '42501';
  end if;
  if p_email is null or char_length(btrim(p_email)) not between 3 and 320 then
    raise exception 'Valid email address is required';
  end if;
  if exists (select 1 from auth.users where lower(email) = lower(btrim(p_email))) then
    raise exception 'account_exists';
  end if;

  update public.admin_invitations
  set status = 'expired'
  where lower(email) = lower(btrim(p_email))
    and role_id = p_role_id
    and company_id is not distinct from p_company_id
    and status = 'pending'
    and expires_at <= now();

  insert into public.admin_invitations (email, role_id, company_id, invited_by)
  values (lower(btrim(p_email)), p_role_id, p_company_id, auth.uid())
  returning * into invitation;

  perform public.admin_write_activity(
    'administrator_invitation_created', null, p_company_id,
    p_role_id, invitation.id, null,
    jsonb_build_object('email', invitation.email, 'role', target_role.name)
  );
  return to_jsonb(invitation);
end;
$$;

create function public.admin_revoke_invitation(p_invitation_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  invitation public.admin_invitations;
begin
  select * into invitation from public.admin_invitations
  where id = p_invitation_id and status = 'pending'
  for update;
  if not found then raise exception 'Pending invitation not found' using errcode = 'P0002'; end if;
  if not public.has_platform_permission('assign_roles', invitation.company_id) then
    raise exception 'Role assignment permission is required' using errcode = '42501';
  end if;

  update public.admin_invitations set status = 'revoked' where id = invitation.id;
  perform public.admin_write_activity(
    'administrator_invitation_revoked', null, invitation.company_id,
    invitation.role_id, invitation.id,
    jsonb_build_object('email', invitation.email, 'status', 'pending'),
    jsonb_build_object('status', 'revoked')
  );
end;
$$;

create function public.admin_list_invitations()
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
  if not public.has_platform_permission('assign_roles') then
    raise exception 'Role assignment permission is required' using errcode = '42501';
  end if;

  return (
    select coalesce(jsonb_agg(jsonb_build_object(
      'id', i.id, 'email', i.email, 'role_id', i.role_id, 'role_name', r.name,
      'company_id', i.company_id, 'company_name', c.name, 'status', i.status,
      'expires_at', i.expires_at, 'created_at', i.created_at
    ) order by i.created_at desc), '[]'::jsonb)
    from public.admin_invitations i
    join public.platform_roles r on r.id = i.role_id
    left join public.companies c on c.id = i.company_id
    where i.status = 'pending' and i.expires_at > now()
  );
end;
$$;

create function public.platform_auth_user_changed()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  bootstrap public.super_admin_bootstrap;
  invitation public.admin_invitations;
begin
  insert into public.platform_users (user_id, full_name, account_status, created_at)
  values (
    new.id,
    nullif(btrim(coalesce(new.raw_user_meta_data ->> 'full_name', '')), ''),
    case when new.email_confirmed_at is null then 'pending_verification' else 'active' end,
    new.created_at
  )
  on conflict (user_id) do update
  set full_name = coalesce(
        nullif(btrim(coalesce(new.raw_user_meta_data ->> 'full_name', '')), ''),
        public.platform_users.full_name
      ),
      account_status = case
        when public.platform_users.account_status = 'pending_verification'
          and new.email_confirmed_at is not null then 'active'
        else public.platform_users.account_status
      end,
      updated_at = now();

  if new.email_confirmed_at is not null then
    select * into bootstrap
    from public.super_admin_bootstrap
    where lower(email) = lower(new.email) and consumed_at is null
    for update;

    if found then
      insert into public.user_role_assignments (user_id, role_id, assigned_by)
      select new.id, r.id, new.id
      from public.platform_roles r
      where r.system_key = 'super_admin'
      on conflict do nothing;

      update public.super_admin_bootstrap set consumed_at = now()
      where email = bootstrap.email and consumed_at is null;

      insert into public.admin_activity_logs (
        actor_user_id, action, target_user_id, role_id, updated_values
      )
      select new.id, 'initial_super_admin_provisioned', new.id, r.id,
        jsonb_build_object('email', lower(new.email), 'provisioning', 'verified-email one-time bootstrap')
      from public.platform_roles r where r.system_key = 'super_admin';
    end if;

    for invitation in
      select * from public.admin_invitations
      where lower(email) = lower(new.email)
        and status = 'pending'
        and expires_at > now()
      for update
    loop
      if invitation.company_id is not null then
        insert into public.company_members (company_id, user_id, role, status)
        values (invitation.company_id, new.id, 'member', 'active')
        on conflict (company_id, user_id) do update
        set status = 'active',
            role = case
              when public.company_members.role in ('owner', 'admin') then public.company_members.role
              else 'member'
            end;
      end if;

      insert into public.user_role_assignments (user_id, role_id, company_id, assigned_by)
      values (new.id, invitation.role_id, invitation.company_id, invitation.invited_by)
      on conflict do nothing;

      update public.admin_invitations
      set status = 'accepted', accepted_by = new.id
      where id = invitation.id;

      insert into public.admin_activity_logs (
        actor_user_id, action, target_user_id, company_id, role_id,
        invitation_id, updated_values
      )
      values (
        new.id, 'administrator_invitation_accepted', new.id, invitation.company_id,
        invitation.role_id, invitation.id, jsonb_build_object('email', lower(new.email))
      );
    end loop;
  end if;

  return new;
end;
$$;

create trigger platform_auth_user_changed
after insert or update of email, email_confirmed_at, raw_user_meta_data
on auth.users
for each row execute function public.platform_auth_user_changed();

alter table public.platform_users enable row level security;
alter table public.platform_permissions enable row level security;
alter table public.platform_roles enable row level security;
alter table public.platform_role_permissions enable row level security;
alter table public.user_role_assignments enable row level security;
alter table public.admin_invitations enable row level security;
alter table public.admin_activity_logs enable row level security;
alter table public.super_admin_bootstrap enable row level security;

create policy "Users can read their own profile"
on public.platform_users for select to authenticated
using (user_id = (select auth.uid()) and account_status = 'active');

create policy "Authorized administrators can read roles"
on public.platform_roles for select to authenticated
using (
  public.has_platform_permission('create_custom_roles')
  or public.has_platform_permission('assign_roles')
);

create policy "Authorized administrators can read permissions"
on public.platform_permissions for select to authenticated
using (public.has_platform_permission('create_custom_roles'));

create policy "Users can read their own role assignments"
on public.user_role_assignments for select to authenticated
using (
  user_id = (select auth.uid())
  or public.has_platform_permission('manage_users')
  or public.has_platform_permission('assign_roles', company_id)
);

create policy "Administrators can read scoped invitations"
on public.admin_invitations for select to authenticated
using (public.has_platform_permission('assign_roles', company_id));

create policy "Administrators can read audit logs"
on public.admin_activity_logs for select to authenticated
using (public.has_platform_permission('view_activity_logs'));

create policy "Active accounts can read platform rankings"
on public.company_rankings for select to authenticated
using (exists (
  select 1 from public.platform_users u
  where u.user_id = (select auth.uid()) and u.account_status = 'active'
));

drop policy "Authenticated users can read company rankings" on public.company_rankings;

drop policy "Company members can read applicable market events" on public.market_events;

create policy "Active accounts can read global market events"
on public.market_events for select to authenticated
using (
  exists (
    select 1 from public.platform_users u
    where u.user_id = (select auth.uid()) and u.account_status = 'active'
  )
  and (company_id is null or public.is_company_member(company_id))
);

grant select on public.platform_users, public.platform_roles, public.platform_permissions,
  public.platform_role_permissions, public.user_role_assignments,
  public.admin_invitations, public.admin_activity_logs to authenticated;

grant execute on function public.is_super_admin() to authenticated;
grant execute on function public.has_platform_permission(text, uuid) to authenticated;
grant execute on function public.has_user_company_admin(uuid, uuid) to authenticated;
grant execute on function public.current_access_context() to authenticated;
grant execute on function public.admin_overview() to authenticated;
grant execute on function public.admin_list_companies(text, text) to authenticated;
grant execute on function public.admin_company_detail(uuid) to authenticated;
grant execute on function public.admin_list_users(text, uuid, text) to authenticated;
grant execute on function public.admin_list_administrators() to authenticated;
grant execute on function public.admin_list_roles() to authenticated;
grant execute on function public.admin_list_permissions() to authenticated;
grant execute on function public.admin_list_activity(integer, uuid) to authenticated;
grant execute on function public.admin_find_user(text) to authenticated;
grant execute on function public.admin_set_company_status(uuid, text) to authenticated;
grant execute on function public.admin_update_company(uuid, text, text, text) to authenticated;
grant execute on function public.admin_set_user_status(uuid, text) to authenticated;
grant execute on function public.admin_create_role(text, text, uuid, text, text, text, text[]) to authenticated;
grant execute on function public.admin_update_role(uuid, text, text, text, text, text[]) to authenticated;
grant execute on function public.admin_delete_role(uuid) to authenticated;
grant execute on function public.admin_assign_role(text, uuid, uuid) to authenticated;
grant execute on function public.admin_revoke_role(uuid) to authenticated;
grant execute on function public.admin_create_invitation(text, uuid, uuid) to authenticated;
grant execute on function public.admin_revoke_invitation(uuid) to authenticated;
grant execute on function public.admin_list_invitations() to authenticated;

revoke all on public.super_admin_bootstrap from anon, authenticated;
revoke all on function public.platform_auth_user_changed() from public, anon, authenticated;
revoke all on function public.admin_write_activity(text, uuid, uuid, uuid, uuid, jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.is_super_admin() from public, anon;
revoke all on function public.has_platform_permission(text, uuid) from public, anon;
revoke all on function public.has_user_company_admin(uuid, uuid) from public, anon;
revoke all on function public.current_access_context() from public, anon;
revoke all on function public.admin_overview() from public, anon;
revoke all on function public.admin_list_companies(text, text) from public, anon;
revoke all on function public.admin_company_detail(uuid) from public, anon;
revoke all on function public.admin_list_users(text, uuid, text) from public, anon;
revoke all on function public.admin_list_administrators() from public, anon;
revoke all on function public.admin_list_roles() from public, anon;
revoke all on function public.admin_list_permissions() from public, anon;
revoke all on function public.admin_list_activity(integer, uuid) from public, anon;
revoke all on function public.admin_find_user(text) from public, anon;
revoke all on function public.admin_set_company_status(uuid, text) from public, anon;
revoke all on function public.admin_update_company(uuid, text, text, text) from public, anon;
revoke all on function public.admin_set_user_status(uuid, text) from public, anon;
revoke all on function public.admin_create_role(text, text, uuid, text, text, text, text[]) from public, anon;
revoke all on function public.admin_update_role(uuid, text, text, text, text, text[]) from public, anon;
revoke all on function public.admin_delete_role(uuid) from public, anon;
revoke all on function public.admin_assign_role(text, uuid, uuid) from public, anon;
revoke all on function public.admin_revoke_role(uuid) from public, anon;
revoke all on function public.admin_create_invitation(text, uuid, uuid) from public, anon;
revoke all on function public.admin_revoke_invitation(uuid) from public, anon;
revoke all on function public.admin_list_invitations() from public, anon;

do $$
declare
  bootstrap_user auth.users;
begin
  select * into bootstrap_user
  from auth.users
  where lower(email) = 'parthapathak789@gmail.com'
    and email_confirmed_at is not null
  limit 1;

  if found then
    insert into public.user_role_assignments (user_id, role_id, assigned_by)
    select bootstrap_user.id, r.id, bootstrap_user.id
    from public.platform_roles r
    where r.system_key = 'super_admin'
    on conflict do nothing;

    update public.super_admin_bootstrap set consumed_at = now()
    where lower(email) = 'parthapathak789@gmail.com' and consumed_at is null;

    insert into public.admin_activity_logs (
      actor_user_id, action, target_user_id, role_id, updated_values
    )
    select bootstrap_user.id, 'initial_super_admin_provisioned', bootstrap_user.id, r.id,
      jsonb_build_object('email', lower(bootstrap_user.email), 'provisioning', 'verified-email one-time bootstrap')
    from public.platform_roles r where r.system_key = 'super_admin';
  end if;
end
$$;
