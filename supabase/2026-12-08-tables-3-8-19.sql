-- As Michael asked on 8 December 2026: table 8 is all his, table 3 is for Samuel (Dad), Juliana (Mum) and Joshua, and
-- table 19 for Isaac and Michael. Michael's 5 seats at table 3 become 4 more at table 8 and 1 at table 19; Samuel (Dad)'s
-- 4 seats move from table 8 to table 3; Joshua's 1 seat moves from table 19 to table 3. Every host keeps the same
-- number of seats, and no code changes: none of the seats that move had a booking. It runs once.

do $$
begin
  if not exists (select 1 from plan where table_num=3 and host='mike' and chairs=5) then
    raise notice 'Tables 3, 8 and 19 are already arranged: nothing changed'; return;
  end if;
  if exists (select 1 from invitations where status<>'cancelled' and ((table_num=3 and host='mike') or (table_num=8 and host='dad') or (table_num=19 and host='joshua'))) then
    raise exception 'A seat that moves has a booking: move that booking first';
  end if;
  delete from plan where table_num=3 and host='mike';
  insert into plan(table_num,host,chairs) values (3,'dad',4),(3,'joshua',1);
  delete from plan where table_num=8 and host='dad';
  update plan set chairs=9 where table_num=8 and host='mike';
  delete from plan where table_num=19 and host='joshua';
  insert into plan(table_num,host,chairs) values (19,'mike',1);
end $$;
