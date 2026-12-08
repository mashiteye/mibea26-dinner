-- The tables are numbered from the front: 1 to 4 beside the high table, left to right, and 17 to 20 by the entrance
-- (until now 1 to 4 were by the entrance), to Michael's plan of 8 December 2026: table 1 for Samuel's guests, 2 for
-- Juliana's, 3 for the guests booked at table 7, 4 for the Bridesmaid & Groomsmen, 5 the family table and 6 for the
-- guests booked at table 10. To make room, three tables move back: the one Michael shares with Juliana (to 7), one of
-- Beatrice's (to 10) and one of Michael's (to 15). Every other table keeps its place in the room under its new number.
-- A table keeps its name, chairs, hosts and guests: only its number changes, and with it the codes of its seats
-- (G1-T7 becomes G1-T3). Every link stays the same and shows the new code.
--   old  1  2  3  4  5  6  7  8  9 10 11 12 13 14 15 16 17 18 19 20
--   new 17 18 19 20 13 14  3 16  9  6 11 12 10 15  4  8  7  5  1  2
-- It changes the numbers once: it finds the family table at 18 first, and does nothing if it is already at 5.

do $$
declare fam int; m int[] := array[17,18,19,20,13,14,3,16,9,6,11,12,10,15,4,8,7,5,1,2];   -- m[old] is the new number
begin
  select table_num into fam from invitations where family and status<>'cancelled' order by created_at limit 1;
  if fam=5 then raise notice 'The tables are already numbered from the front: nothing changed'; return; end if;
  if fam is distinct from 18 then raise exception 'The family table should be 18 before this change, not %', fam; end if;
  alter table plan drop constraint plan_table_num_fkey;
  alter table invitations drop constraint invitations_table_num_fkey;
  alter table dinner_tables drop constraint dinner_tables_num_check;
  -- each number moves out of the way first (101 to 120), so no number is ever held twice, then to its new number
  update dinner_tables set num=num+100;
  update dinner_tables set num=m[num-100];
  update plan set table_num=table_num+100;
  update plan set table_num=m[table_num-100];
  update invitations set table_num=table_num+100 where table_num is not null;
  update invitations set table_num=m[table_num-100] where table_num is not null;
  alter table dinner_tables add constraint dinner_tables_num_check check (num between 1 and 20);
  alter table plan add constraint plan_table_num_fkey foreign key (table_num) references dinner_tables(num);
  alter table invitations add constraint invitations_table_num_fkey foreign key (table_num) references dinner_tables(num);
end $$;

-- the family table is 5 now: a booking made without a table (an older page) still goes there last
create or replace function _seat(p_host text, p_n int, p_skip uuid default null) returns int language sql stable set search_path=public as $$
  with held as (
    select table_num, host, sum(_held(i)) c from invitations i
    where table_num is not null and _holds(i) and grp is distinct from p_skip
    group by table_num, host
  ), tot as (select table_num, sum(c) c from held group by table_num)
  select coalesce(
    (select p.table_num from plan p
       join dinner_tables d on d.num=p.table_num
       left join held h on h.table_num=p.table_num and h.host=p.host
       left join tot t on t.table_num=p.table_num
     where p.host=p_host and p.chairs-coalesce(h.c,0)>=p_n and d.chairs-coalesce(t.c,0)>=p_n
     order by p.table_num=5, p.chairs-coalesce(h.c,0)-p_n, p.table_num limit 1),
    (select d.num from dinner_tables d left join tot t on t.table_num=d.num
     where d.num<>5 and d.chairs-coalesce(t.c,0)>=p_n
     order by d.chairs-coalesce(t.c,0)-p_n, d.num limit 1))
$$;
