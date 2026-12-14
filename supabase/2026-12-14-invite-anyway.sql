-- As Michael asked on 14 December 2026: a number that already has an invitation at another table no longer stops a
-- host. The page warns them and offers "Invite here anyway"; if they choose it, the booking (or the edit, or the
-- reassignment) goes through. Without that choice the number is still refused at a second table, as before. A family
-- sharing a number at the same table still sits together. Only the three functions that refuse a used number change:
-- each takes p_anyway (false unless the host chose it). Safe to run again.

drop function if exists host_invite(text,int,int,int[],text,text,boolean);
drop function if exists host_invite(text,int,int,int[],text,text,boolean,boolean);
CREATE FUNCTION public.host_invite(p_token text, p_count integer DEFAULT NULL::integer, p_table integer DEFAULT NULL::integer, p_chairs integer[] DEFAULT NULL::integer[], p_name text DEFAULT NULL::text, p_phone text DEFAULT NULL::text, p_paper boolean DEFAULT false, p_anyway boolean DEFAULT false)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare h hosts; s settings; n int; t int; ch int[]; g uuid; b uuid := gen_random_uuid(); v_exp timestamptz; v_phone text; v_name text; u invitations; e text; k int;
begin
  select * into h from hosts where token=p_token for update;   -- one invitation at a time per host
  if not found then return json_build_object('error','not_found'); end if;
  select * into s from settings;
  if now()>s.late_deadline then return json_build_object('error','closed'); end if;
  -- every booking is under a name the host knows: the person invited, whose family or friends fill any other seats
  if nullif(btrim(coalesce(p_name,'')),'') is null then return json_build_object('error','name'); end if;
  if p_chairs is not null then p_chairs := array(select unnest(p_chairs)); end if;   -- one flat list, counted from 1
  n := coalesce(cardinality(p_chairs),p_count);
  if n is null or n<1 or n>20 then return json_build_object('error','count'); end if;   -- as many as the table has free for this host: checked below
  if _left(h,null)<n then return json_build_object('error','full','left',greatest(0,_left(h,null))); end if;
  if p_phone is not null then
    v_phone := _phone(p_phone);
    if v_phone is null then return json_build_object('error','phone'); end if;
    perform pg_advisory_xact_lock(hashtext(v_phone));   -- the number first, then the table: the same order in every function
  end if;
  if p_table is null then
    t := _seat(h.key,n);
    if t is not null then
      perform pg_advisory_xact_lock(4242,t);
      ch := _pick(t,n);
      if ch is null then t := null; end if;   -- the table filled meanwhile: not seated yet, for Michael to place
    end if;
  else
    t := p_table;
    perform pg_advisory_xact_lock(4242,t);   -- one change at a time per table: two hosts at a shared table can't take the same chair
    if _room(h.key,t,null)<n then return json_build_object('error','table','room',greatest(0,_room(h.key,t,null))); end if;
    if p_chairs is null then
      ch := _pick(t,n);
      if ch is null then return json_build_object('error','taken'); end if;
    else
      e := _bad_chairs(t,p_chairs,null);
      if e is not null then return json_build_object('error',e); end if;
      ch := p_chairs;
    end if;
  end if;
  if v_phone is not null then
    u := _used(v_phone,null,t);
    if u.num is not null and not coalesce(p_anyway,false) then return json_build_object('error','used','used',_usedjson(u,h)); end if;   -- unless the host chose to invite anyway
  end if;
  v_exp := case when now()<=s.deadline then s.deadline else s.late_deadline end;
  v_name := _label(nullif(left(btrim(coalesce(p_name,'')),60),''),n);
  for k in 1..n loop
    g := _make(h.key,1,false,t,v_exp,case when ch is null then null else array[ch[k]] end,v_name,v_phone,b,p_paper);
  end loop;
  return json_build_object('booking',b,'grp',g,'confirm_by',v_exp,'confirm',s.confirm,
    'invitations',(select json_agg(_iv(i) order by i.chairs[1], i.num) from invitations i where i.booking=b));
end $function$;

drop function if exists host_edit(text,int,text,text,int[],int,boolean);
drop function if exists host_edit(text,int,text,text,int[],int,boolean,boolean);
CREATE FUNCTION public.host_edit(p_token text, p_num integer, p_name text, p_phone text, p_chairs integer[] DEFAULT NULL::integer[], p_seen integer DEFAULT NULL::integer, p_paper boolean DEFAULT NULL::boolean, p_anyway boolean DEFAULT false)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare h hosts; s settings; i invitations; v_phone text; u invitations; n int; e text;
begin
  select * into h from hosts where token=p_token for update;
  if not found then return json_build_object('error','not_found'); end if;
  if nullif(btrim(coalesce(p_name,'')),'') is null then return json_build_object('error','name'); end if;
  v_phone := _phone(p_phone);   -- empty: no number (an invitation saved without WhatsApp)
  if v_phone is null and regexp_replace(coalesce(p_phone,''),'[^0-9]','','g')<>'' then return json_build_object('error','phone'); end if;
  if v_phone is not null then perform pg_advisory_xact_lock(hashtext(v_phone)); end if;   -- the number before the invitation: the same order as admin_move
  select * into i from invitations where num=p_num and host=h.key and not family for update;
  if not found or not _holds(i) then return json_build_object('error','gone'); end if;
  if v_phone is not null then
    u := _used(v_phone,i.num,i.table_num);
    if u.num is not null and not coalesce(p_anyway,false) then return json_build_object('error','used','used',_usedjson(u,h)); end if;   -- unless the host chose to invite anyway
  end if;
  if p_chairs is not null then p_chairs := array(select unnest(p_chairs)); end if;
  if p_chairs is not null and p_seen is not null and p_seen<>_held(i) then return json_build_object('error','gone'); end if;
  if p_chairs is not null and cardinality(p_chairs)<>_held(i) then
    select * into s from settings;
    if now()>s.late_deadline then return json_build_object('error','closed'); end if;
    n := cardinality(p_chairs);
    if n<>1 then return json_build_object('error','count'); end if;
    if i.table_num is null then return json_build_object('error','table'); end if;
    perform pg_advisory_xact_lock(4242,i.table_num);
    if _left(h,i.grp)<n then return json_build_object('error','full'); end if;
    if _room(h.key,i.table_num,i.grp)<n then return json_build_object('error','table'); end if;
    e := _bad_chairs(i.table_num,p_chairs,i.grp);
    if e is not null then return json_build_object('error',e); end if;
    update invitations set chairs=p_chairs, seats=n, att=case when status='confirmed' then n else att end where num=i.num;
  end if;
  update invitations set name=left(btrim(p_name),60), phone=v_phone, paper=coalesce(p_paper,paper) where num=i.num returning * into i;
  return _iv(i);
end $function$;

drop function if exists host_reassign(text,int,text,text,int[],int,boolean);
drop function if exists host_reassign(text,int,text,text,int[],int,boolean,boolean);
CREATE FUNCTION public.host_reassign(p_token text, p_num integer, p_name text, p_phone text, p_chairs integer[] DEFAULT NULL::integer[], p_seen integer DEFAULT NULL::integer, p_paper boolean DEFAULT false, p_anyway boolean DEFAULT false)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare h hosts; s settings; i invitations; v_phone text; u invitations; n int; ch int[]; e text; g uuid; b uuid := gen_random_uuid(); v_exp timestamptz; k int;
begin
  select * into h from hosts where token=p_token for update;
  if not found then return json_build_object('error','not_found'); end if;
  select * into s from settings;
  if now()>s.late_deadline then return json_build_object('error','closed'); end if;
  if nullif(btrim(coalesce(p_name,'')),'') is null then return json_build_object('error','name'); end if;
  v_phone := _phone(p_phone);   -- empty: no number (an invitation saved without WhatsApp)
  if v_phone is null and regexp_replace(coalesce(p_phone,''),'[^0-9]','','g')<>'' then return json_build_object('error','phone'); end if;
  if v_phone is not null then perform pg_advisory_xact_lock(hashtext(v_phone)); end if;   -- the number before the invitation: the same order as admin_move
  select * into i from invitations where num=p_num and host=h.key and not family for update;
  if not found or not _holds(i) then return json_build_object('error','gone'); end if;
  if v_phone is not null then
    u := _used(v_phone,i.num,i.table_num);
    if u.num is not null and not coalesce(p_anyway,false) then return json_build_object('error','used','used',_usedjson(u,h)); end if;   -- unless the host chose to invite anyway
  end if;
  if i.table_num is null then return json_build_object('error','table'); end if;
  perform pg_advisory_xact_lock(4242,i.table_num);
  if p_seen is not null and p_seen is distinct from _held(i) then return json_build_object('error','gone'); end if;
  if p_chairs is not null then p_chairs := array(select unnest(p_chairs)); end if;
  ch := case when p_chairs is not null and cardinality(p_chairs)<>_held(i) then p_chairs else i.chairs[1:_held(i)] end;
  n := cardinality(ch);
  if n is null or n<1 or n>20 then return json_build_object('error','count'); end if;
  if ch is distinct from i.chairs[1:_held(i)] then
    if _left(h,i.grp)<n then return json_build_object('error','full'); end if;
    if _room(h.key,i.table_num,i.grp)<n then return json_build_object('error','table'); end if;
    e := _bad_chairs(i.table_num,ch,i.grp);
    if e is not null then return json_build_object('error',e); end if;
  end if;
  update invitations set status='cancelled' where num=i.num;
  v_exp := case when now()<=s.deadline then s.deadline else s.late_deadline end;
  for k in 1..n loop
    g := _make(h.key,1,false,i.table_num,v_exp,array[ch[k]],_label(left(btrim(p_name),60),n),v_phone,b,p_paper);
  end loop;
  return json_build_object('booking',b,'grp',g,'confirm_by',v_exp,'confirm',s.confirm,'replaced',i.num,'replaced_name',i.name,
    'invitations',(select json_agg(_iv(x) order by x.chairs[1], x.num) from invitations x where x.booking=b));
end $function$;

-- the web may call these, as before: they run as the database owner and check the code in the link first
revoke execute on function host_invite(text,int,int,int[],text,text,boolean,boolean), host_edit(text,int,text,text,int[],int,boolean,boolean), host_reassign(text,int,text,text,int[],int,boolean,boolean) from public;
grant execute on function host_invite(text,int,int,int[],text,text,boolean,boolean), host_edit(text,int,text,text,int[],int,boolean,boolean), host_reassign(text,int,text,text,int[],int,boolean,boolean) to anon, authenticated;

notify pgrst, 'reload schema';   -- the web sees the new p_anyway at once
