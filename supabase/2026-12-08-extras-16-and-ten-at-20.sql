-- As Michael asked late on 8 December 2026: tables 3 and 16 swap, so Beatrice's table is 3, in the front row, and the
-- table of each host's leftover seats (called Extras on the room map) is 16; tables 17 and 18 swap, so Joshua's table is
-- 17 and Priscilla's 18. A table keeps its name, chairs, hosts and guests: only its number changes, and none of the four
-- had a booking, so no code changes. The Bridesmaid & Groomsmen's table (20) has 10 chairs, all theirs, so they keep no
-- seat at Extras, which has 8. Safe to run again.

do $$
begin
  if exists (select 1 from invitations where status<>'cancelled' and table_num in (3,16,17,18))
     and exists (select 1 from plan where table_num=16 and host='bea' and chairs=9) then
    raise exception 'A guest booked at table 3, 16, 17 or 18 would get a new code: nothing changed';
  end if;
  if exists (select 1 from plan where table_num=16 and host='bea' and chairs=9) and exists (select 1 from plan where table_num=3 and host='dad' and chairs=1)
     and exists (select 1 from plan where table_num=17 and host='priscilla' and chairs=9) and exists (select 1 from plan where table_num=18 and host='joshua' and chairs=9) then
    alter table plan drop constraint plan_table_num_fkey;
    alter table invitations drop constraint invitations_table_num_fkey;
    alter table dinner_tables drop constraint dinner_tables_num_check;
    -- out of the way first, so no number is ever held twice, then to the other number
    update dinner_tables set num=num+100 where num in (3,16,17,18);
    update dinner_tables set num=case num-100 when 3 then 16 when 16 then 3 when 17 then 18 else 17 end where num>100;
    update plan set table_num=table_num+100 where table_num in (3,16,17,18);
    update plan set table_num=case table_num-100 when 3 then 16 when 16 then 3 when 17 then 18 else 17 end where table_num>100;
    update invitations set table_num=table_num+100 where table_num in (3,16,17,18);
    update invitations set table_num=case table_num-100 when 3 then 16 when 16 then 3 when 17 then 18 else 17 end where table_num>100;
    alter table dinner_tables add constraint dinner_tables_num_check check (num between 1 and 20);
    alter table plan add constraint plan_table_num_fkey foreign key (table_num) references dinner_tables(num);
    alter table invitations add constraint invitations_table_num_fkey foreign key (table_num) references dinner_tables(num);
  else
    raise notice 'Tables 3 and 16, and 17 and 18, are already swapped: nothing changed there';
  end if;
  if exists (select 1 from plan where table_num=16 and host='party') then
    delete from plan where table_num=16 and host='party';
    update plan set chairs=10 where table_num=20 and host='party';
    update dinner_tables set chairs=8 where num=16;
    update dinner_tables set chairs=10 where num=20;
  else
    raise notice 'The Bridesmaid & Groomsmen already have all 10 chairs at table 20: nothing changed there';
  end if;
  if (select sum(chairs) from dinner_tables)<>180 or (select sum(chairs) from plan)<>180
     or exists (select 1 from dinner_tables d where d.chairs<>(select coalesce(sum(p.chairs),0) from plan p where p.table_num=d.num))
     or exists (select 1 from hosts h where h.seats<>(select coalesce(sum(p.chairs),0) from plan p where p.host=h.key)) then
    raise exception 'The tables, the plan and the hosts'' seats disagree: nothing changed';
  end if;
end $$;
