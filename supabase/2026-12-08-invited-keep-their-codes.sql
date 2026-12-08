-- The guests already invited keep the codes their messages carry: table numbers 3 and 7 swap, and 6 and 10 swap.
-- The guests booked at table 7 on 6 December are back at table 7 (G1-T7 to G7-T7), and those booked at table 10 back
-- at table 10, as their messages say. The table Michael shares with Juliana (Mum) becomes 3, and one of Beatrice's
-- becomes 6. Every other table, seat and code stays as it is. A table keeps its name, chairs, hosts and guests: only
-- its number changes. It runs once: it does nothing unless table 3 holds Michael's seven chairs.

do $$
declare m int[] := array[1,2,7,4,5,10,3,8,9,6,11,12,13,14,15,16,17,18,19,20];   -- m[now] is the number after
begin
  if not exists (select 1 from plan where table_num=3 and host='mike' and chairs=7) then
    raise notice 'Tables 3 and 7, and 6 and 10, are already swapped back: nothing changed'; return;
  end if;
  alter table plan drop constraint plan_table_num_fkey;
  alter table invitations drop constraint invitations_table_num_fkey;
  alter table dinner_tables drop constraint dinner_tables_num_check;
  -- out of the way first (103 to 110), so no number is ever held twice, then to the new number
  update dinner_tables set num=num+100 where num in (3,6,7,10);
  update dinner_tables set num=m[num-100] where num>100;
  update plan set table_num=table_num+100 where table_num in (3,6,7,10);
  update plan set table_num=m[table_num-100] where table_num>100;
  update invitations set table_num=table_num+100 where table_num in (3,6,7,10);
  update invitations set table_num=m[table_num-100] where table_num>100;
  alter table dinner_tables add constraint dinner_tables_num_check check (num between 1 and 20);
  alter table plan add constraint plan_table_num_fkey foreign key (table_num) references dinner_tables(num);
  alter table invitations add constraint invitations_table_num_fkey foreign key (table_num) references dinner_tables(num);
end $$;
