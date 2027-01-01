-- Google may also be chosen for the address search, as long as Google is the map.
alter table settings drop constraint settings_search_pick_check;
alter table settings add constraint settings_search_pick_check check (search_pick in ('','free','ola','google'));
