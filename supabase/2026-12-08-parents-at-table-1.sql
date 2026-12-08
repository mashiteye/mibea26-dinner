-- Samuel (Dad) and Juliana (Mum) sit side by side at table 1: Samuel in seat 1 (G1-T1), Juliana in seat 9 (G9-T1).
-- Their own seats move there from the family table, 5, where everyone else keeps their seat and code. Their names carry
-- (Dad) and (Mum) everywhere, out of respect. Table 2 stays Juliana's nine chairs, empty for now. Every host keeps the
-- same number of chairs: Samuel gives Juliana one chair at table 1, and she gives him one back at the family table.
-- It runs once: it does nothing if Juliana already has a chair at table 1.

update hosts set name='Samuel (Dad)' where key='dad' and name='Samuel';
update hosts set name='Juliana (Mum)' where key='mum' and name='Juliana';

do $$
begin
  if exists (select 1 from plan where table_num=1 and host='mum') then
    raise notice 'Samuel (Dad) and Juliana (Mum) are already at table 1: nothing changed'; return;
  end if;
  update plan set chairs=chairs-1 where table_num=1 and host='dad';
  insert into plan(table_num,host,chairs) values (1,'mum',1);
  update plan set chairs=chairs+1 where table_num=5 and host='dad';
  update plan set chairs=chairs-1 where table_num=5 and host='mum';
  update invitations set table_num=1, chairs=array[1], name='Samuel (Dad)' where host='dad' and family and own='you' and status<>'cancelled';
  update invitations set table_num=1, chairs=array[9], name='Juliana (Mum)' where host='mum' and family and own='you' and status<>'cancelled';
end $$;
