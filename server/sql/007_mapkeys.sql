-- Map services that the admin manages: the key (encrypted), its limit, and which service is used for what.
create table map_keys (service text primary key check (service in ('ola','google','other')), secret text not null, hint text not null default '', credit text not null default '', monthly int not null, by text references users, at timestamptz not null default now());
alter table settings add column map_pick text not null default '' check (map_pick in ('','free','ola','google','other')), add column search_pick text not null default '' check (search_pick in ('','free','ola'));
update map_use set kind = 'ola:' || kind where position(':' in kind) = 0;
