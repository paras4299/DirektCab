-- Reviews of pumps, the word about a price alone, and pictures for the companies.
alter table cng_reports alter column gas drop not null;
create table cng_reviews (cng text not null references cng on delete cascade, driver_id text not null references users, stars int not null check (stars between 1 and 5), text text not null default '', at timestamptz not null default now(), primary key (cng, driver_id));
create table cng_logos (company text primary key, file text not null references files on delete cascade, at timestamptz not null default now());
