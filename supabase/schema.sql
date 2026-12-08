-- Dinner Night · invitations, one per seat
-- Run in the Supabase SQL editor. It is safe to run again: it keeps existing data, and it brings an older setup up to date.
--
-- One invitation is one seat. Its code is its seat and table: G3-T10 is guest 3 at table 10. A host books a name (a
-- person, a family, a team) with a number of seats, and gets that many invitations, each with its own code and link.
-- What is stored: for each invitation, who it is for (a name, and the WhatsApp number the host sent it to, if any),
-- which host made it, its table and seat, whether it went on WhatsApp or on a paper card, and whether its guest has
-- come in. The hosts' phone numbers (for the gate's Call button) are added privately, never here.
-- Nobody reads the tables directly. Guests, hosts, the gate and the overall view go through the functions below, and
-- each function checks the secret code in that person's link. A host sees names and numbers for their own guests only.
-- After the dinner, clear them: update invitations set name=null, phone=null;

-- ---------- tables ----------
create table if not exists settings (
  id boolean primary key default true check (id),
  deadline timestamptz not null default '2026-12-12 23:59:59+00',   -- confirm by 12 December (Accra is UTC+0)
  late_deadline timestamptz not null default '2026-12-19 23:59:59+00', -- invitations made after 12 December: confirm by the 19th
  admin_token text not null,
  gate_token text not null
);

create table if not exists hosts (
  key text primary key,
  name text not null,
  role text,
  seats int not null check (seats > 0),
  token text not null unique
);
alter table settings alter column deadline set default '2026-12-12 23:59:59+00';
alter table hosts add column if not exists phone text;
-- Confirm. On: an invitation waits for its guest to confirm on their page, and seats not confirmed in time go back to
-- the host. Off: a booked invitation counts as coming from the start; a guest who can't come tells their host, who
-- cancels it or gives it to someone else. The page's own switch (config.js) must say the same
alter table settings add column if not exists confirm boolean not null default true;

create table if not exists dinner_tables (
  num int primary key check (num between 1 and 20),
  name text not null,
  chairs int not null default 9 check (chairs between 1 and 20)
);

-- where each host's guests sit to begin with: chairs per host per table
create table if not exists plan (
  table_num int not null references dinner_tables(num),
  host text not null references hosts(key),
  chairs int not null check (chairs > 0),
  primary key (table_num, host)
);

-- one row per invitation: one seat, one code (rows from before the change may hold several seats until they are split, below)
create table if not exists invitations (
  num int primary key check (num between 100 and 99999),
  token text not null unique,
  host text not null references hosts(key),
  grp uuid not null,
  pos int not null default 0,
  family boolean not null default false,                -- the family hosts' own invitations, at the family table
  own text check (own in ('you','wife')),
  kids int not null default 0,                          -- children who come in with them and take no chair
  status text not null default 'sent' check (status in ('sent','confirmed','cancelled')),
  expires_at timestamptz not null,                      -- not confirmed by then: the seats go back to the host
  table_num int references dinner_tables(num),
  created_at timestamptz not null default now(),
  confirmed_at timestamptz,
  arrived_at timestamptz
);
alter table invitations add column if not exists seats int not null default 1;      -- seats the host gave it
alter table invitations add column if not exists att int;                           -- seats confirmed: the household may confirm fewer
alter table invitations add column if not exists arrived int not null default 0;    -- people let in at the gate so far
alter table invitations add column if not exists admits text[] not null default '{}'; -- the gate's admissions already counted, so a resend counts once
alter table invitations add column if not exists name text;                         -- who it is for: a person, a family or a team
alter table invitations add column if not exists phone text;                        -- the WhatsApp number it went to, digits with the country code (233...)
alter table invitations add column if not exists chairs int[];                      -- its seat numbers at its table: 1 to 9, clockwise from the side facing the high table
alter table invitations add column if not exists booking uuid;                      -- the invitations made together in one booking: a family of four is four invitations
alter table invitations add column if not exists paper boolean not null default false; -- given on a printed card, with its code written on it, not on WhatsApp
-- num is the row's own number, no longer shown to anyone: the code a guest gives is G(seat)-T(table). It has more room now
alter table invitations drop constraint if exists invitations_num_check;
alter table invitations add constraint invitations_num_check check (num between 100 and 99999);
create index if not exists invitations_host on invitations(host);
create index if not exists invitations_grp on invitations(grp);
create index if not exists invitations_table on invitations(table_num);
create index if not exists invitations_phone on invitations(phone);
create index if not exists invitations_booking on invitations(booking);

alter table settings enable row level security;
alter table hosts enable row level security;
alter table dinner_tables enable row level security;
alter table plan enable row level security;
alter table invitations enable row level security;
revoke all on settings, hosts, dinner_tables, plan, invitations from anon, authenticated;

-- an older setup made one row per person. Each stays as it is, an invitation for one seat: its number may already be
-- with a guest, and it may have confirmed. Its answer and arrival carry over to the seat counts
update invitations set att=seats where status='confirmed' and att is null;
-- the date to confirm by moved from 10 to 12 December: the setting, and every invitation that had the old date
update settings set deadline='2026-12-12 23:59:59+00' where deadline='2026-12-10 23:59:59+00';
update invitations set expires_at='2026-12-12 23:59:59+00' where expires_at='2026-12-10 23:59:59+00';
update invitations set arrived=coalesce(att,seats) where arrived_at is not null and arrived=0;

-- ---------- helpers (not callable from the web) ----------
create or replace function _token() returns text language sql volatile set search_path=public as $$
  select substr(replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-',''),1,24)
$$;
-- a guest's link code: shorter, so the link in the WhatsApp message is shorter
create or replace function _short_token() returns text language sql volatile set search_path=public as $$
  select substr(replace(gen_random_uuid()::text,'-',''),1,12)
$$;

-- an invitation still holds its seats: confirmed, or waiting and not past its date
create or replace function _holds(i invitations) returns boolean language sql stable set search_path=public as $$
  select i.status='confirmed' or (i.status='sent' and now()<=i.expires_at)
$$;
-- the chairs it holds: what was confirmed, or all its seats while it waits
create or replace function _held(i invitations) returns int language sql stable set search_path=public as $$
  select case when i.status='confirmed' then coalesce(i.att,i.seats) when i.status='sent' and now()<=i.expires_at then i.seats else 0 end
$$;
-- the state a guest, host or the gate sees
create or replace function _state(i invitations) returns text language sql stable set search_path=public as $$
  select case when i.status='sent' and now()>i.expires_at then 'expired' else i.status end
$$;

-- the code a guest gives at the gate: G, their seat, T, their table. G3-T10 is guest 3 at table 10. A seat holds one
-- invitation at a time, so no two share a code; a cancelled invitation's code passes to whoever is given that seat next
create or replace function _code(i invitations) returns text language sql stable set search_path=public as $$
  select case when i.table_num is not null and i.chairs[1] is not null then 'G'||i.chairs[1]||'-T'||i.table_num end
$$;
-- the name on a booking of more than one seat: "Michael" for two seats is "Michael & family" on each invitation. A name
-- that already says who they are together (a family, a team, a couple with "&") stays as typed
create or replace function _label(p_name text, p_n int) returns text language sql immutable set search_path=public as $$
  select case when p_name is null or coalesce(p_n,1)<2 or p_name ~* '\m(family|team|group|friends)\M|&' then p_name else left(p_name,51)||' & family' end
$$;

-- a WhatsApp number however it was typed (024 412 3456, +233 24 412 3456, 00233...), as digits with the country code.
-- Null when it can't be a number: a number from abroad needs its country code
create or replace function _phone(p text) returns text language sql immutable set search_path=public as $$
  select case
    when d ~ '^2330[0-9]{9}$' then '233'||substr(d,5)
    when d ~ '^0[0-9]{9}$' then '233'||substr(d,2)
    when d ~ '^[235][0-9]{8}$' then '233'||d
    when d ~ '^233[1-9][0-9]{8}$' then d
    when d ~ '^233' then null                    -- Ghana's code with a digit too many or too few
    when d ~ '^[1-9][0-9]{10,14}$' then d
  end
  from (select regexp_replace(regexp_replace(coalesce(p,''),'[^0-9]','','g'),'^00','') d) x
$$;

-- the seat numbers taken at a table, leaving out one invitation (the one being changed)
create or replace function _taken(p_table int, p_skip uuid default null) returns int[] language sql stable set search_path=public as $$
  select coalesce(array_agg(c),'{}') from invitations i, unnest(i.chairs[1:_held(i)]) c
  where i.table_num=p_table and _holds(i) and i.grp is distinct from p_skip
$$;

-- n free seats at a table, side by side, going round from a chosen seat (or seat 1). When no n are free side by side:
-- the free seats nearest the chosen one. Null when the table hasn't n free seats
create or replace function _pick(p_table int, p_n int, p_skip uuid default null, p_start int default null) returns int[] language plpgsql stable set search_path=public as $$
declare cap int; taken int[]; run int[]; st int; k int; c int; ch int;
begin
  select d.chairs into cap from dinner_tables d where d.num=p_table;
  if cap is null or p_n is null or p_n<1 or p_n>cap then return null; end if;
  taken := _taken(p_table,p_skip);
  for k in 0..cap-1 loop
    st := ((coalesce(p_start,1)-1+k) % cap)+1;
    run := '{}';
    for c in 0..p_n-1 loop
      ch := ((st-1+c) % cap)+1;
      exit when ch = any(taken);
      run := run || ch;
    end loop;
    if cardinality(run)=p_n then return run; end if;
  end loop;
  select array_agg(x order by (x-coalesce(p_start,1)+cap) % cap) into run from generate_series(1,cap) x where not x = any(taken);
  if coalesce(cardinality(run),0)<p_n then return null; end if;
  return run[1:p_n];
end $$;

-- what's wrong with these seat numbers at this table, if anything: repeated, not at this table, or already taken
create or replace function _bad_chairs(p_table int, p_chairs int[], p_skip uuid default null) returns text language sql stable set search_path=public as $$
  select case
    when p_chairs is null or cardinality(p_chairs)=0 then 'count'
    when not exists (select 1 from dinner_tables where num=p_table) then 'table'
    when (select count(distinct c) from unnest(p_chairs) c)<>cardinality(p_chairs) then 'chairs'
    when exists (select 1 from unnest(p_chairs) c, dinner_tables d where d.num=p_table and (c is null or c<1 or c>d.chairs)) then 'chairs'
    when p_chairs && _taken(p_table,p_skip) then 'taken'
  end
$$;

-- a host's chairs still free at one table: their planned chairs there, less what their invitations hold there
create or replace function _room(p_host text, p_table int, p_skip uuid default null) returns int language sql stable set search_path=public as $$
  select coalesce((select p.chairs from plan p where p.host=p_host and p.table_num=p_table),0)
    - coalesce((select sum(_held(i)) from invitations i where i.host=p_host and i.table_num=p_table and _holds(i) and i.grp is distinct from p_skip),0)::int
$$;

-- the seats a host can still give: their seats, less their own family seats, less what their invitations hold
create or replace function _left(h hosts, p_skip uuid default null) returns int language sql stable set search_path=public as $$
  select h.seats
    - coalesce((select sum(i.seats) from invitations i where i.host=h.key and i.family and i.status<>'cancelled'),0)::int
    - coalesce((select sum(_held(i)) from invitations i where i.host=h.key and not i.family and i.grp is distinct from p_skip),0)::int
$$;

-- the invitation already using a WhatsApp number at another table, if any. One number, one table: several
-- invitations may share a number at the same table (a family, seated together), never at two tables
drop function if exists _used(text,int);
create or replace function _used(p_phone text, p_skip int default null, p_table int default null) returns invitations language sql stable set search_path=public as $$
  select * from invitations i where i.phone=p_phone and _holds(i) and i.num is distinct from p_skip and i.table_num is distinct from p_table
  order by i.created_at limit 1
$$;
-- what a host is told about it: their own guest in full, another host's guest only by that host's name and table
create or replace function _usedjson(u invitations, h hosts) returns json language sql stable set search_path=public as $$
  select case when u.host=h.key then json_build_object('mine',true,'num',u.num,'name',u.name,'table',u.table_num,'chairs',u.chairs[1:_held(u)])
    else json_build_object('mine',false,'host',(select x.name from hosts x where x.key=u.host),'table',u.table_num) end
$$;
-- one invitation as its own host sees it
create or replace function _iv(i invitations) returns json language sql stable set search_path=public as $$
  select json_build_object('num',i.num,'code',_code(i),'token',i.token,'host',i.host,'grp',i.grp,'booking',i.booking,'paper',i.paper,'family',i.family,'own',i.own,'kids',i.kids,
    'name',i.name,'phone',i.phone,'status',_state(i),'table',i.table_num,'chairs',i.chairs[1:_held(i)],'seats',i.seats,'att',i.att,
    'arrived',i.arrived,'arrived_at',i.arrived_at,'created_at',i.created_at,'confirm_by',i.expires_at)
$$;

-- a table for an invitation of n seats from one host, when the host didn't choose one. First the host's own planned
-- chairs, the table where it fits most snugly first (the family table only when nothing else fits); then any other
-- table with room. Null when nothing fits: the overall view shows it as not seated yet
create or replace function _seat(p_host text, p_n int, p_skip uuid default null) returns int language sql stable set search_path=public as $$
  with held as (
    select table_num, host, sum(_held(i)) c from invitations i
    where table_num is not null and _holds(i) and grp is distinct from p_skip
    group by table_num, host
  ), tot as (select table_num, sum(c) c from held group by table_num)
  select coalesce(
    (select p.table_num from plan p
       join dinner_tables d on d.num=p.table_num
       left join held h on h.table_num=p.table_num and h.host=p.host
       left join tot t on t.table_num=p.table_num
     where p.host=p_host and p.chairs-coalesce(h.c,0)>=p_n and d.chairs-coalesce(t.c,0)>=p_n
     order by p.table_num=5, p.chairs-coalesce(h.c,0)-p_n, p.table_num limit 1),
    (select d.num from dinner_tables d left join tot t on t.table_num=d.num
     where d.num<>5 and d.chairs-coalesce(t.c,0)>=p_n
     order by d.chairs-coalesce(t.c,0)-p_n, d.num limit 1))
$$;

-- a fresh row number nobody has had. Never shown: it only tells one invitation from another
create or replace function _fresh_num() returns int language plpgsql volatile set search_path=public as $$
declare n int;
begin
  loop
    n := 1000 + floor(random()*99000)::int;   -- 1000 to 99999: room for every cancelled and reassigned invitation too
    exit when not exists (select 1 from invitations where num=n);
  end loop;
  return n;
end $$;

-- make one invitation for one host, at one table and seat. With Confirm off it counts as coming from the start
drop function if exists _make(text,int,boolean,int,timestamptz);
drop function if exists _make(text,int,boolean,int,timestamptz,int[],text,text);
create or replace function _make(p_host text, p_n int, p_family boolean, p_table int, p_expires timestamptz,
  p_chairs int[] default null, p_name text default null, p_phone text default null, p_booking uuid default null, p_paper boolean default false)
  returns uuid language plpgsql volatile set search_path=public as $$
declare g uuid := gen_random_uuid(); c boolean := coalesce((select confirm from settings),true);
begin
  loop
    begin
      insert into invitations(num,token,host,grp,pos,family,table_num,expires_at,seats,chairs,name,phone,booking,paper,status,confirmed_at,att)
      values (_fresh_num(),_short_token(),p_host,g,0,p_family,p_table,p_expires,p_n,p_chairs,p_name,p_phone,p_booking,coalesce(p_paper,false),
        case when c then 'sent' else 'confirmed' end,case when c then null else now() end,case when c then null else p_n end);
      exit;
    exception when unique_violation then
      null;   -- another invitation took that number or link code at the same moment: draw again
    end;
  end loop;
  return g;
end $$;

revoke execute on function _token(), _short_token(), _holds(invitations), _held(invitations), _state(invitations), _phone(text),
  _taken(int,uuid), _pick(int,int,uuid,int), _bad_chairs(int,int[],uuid), _room(text,int,uuid), _left(hosts,uuid), _used(text,int,int),
  _usedjson(invitations,hosts), _iv(invitations), _seat(text,int,uuid), _fresh_num(), _code(invitations), _label(text,int),
  _make(text,int,boolean,int,timestamptz,int[],text,text,uuid,boolean)
  from public, anon, authenticated;

-- invitations made before seat numbers existed get them now, in the order they were made, so an older group of
-- one-person invitations sits side by side
do $$
declare r record;
begin
  for r in select i.num from invitations i where i.table_num is not null and i.chairs is null and _holds(i)
           order by i.table_num, i.family desc, array_position(array['mike','bea','mum','dad','joshua','isaac','benjamin'],i.host), i.created_at, i.pos, i.num loop
    update invitations x set chairs=_pick(x.table_num,_held(x)) where x.num=r.num;
  end loop;
end $$;
-- then each of them is an invitation of its own: one row per group, as every new invitation is. It keeps its number,
-- link, answer and seat; Michael moves them one by one
update invitations set grp=gen_random_uuid(), pos=0 where pos>0;

-- ---------- the guest: their own invitation, and Confirm (how many of the seats, for a household) ----------
-- a cancelled invitation says so, with the first name and number of the host who invited them, so they can call
create or replace function guest_get(p_token text) returns json language sql stable security definer set search_path=public as $$
  select case when i.status='cancelled' then json_build_object('status','cancelled','host',h.name,'host_phone',_phone(h.phone))
    else json_build_object('num',i.num,'code',_code(i),'status',_state(i),'seats',i.seats,'att',i.att,'confirm_by',i.expires_at,
      'confirm',coalesce((select confirm from settings),true)) end
  from invitations i join hosts h on h.key=i.host where i.token=p_token
$$;

-- a household that confirms fewer than its seats keeps the first of its seat numbers; the rest go back to the host
drop function if exists guest_confirm(text);
create or replace function guest_confirm(p_token text, p_count int default null) returns json language plpgsql security definer set search_path=public as $$
declare i invitations; v_att int;
begin
  select * into i from invitations where token=p_token and status<>'cancelled' for update;
  if not found then return json_build_object('error','not_found'); end if;
  if i.status='sent' and now()<=i.expires_at then
    v_att := least(i.seats,greatest(1,coalesce(p_count,i.seats)));
    update invitations set status='confirmed', confirmed_at=now(), att=v_att, chairs=i.chairs[1:v_att]
    where num=i.num returning * into i;
  end if;
  return json_build_object('num',i.num,'code',_code(i),'status',_state(i),'seats',i.seats,'att',i.att);
end $$;

-- ---------- a host: their page, Invite at a table, the phone check, Edit only, Reassign, Cancel ----------
create or replace function host_get(p_token text) returns json language plpgsql stable security definer set search_path=public as $$
declare h hosts;
begin
  select * into h from hosts where token=p_token;
  if not found then return json_build_object('error','not_found'); end if;
  return json_build_object(
    'key',h.key,'name',h.name,'role',h.role,'seats',h.seats,
    'own',(select coalesce(json_agg(json_build_object('num',num,'token',token,'own',own,'kids',kids,'seats',seats) order by created_at),'[]'::json) from invitations where host=h.key and family and status<>'cancelled'),
    'confirmed',(select coalesce(sum(coalesce(att,seats)),0) from invitations i where host=h.key and not family and i.status='confirmed'),
    'waiting',(select coalesce(sum(seats),0) from invitations i where host=h.key and not family and i.status='sent' and now()<=i.expires_at));
end $$;

-- is this WhatsApp number free for this table? Checked as the host types it, before they send
drop function if exists host_phone(text,text,int);
create or replace function host_phone(p_token text, p_phone text, p_skip int default null, p_table int default null) returns json language plpgsql stable security definer set search_path=public as $$
declare h hosts; v text := _phone(p_phone); u invitations;
begin
  select * into h from hosts where token=p_token;
  if not found then return json_build_object('error','not_found'); end if;
  if v is null then return json_build_object('valid',false); end if;
  u := _used(v,p_skip,p_table);
  if u.num is null then return json_build_object('valid',true,'phone',v); end if;
  return json_build_object('valid',true,'phone',v,'used',_usedjson(u,h));
end $$;

-- a booking at the table and seats the host chose: one name (a person, a family, a team) and a number of seats makes
-- that many invitations, each for one seat with its own code and link. p_paper: they go on printed cards, with the
-- codes written on them, so a number is not needed. Without a table (an older page), the best table is found
drop function if exists host_invite(text,int);
drop function if exists host_invite(text,int,int,int[],text,text);
create or replace function host_invite(p_token text, p_count int default null, p_table int default null, p_chairs int[] default null,
  p_name text default null, p_phone text default null, p_paper boolean default false) returns json language plpgsql security definer set search_path=public as $$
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
    if u.num is not null then return json_build_object('error','used','used',_usedjson(u,h)); end if;
  end if;
  v_exp := case when now()<=s.deadline then s.deadline else s.late_deadline end;
  v_name := _label(nullif(left(btrim(coalesce(p_name,'')),60),''),n);
  for k in 1..n loop
    g := _make(h.key,1,false,t,v_exp,case when ch is null then null else array[ch[k]] end,v_name,v_phone,b,p_paper);
  end loop;
  return json_build_object('booking',b,'grp',g,'confirm_by',v_exp,'confirm',s.confirm,
    'invitations',(select json_agg(_iv(i) order by i.chairs[1], i.num) from invitations i where i.booking=b));
end $$;

-- Edit only: fix the name or number, or say it goes on a paper card after all (p_paper). Nothing is sent and the
-- code stays. An invitation is one seat: p_chairs and p_seen are an older page's way of changing how many seats one
-- invitation held, and are refused for anything but one
drop function if exists host_edit(text,int,text,text,int[]);
drop function if exists host_edit(text,int,text,text,int[],int);
create or replace function host_edit(p_token text, p_num int, p_name text, p_phone text, p_chairs int[] default null, p_seen int default null,
  p_paper boolean default null) returns json language plpgsql security definer set search_path=public as $$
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
    if u.num is not null then return json_build_object('error','used','used',_usedjson(u,h)); end if;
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
end $$;

-- Reassign: the seat goes to someone else. Their invitation has a new link, and the old link stops working. The code
-- stays with the seat, so an old message or card still shows it: at the gate that code now belongs to the new name.
-- p_paper: the new invitation goes on a printed card. p_chairs and p_seen are an older page's, as in Edit only
drop function if exists host_reassign(text,int,text,text,int[]);
drop function if exists host_reassign(text,int,text,text,int[],int);
create or replace function host_reassign(p_token text, p_num int, p_name text, p_phone text, p_chairs int[] default null, p_seen int default null,
  p_paper boolean default false) returns json language plpgsql security definer set search_path=public as $$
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
    if u.num is not null then return json_build_object('error','used','used',_usedjson(u,h)); end if;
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
end $$;

-- Cancel: the invitation's code stops working and its seats are free again
create or replace function host_cancel(p_token text, p_num int) returns json language plpgsql security definer set search_path=public as $$
declare h hosts; n int;
begin
  select * into h from hosts where token=p_token;
  if not found then return json_build_object('error','not_found'); end if;
  update invitations set status='cancelled' where num=p_num and host=h.key and not family and status<>'cancelled';
  get diagnostics n = row_count;
  return json_build_object('cancelled',n);
end $$;

-- the older page's "Didn't send it?": cancels an invitation nobody has confirmed
create or replace function host_undo(p_token text, p_grp uuid) returns json language plpgsql security definer set search_path=public as $$
declare h hosts; n int;
begin
  select * into h from hosts where token=p_token;
  if not found then return json_build_object('error','not_found'); end if;
  if exists (select 1 from invitations where grp=p_grp and host=h.key and status='confirmed') then return json_build_object('error','confirmed'); end if;
  update invitations set status='cancelled' where grp=p_grp and host=h.key and status='sent' and not family;
  get diagnostics n = row_count;
  return json_build_object('cancelled',n);
end $$;

-- everything a host's page shows: their own guests in full, and the whole room, where other hosts' invitations show
-- only as seats and counts, never their numbers, names or phones
create or replace function host_overview(p_token text) returns json language plpgsql stable security definer set search_path=public as $$
declare h hosts; s settings;
begin
  select * into h from hosts where token=p_token;
  if not found then return json_build_object('error','not_found'); end if;
  select * into s from settings;
  return json_build_object(
    'me',h.key,'deadline',s.deadline,'late_deadline',s.late_deadline,'confirm',s.confirm,'at',now(),'left',_left(h,null),
    'hosts',(select json_agg(json_build_object('key',x.key,'name',x.name,'role',x.role,'seats',x.seats,
        'own',(select coalesce(sum(seats),0) from invitations i where i.host=x.key and i.family and i.status<>'cancelled'),
        'confirmed',(select coalesce(sum(coalesce(att,seats)),0) from invitations i where i.host=x.key and not i.family and i.status='confirmed'),
        'waiting',(select coalesce(sum(seats),0) from invitations i where i.host=x.key and not i.family and i.status='sent' and now()<=i.expires_at))
      order by array_position(array['mike','bea','mum','dad','joshua','isaac','benjamin'],x.key)) from hosts x),
    'tables',(select json_agg(json_build_object('num',num,'name',name,'chairs',chairs) order by num) from dinner_tables),
    'plan',(select json_agg(json_build_object('table',table_num,'host',host,'chairs',chairs)) from plan),
    'invitations',(select coalesce(json_agg(case when i.host=h.key then _iv(i) else json_build_object('num',null,'host',i.host,'grp',i.grp,
        'family',i.family,'own',i.own,'kids',0,'status',_state(i),'table',i.table_num,'chairs',i.chairs[1:_held(i)],'seats',i.seats,'att',i.att) end
        order by i.table_num, i.created_at),'[]'::json) from invitations i where _holds(i)),
    'today',(select coalesce(sum(coalesce(att,seats)),0) from invitations i where i.status='confirmed' and not i.family and i.confirmed_at>=date_trunc('day',now())),
    'last',(select max(confirmed_at) from invitations i where i.status='confirmed' and not i.family));
end $$;

-- ---------- the gate: the whole list (kept on the phone for no-signal moments), Let in, and Undo ----------
-- The gate works table by table: each table's codes, the name booked on each, its host, and whether it is in. For
-- finding a guest by phone, each invitation carries a fingerprint of its number (sha256 of the gate's code and the
-- number) and its last four digits, never the number itself: the gate phone can match the number a guest gives, and
-- show its ending for a check, but holds nobody's number
create or replace function gate_list(p_token text) returns json language plpgsql stable security definer set search_path=public as $$
begin
  if not exists (select 1 from settings where gate_token=p_token) then return json_build_object('error','not_found'); end if;
  return json_build_object(
    'hosts',(select json_object_agg(key,json_build_object('name',name,'role',role,'phone',phone) order by array_position(array['mike','bea','mum','dad','joshua','isaac','benjamin'],key)) from hosts),
    'tables',(select json_agg(json_build_object('num',num,'name',name,'chairs',chairs) order by num) from dinner_tables),
    'plan',(select json_agg(json_build_object('table',table_num,'host',host,'chairs',chairs) order by table_num, host) from plan),
    'invitations',(select coalesce(json_agg(json_build_object('num',i.num,'code',_code(i),'host',i.host,'grp',i.grp,'booking',i.booking,'paper',i.paper,'family',i.family,'own',i.own,'kids',i.kids,
        'name',i.name,'status',_state(i),'table',i.table_num,'chairs',i.chairs[1:_held(i)],'seats',i.seats,'att',i.att,'arrived',i.arrived,'arrived_at',i.arrived_at,
        'p4',right(i.phone,4),
        'ph',case when i.phone is not null then encode(sha256(convert_to(p_token||':'||i.phone,'UTF8')),'hex') end)),'[]'::json)
      from invitations i where i.status<>'cancelled'),
    'confirm',coalesce((select confirm from settings),true),
    'at',now());
end $$;

-- let in n people on one number, never more than it confirmed. p_at: when the attendant tapped Let in, for admissions
-- saved on the phone while there was no signal. p_id: that admission's id from the phone, so sending it twice counts once
drop function if exists gate_admit(text,int[],timestamptz);
drop function if exists gate_admit(text,int,int,timestamptz);
create or replace function gate_admit(p_token text, p_num int, p_n int, p_at timestamptz default null, p_id text default null) returns json language plpgsql security definer set search_path=public as $$
declare i invitations;
begin
  if not exists (select 1 from settings where gate_token=p_token) then return json_build_object('error','not_found'); end if;
  update invitations set arrived=least(coalesce(att,seats),arrived+greatest(1,coalesce(p_n,1))),
    arrived_at=greatest(arrived_at,least(coalesce(p_at,now()),now())),
    admits=case when p_id is null then admits else array_append(admits,p_id) end
  where num=p_num and status='confirmed' and arrived<coalesce(att,seats) and (p_id is null or not p_id=any(admits))
  returning * into i;
  if not found then select * into i from invitations where num=p_num; end if;
  return json_build_object('num',i.num,'att',coalesce(i.att,i.seats),'arrived',i.arrived,'arrived_at',i.arrived_at);
end $$;

-- Undo: a code let in by mistake (the wrong line tapped) is not in after all. p_id as in Let in: sent twice, it counts once
create or replace function gate_undo(p_token text, p_num int, p_id text default null) returns json language plpgsql security definer set search_path=public as $$
declare i invitations;
begin
  if not exists (select 1 from settings where gate_token=p_token) then return json_build_object('error','not_found'); end if;
  update invitations set arrived=0, arrived_at=null,
    admits=case when p_id is null then admits else array_append(admits,p_id) end
  where num=p_num and (p_id is null or not p_id=any(admits))
  returning * into i;
  if not found then select * into i from invitations where num=p_num; end if;
  return json_build_object('num',i.num,'att',coalesce(i.att,i.seats),'arrived',i.arrived,'arrived_at',i.arrived_at);
end $$;

-- ---------- the overall view: everything, the hosts' links, and moving an invitation ----------
-- Michael's page is a host page for every host: it has each host's code (so it acts as that host, within that host's
-- seats and tables) and each invitation's link code (so it can send the invitation again)
create or replace function admin_get(p_token text) returns json language plpgsql stable security definer set search_path=public as $$
declare s settings;
begin
  select * into s from settings;
  if s.admin_token is distinct from p_token then return json_build_object('error','not_found'); end if;
  return json_build_object(
    'deadline',s.deadline,'late_deadline',s.late_deadline,'confirm',s.confirm,'at',now(),'gate_token',s.gate_token,
    'hosts',(select json_agg(json_build_object('key',key,'name',name,'role',role,'seats',seats,'token',token,'phone',phone) order by array_position(array['mike','bea','mum','dad','joshua','isaac','benjamin'],key)) from hosts),
    'tables',(select json_agg(json_build_object('num',num,'name',name,'chairs',chairs) order by num) from dinner_tables),
    'plan',(select json_agg(json_build_object('table',table_num,'host',host,'chairs',chairs) order by table_num, host) from plan),
    'invitations',(select coalesce(json_agg(json_build_object('num',i.num,'code',_code(i),'token',i.token,'host',i.host,'grp',i.grp,'booking',i.booking,'paper',i.paper,'family',i.family,'own',i.own,'kids',i.kids,
        'name',i.name,'phone',i.phone,'status',_state(i),'table',i.table_num,'chairs',i.chairs[1:_held(i)],'seats',i.seats,'att',i.att,'arrived',i.arrived,
        'created_at',i.created_at,'confirmed_at',i.confirmed_at,'arrived_at',i.arrived_at,'confirm_by',i.expires_at)
        order by i.table_num, i.created_at),'[]'::json)
      from invitations i where i.status<>'cancelled'));
end $$;

-- move an invitation to another table: side by side with its family where the table allows. Its family moves with
-- it: the invitations of the same booking, and those sent to the same number, at the same table (one number, one
-- table), in the order of their seats. A move changes each one's code (the code is the seat and the table): the page
-- says so, and they are sent again or their cards rewritten
drop function if exists admin_move(text,uuid,int);
create or replace function admin_move(p_token text, p_grp uuid, p_table int, p_chairs int[] default null) returns json language plpgsql security definer set search_path=public as $$
declare i invitations; x invitations; gs uuid[]; n int; ch int[]; e text; k int := 0; v_phone text; v_table int; v_booking uuid;
begin
  if not exists (select 1 from settings where admin_token=p_token) then return json_build_object('error','not_found'); end if;
  select * into i from invitations y where y.grp=p_grp and _holds(y) order by y.created_at limit 1;
  if not found then return json_build_object('error','not_found'); end if;
  if not exists (select 1 from dinner_tables where num=p_table) then return json_build_object('error','table'); end if;
  v_phone := i.phone; v_table := i.table_num; v_booking := i.booking;
  if v_phone is not null then perform pg_advisory_xact_lock(hashtext(v_phone)); end if;   -- the number, the table, then the rows: the order every function keeps
  perform pg_advisory_xact_lock(4242,p_table);
  -- the invitation and its family, locked, then looked at again: a change that was in progress is done by now
  perform 1 from invitations y where _holds(y) and (y.grp=p_grp or (((v_phone is not null and y.phone=v_phone) or (v_booking is not null and y.booking=v_booking)) and y.table_num is not distinct from v_table and p_table is distinct from v_table)) for update;
  select * into i from invitations y where y.grp=p_grp and _holds(y) order by y.created_at limit 1;
  if not found or i.phone is distinct from v_phone or i.table_num is distinct from v_table then return json_build_object('error','gone'); end if;
  select array_agg(y.grp order by y.chairs[1], y.created_at, y.num), sum(_held(y)) into gs, n from invitations y
  where _holds(y) and (y.grp=p_grp or (((v_phone is not null and y.phone=v_phone) or (v_booking is not null and y.booking=v_booking)) and y.table_num is not distinct from v_table and p_table is distinct from v_table));
  if p_chairs is not null then p_chairs := array(select unnest(p_chairs)); end if;
  if p_chairs is null then
    ch := _pick(p_table,n,p_grp);
    if ch is null then return json_build_object('error','full','free',(select d.chairs from dinner_tables d where d.num=p_table)-cardinality(_taken(p_table,p_grp))); end if;
  else
    e := coalesce(_bad_chairs(p_table,p_chairs,p_grp),case when cardinality(p_chairs)<>n then 'count' end);
    if e is not null then return json_build_object('error',e); end if;
    ch := p_chairs;
  end if;
  for x in select y.* from invitations y where y.grp=any(gs) and _holds(y) order by array_position(gs,y.grp), y.num loop
    update invitations set table_num=p_table, chairs=ch[k+1:k+_held(x)] where num=x.num;
    k := k+_held(x);
  end loop;
  return json_build_object('moved',n,'table',p_table,'chairs',ch,'nums',(select json_agg(num order by num) from invitations where grp=any(gs) and status<>'cancelled'),
    'codes',(select json_agg(_code(y) order by y.chairs[1]) from invitations y where y.grp=any(gs) and y.status<>'cancelled'));
end $$;

-- the web may call these, and only these. They run as the database owner (security definer) on purpose: the tables
-- themselves stay closed, and each function checks the code in the link before it reads or changes anything
revoke execute on function guest_get(text), guest_confirm(text,int), host_get(text), host_phone(text,text,int,int),
  host_invite(text,int,int,int[],text,text,boolean), host_edit(text,int,text,text,int[],int,boolean), host_reassign(text,int,text,text,int[],int,boolean), host_cancel(text,int),
  host_undo(text,uuid), host_overview(text), gate_list(text), gate_admit(text,int,int,timestamptz,text), gate_undo(text,int,text), admin_get(text), admin_move(text,uuid,int,int[]) from public;
grant execute on function guest_get(text), guest_confirm(text,int), host_get(text), host_phone(text,text,int,int),
  host_invite(text,int,int,int[],text,text,boolean), host_edit(text,int,text,text,int[],int,boolean), host_reassign(text,int,text,text,int[],int,boolean), host_cancel(text,int),
  host_undo(text,uuid), host_overview(text), gate_list(text), gate_admit(text,int,int,timestamptz,text), gate_undo(text,int,text), admin_get(text), admin_move(text,uuid,int,int[]) to anon, authenticated;

-- ---------- one seat per invitation: an invitation that held several seats becomes one invitation per seat ----------
-- The first seat keeps the invitation's own link; each further seat gets an invitation of its own, with the same name,
-- number and answer, in the same booking. Safe to run again: afterwards nothing holds more than one seat
-- >>> split
do $$
declare r invitations; k int; b uuid; held int;
begin
  for r in select * from invitations i where i.status<>'cancelled' and cardinality(i.chairs)>1 order by i.num loop
    b := coalesce(r.booking,gen_random_uuid());
    held := least(cardinality(r.chairs),case when r.status='confirmed' then coalesce(r.att,r.seats) else r.seats end);
    for k in 2..held loop
      loop
        begin
          insert into invitations(num,token,host,grp,pos,family,own,kids,status,expires_at,table_num,created_at,confirmed_at,arrived_at,
            seats,att,arrived,name,phone,chairs,booking,paper)
          values (_fresh_num(),_short_token(),r.host,gen_random_uuid(),0,r.family,case when r.family and r.own='you' then 'wife' else r.own end,0,
            r.status,r.expires_at,r.table_num,r.created_at,r.confirmed_at,case when r.arrived>=k then r.arrived_at end,
            1,case when r.status='confirmed' then 1 end,case when r.arrived>=k then 1 else 0 end,r.name,r.phone,array[r.chairs[k]],b,r.paper);
          exit;
        exception when unique_violation then
          null;   -- that row number or link code was just taken: draw again
        end;
      end loop;
    end loop;
    update invitations set seats=1, att=case when status='confirmed' then 1 else att end, arrived=least(arrived,1), chairs=chairs[1:1], booking=b where num=r.num;
  end loop;
end $$;
-- <<< split

-- >>> seeds
-- ---------- the people, the room and the family table (a new setup only: a room arranged since is left as it is) ----------
insert into settings(admin_token,gate_token) select _token(),_token() where not exists (select 1 from settings);

insert into hosts(key,name,role,seats,token)
select v.key,v.name,v.role,v.seats,_token() from (values
  ('mike','Michael',null,43),
  ('bea','Beatrice',null,37),
  ('mum','Juliana (Mum)','Mum',20),
  ('dad','Samuel (Dad)','Dad',20),
  ('joshua','Joshua',null,20),
  ('isaac','Isaac',null,20),
  ('benjamin','Benjamin',null,20)) v(key,name,role,seats)
where not exists (select 1 from hosts);

-- the tables run from the front: 1 to 4 beside the high table, left to right as the room map shows them, 17 to 20 by
-- the entrance
insert into dinner_tables(num,name) values
  (1,'Azalea'),(2,'Dahlia'),(3,'Violet'),(4,'Iris'),(5,'Sunflower'),(6,'Tulip'),(7,'Bougainvillea'),(8,'Daisy'),(9,'Gardenia'),(10,'Camellia'),
  (11,'Lavender'),(12,'Peony'),(13,'Hibiscus'),(14,'Frangipani'),(15,'Freesia'),(16,'Magnolia'),(17,'Rose'),(18,'Lily'),(19,'Jasmine'),(20,'Orchid')
on conflict (num) do nothing;

-- 180 chairs: Michael 43, Beatrice 37, and 20 each for Juliana, Samuel, Joshua, Isaac and Benjamin. Samuel (Dad) and
-- Juliana (Mum) sit side by side at table 1, with seven of Samuel's guests; table 2 is Michael's, for close
-- family, and Juliana's nine chairs are table 15. Table 7 is shared (Michael 7, Beatrice 1, Benjamin 1); table 5 is the family
-- table, with one guest chair each for Juliana and Samuel
insert into plan(table_num,host,chairs)
select v.t,v.h,v.c from (values
  (1,'dad',8),(1,'mum',1),(2,'mike',9),(3,'mum',9),(4,'mike',9),
  (5,'dad',3),(5,'mum',1),(5,'benjamin',1),(5,'joshua',2),(5,'isaac',2),(6,'bea',9),(7,'mike',7),(7,'bea',1),(7,'benjamin',1),(8,'dad',9),
  (9,'bea',9),(10,'mike',9),(11,'mike',9),(12,'bea',9),
  (13,'benjamin',9),(14,'benjamin',9),(15,'mum',9),(16,'bea',9),
  (17,'joshua',9),(18,'joshua',9),(19,'isaac',9),(20,'isaac',9)) v(t,h,c)
where not exists (select 1 from plan);

-- the family hosts' own invitations at the family table, confirmed from the start: one each, and one each for
-- Joshua's and Isaac's wives beside them. Joshua's four children come in with him, Michael's three with Isaac's wife
do $$
declare g uuid; s settings;
begin
  select * into s from settings;
  if not exists (select 1 from invitations where family) then
    g := _make('mum',1,true,1,s.deadline,array[9]);   -- Juliana (Mum) beside Samuel (Dad), at table 1
    g := _make('dad',1,true,1,s.deadline,array[1]);
    g := _make('joshua',1,true,5,s.deadline,_pick(5,1));
    update invitations set kids=4 where grp=g;
    g := _make('joshua',1,true,5,s.deadline,_pick(5,1));
    update invitations set own='wife' where grp=g;
    g := _make('isaac',1,true,5,s.deadline,_pick(5,1));
    g := _make('isaac',1,true,5,s.deadline,_pick(5,1));
    update invitations set own='wife', kids=3 where grp=g;
    g := _make('benjamin',1,true,5,s.deadline,_pick(5,1));
    update invitations set own='you' where family and own is null;
    update invitations set status='confirmed', confirmed_at=now(), att=seats where family and status='sent';
  end if;
end $$;
-- <<< seeds

-- Michael's overall view: open this link and keep it to yourself. Each host's link, and the gate's, are inside it
select 'https://mashiteye.github.io/mibea26-dinner/admin.html?k='||admin_token as your_overall_view_link from settings;
