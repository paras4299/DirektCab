-- Calls inside the app. The voice goes from phone to phone; the server only helps the two phones find each other.
create table calls (id text primary key, caller text not null references users, callee text not null references users, driver_id text not null references drivers,
  status text not null default 'ringing' check (status in ('ringing','active','ended','missed','declined','cancelled','busy')), secret text not null,
  created_at timestamptz not null default now(), rang_at timestamptz, answered_at timestamptz, ended_at timestamptz, caller_at timestamptz not null default now(), callee_at timestamptz);
create index calls_caller on calls(caller, created_at desc);
create index calls_callee on calls(callee, created_at desc);
create table call_signals (id bigserial primary key, call_id text not null references calls on delete cascade, sender text not null, data jsonb not null);
create index call_signals_call on call_signals(call_id, id);
