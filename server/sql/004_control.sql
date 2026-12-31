-- The admin controls every driver and the whole app from one place.
alter table settings add column phone_mode text not null default 'booked' check (phone_mode in ('booked','always','team')), add column calendar boolean not null default true,
  add column calls boolean not null default true, add column requests boolean not null default true, add column signup boolean not null default true, add column announcement text not null default '';
alter table drivers add column plan_price int check (plan_price between 0 and 100000), add column phone_mode text check (phone_mode in ('booked','always','team')), add column calendar boolean,
  add column admin_note text not null default '', add column aadhaar_checked timestamptz;
alter table payments drop constraint payments_method_check, add constraint payments_method_check check (method in ('upi','online','cash','free')), add column note text not null default '';
-- The driver says again that he is coming, some hours before pickup. The customer can show where he is standing.
alter table bookings add column ready_at timestamptz, add column ready_asked timestamptz, add column ready_late timestamptz, add column spot_lat float8, add column spot_lng float8, add column spot_at timestamptz;
create table admin_log (id bigserial primary key, admin text not null references users, action text not null, target text, detail text not null default '', at timestamptz not null default now());
create index admin_log_at on admin_log (at desc);
create index drivers_home on drivers (home_lat, home_lng) where status = 'approved';
