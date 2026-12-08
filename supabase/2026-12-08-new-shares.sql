-- As Michael asked on the night of 8 December 2026: the seats each host gives are Michael 45, Beatrice 45, Joshua 20,
-- Benjamin 20, Samuel (Dad) 10, Juliana (Mum) 10, Isaac 10 and Priscilla 10, and the Bridesmaid & Groomsmen have 10:
-- 180 in all. No seat is reserved for a host themself, so the seven family invitations (Samuel (Dad) and Juliana (Mum)
-- at table 1; Joshua, Esther, Isaac and Benjamin at table 5; Priscilla at table 20) are cancelled, and table 5 is no
-- longer the family table. Each host's seats are whole tables, with what is left over from each gathered at table 3.
-- Every guest already booked keeps their table, seat and code. It runs once, and changes nothing if a booked guest
-- would lose their seat.

do $$
declare bad text;
begin
  if (select seats from hosts where key='bea')=45 then
    raise notice 'The new shares are already in place: nothing changed'; return;
  end if;
  update invitations set status='cancelled' where family and status<>'cancelled';
  update hosts set seats=case key when 'mike' then 45 when 'bea' then 45 when 'joshua' then 20 when 'benjamin' then 20
    when 'dad' then 10 when 'mum' then 10 when 'isaac' then 10 when 'priscilla' then 10 when 'party' then 10 else seats end;
  delete from plan;
  insert into plan(table_num,host,chairs) values
    (1,'dad',9),(2,'mike',9),
    (3,'dad',1),(3,'mum',1),(3,'joshua',2),(3,'benjamin',2),(3,'isaac',1),(3,'priscilla',1),(3,'party',1),
    (4,'joshua',9),(5,'bea',9),(6,'bea',9),(7,'mike',9),(8,'mike',9),(9,'bea',9),(10,'mike',9),(11,'mike',9),(12,'bea',9),
    (13,'benjamin',9),(14,'benjamin',9),(15,'mum',9),(16,'bea',9),(17,'priscilla',9),(18,'joshua',9),(19,'isaac',9),(20,'party',9);
  -- every guest still booked sits where their host has chairs enough for them
  select string_agg(distinct i.host||' at table '||i.table_num, ', ') into bad from invitations i
   where i.status<>'cancelled' and i.table_num is not null
     and (select coalesce(sum(_held(x)),0) from invitations x where x.status<>'cancelled' and x.host=i.host and x.table_num=i.table_num)
       > coalesce((select p.chairs from plan p where p.table_num=i.table_num and p.host=i.host),0);
  if bad is not null then raise exception 'Booked guests would lose their seats (%): nothing changed', bad; end if;
  if (select sum(chairs) from plan)<>180 or exists (select 1 from hosts h where h.seats<>(select coalesce(sum(p.chairs),0) from plan p where p.host=h.key)) then
    raise exception 'The plan and the hosts'' seats disagree: nothing changed';
  end if;
end $$;
