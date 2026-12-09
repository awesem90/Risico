-- Risico online play. Paste this whole file into the Supabase SQL editor and
-- press Run. It is safe to run again.
--
-- The app only ever calls the functions below, with the publishable key. The
-- tables themselves have row level security on and no policies, so nobody can
-- read or write them directly: every change goes through a function that
-- checks the caller's secret player token.

create table if not exists public.rooms (
  code        text primary key,
  host_token  uuid not null,
  status      text not null default 'lobby',     -- lobby, playing
  version     int  not null default 0,           -- bumped on every state push
  state       jsonb,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);

create table if not exists public.room_players (
  room_code  text not null references public.rooms(code) on delete cascade,
  seat       int  not null,
  name       text not null,
  token      uuid not null,
  joined_at  timestamptz not null default now(),
  primary key (room_code, seat)
);

-- When the player on move got the turn, for the seven-day shot clock.
alter table public.rooms add column if not exists turn_started_at timestamptz not null default now();

alter table public.rooms enable row level security;
alter table public.room_players enable row level security;
revoke all on public.rooms from anon, authenticated;
revoke all on public.room_players from anon, authenticated;


-- Players in a room, as [{seat, name}], without their tokens.
create or replace function public.risico_players(p_code text)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('seat', seat, 'name', name) order by seat), '[]')
  from room_players where room_code = p_code;
$$;


-- Open a room and sit down in seat 0. Returns the room code.
create or replace function public.risico_create_room(p_name text, p_token uuid)
returns text language plpgsql security definer set search_path = public as $$
declare
  v_code text;
  v_alphabet text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
begin
  -- Games nobody has touched for a month are cleared out; lobbies after two days.
  delete from rooms where updated_at < now() - interval '30 days'
    or (status = 'lobby' and updated_at < now() - interval '2 days');
  loop
    v_code := '';
    for i in 1..5 loop
      v_code := v_code || substr(v_alphabet, 1 + floor(random() * length(v_alphabet))::int, 1);
    end loop;
    exit when not exists (select 1 from rooms where code = v_code);
  end loop;
  insert into rooms (code, host_token) values (v_code, p_token);
  insert into room_players (room_code, seat, name, token)
    values (v_code, 0, left(coalesce(nullif(trim(p_name), ''), 'Host'), 16), p_token);
  return v_code;
end $$;


-- Take the next free seat, or get your old seat back. Returns the seat, or
-- raises when the room is missing, full or already playing.
create or replace function public.risico_join_room(p_code text, p_name text, p_token uuid)
returns int language plpgsql security definer set search_path = public as $$
declare
  v_room rooms;
  v_seat int;
begin
  p_code := upper(trim(p_code));
  select * into v_room from rooms where code = p_code for update;
  if not found then
    raise exception 'No game with code %', p_code;
  end if;
  select seat into v_seat from room_players where room_code = p_code and token = p_token;
  if found then
    return v_seat;
  end if;
  if v_room.status <> 'lobby' then
    raise exception 'That game has already started';
  end if;
  select min(s) into v_seat from generate_series(0, 5) s
    where s not in (select seat from room_players where room_code = p_code);
  if v_seat is null then
    raise exception 'That game is full';
  end if;
  insert into room_players (room_code, seat, name, token)
    values (p_code, v_seat, left(coalesce(nullif(trim(p_name), ''), 'Player'), 16), p_token);
  update rooms set updated_at = now() where code = p_code;
  return v_seat;
end $$;


-- Leave a room that has not started yet. The host leaving closes it.
create or replace function public.risico_leave_room(p_code text, p_token uuid)
returns void language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from rooms where code = p_code and host_token = p_token and status = 'lobby') then
    delete from rooms where code = p_code;
  else
    delete from room_players r using rooms g
      where r.room_code = p_code and r.token = p_token and g.code = p_code and g.status = 'lobby';
  end if;
end $$;


-- The room as the app sees it. The state is only sent when it is newer than
-- the version the caller already has.
create or replace function public.risico_get_room(p_code text, p_since int)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'status', status,
    'version', version,
    'players', risico_players(code),
    'state', case when version > p_since then state else null end,
    'turn_age', extract(epoch from now() - turn_started_at)::int
  )
  from rooms where code = p_code;
$$;


-- Every game this phone sits in, newest first, so the app can list them.
create or replace function public.risico_my_games(p_token uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'code', r.code, 'seat', p.seat, 'name', p.name, 'status', r.status,
    'host', r.host_token = p_token,
    'players', risico_players(r.code),
    'current', (r.state ->> 'current')::int,
    'phase', r.state ->> 'phase',
    'winner', (r.state ->> 'winner_seat')::int,
    'setup_left', (r.state -> 'setup_left' ->> p.seat)::int,
    'turn_id', (r.state ->> 'turn_id')::int,
    'turn_age', extract(epoch from now() - r.turn_started_at)::int
  ) order by r.updated_at desc), '[]')
  from room_players p join rooms r on r.code = p.room_code
  where p.token = p_token;
$$;


-- Place all your opening armies at once, while everyone is placing. Checked
-- here: only your own territories, and exactly as many as you have left.
create or replace function public.risico_submit_setup(p_code text, p_token uuid, p_place jsonb)
returns int language plpgsql security definer set search_path = public as $$
declare
  v_room rooms;
  v_seat int;
  v_left int;
  v_total int := 0;
  v_key text;
  v_val text;
  v_n int;
  v_state jsonb;
begin
  select * into v_room from rooms where code = p_code for update;
  if not found or v_room.status <> 'playing' or v_room.state ->> 'phase' <> 'setup' then
    raise exception 'Not placing right now';
  end if;
  select seat into v_seat from room_players where room_code = p_code and token = p_token;
  if v_seat is null then
    raise exception 'You are not in this game';
  end if;
  v_left := (v_room.state -> 'setup_left' ->> v_seat)::numeric::int;
  if v_left <= 0 then
    raise exception 'You have already placed';
  end if;
  v_state := v_room.state;
  for v_key, v_val in select key, value from jsonb_each_text(p_place) loop
    v_n := v_val::numeric::int;
    if v_n < 0 or (v_state -> 'owner' ->> v_key)::numeric::int is distinct from v_seat then
      raise exception 'Not your territory: %', v_key;
    end if;
    v_total := v_total + v_n;
    v_state := jsonb_set(v_state, array['armies', v_key],
      to_jsonb((v_state -> 'armies' ->> v_key)::numeric::int + v_n));
  end loop;
  if v_total <> v_left then
    raise exception 'Place exactly % armies', v_left;
  end if;
  v_state := jsonb_set(v_state, array['setup_left', v_seat::text], '0'::jsonb);
  update rooms set state = v_state, version = version + 1, updated_at = now()
    where code = p_code;
  return v_room.version + 1;
end $$;


-- The host starts the game with the opening state.
create or replace function public.risico_start_room(p_code text, p_token uuid, p_state jsonb)
returns int language plpgsql security definer set search_path = public as $$
begin
  update rooms set status = 'playing', state = p_state, version = 1, updated_at = now(),
      turn_started_at = now()
    where code = p_code and host_token = p_token and status = 'lobby';
  if not found then
    raise exception 'Only the host can start, and only once';
  end if;
  return 1;
end $$;


-- Send the state after a move. Allowed for the player whose turn it is, for
-- the host while a bot is on move, and for anyone at the table once the player
-- on move has let seven days pass (their turn is then played for them).
-- p_version must be the version the sender last saw, so two pushes can never
-- overwrite each other.
create or replace function public.risico_push_state(
  p_code text, p_token uuid, p_version int, p_state jsonb
) returns int language plpgsql security definer set search_path = public as $$
declare
  v_room rooms;
  v_current int;
  v_seat int;
  v_is_bot boolean;
begin
  select * into v_room from rooms where code = p_code for update;
  if not found or v_room.status <> 'playing' then
    raise exception 'No game running with code %', p_code;
  end if;
  if v_room.version <> p_version then
    raise exception 'Out of date: at version %, you sent %', v_room.version, p_version;
  end if;
  v_current := (v_room.state ->> 'current')::int;
  v_is_bot := (v_room.state -> 'seats' -> v_current ->> 'is_bot')::boolean;
  select seat into v_seat from room_players where room_code = p_code and token = p_token;
  if not ((v_seat is not null and v_seat = v_current)
          or (v_is_bot and v_room.host_token = p_token)
          or (v_seat is not null and v_room.turn_started_at < now() - interval '7 days')) then
    raise exception 'Not your turn';
  end if;
  update rooms set state = p_state, version = version + 1, updated_at = now(),
      turn_started_at = case
        when (p_state ->> 'turn_id') is distinct from (v_room.state ->> 'turn_id')
          then now() else turn_started_at end
    where code = p_code;
  return v_room.version + 1;
end $$;


revoke all on function public.risico_players(text) from public;
grant execute on function public.risico_create_room(text, uuid) to anon, authenticated;
grant execute on function public.risico_join_room(text, text, uuid) to anon, authenticated;
grant execute on function public.risico_leave_room(text, uuid) to anon, authenticated;
grant execute on function public.risico_get_room(text, int) to anon, authenticated;
grant execute on function public.risico_start_room(text, uuid, jsonb) to anon, authenticated;
grant execute on function public.risico_push_state(text, uuid, int, jsonb) to anon, authenticated;
grant execute on function public.risico_my_games(uuid) to anon, authenticated;
grant execute on function public.risico_submit_setup(text, uuid, jsonb) to anon, authenticated;

notify pgrst, 'reload schema';
