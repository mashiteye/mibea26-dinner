-- As Michael asked on 8 December 2026: the table kept by name for the Bridesmaid & Groomsmen (table 20) is called
-- Reserved, and tables 4 and 17 swap: Joshua's nine chairs become table 4, in the front row, and Priscilla's become
-- table 17. Both were empty, so no code changes. A table keeps its name, chairs, hosts and guests: only its number
-- changes. Safe to run again.

update dinner_tables set name='Reserved' where name='Bridesmaid & Groomsmen';

do $$
begin
  if not (exists (select 1 from plan where table_num=4 and host='priscilla' and chairs=9)
      and exists (select 1 from plan where table_num=17 and host='joshua' and chairs=9)) then
    raise notice 'Tables 4 and 17 are already swapped: nothing changed there'; return;
  end if;
  alter table plan drop constraint plan_table_num_fkey;
  alter table invitations drop constraint invitations_table_num_fkey;
  alter table dinner_tables drop constraint dinner_tables_num_check;
  -- out of the way first, so no number is ever held twice, then to the other number
  update dinner_tables set num=num+100 where num in (4,17);
  update dinner_tables set num=case num-100 when 4 then 17 else 4 end where num>100;
  update plan set table_num=table_num+100 where table_num in (4,17);
  update plan set table_num=case table_num-100 when 4 then 17 else 4 end where table_num>100;
  update invitations set table_num=table_num+100 where table_num in (4,17);
  update invitations set table_num=case table_num-100 when 4 then 17 else 4 end where table_num>100;
  alter table dinner_tables add constraint dinner_tables_num_check check (num between 1 and 20);
  alter table plan add constraint plan_table_num_fkey foreign key (table_num) references dinner_tables(num);
  alter table invitations add constraint invitations_table_num_fkey foreign key (table_num) references dinner_tables(num);
end $$;
