-- Drivers see only pumps that surely have CNG, until the admin wants all. What the admin knows about a pump of Google stays with its id.
alter table settings add column cng_all boolean not null default false;
create table cng_marks (id text primary key, has boolean not null, by text references users on delete set null, at timestamptz not null default now());
-- Google calls this one only "IndianOil". Name and place are from IndianOil's own page of the pump.
insert into cng(id,name,brand,address,lat,lng,source,edited) select 'aum-petroleum-ganod','Aum Petroleum','IndianOil','NH 27, Ganod, Upleta',21.697101,70.165601,'admin',true
  where not exists (select 1 from cng where status='live' and abs(lat-21.697101)<.003 and abs(lng-70.165601)<.003);
