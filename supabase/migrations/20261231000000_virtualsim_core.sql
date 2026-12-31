create table public.companies (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 120),
  industry text not null check (industry in ('SaaS', 'E-commerce', 'D2C', 'FinTech')),
  business_model text not null check (business_model in ('Subscription', 'Freemium', 'Marketplace', 'Direct-to-Consumer')),
  seed_capital numeric(14, 2) not null default 0 check (seed_capital >= 0),
  created_at timestamptz not null default now()
);

create table public.company_members (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner', 'admin', 'member')),
  status text not null default 'active' check (status in ('active', 'removed')),
  joined_at timestamptz not null default now(),
  primary key (company_id, user_id)
);

create table public.resource_allocations (
  company_id uuid not null references public.companies(id) on delete cascade,
  category text not null check (category in ('product_development', 'marketing', 'hiring', 'operations')),
  allocated_amount numeric(14, 2) not null default 0 check (allocated_amount >= 0),
  updated_at timestamptz not null default now(),
  primary key (company_id, category)
);

create table public.company_invitations (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  email text not null check (char_length(btrim(email)) between 3 and 320),
  role text not null default 'member' check (role in ('admin', 'member')),
  status text not null default 'pending' check (status in ('pending', 'accepted', 'rejected', 'revoked')),
  invited_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create unique index company_invitations_pending_email_idx
on public.company_invitations (company_id, lower(email))
where status = 'pending';

create table public.company_partners (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  organization_name text not null check (char_length(btrim(organization_name)) between 1 and 160),
  contact_email text,
  partnership_type text not null check (char_length(btrim(partnership_type)) between 1 and 80),
  status text not null default 'pending' check (status in ('pending', 'active', 'ended')),
  description text not null default '',
  created_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table public.simulation_decisions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  decision_type text not null check (char_length(btrim(decision_type)) between 1 and 80),
  inputs jsonb not null default '{}'::jsonb,
  submitted_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create table public.simulation_outcomes (
  id uuid primary key default gen_random_uuid(),
  decision_id uuid not null unique references public.simulation_decisions(id) on delete cascade,
  company_id uuid not null references public.companies(id) on delete cascade,
  calculations jsonb not null,
  created_at timestamptz not null default now()
);

create table public.company_metrics (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  metric_key text not null,
  value numeric not null,
  period_start date not null,
  period_end date not null,
  calculation_version text not null,
  created_at timestamptz not null default now(),
  check (period_end >= period_start),
  unique (company_id, metric_key, period_start, period_end, calculation_version)
);

create table public.market_events (
  id uuid primary key default gen_random_uuid(),
  company_id uuid references public.companies(id) on delete cascade,
  event_type text not null,
  description text not null,
  effects jsonb not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  created_at timestamptz not null default now(),
  check (ends_at > starts_at)
);

create table public.funding_applications (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  requested_round text not null,
  status text not null default 'submitted' check (status in ('submitted', 'approved', 'rejected', 'withdrawn')),
  submitted_by uuid not null references auth.users(id),
  created_at timestamptz not null default now()
);

create table public.funding_records (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  application_id uuid references public.funding_applications(id),
  amount numeric(14, 2) not null check (amount > 0),
  round_name text not null,
  created_at timestamptz not null default now()
);

create table public.company_rankings (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  period_start date not null,
  period_end date not null,
  revenue_rank integer check (revenue_rank > 0),
  valuation_rank integer check (valuation_rank > 0),
  capital_efficiency_rank integer check (capital_efficiency_rank > 0),
  calculated_at timestamptz not null default now(),
  check (period_end >= period_start),
  unique (company_id, period_start, period_end)
);

create table public.company_milestones (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  milestone_key text not null,
  achieved_at timestamptz not null default now(),
  evidence jsonb not null,
  unique (company_id, milestone_key)
);

create function public.is_company_member(p_company_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.company_members m
    where m.company_id = p_company_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
  );
$$;

create function public.is_company_admin(p_company_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1
    from public.company_members m
    where m.company_id = p_company_id
      and m.user_id = (select auth.uid())
      and m.status = 'active'
      and m.role in ('owner', 'admin')
  );
$$;

create function public.create_company(p_name text, p_industry text, p_business_model text)
returns public.companies
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  created_company public.companies;
begin
  if auth.uid() is null then
    raise exception 'Authentication is required';
  end if;

  if p_name is null or char_length(btrim(p_name)) not between 1 and 120 then
    raise exception 'Company name must be between 1 and 120 characters';
  end if;

  if p_industry not in ('SaaS', 'E-commerce', 'D2C', 'FinTech') then
    raise exception 'Unsupported industry';
  end if;

  if p_business_model not in ('Subscription', 'Freemium', 'Marketplace', 'Direct-to-Consumer') then
    raise exception 'Unsupported business model';
  end if;

  insert into public.companies (name, industry, business_model)
  values (btrim(p_name), p_industry, p_business_model)
  returning * into created_company;

  insert into public.company_members (company_id, user_id, role)
  values (created_company.id, auth.uid(), 'owner');

  insert into public.resource_allocations (company_id, category)
  values
    (created_company.id, 'product_development'),
    (created_company.id, 'marketing'),
    (created_company.id, 'hiring'),
    (created_company.id, 'operations');

  return created_company;
end;
$$;

create function public.set_resource_allocation(
  p_company_id uuid,
  p_category text,
  p_allocated_amount numeric
)
returns public.resource_allocations
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  company_capital numeric(14, 2);
  other_allocations numeric(14, 2);
  saved_allocation public.resource_allocations;
begin
  if not public.is_company_admin(p_company_id) then
    raise exception 'Company administrator permission is required';
  end if;

  if p_category not in ('product_development', 'marketing', 'hiring', 'operations')
     or p_allocated_amount is null
     or p_allocated_amount < 0 then
    raise exception 'Invalid resource allocation';
  end if;

  select c.seed_capital into company_capital
  from public.companies c
  where c.id = p_company_id
  for update;

  if not found then
    raise exception 'Company not found';
  end if;

  select coalesce(sum(r.allocated_amount), 0) into other_allocations
  from public.resource_allocations r
  where r.company_id = p_company_id and r.category <> p_category;

  if other_allocations + p_allocated_amount > company_capital then
    raise exception 'Allocations cannot exceed recorded virtual seed capital';
  end if;

  insert into public.resource_allocations (company_id, category, allocated_amount, updated_at)
  values (p_company_id, p_category, p_allocated_amount, now())
  on conflict (company_id, category)
  do update set allocated_amount = excluded.allocated_amount, updated_at = excluded.updated_at
  returning * into saved_allocation;

  return saved_allocation;
end;
$$;

alter table public.companies enable row level security;
alter table public.company_members enable row level security;
alter table public.resource_allocations enable row level security;
alter table public.company_invitations enable row level security;
alter table public.company_partners enable row level security;
alter table public.simulation_decisions enable row level security;
alter table public.simulation_outcomes enable row level security;
alter table public.company_metrics enable row level security;
alter table public.market_events enable row level security;
alter table public.funding_applications enable row level security;
alter table public.funding_records enable row level security;
alter table public.company_rankings enable row level security;
alter table public.company_milestones enable row level security;

create policy "Members can read their companies"
on public.companies for select to authenticated
using (public.is_company_member(id));

create policy "Company admins can update company details"
on public.companies for update to authenticated
using (public.is_company_admin(id))
with check (public.is_company_admin(id));

create policy "Owners can delete companies"
on public.companies for delete to authenticated
using (
  exists (
    select 1 from public.company_members m
    where m.company_id = id and m.user_id = (select auth.uid())
      and m.role = 'owner' and m.status = 'active'
  )
);

create policy "Company members can read membership"
on public.company_members for select to authenticated
using (public.is_company_member(company_id));

create policy "Company members can read allocations"
on public.resource_allocations for select to authenticated
using (public.is_company_member(company_id));

create policy "Company admins can read invitations"
on public.company_invitations for select to authenticated
using (public.is_company_admin(company_id));

create policy "Company members can read partners"
on public.company_partners for select to authenticated
using (public.is_company_member(company_id));

create policy "Company admins can add partners"
on public.company_partners for insert to authenticated
with check (public.is_company_admin(company_id) and created_by = (select auth.uid()));

create policy "Company admins can update partners"
on public.company_partners for update to authenticated
using (public.is_company_admin(company_id))
with check (public.is_company_admin(company_id));

create policy "Company admins can remove partners"
on public.company_partners for delete to authenticated
using (public.is_company_admin(company_id));

create policy "Company members can read decisions"
on public.simulation_decisions for select to authenticated
using (public.is_company_member(company_id));

create policy "Company members can submit decisions"
on public.simulation_decisions for insert to authenticated
with check (public.is_company_member(company_id) and submitted_by = (select auth.uid()));

create policy "Company members can read outcomes"
on public.simulation_outcomes for select to authenticated
using (public.is_company_member(company_id));

create policy "Company members can read metrics"
on public.company_metrics for select to authenticated
using (public.is_company_member(company_id));

create policy "Company members can read applicable market events"
on public.market_events for select to authenticated
using (company_id is null or public.is_company_member(company_id));

create policy "Company members can read funding applications"
on public.funding_applications for select to authenticated
using (public.is_company_member(company_id));

create policy "Company admins can submit funding applications"
on public.funding_applications for insert to authenticated
with check (
  public.is_company_admin(company_id)
  and submitted_by = (select auth.uid())
  and status = 'submitted'
);

create policy "Company members can read funding records"
on public.funding_records for select to authenticated
using (public.is_company_member(company_id));

create policy "Authenticated users can read company rankings"
on public.company_rankings for select to authenticated
using (true);

create policy "Company members can read milestones"
on public.company_milestones for select to authenticated
using (public.is_company_member(company_id));

grant select, delete on public.companies to authenticated;
grant update (name, industry, business_model) on public.companies to authenticated;
grant select on public.company_members, public.resource_allocations,
  public.company_invitations, public.simulation_outcomes, public.company_metrics,
  public.market_events, public.funding_records, public.company_rankings,
  public.company_milestones to authenticated;
grant select, insert, update, delete on public.company_partners to authenticated;
grant select, insert on public.simulation_decisions, public.funding_applications to authenticated;
grant execute on function public.is_company_member(uuid) to authenticated;
grant execute on function public.is_company_admin(uuid) to authenticated;
grant execute on function public.create_company(text, text, text) to authenticated;
grant execute on function public.set_resource_allocation(uuid, text, numeric) to authenticated;

revoke update on public.companies from authenticated;
grant update (name, industry, business_model) on public.companies to authenticated;
revoke all on function public.create_company(text, text, text) from public, anon;
revoke all on function public.set_resource_allocation(uuid, text, numeric) from public, anon;
revoke all on function public.is_company_member(uuid) from public, anon;
revoke all on function public.is_company_admin(uuid) from public, anon;
