-- Pumps that came from the search of Ola Maps are kept once a driver or the admin says something about them.
alter table cng drop constraint cng_source_check;
alter table cng add constraint cng_source_check check (source in ('osm','driver','admin','ola'));
