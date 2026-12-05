-- NEON RUSH PRO - Supabase schema (Phase 4 backend, ready now)
-- Run in the Supabase SQL editor. The app only ever uses the anon key;
-- NEVER put the service_role key in the app.

create extension if not exists "pgcrypto";

-- ---------------------------------------------------------------- profiles
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  username    text unique not null check (char_length(username) between 3 and 20),
  avatar      text not null default 'default',
  coins       integer not null default 0 check (coins >= 0),
  created_at  timestamptz not null default now()
);

-- Auto-create a profile on signup.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, username)
  values (new.id, 'runner_' || substr(replace(new.id::text, '-', ''), 1, 8))
  on conflict do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ------------------------------------------------------------------ scores
-- Rows are inserted ONLY through submit_score(); clients have no direct insert.
create table if not exists public.scores (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null references public.profiles(id) on delete cascade,
  run_id       text not null,
  score        integer not null check (score >= 0),
  duration_ms  integer not null check (duration_ms > 0),
  coins        integer not null default 0 check (coins >= 0),
  created_at   timestamptz not null default now(),
  unique (user_id, run_id)               -- same run can never be counted twice
);
create index if not exists scores_user_idx    on public.scores (user_id, score desc);
create index if not exists scores_created_idx on public.scores (created_at desc);

-- ------------------------------------------------------------ coin ledger
create table if not exists public.transactions (
  id          text primary key,           -- same id the app uses locally -> idempotent sync
  user_id     uuid not null references public.profiles(id) on delete cascade,
  delta       integer not null,
  reason      text not null,
  created_at  timestamptz not null default now()
);

-- ------------------------------------------------------------ daily reward
create table if not exists public.daily_claims (
  user_id     uuid primary key references public.profiles(id) on delete cascade,
  last_claim  date not null,
  streak      integer not null default 1
);

-- --------------------------------------------------------------------- RLS
alter table public.profiles     enable row level security;
alter table public.scores       enable row level security;
alter table public.transactions enable row level security;
alter table public.daily_claims enable row level security;

-- Leaderboards need to read usernames/avatars of everyone.
create policy "profiles readable by all" on public.profiles for select using (true);
-- Users may edit only username/avatar of their own row; coins are server-controlled.
create policy "update own profile" on public.profiles for update
  using (auth.uid() = id) with check (auth.uid() = id);
revoke update on public.profiles from anon, authenticated;
grant  update (username, avatar) on public.profiles to authenticated;

create policy "scores readable by all" on public.scores for select using (true);
-- (no insert/update/delete policies on scores => clients cannot write directly)

create policy "read own transactions" on public.transactions for select using (auth.uid() = user_id);
create policy "read own claims"       on public.daily_claims for select using (auth.uid() = user_id);

-- ------------------------------------------------------------- submit_score
-- Heuristic anti-cheat (the real defence is that scores can only arrive here):
--  * authenticated user, run_id unique per user
--  * minimum run length, max plausible points/second
--  * at most one submission every 10 seconds
-- Max rate in the game: 10 pts/s x multiplier(<=5) x overdrive(2) = 100/s of
-- survival points, plus pickups. 400/s leaves generous headroom.
create or replace function public.submit_score(p_run_id text, p_score int, p_duration_ms int, p_coins int)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  best int;
begin
  if uid is null then raise exception 'not authenticated'; end if;
  if p_score < 0 or p_coins < 0 or p_duration_ms < 3000 then raise exception 'invalid run'; end if;
  if p_score > (p_duration_ms / 1000.0) * 400 + p_coins * 300 then raise exception 'implausible score'; end if;
  if exists (select 1 from scores where user_id = uid and created_at > now() - interval '10 seconds') then
    raise exception 'rate limited';
  end if;

  insert into scores (user_id, run_id, score, duration_ms, coins)
  values (uid, p_run_id, p_score, p_duration_ms, p_coins)
  on conflict (user_id, run_id) do nothing;   -- duplicate submission is a no-op

  select max(score) into best from scores where user_id = uid;
  return jsonb_build_object('personal_best', best);
end $$;

-- ------------------------------------------------------------- leaderboard
-- period: 'all' | 'week' | 'month'. One row per user (their best score in the
-- period); a personal best is never lowered because we take max(). Rank only
-- changes when someone else genuinely scores higher.
create or replace function public.leaderboard(p_period text default 'all', p_limit int default 100)
returns table (rank bigint, user_id uuid, username text, avatar text, score int)
language sql stable security definer set search_path = public as $$
  with best as (
    select s.user_id, max(s.score) as score
    from scores s
    where case p_period
            when 'week'  then s.created_at >= date_trunc('week',  now())
            when 'month' then s.created_at >= date_trunc('month', now())
            else true end
    group by s.user_id
  )
  select dense_rank() over (order by b.score desc) as rank,
         b.user_id, p.username, p.avatar, b.score
  from best b join profiles p on p.id = b.user_id
  order by b.score desc, p.username
  limit least(p_limit, 200);
$$;

-- ------------------------------------------------------------ daily reward
-- Uses SERVER time (UTC date). Streak continues only if last claim was yesterday.
create or replace function public.claim_daily_reward()
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  today date := (now() at time zone 'utc')::date;
  rec daily_claims%rowtype;
  new_streak int;
  reward int;
begin
  if uid is null then raise exception 'not authenticated'; end if;
  select * into rec from daily_claims where user_id = uid for update;

  if found and rec.last_claim = today then
    return jsonb_build_object('claimed', false, 'streak', rec.streak);
  end if;

  new_streak := case when found and rec.last_claim = today - 1 then rec.streak + 1 else 1 end;
  reward := least(50 + (new_streak - 1) * 25, 300) + case when new_streak % 7 = 0 then 500 else 0 end;

  insert into daily_claims (user_id, last_claim, streak) values (uid, today, new_streak)
  on conflict (user_id) do update set last_claim = excluded.last_claim, streak = excluded.streak;

  insert into transactions (id, user_id, delta, reason)
  values ('daily:' || uid || ':' || today, uid, reward, 'daily_reward')
  on conflict do nothing;
  update profiles set coins = coins + reward where id = uid;

  return jsonb_build_object('claimed', true, 'streak', new_streak, 'reward', reward);
end $$;

grant execute on function public.submit_score(text,int,int,int) to authenticated;
grant execute on function public.leaderboard(text,int)          to anon, authenticated;
grant execute on function public.claim_daily_reward()           to authenticated;
