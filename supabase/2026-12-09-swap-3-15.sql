-- As Michael asked early on 9 December 2026: tables 3 and 15 swap, so Juliana (Mum)'s nine chairs are table 3, in the
-- front row, and Beatrice's are table 15. A table keeps its name, chairs, hosts and guests: only its number changes, and
-- neither had a booking, so no code changes. Safe to run again.

do $$
begin
  if not (exists (select 1 from plan where table_num=3 and host='bea' and chairs=9)
      and exists (select 1 from plan where table_num=15 and host='mum' and chairs=9)) then
    raise notice 'Tables 3 and 15 are already swapped: nothing changed'; return;
  end if;
  if exists (select 1 from invitations where status<>'cancelled' and table_num in (3,15)) then
    raise exception 'A guest booked at table 3 or 15 would get a new code: nothing changed';
  end if;
  alter table plan drop constraint plan_table_num_fkey;
  alter table invitations drop constraint invitations_table_num_fkey;
  alter table dinner_tables drop constraint dinner_tables_num_check;
  -- out of the way first, so no number is ever held twice, then to the other number
  update dinner_tables set num=num+100 where num in (3,15);
  update dinner_tables set num=case num-100 when 3 then 15 else 3 end where num>100;
  update plan set table_num=table_num+100 where table_num in (3,15);
  update plan set table_num=case table_num-100 when 3 then 15 else 3 end where table_num>100;
  update invitations set table_num=table_num+100 where table_num in (3,15);
  update invitations set table_num=case table_num-100 when 3 then 15 else 3 end where table_num>100;
  alter table dinner_tables add constraint dinner_tables_num_check check (num between 1 and 20);
  alter table plan add constraint plan_table_num_fkey foreign key (table_num) references dinner_tables(num);
  alter table invitations add constraint invitations_table_num_fkey foreign key (table_num) references dinner_tables(num);
end $$;
