-- Two swaps, as Michael asked on 8 December 2026. Tables 2 and 15: Michael takes table 2, in the front row, to give to
-- close family, and Juliana (Mum) takes table 15 for her guests. Tables 4 and 20: the Bridesmaid & Groomsmen, whose
-- seats are kept by name, move to table 20, and Priscilla's nine chairs become table 4. No code that has gone out
-- changes. A table keeps its name, chairs, hosts and guests: only its number changes. Each swap runs once.

do $$
begin
  if not (exists (select 1 from plan where table_num=2 and host='mum' and chairs=9)
      and exists (select 1 from plan where table_num=15 and host='mike' and chairs=9)) then
    raise notice 'Tables 2 and 15 are already swapped: nothing changed there'; return;
  end if;
  alter table plan drop constraint plan_table_num_fkey;
  alter table invitations drop constraint invitations_table_num_fkey;
  alter table dinner_tables drop constraint dinner_tables_num_check;
  -- out of the way first, so no number is ever held twice, then to the other number
  update dinner_tables set num=num+100 where num in (2,15);
  update dinner_tables set num=case num-100 when 2 then 15 else 2 end where num>100;
  update plan set table_num=table_num+100 where table_num in (2,15);
  update plan set table_num=case table_num-100 when 2 then 15 else 2 end where table_num>100;
  update invitations set table_num=table_num+100 where table_num in (2,15);
  update invitations set table_num=case table_num-100 when 2 then 15 else 2 end where table_num>100;
  alter table dinner_tables add constraint dinner_tables_num_check check (num between 1 and 20);
  alter table plan add constraint plan_table_num_fkey foreign key (table_num) references dinner_tables(num);
  alter table invitations add constraint invitations_table_num_fkey foreign key (table_num) references dinner_tables(num);
end $$;

do $$
begin
  if not (exists (select 1 from plan where table_num=4 and host='party')
      and exists (select 1 from plan where table_num=20 and host='priscilla' and chairs=9)) then
    raise notice 'Tables 4 and 20 are already swapped: nothing changed there'; return;
  end if;
  alter table plan drop constraint plan_table_num_fkey;
  alter table invitations drop constraint invitations_table_num_fkey;
  alter table dinner_tables drop constraint dinner_tables_num_check;
  -- out of the way first, so no number is ever held twice, then to the other number
  update dinner_tables set num=num+100 where num in (4,20);
  update dinner_tables set num=case num-100 when 4 then 20 else 4 end where num>100;
  update plan set table_num=table_num+100 where table_num in (4,20);
  update plan set table_num=case table_num-100 when 4 then 20 else 4 end where table_num>100;
  update invitations set table_num=table_num+100 where table_num in (4,20);
  update invitations set table_num=case table_num-100 when 4 then 20 else 4 end where table_num>100;
  alter table dinner_tables add constraint dinner_tables_num_check check (num between 1 and 20);
  alter table plan add constraint plan_table_num_fkey foreign key (table_num) references dinner_tables(num);
  alter table invitations add constraint invitations_table_num_fkey foreign key (table_num) references dinner_tables(num);
end $$;
