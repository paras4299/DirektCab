-- CNG pumps, and what drivers say about them.
alter table settings add column cng boolean not null default true, add column cng_at timestamptz, add column cng_try timestamptz, add column cng_error text;
create table cng (id text primary key, name text not null, brand text not null default '', address text not null default '', hours text not null default '', lat float8 not null, lng float8 not null, source text not null check (source in ('osm','driver','admin')), osm text unique,
  status text not null default 'live' check (status in ('live','pending','closed')), edited boolean not null default false, flag text, added_by text references users, at timestamptz not null default now());
create index cng_at on cng (lat, lng) where status = 'live';
create table cng_reports (id bigserial primary key, cng text not null references cng on delete cascade, driver_id text not null references users, gas boolean not null, wait int check (wait in (0,10,30,60)), price numeric(6,2) check (price between 20 and 300), at timestamptz not null default now());
create index cng_reports_at on cng_reports (cng, at desc);
