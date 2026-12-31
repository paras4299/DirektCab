-- How often the paid map service was asked in each month, so that the free part is never passed.
create table map_use (month text not null, kind text not null, n int not null default 0, primary key (month, kind));
