create table if not exists public.votes (
  voter_id text primary key,
  voter_name text not null,
  ratings jsonb not null,
  ts bigint not null
);

create or replace function public.is_valid_skumtomte_ratings(p_ratings jsonb)
returns boolean
language plpgsql
immutable
strict
set search_path = ''
as $$
begin
  if jsonb_typeof(p_ratings) <> 'object' then
    return false;
  end if;

  if (select count(*) from jsonb_object_keys(p_ratings)) not between 1 and 6 then
    return false;
  end if;

  return not exists (
    select 1
    from jsonb_each(p_ratings) as rating(key, value)
    where rating.key not in (
      'skum-1', 'skum-2', 'skum-3', 'skum-4', 'skum-5', 'skum-6'
    )
    or jsonb_typeof(rating.value) <> 'number'
    or rating.value::text !~ '^[1-5]$'
  );
end;
$$;

revoke all on function public.is_valid_skumtomte_ratings(jsonb) from public;
grant execute on function public.is_valid_skumtomte_ratings(jsonb) to anon, authenticated;

alter table public.votes
  drop constraint if exists votes_voter_id_length,
  add constraint votes_voter_id_length
    check (length(btrim(voter_id)) between 1 and 100),
  drop constraint if exists votes_voter_name_length,
  add constraint votes_voter_name_length
    check (length(btrim(voter_name)) between 1 and 100),
  drop constraint if exists votes_ratings_valid,
  add constraint votes_ratings_valid
    check (public.is_valid_skumtomte_ratings(ratings));

create table if not exists public.settings (
  id integer primary key check (id = 1),
  title text not null,
  subtitle text not null,
  updated_at timestamp with time zone not null
);

create table if not exists public.spvsab25_weeks (
  week_number integer primary key check (week_number between 1 and 53),
  created_at timestamp with time zone not null default now()
);

insert into public.spvsab25_weeks (week_number)
values (51)
on conflict (week_number) do nothing;

insert into public.spvsab25_weeks (week_number)
values (52), (1)
on conflict (week_number) do nothing;

create table if not exists public.spvsab25_events (
  id text primary key,
  week_number integer not null references public.spvsab25_weeks (week_number) on delete cascade,
  week_end_number integer references public.spvsab25_weeks (week_number) on delete cascade,
  subject text not null check (length(btrim(subject)) between 1 and 80),
  event_type text not null check (event_type in ('lesson', 'homework', 'holiday', 'assignment', 'exam')),
  is_active boolean not null default true,
  event_date text not null default '' check (length(event_date) <= 60),
  title text not null check (length(btrim(title)) between 1 and 160),
  description text not null default '' check (length(description) <= 300),
  created_at timestamp with time zone not null default now()
);

alter table public.spvsab25_events
  drop constraint if exists spvsab25_events_event_type_check;

alter table public.spvsab25_events
  add constraint spvsab25_events_event_type_check
  check (event_type in ('lesson', 'homework', 'holiday', 'assignment', 'exam'));

alter table public.spvsab25_events
  add column if not exists week_end_number integer;

alter table public.spvsab25_events
  add column if not exists is_active boolean not null default true;

alter table public.spvsab25_events
  drop constraint if exists spvsab25_events_week_end_number_check;

alter table public.spvsab25_events
  add constraint spvsab25_events_week_end_number_check
  check (week_end_number is null or week_end_number between 1 and 53);

alter table public.spvsab25_events
  drop constraint if exists spvsab25_events_week_end_number_fkey;

alter table public.spvsab25_events
  add constraint spvsab25_events_week_end_number_fkey
  foreign key (week_end_number)
  references public.spvsab25_weeks (week_number)
  on delete cascade;

create table if not exists public.spvsab25_subjects (
  subject text primary key check (length(btrim(subject)) between 1 and 80),
  enabled boolean not null default true,
  created_at timestamp with time zone not null default now()
);

alter table public.spvsab25_events
  add column if not exists week_number integer;

update public.spvsab25_events
  set week_number = 51
  where week_number is null;

alter table public.spvsab25_events
  alter column week_number set not null;

do $$
begin
  if not exists (
    select 1
    from pg_constraint
    where conrelid = 'public.spvsab25_events'::regclass
      and conname = 'spvsab25_events_week_number_fkey'
  ) then
    alter table public.spvsab25_events
      add constraint spvsab25_events_week_number_fkey
      foreign key (week_number)
      references public.spvsab25_weeks (week_number)
      on delete cascade;
  end if;
end;
$$;

insert into public.spvsab25_events (
  id, week_number, week_end_number, subject, event_type, title
)
values (
  'spvsab25-christmas-holiday', 52, 1, 'Lov', 'holiday', 'Jullov'
)
on conflict (id) do nothing;

do $$
declare
  updated_at_type text;
begin
  select data_type
    into updated_at_type
    from information_schema.columns
    where table_schema = 'public'
      and table_name = 'settings'
      and column_name = 'updated_at';

  if updated_at_type = 'bigint' then
    alter table public.settings
      alter column updated_at type timestamp with time zone
      using to_timestamp(updated_at / 1000.0);
  elsif updated_at_type is distinct from 'timestamp with time zone' then
    raise exception 'Unsupported public.settings.updated_at type: %', updated_at_type;
  end if;
end;
$$;

create table if not exists public.skumtomte_admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);

alter table public.votes enable row level security;
alter table public.settings enable row level security;
alter table public.skumtomte_admins enable row level security;
alter table public.spvsab25_events enable row level security;
alter table public.spvsab25_weeks enable row level security;
alter table public.spvsab25_subjects enable row level security;

create or replace function public.is_skumtomte_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.skumtomte_admins
    where user_id = auth.uid()
  );
$$;

revoke all on function public.is_skumtomte_admin() from public;
grant execute on function public.is_skumtomte_admin() to authenticated;

do $$
declare
  class_prefix text;
begin
  foreach class_prefix in array array['spvsab26', 'spvsab24', 'spvte26', 'spvte25', 'spvte24']
  loop
    execute format(
      'create table if not exists public.%I (
        week_number integer primary key check (week_number between 1 and 53),
        created_at timestamp with time zone not null default now()
      )',
      class_prefix || '_weeks'
    );
    execute format(
      'create table if not exists public.%I (
        id text primary key,
        week_number integer not null references public.%I (week_number) on delete cascade,
        week_end_number integer references public.%I (week_number) on delete cascade,
        subject text not null check (length(btrim(subject)) between 1 and 80),
        event_type text not null check (event_type in (''lesson'', ''homework'', ''holiday'', ''assignment'', ''exam'')),
        is_active boolean not null default true,
        event_date text not null default '''' check (length(event_date) <= 60),
        title text not null check (length(btrim(title)) between 1 and 160),
        description text not null default '''' check (length(description) <= 300),
        created_at timestamp with time zone not null default now()
      )',
      class_prefix || '_events',
      class_prefix || '_weeks',
      class_prefix || '_weeks'
    );
    execute format(
      'create table if not exists public.%I (
        subject text primary key check (length(btrim(subject)) between 1 and 80),
        enabled boolean not null default true,
        created_at timestamp with time zone not null default now()
      )',
      class_prefix || '_subjects'
    );

    execute format('alter table public.%I enable row level security', class_prefix || '_weeks');
    execute format('alter table public.%I enable row level security', class_prefix || '_events');
    execute format('alter table public.%I enable row level security', class_prefix || '_subjects');

    execute format('grant select on table public.%I to anon, authenticated', class_prefix || '_weeks');
    execute format('grant insert, delete on table public.%I to authenticated', class_prefix || '_weeks');
    execute format('grant select on table public.%I to anon, authenticated', class_prefix || '_events');
    execute format('grant insert, update, delete on table public.%I to authenticated', class_prefix || '_events');
    execute format('grant select on table public.%I to anon, authenticated', class_prefix || '_subjects');
    execute format('grant insert, update, delete on table public.%I to authenticated', class_prefix || '_subjects');

    execute format('drop policy if exists %I on public.%I', class_prefix || '_weeks_read', class_prefix || '_weeks');
    execute format(
      'create policy %I on public.%I for select to anon, authenticated using (true)',
      class_prefix || '_weeks_read',
      class_prefix || '_weeks'
    );
    execute format('drop policy if exists %I on public.%I', class_prefix || '_weeks_insert', class_prefix || '_weeks');
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (public.is_skumtomte_admin())',
      class_prefix || '_weeks_insert',
      class_prefix || '_weeks'
    );
    execute format('drop policy if exists %I on public.%I', class_prefix || '_weeks_delete', class_prefix || '_weeks');
    execute format(
      'create policy %I on public.%I for delete to authenticated using (public.is_skumtomte_admin())',
      class_prefix || '_weeks_delete',
      class_prefix || '_weeks'
    );

    execute format('drop policy if exists %I on public.%I', class_prefix || '_events_read', class_prefix || '_events');
    execute format(
      'create policy %I on public.%I for select to anon, authenticated using (true)',
      class_prefix || '_events_read',
      class_prefix || '_events'
    );
    execute format('drop policy if exists %I on public.%I', class_prefix || '_events_insert', class_prefix || '_events');
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (public.is_skumtomte_admin())',
      class_prefix || '_events_insert',
      class_prefix || '_events'
    );
    execute format('drop policy if exists %I on public.%I', class_prefix || '_events_update', class_prefix || '_events');
    execute format(
      'create policy %I on public.%I for update to authenticated using (public.is_skumtomte_admin()) with check (public.is_skumtomte_admin())',
      class_prefix || '_events_update',
      class_prefix || '_events'
    );
    execute format('drop policy if exists %I on public.%I', class_prefix || '_events_delete', class_prefix || '_events');
    execute format(
      'create policy %I on public.%I for delete to authenticated using (public.is_skumtomte_admin())',
      class_prefix || '_events_delete',
      class_prefix || '_events'
    );

    execute format('drop policy if exists %I on public.%I', class_prefix || '_subjects_read', class_prefix || '_subjects');
    execute format(
      'create policy %I on public.%I for select to anon, authenticated using (true)',
      class_prefix || '_subjects_read',
      class_prefix || '_subjects'
    );
    execute format('drop policy if exists %I on public.%I', class_prefix || '_subjects_insert', class_prefix || '_subjects');
    execute format(
      'create policy %I on public.%I for insert to authenticated with check (public.is_skumtomte_admin())',
      class_prefix || '_subjects_insert',
      class_prefix || '_subjects'
    );
    execute format('drop policy if exists %I on public.%I', class_prefix || '_subjects_update', class_prefix || '_subjects');
    execute format(
      'create policy %I on public.%I for update to authenticated using (public.is_skumtomte_admin()) with check (public.is_skumtomte_admin())',
      class_prefix || '_subjects_update',
      class_prefix || '_subjects'
    );
    execute format('drop policy if exists %I on public.%I', class_prefix || '_subjects_delete', class_prefix || '_subjects');
    execute format(
      'create policy %I on public.%I for delete to authenticated using (public.is_skumtomte_admin())',
      class_prefix || '_subjects_delete',
      class_prefix || '_subjects'
    );
  end loop;
end;
$$;

drop policy if exists "Public can read votes" on public.votes;
create policy "Public can read votes"
  on public.votes for select to anon, authenticated
  using (true);

drop policy if exists "Public can submit votes" on public.votes;
create policy "Public can submit votes"
  on public.votes for insert to anon, authenticated
  with check (true);

-- Open UPDATE is a deliberate low-friction choice for this anonymous school poll;
-- it allows anyone to revise a voter_id, so use authenticated voter identities for stronger abuse prevention.
drop policy if exists "Public can update votes" on public.votes;
create policy "Public can update votes"
  on public.votes for update to anon, authenticated
  using (true)
  with check (true);

drop policy if exists "Admins can delete votes" on public.votes;
create policy "Admins can delete votes"
  on public.votes for delete to authenticated
  using (public.is_skumtomte_admin());

drop policy if exists "Public can read settings" on public.settings;
create policy "Public can read settings"
  on public.settings for select to anon, authenticated
  using (true);

drop policy if exists "Admins can create settings" on public.settings;
create policy "Admins can create settings"
  on public.settings for insert to authenticated
  with check (public.is_skumtomte_admin());

drop policy if exists "Admins can update settings" on public.settings;
create policy "Admins can update settings"
  on public.settings for update to authenticated
  using (public.is_skumtomte_admin())
  with check (public.is_skumtomte_admin());

grant select, insert, update on public.votes to anon, authenticated;
grant delete on public.votes to authenticated;
grant select on public.settings to anon, authenticated;
grant insert, update on public.settings to authenticated;
grant select on public.spvsab25_events to anon, authenticated;
grant insert, update, delete on public.spvsab25_events to authenticated;
grant select on public.spvsab25_weeks to anon, authenticated;
grant insert, delete on public.spvsab25_weeks to authenticated;
grant select on public.spvsab25_subjects to anon, authenticated;
grant insert, update, delete on public.spvsab25_subjects to authenticated;
grant usage on schema public to anon, authenticated;
revoke all on public.skumtomte_admins from anon, authenticated;

drop policy if exists "Public can read SPVSAB25 events" on public.spvsab25_events;
create policy "Public can read SPVSAB25 events"
  on public.spvsab25_events for select to anon, authenticated
  using (true);

drop policy if exists "Admins can create SPVSAB25 events" on public.spvsab25_events;
create policy "Admins can create SPVSAB25 events"
  on public.spvsab25_events for insert to authenticated
  with check (public.is_skumtomte_admin());

drop policy if exists "Admins can delete SPVSAB25 events" on public.spvsab25_events;
create policy "Admins can delete SPVSAB25 events"
  on public.spvsab25_events for delete to authenticated
  using (public.is_skumtomte_admin());

drop policy if exists "Admins can update SPVSAB25 events" on public.spvsab25_events;
create policy "Admins can update SPVSAB25 events"
  on public.spvsab25_events for update to authenticated
  using (public.is_skumtomte_admin())
  with check (public.is_skumtomte_admin());

drop policy if exists "Public can read SPVSAB25 subjects" on public.spvsab25_subjects;
create policy "Public can read SPVSAB25 subjects"
  on public.spvsab25_subjects for select to anon, authenticated
  using (true);

drop policy if exists "Admins can create SPVSAB25 subjects" on public.spvsab25_subjects;
create policy "Admins can create SPVSAB25 subjects"
  on public.spvsab25_subjects for insert to authenticated
  with check (public.is_skumtomte_admin());

drop policy if exists "Admins can update SPVSAB25 subjects" on public.spvsab25_subjects;
create policy "Admins can update SPVSAB25 subjects"
  on public.spvsab25_subjects for update to authenticated
  using (public.is_skumtomte_admin())
  with check (public.is_skumtomte_admin());

drop policy if exists "Admins can delete SPVSAB25 subjects" on public.spvsab25_subjects;
create policy "Admins can delete SPVSAB25 subjects"
  on public.spvsab25_subjects for delete to authenticated
  using (public.is_skumtomte_admin());

drop policy if exists "Public can read SPVSAB25 weeks" on public.spvsab25_weeks;
create policy "Public can read SPVSAB25 weeks"
  on public.spvsab25_weeks for select to anon, authenticated
  using (true);

drop policy if exists "Admins can create SPVSAB25 weeks" on public.spvsab25_weeks;
create policy "Admins can create SPVSAB25 weeks"
  on public.spvsab25_weeks for insert to authenticated
  with check (public.is_skumtomte_admin());

drop policy if exists "Admins can delete SPVSAB25 weeks" on public.spvsab25_weeks;
create policy "Admins can delete SPVSAB25 weeks"
  on public.spvsab25_weeks for delete to authenticated
  using (public.is_skumtomte_admin());

insert into public.settings (id, title, subtitle, updated_at)
values (
  1,
  'Skumtomtetestet 2026',
  'Det stora skumtomtetestet! Ge 1–5 skumtomtar till varje smak.',
  to_timestamp(0)
)
on conflict (id) do nothing;

insert into public.skumtomte_admins (user_id)
values ('3d9a5566-fe64-4c4d-b091-4ffb3e92ef82')
on conflict do nothing;
