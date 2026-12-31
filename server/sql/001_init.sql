-- DirektCab database. PostgreSQL 14 or newer. Applied automatically at start.
create table users (
  id text primary key, phone text unique, name text not null default '',
  contact_name text, contact_phone text,
  admin boolean not null default false, blocked boolean not null default false, deleted boolean not null default false,
  created_at timestamptz not null default now());

create table otps (phone text primary key, hash text not null, until timestamptz not null, tries int not null default 0);
create table sessions (id text primary key, user_id text not null references users on delete cascade, until timestamptz not null, created_at timestamptz not null default now());
create index on sessions (user_id);
create table push_tokens (token text primary key, user_id text not null references users on delete cascade, platform text, at timestamptz not null default now());
create index on push_tokens (user_id);
create table rate_limits (key text primary key, start timestamptz not null, n int not null);

create table files (id text primary key, owner text not null references users on delete cascade, type text not null, bytes bytea not null, at timestamptz not null default now());
create index on files (owner);

create table drivers (
  id text primary key references users, name text not null, car text not null, color text not null, plate text not null,
  seats int not null check (seats between 0 and 12), ac boolean not null default true, upi text not null default '', show_phone boolean not null default false,
  photo text references files on delete set null,
  status text not null default 'draft' check (status in ('draft','pending','approved','rejected','deleted')),
  reason text, plan_until timestamptz, trial_used boolean not null default false, warned_for timestamptz,
  created_at timestamptz not null default now());
create unique index drivers_plate on drivers (plate) where status <> 'deleted';
create table driver_docs (driver_id text not null references drivers on delete cascade, kind text not null, file text not null references files on delete cascade, at timestamptz not null default now(), primary key (driver_id, kind));

create table payments (
  id text primary key, driver_id text not null references drivers, amount int not null, days int not null,
  method text not null default 'upi' check (method in ('upi','online')), ref text, link_id text unique, link_url text,
  status text not null default 'pending' check (status in ('created','pending','paid','rejected')),
  at timestamptz not null default now(), checked_at timestamptz);
create unique index payments_ref on payments (ref) where status <> 'rejected' and ref is not null;
create unique index payments_one_pending on payments (driver_id) where status = 'pending';
create index on payments (at desc);

create table trips (
  id text primary key, driver_id text not null references drivers,
  from_name text not null, from_lat float8 not null, from_lng float8 not null,
  to_name text not null, to_lat float8 not null, to_lng float8 not null,
  leave timestamptz not null, seats int not null, price int not null,
  route jsonb not null, min_lat float8 not null, max_lat float8 not null, min_lng float8 not null, max_lng float8 not null,
  status text not null default 'open' check (status in ('open','booked','live','done','cancelled','expired')),
  created_at timestamptz not null default now());
create index trips_open on trips (leave) where status = 'open';
create index on trips (driver_id, leave desc);

create table bookings (
  id text primary key, trip_id text not null references trips, driver_id text not null references drivers, customer_id text not null references users,
  pickup_name text not null, pickup_lat float8 not null, pickup_lng float8 not null,
  drop_name text not null, drop_lat float8 not null, drop_lng float8 not null,
  people int not null, note text not null default '', listed int not null, offer int not null, offer_by text not null, fare int, km int not null,
  leave timestamptz not null, status text not null default 'requested' check (status in ('requested','countered','confirmed','arrived','live','done','cancelled','declined')),
  code text, code_tries int not null default 0, share text unique,
  created_at timestamptz not null default now(), confirmed_at timestamptz, arrived_at timestamptz, started_at timestamptz, done_at timestamptz,
  cancelled_at timestamptz, cancelled_by text, reason text, fee int not null default 0,
  pos_lat float8, pos_lng float8, pos_at timestamptz, left_km int, eta timestamptz, off_route timestamptz,
  paid text, rating int check (rating between 1 and 5), overcharge boolean not null default false, review text not null default '');
-- The database itself refuses to sell one trip twice.
create unique index bookings_one_per_trip on bookings (trip_id) where status in ('confirmed','arrived','live','done');
create unique index bookings_one_request on bookings (trip_id, customer_id) where status in ('requested','countered');
create index on bookings (driver_id, status);
create index on bookings (customer_id, created_at desc);
create index on bookings (created_at desc);

create table saved_drivers (user_id text references users on delete cascade, driver_id text references drivers on delete cascade, at timestamptz not null default now(), primary key (user_id, driver_id));
create table alerts (
  id text primary key, user_id text not null references users on delete cascade, date date not null, people int not null,
  pickup_name text not null, pickup_lat float8 not null, pickup_lng float8 not null, drop_name text not null, drop_lat float8 not null, drop_lng float8 not null,
  at timestamptz not null default now(), unique (user_id, date, pickup_name, drop_name));
create index on alerts (date);
create table messages (id text primary key, trip_id text not null references trips, customer_id text not null references users, sender text not null references users, text text not null, at timestamptz not null default now());
create index on messages (trip_id, customer_id, at);
create table notifs (id text primary key, user_id text not null references users on delete cascade, text text not null, link jsonb, read boolean not null default false, at timestamptz not null default now());
create index on notifs (user_id, at desc);
create table sos (id text primary key, booking_id text not null references bookings, by_user text not null references users, role text not null, lat float8, lng float8, status text not null default 'open', at timestamptz not null default now());

create table settings (
  id int primary key default 1 check (id = 1), plan_price int not null default 299, plan_days int not null default 30, trial_days int not null default 0,
  business_upi text not null default '', free_cancel_hours int not null default 2, cancel_fee int not null default 100, detour_km int not null default 15, support_phone text not null default '');
insert into settings default values;
create table geo_cache (key text primary key, value jsonb not null, at timestamptz not null default now());
