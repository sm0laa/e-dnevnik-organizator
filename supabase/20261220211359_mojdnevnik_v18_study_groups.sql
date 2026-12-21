-- MojDnevnik 1.8. Izvršiti nakon privatnih dnevnika iz verzije 1.4.
-- Promjene za Realtime sadrže samo vlastiti identifikator i signal za ponovno čitanje.
create table public.mojdnevnik_signal (
 vlasnik uuid primary key references auth.users(id) on delete cascade,
 oznaka uuid not null default gen_random_uuid(), podrucje text not null
);
alter table public.mojdnevnik_signal enable row level security;
revoke all on public.mojdnevnik_signal from public,anon,authenticated;
grant select on public.mojdnevnik_signal to authenticated;
create policy "Vlastite obavijesti" on public.mojdnevnik_signal for select to authenticated
 using (vlasnik=(select mojdnevnik_private.potvrdeni_korisnik()));
do $$ begin
 if exists(select from pg_publication where pubname='supabase_realtime') then
  alter publication supabase_realtime add table public.mojdnevnik_signal;
 end if;
end $$;

create table mojdnevnik_private.ekipa (
 u uuid primary key references auth.users(id) on delete cascade, tag uuid unique not null default gen_random_uuid(),
 code text unique not null default upper(left(replace(gen_random_uuid()::text,'-',''),16)),
 nick text not null check(length(btrim(nick)) between 2 and 28), joined timestamptz not null default now()
);
create table mojdnevnik_private.veze (
 sender uuid references mojdnevnik_private.ekipa(u) on delete cascade, recipient uuid references mojdnevnik_private.ekipa(u) on delete cascade,
 ok boolean not null default false, created timestamptz not null default now(),primary key(sender,recipient),check(sender<>recipient)
);
create unique index par on mojdnevnik_private.veze(least(sender,recipient),greatest(sender,recipient));
create index veze_recipient on mojdnevnik_private.veze(recipient);
create table mojdnevnik_private.sobe (
 id uuid primary key default gen_random_uuid(), owner_id uuid not null references mojdnevnik_private.ekipa(u) on delete cascade,
 title text not null check(length(btrim(title)) between 1 and 42), schedule jsonb not null default '[]',
 started timestamptz, until_at timestamptz, created timestamptz not null default now()
);
create index vlasnik_sobe on mojdnevnik_private.sobe(owner_id);
create table mojdnevnik_private.clanovi (
 room uuid references mojdnevnik_private.sobe(id) on delete cascade,
 member_id uuid references mojdnevnik_private.ekipa(u) on delete cascade, ok boolean not null default false,
 score integer, week date, primary key(room,member_id)
);
create index clan_sobe on mojdnevnik_private.clanovi(member_id);
create table mojdnevnik_private.posiljke (
 id uuid primary key default gen_random_uuid(),sender uuid not null references mojdnevnik_private.ekipa(u) on delete cascade,
 recipient uuid not null references mojdnevnik_private.ekipa(u) on delete cascade,
 kind text not null check(kind in ('cards','quiz','task')), title text not null check(length(btrim(title)) between 1 and 160),
 items jsonb not null, created timestamptz not null default now()
);
create index prima on mojdnevnik_private.posiljke(recipient);
create index salje on mojdnevnik_private.posiljke(sender);
create table mojdnevnik_private.povijest (
 u uuid not null references auth.users(id) on delete cascade, id uuid primary key default gen_random_uuid(),
 created timestamptz not null default clock_timestamp(), manual boolean not null, doc text not null
);
create index kopije on mojdnevnik_private.povijest(u,created desc);
do $$ declare t text; begin
 foreach t in array array['ekipa','veze','sobe','clanovi','posiljke','povijest'] loop
  execute format('alter table mojdnevnik_private.%I enable row level security',t);
  execute format('revoke all on mojdnevnik_private.%I from public, anon, authenticated',t);
 end loop;
end $$;

create function mojdnevnik_private.javi(person uuid,area text)
returns void language sql set search_path='' as $$
 insert into public.mojdnevnik_signal(vlasnik,podrucje) values(person,area)
 on conflict (vlasnik) do update set oznaka=gen_random_uuid(),podrucje=excluded.podrucje;
$$;
create function mojdnevnik_private.kopiraj(person uuid,payload text,requested boolean)
returns void language plpgsql set search_path='' as $$
begin
 if payload is null or (not requested and exists(select from mojdnevnik_private.povijest where u=person and not manual and created>now()-interval '30 minutes')) then return; end if;
 insert into mojdnevnik_private.povijest(u,doc,manual) values(person,payload,requested);
 delete from mojdnevnik_private.povijest where u=person and id in (
  select id from mojdnevnik_private.povijest where u=person and manual=requested order by created desc offset 5
 );
end $$;
create function mojdnevnik_private.promjena()
returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='DELETE' then
  delete from mojdnevnik_private.povijest where u=old.vlasnik;
  if exists(select from auth.users where id=old.vlasnik) then perform mojdnevnik_private.javi(old.vlasnik,'diary'); end if;
 else
  if tg_op='UPDATE' and old.sadrzaj is distinct from new.sadrzaj then
   perform mojdnevnik_private.kopiraj(new.vlasnik,old.sadrzaj,false);
  end if;
  perform mojdnevnik_private.javi(new.vlasnik,'diary');
 end if;
 return null;
end $$;
revoke all on function mojdnevnik_private.javi(uuid,text),mojdnevnik_private.kopiraj(uuid,text,boolean),mojdnevnik_private.promjena() from public,anon,authenticated;
create trigger promjena_dnevnika after insert or update or delete on public.mojdnevnik_dnevnici
 for each row execute function mojdnevnik_private.promjena();

-- Jedino privatno sučelje. Identitet i primatelj određuju se iz potvrđene sesije i članstva.
create function mojdnevnik_private.radnja(op text, p jsonb)
returns jsonb language plpgsql security definer set search_path=pg_catalog,mojdnevnik_private,pg_temp as $$
declare
 me uuid:=mojdnevnik_private.potvrdeni_korisnik();
 other_id uuid; rid uuid; host_id uuid; j jsonb; outbox jsonb; data text; minutes int;
 people uuid[]:=array[]::uuid[]; x uuid; n text:=btrim(p->>'name'); kind8 text:=p->>'kind';
 monday8 date:=date_trunc('week',now() at time zone 'Europe/Zagreb')::date;
begin
 if me is null then raise insufficient_privilege; end if;
 if op is null or p is null or jsonb_typeof(p)<>'object' or octet_length(p::text)>90000 then return '{"err":"input"}'; end if;
 if op='status' then
  return jsonb_build_object('rev',(select verzija from public.mojdnevnik_dnevnici where vlasnik=me),'pulse',(select oznaka from public.mojdnevnik_signal where vlasnik=me),'clock',now());
 elsif op='devices' then
  return jsonb_build_object('devices',coalesce((select jsonb_agg(jsonb_build_object('current',s.id::text=auth.jwt()->>'session_id',
    'agent',left(coalesce(s.user_agent,''),320),'start',s.created_at,'last',coalesce(s.refreshed_at,s.updated_at,s.created_at))
    order by s.created_at desc) from auth.sessions s where s.user_id=me and (s.not_after is null or s.not_after>now())),'[]'));
 elsif op in ('backups','backup','forget','read','purge') then
  perform pg_advisory_xact_lock(hashtextextended(me::text,0));
  if op='read' then
   return jsonb_build_object('doc',(select doc from povijest where u=me and id=(p->>'id')::uuid));
  elsif op='backup' then
   select sadrzaj into data from public.mojdnevnik_dnevnici where vlasnik=me and verzija=(p->>'rev')::uuid;
   if data is null then return '{"err":"changed"}'; end if;
   perform kopiraj(me,data,true);
  elsif op='forget' then delete from povijest where u=me and id=(p->>'id')::uuid;
  elsif op='purge' then delete from povijest where u=me;
  end if;
  return jsonb_build_object('copies',coalesce((select jsonb_agg(jsonb_build_object('id',id,'date',created,'manual',manual,'size',octet_length(doc)) order by created desc) from povijest where u=me),'[]'));
 end if;
 if op<>'get' then perform pg_advisory_xact_lock(hashtextextended(me::text,1)); end if;
 if op='join' then
  if n is null or length(n) not between 2 and 28 or n ~ '[[:cntrl:]@]' then return '{"err":"nick"}'; end if;
  insert into ekipa(u,nick) values(me,n) on conflict(u) do update set nick=excluded.nick;
 elsif not exists(select from ekipa where u=me) then return '{"profile":null}';
 elsif op='rotate' then update ekipa set code=upper(left(replace(gen_random_uuid()::text,'-',''),16)) where u=me;
 elsif op='request' then
  select u into other_id from ekipa where code=upper(btrim(p->>'code')) and u<>me;
  if other_id is null then return '{"err":"code"}'; end if;
  if (select count(*) from veze where sender=me or recipient=me)>=80 or (select count(*) from veze where recipient=other_id and not ok)>=30 then return '{"err":"limit"}'; end if;
  insert into veze(sender,recipient) values(me,other_id) on conflict do nothing;
  if not found then return '{"err":"exists"}'; end if;
  people:=array[other_id];
 elsif op in ('accept','unlink','send','invite','kick') then
  select u into other_id from ekipa where tag=(p->>'friend')::uuid and u<>me;
  if other_id is null then return '{"err":"missing"}'; end if;
  people:=array[other_id];
  if op='accept' then
   update veze set ok=true where sender=other_id and recipient=me and not ok;
   if not found then return '{"err":"missing"}'; end if;
  elsif op='unlink' then
   delete from veze where (sender=me and recipient=other_id) or (sender=other_id and recipient=me);
   if not found then return '{"err":"missing"}'; end if;
   delete from posiljke where (sender=me and recipient=other_id) or (sender=other_id and recipient=me);
   delete from clanovi c using sobe s where s.id=c.room and ((c.member_id=me and s.owner_id=other_id) or (c.member_id=other_id and s.owner_id=me));
  elsif op='kick' then
   delete from clanovi c using sobe s where c.room=s.id and s.owner_id=me and s.id=(p->>'room')::uuid and c.member_id=other_id;
   if not found then return '{"err":"missing"}'; end if;
  else
   if not exists(select from veze where ok and ((sender=me and recipient=other_id) or (recipient=me and sender=other_id))) then return '{"err":"friends"}'; end if;
   if op='invite' then
    rid:=(p->>'room')::uuid;
    if not exists(select from sobe where id=rid and owner_id=me) then return '{"err":"owner"}'; end if;
    if (select count(*) from clanovi where room=rid)>=40 then return '{"err":"limit"}'; end if;
    insert into clanovi(room,member_id) values(rid,other_id) on conflict do nothing;
    if not found then return '{"err":"exists"}'; end if;
   else
    if n is null or length(n) not between 1 and 160 or kind8 is null or kind8 not in ('task','cards','quiz') then return '{"err":"input"}'; end if;
    j:=case when kind8='task' then '[]'::jsonb else p->'items' end;
    if j is null or jsonb_typeof(j)<>'array' or jsonb_array_length(j)>60 or octet_length(j::text)>48000 then return '{"err":"limit"}'; end if;
    if kind8<>'task' and (jsonb_array_length(j)<(case when kind8='quiz' then 2 else 1 end) or exists(
      select from jsonb_array_elements(j) v where jsonb_typeof(v->'q') is distinct from 'string' or jsonb_typeof(v->'a') is distinct from 'string'
      or length(btrim(v->>'q')) not between 1 and 420 or length(btrim(v->>'a')) not between 1 and 1800)) then return '{"err":"input"}'; end if;
    delete from posiljke where created<now()-interval '30 days' and (sender=me or recipient=me);
    if (select count(*) from posiljke where sender=me and recipient=other_id)>=10 or (select count(*) from posiljke where recipient=other_id)>=40 or (select count(*) from posiljke where sender=me)>=60 then return '{"err":"limit"}'; end if;
    insert into posiljke(sender,recipient,kind,title,items) values(me,other_id,kind8,n,
     coalesce((select jsonb_agg(jsonb_build_object('q',v->>'q','a',v->>'a')) from jsonb_array_elements(j) v),'[]'));
   end if;
  end if;
 elsif op='dismiss' then
  delete from posiljke where id=(p->>'id')::uuid and recipient=me;
 elsif op='create' then
  if n is null or length(n) not between 1 and 42 then return '{"err":"input"}'; end if;
  if (select count(*) from clanovi where member_id=me and ok)>=15 then return '{"err":"limit"}'; end if;
  insert into sobe(owner_id,title) values(me,n) returning id into rid;
  insert into clanovi(room,member_id,ok) values(rid,me,true);

 elsif op in ('enter','leave','timer','stop','plan','score') then
  rid:=(p->>'room')::uuid;
  select s.owner_id into host_id from sobe s join clanovi c on c.room=s.id where s.id=rid and c.member_id=me and (c.ok or op in ('enter','leave')) for update of s;
  if host_id is null then return '{"err":"missing"}'; end if;
  select array_agg(member_id order by member_id) into people from clanovi where room=rid and member_id<>me;
  if op='enter' then
   if (select count(*) from clanovi where member_id=me and ok)>=15 then return '{"err":"limit"}'; end if;
   update clanovi set ok=true where room=rid and member_id=me;
  elsif op='leave' then
   if me=host_id then delete from sobe where id=rid; else delete from clanovi where room=rid and member_id=me; end if;
  elsif op='score' then
   minutes:=null;
   if p->>'opt'='true' then
    select sadrzaj into data from public.mojdnevnik_dnevnici where vlasnik=me;
    if data is null or data::jsonb->>'demo' is distinct from 'false' then return '{"err":"demo"}'; end if;
    select least(10080,coalesce(sum((v->>'min')::numeric),0))::int into minutes from jsonb_array_elements(data::jsonb->'focus') v
     where v->>'date' between monday8::text and (now() at time zone 'Europe/Zagreb')::date::text and v->>'min' ~ '^[0-9]{1,3}$';
   end if;
   update clanovi set score=minutes,week=monday8 where room=rid and member_id=me;
  elsif host_id<>me then return '{"err":"owner"}';
  elsif op='timer' then
   minutes:=(p->>'minutes')::int;
   if minutes is null or minutes not in (5,10,15,20,25,30,45,60) then return '{"err":"input"}'; end if;
   update sobe set started=now(),until_at=now()+make_interval(mins=>minutes) where id=rid;
  elsif op='stop' then update sobe set started=null,until_at=null where id=rid;
  else
   j:=p->'lessons';
   if j is null or jsonb_typeof(j)<>'array' or jsonb_array_length(j)>110 or octet_length(j::text)>26000 then return '{"err":"limit"}'; end if;
   if exists(select from jsonb_array_elements(j) v where not coalesce(
     v->>'day' ~ '^[0-6]$' and v->>'week' in ('A','B','*') and length(btrim(v->>'name')) between 1 and 90
     and v->>'from' ~ '^[0-9]{1,4}$' and v->>'to' ~ '^[0-9]{1,4}$' and (v->>'from')::int < (v->>'to')::int and (v->>'to')::int<1440,false)) then return '{"err":"input"}'; end if;
   update sobe set schedule=coalesce((select jsonb_agg(jsonb_build_object('name',v->>'name','day',(v->>'day')::int,'week',v->>'week','from',(v->>'from')::int,'to',(v->>'to')::int)) from jsonb_array_elements(j) v),'[]') where id=rid;
  end if;
 elsif op='quit' then
  select array_agg(distinct peer) into people from (select case when sender=me then recipient else sender end as peer from veze where sender=me or recipient=me) z;
  delete from ekipa where u=me;
  for x in select distinct a from unnest(array_append(people,me)) a order by a loop perform javi(x,'team'); end loop;
  return '{"profile":null}';
 elsif op<>'get' then return '{"err":"input"}';
 end if;
 if op<>'get' then
  for x in select distinct a from unnest(array_append(people,me)) a order by a loop perform javi(x,'team'); end loop;
 end if;
 select jsonb_build_object(
 'clock',now(),'profile',jsonb_build_object('name',e.nick,'code',e.code,'tag',e.tag),
 'friends',coalesce((select jsonb_agg(jsonb_build_object('tag',q.tag,'name',q.nick,'state',case when v.ok then 'yes' when v.sender=me then 'out' else 'in' end) order by q.nick)
   from veze v join ekipa q on q.u=case when v.sender=me then v.recipient else v.sender end where v.sender=me or v.recipient=me),'[]'),
 'mail',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'from',q.nick,'kind',m.kind,'name',m.title,'items',m.items,'date',m.created) order by m.created desc)
   from posiljke m join ekipa q on q.u=m.sender where m.recipient=me and m.created>now()-interval '30 days'),'[]'),
 'rooms',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'name',s.title,'owner',s.owner_id=me,'host',q.nick,'inside',c.ok,
 'lessons',case when c.ok then s.schedule end,'started',case when c.ok then s.started end,'end',case when c.ok then s.until_at end,
 'members',case when c.ok then (select jsonb_agg(jsonb_build_object('tag',k.tag,'name',k.nick,'inside',h.ok,'score',case when h.week=monday8 then h.score end) order by k.nick)
    from clanovi h join ekipa k on h.member_id=k.u where h.room=s.id and (h.ok or s.owner_id=me)) end) order by s.created desc)
    from clanovi c join sobe s on c.room=s.id join ekipa q on q.u=s.owner_id where c.member_id=me),'[]')
 ) into outbox from ekipa e where e.u=me;
 return outbox;
end $$;
revoke all on function mojdnevnik_private.radnja(text,jsonb) from public,anon,authenticated;
grant execute on function mojdnevnik_private.radnja(text,jsonb) to authenticated;
create function public.mojdnevnik_18(op text,p jsonb default '{}')
 returns jsonb language sql security invoker set search_path='' as $$
 select mojdnevnik_private.radnja(op,p)
$$;
revoke all on function public.mojdnevnik_18(text,jsonb) from public,anon,authenticated;
grant execute on function public.mojdnevnik_18(text,jsonb) to authenticated;
notify pgrst,'reload schema';
