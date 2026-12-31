-- Email and password login, driver pages, requests with offers, calendar, fare terms and driver business tools.
drop table otps;
alter table users add email text, add pass text;
create unique index users_email on users (lower(email)) where email is not null;
create table password_resets (user_id text primary key references users on delete cascade, hash text not null, until timestamptz not null, tries int not null default 0);

alter table drivers add slug text unique, add about text not null default '', add per_km int, add car_year int, add luggage int not null default 2,
  add car_type text not null default 'sedan' check (car_type in ('hatchback','sedan','suv','tempo')),
  add home_name text, add home_lat float8, add home_lng float8, add verified_at timestamptz, add insurance_until date, add permit_until date;
create index on drivers (home_lat, home_lng) where status = 'approved';
create table car_photos (driver_id text not null references drivers on delete cascade, kind text not null, file text not null references files on delete cascade, at timestamptz not null default now(), primary key (driver_id, kind));
create table driver_days (driver_id text not null references drivers on delete cascade, date date not null, status text not null check (status in ('available','busy','returning','after')), after_hour int, primary key (driver_id, date));

alter table trips add regular int, add terms jsonb not null default '{}', add detour int, add request_id text;
alter table bookings add terms jsonb not null default '{}', add passenger_name text, add passenger_phone text;
alter table alerts alter column date drop not null, add max_price int;

create table requests (
  id text primary key, customer_id text not null references users,
  from_name text not null, from_lat float8 not null, from_lng float8 not null, to_name text not null, to_lat float8 not null, to_lng float8 not null,
  leave timestamptz not null, flexible boolean not null default false, people int not null, car_type text, cars int not null default 1, days int not null default 1, budget int, note text not null default '',
  route jsonb not null, status text not null default 'open' check (status in ('open','done','cancelled','expired')), created_at timestamptz not null default now());
create index on requests (leave) where status = 'open';
create index on requests (customer_id, created_at desc);
create table offers (
  id text primary key, request_id text not null references requests on delete cascade, driver_id text not null references drivers, price int not null, terms jsonb not null default '{}', note text not null default '',
  status text not null default 'open' check (status in ('open','accepted','declined','withdrawn')), booking_id text references bookings, at timestamptz not null default now(), unique (request_id, driver_id));
create index on offers (driver_id, at desc);
create table expenses (id text primary key, driver_id text not null references drivers on delete cascade, date date not null, kind text not null, amount int not null check (amount > 0), note text not null default '', at timestamptz not null default now());
create index on expenses (driver_id, date);
create table searches (id bigint generated always as identity primary key, user_id text references users on delete cascade, from_town text not null, to_town text not null, date date not null, at timestamptz not null default now());
create index on searches (at);
