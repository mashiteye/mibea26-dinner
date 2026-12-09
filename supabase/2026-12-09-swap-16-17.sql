-- As Michael asked early on 9 December 2026: tables 16 and 17 swap, so Joshua's nine chairs are table 16 and Extras,
-- the table of each host's leftover seats (8 chairs), is 17. A table keeps its name, chairs, hosts and guests: only its
-- number changes, and neither had a booking, so no code changes. Safe to run again.

do $$
begin
  if not (exists (select 1 from plan where table_num=16 and host='dad' and chairs=1)
      and exists (select 1 from plan where table_num=17 and host='joshua' and chairs=9)) then
    raise notice 'Tables 16 and 17 are already swapped: nothing changed'; return;
  end if;
  if exists (select 1 from invitations where status<>'cancelled' and table_num in (16,17)) then
    raise exception 'A guest booked at table 16 or 17 would get a new code: nothing changed';
  end if;
  alter table plan drop constraint plan_table_num_fkey;
  alter table invitations drop constraint invitations_table_num_fkey;
  alter table dinner_tables drop constraint dinner_tables_num_check;
  -- out of the way first, so no number is ever held twice, then to the other number
  update dinner_tables set num=num+100 where num in (16,17);
  update dinner_tables set num=case num-100 when 16 then 17 else 16 end where num>100;
  update plan set table_num=table_num+100 where table_num in (16,17);
  update plan set table_num=case table_num-100 when 16 then 17 else 16 end where table_num>100;
  update invitations set table_num=table_num+100 where table_num in (16,17);
  update invitations set table_num=case table_num-100 when 16 then 17 else 16 end where table_num>100;
  alter table dinner_tables add constraint dinner_tables_num_check check (num between 1 and 20);
  alter table plan add constraint plan_table_num_fkey foreign key (table_num) references dinner_tables(num);
  alter table invitations add constraint invitations_table_num_fkey foreign key (table_num) references dinner_tables(num);
end $$;
