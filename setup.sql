-- =====================================================================
--  ระบบแข่งขันงานศิลปหัตถกรรมนักเรียน ระดับกลุ่มเครือข่าย — Supabase
--  วิธีใช้: Supabase > SQL Editor > New query > วางทั้งไฟล์ > Run
--  รันซ้ำได้ ข้อมูลเดิมไม่หาย (ใช้อัปเดตเวอร์ชันได้ด้วย)
--  ผู้ดูแลระบบเริ่มต้น: admin / admin1234  (เปลี่ยนรหัสทันทีหลังเข้าสู่ระบบ)
-- =====================================================================

create extension if not exists pgcrypto with schema extensions;
create schema if not exists app;
revoke all on schema app from public;

create or replace function app.new_id() returns text language sql volatile as
$$ select replace(gen_random_uuid()::text, '-', '') $$;
create or replace function app.now_local() returns timestamp language sql stable as
$$ select (now() at time zone 'Asia/Bangkok') $$;
create or replace function app.now_text() returns text language sql stable as
$$ select to_char(now() at time zone 'Asia/Bangkok', 'YYYY-MM-DD"T"HH24:MI:SS') $$;

-- ---------------- tables ----------------
create table if not exists app.settings (key text primary key, value text not null default '');
create table if not exists app.users (
  id text primary key default app.new_id(), username text not null unique, "passHash" text not null,
  role text not null default 'school', "schoolId" text default '', name text default '', active text default 'TRUE',
  "createdAt" text default app.now_text());
create table if not exists app.sessions (token text primary key, "userId" text not null, expires timestamptz not null);
create table if not exists app.schools (
  id text primary key default app.new_id(), name text default '', district text default '', director text default '',
  phone text default '', email text default '');
create table if not exists app.competitions (
  id text primary key default app.new_id(), code text default '', category text default '', name text default '', level text default '',
  "maxStudents" text default '1', "maxTeachers" text default '1', "teamsPerSchool" text default '1',
  date text default '', "timeStart" text default '', "timeEnd" text default '', "venueId" text default '', room text default '',
  "resultPublished" text default 'FALSE', note text default '');
create table if not exists app.venues (
  id text primary key default app.new_id(), name text default '', address text default '', "mapQuery" text default '', phone text default '');
create table if not exists app.registrations (
  id text primary key default app.new_id(), "competitionId" text not null, "schoolId" text not null,
  students jsonb not null default '[]', teachers jsonb not null default '[]', score text default '',
  "createdAt" text default app.now_text(), "updatedAt" text default app.now_text());
create table if not exists app.judges (
  id text primary key default app.new_id(), "competitionId" text default '', prefix text default '', name text default '',
  position text default '', org text default '', role text default '');
create table if not exists app.news (
  id text primary key default app.new_id(), title text default '', body text default '', image text default '', date text default '', pinned text default 'FALSE');
create table if not exists app.documents (
  id text primary key default app.new_id(), title text default '', url text default '', category text default '', date text default '');
create table if not exists app.timeline (
  id text primary key default app.new_id(), "dateStart" text default '', "dateEnd" text default '', title text default '', detail text default '', highlight text default 'FALSE');
create index if not exists registrations_comp on app.registrations ("competitionId");
create index if not exists registrations_school on app.registrations ("schoolId");

-- Row Level Security on, with no policies: nobody can touch the tables directly, only through public.api()
do $$ declare t text; begin
  foreach t in array array['settings','users','sessions','schools','competitions','venues','registrations','judges','news','documents','timeline'] loop
    execute format('alter table app.%I enable row level security', t);
  end loop;
end $$;

insert into app.settings(key, value) values
 ('eventTitle','งานศิลปหัตถกรรมนักเรียน ครั้งที่ 74'),
 ('networkName','กลุ่มเครือข่ายพัฒนาคุณภาพการศึกษา'),
 ('orgName','สำนักงานเขตพื้นที่การศึกษาประถมศึกษา'),
 ('academicYear','2569'),
 ('slogan','ร้อยหัตถศิลป์ถิ่นชาติพันธุ์ สร้างสรรค์คุณค่า รักษาวัฒนธรรม'),
 ('regStart',''),('regEnd',''),('regOpen','TRUE'),
 ('popupEnabled','TRUE'),('popupTitle','เปิดระบบลงทะเบียนแข่งขัน'),
 ('popupText','ขอให้ทุกโรงเรียนดำเนินการลงทะเบียนให้เรียบร้อยก่อนปิดระบบ และตรวจสอบชื่อ-สกุลนักเรียนให้ถูกต้อง เพราะจะใช้พิมพ์เกียรติบัตร'),
 ('certOpen','FALSE'),('certSigner1Name',''),('certSigner1Title','ประธานกลุ่มเครือข่าย'),
 ('certSigner2Name',''),('certSigner2Title','ผู้อำนวยการสำนักงานเขตพื้นที่การศึกษา'),
 ('contactName',''),('contactPhone',''),('heroImage',''),
 ('about','ระบบบริหารจัดการการแข่งขันงานศิลปหัตถกรรมนักเรียนระดับกลุ่มเครือข่าย ตั้งแต่การลงทะเบียน จัดตารางแข่งขัน แต่งตั้งกรรมการ บันทึกคะแนน ประกาศผล จนถึงพิมพ์เกียรติบัตร'),
 ('pdpaText','เว็บไซต์นี้เก็บข้อมูลชื่อ-สกุลของนักเรียน ครู และกรรมการ เพื่อใช้ในการจัดการแข่งขันและออกเกียรติบัตรเท่านั้น ตาม พ.ร.บ.คุ้มครองข้อมูลส่วนบุคคล พ.ศ. 2562')
on conflict (key) do nothing;

insert into app.users(username, "passHash", role, name)
select 'admin', extensions.crypt('admin1234', extensions.gen_salt('bf', 8)), 'admin', 'ผู้ดูแลระบบ'
where not exists (select 1 from app.users where role = 'admin');

-- ---------------- helpers ----------------
create or replace function app.fail(msg text) returns void language plpgsql as
$$ begin raise exception using errcode = 'P0001', message = msg; end $$;
create or replace function app.is_true(v text) returns boolean language sql immutable as
$$ select upper(coalesce(v, '')) in ('TRUE', '1') $$;
create or replace function app.num(v text, d numeric) returns numeric language sql immutable as
$$ select case when v ~ '^\s*-?[0-9]+(\.[0-9]+)?\s*$' then trim(v)::numeric else d end $$;
create or replace function app.code_key(v text) returns text language sql immutable as
$$ select lpad(coalesce(substring(coalesce(v,'') from '^[0-9]+'), '999999999'), 9, '0') || coalesce(v, '') $$;
create or replace function app.person_name(p jsonb) returns text language sql immutable as
$$ select trim(coalesce(p->>'prefix','') || coalesce(p->>'first','') || ' ' || coalesce(p->>'last','')) $$;
create or replace function app.names(arr jsonb) returns jsonb language sql immutable as
$$ select coalesce(jsonb_agg(app.person_name(p)), '[]'::jsonb) from jsonb_array_elements(coalesce(arr,'[]'::jsonb)) p $$;

create or replace function app.settings_json() returns jsonb language sql stable as
$$ select coalesce(jsonb_object_agg(key, value), '{}'::jsonb) from app.settings $$;

create or replace function app.reg_status() returns jsonb language plpgsql stable as $$
declare s jsonb := app.settings_json(); n timestamp := app.now_local();
begin
  if not app.is_true(s->>'regOpen') then return jsonb_build_object('open', false, 'reason', 'ระบบลงทะเบียนปิดอยู่'); end if;
  if coalesce(s->>'regStart','') <> '' and n < (s->>'regStart')::timestamp then return jsonb_build_object('open', false, 'reason', 'ยังไม่ถึงเวลาเปิดลงทะเบียน'); end if;
  if coalesce(s->>'regEnd','') <> '' and n > (s->>'regEnd')::timestamp then return jsonb_build_object('open', false, 'reason', 'หมดเวลาลงทะเบียนแล้ว'); end if;
  return jsonb_build_object('open', true, 'reason', '');
end $$;

-- ranking: equal scores share a rank (1,1,3...)
create or replace function app.results() returns table(reg_id text, score numeric, rnk int, medal text) language sql stable as $$
  select id, s, (rank() over (partition by "competitionId" order by s desc))::int,
         case when s >= 80 then 'gold' when s >= 70 then 'silver' when s >= 60 then 'bronze' else 'participation' end
  from (select id, "competitionId", trim(score)::numeric s from app.registrations
        where score ~ '^\s*[0-9]+(\.[0-9]+)?\s*$') x
$$;

create or replace function app.safe_user(u app.users) returns jsonb language sql immutable as
$$ select case when u.id is null then null else jsonb_build_object('id', u.id, 'username', u.username, 'role', u.role,
     'schoolId', coalesce(u."schoolId",''), 'name', coalesce(u.name,''), 'active', app.is_true(u.active)) end $$;

create or replace function app.require_user(p_token text, p_role text default null) returns app.users language plpgsql as $$
declare s app.sessions; u app.users;
begin
  select * into s from app.sessions where token = coalesce(p_token,'') and expires > now();
  if s.token is null then perform app.fail('กรุณาเข้าสู่ระบบใหม่อีกครั้ง'); end if;
  select * into u from app.users where id = s."userId";
  if u.id is null or not app.is_true(u.active) then perform app.fail('บัญชีนี้ถูกปิดการใช้งาน'); end if;
  if p_role = 'admin' and u.role <> 'admin' then perform app.fail('เฉพาะผู้ดูแลระบบเท่านั้น'); end if;
  update app.sessions set expires = now() + interval '12 hours' where token = s.token and expires < now() + interval '11 hours';
  return u;
end $$;

-- ---------------- public ----------------
create or replace function app.get_public() returns jsonb language plpgsql as $$
declare res jsonb;
begin
  with r as (select * from app.results()),
  comp as (select c.*, app.is_true(c."resultPublished") pub from app.competitions c),
  tm as (select g.*, coalesce(c.pub,false) pub, r.score sc, r.rnk, r.medal
         from app.registrations g left join comp c on c.id = g."competitionId" left join r on r.reg_id = g.id)
  select jsonb_build_object(
    'settings', app.settings_json(),
    'reg', app.reg_status(),
    'now', app.now_text(),
    'schools', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', name, 'district', district) order by name) from app.schools), '[]'),
    'competitions', coalesce((select jsonb_agg(jsonb_build_object(
        'id', c.id, 'code', c.code, 'category', c.category, 'name', c.name, 'level', c.level,
        'maxStudents', app.num(c."maxStudents",1), 'maxTeachers', app.num(c."maxTeachers",1), 'teamsPerSchool', app.num(c."teamsPerSchool",1),
        'date', c.date, 'timeStart', c."timeStart", 'timeEnd', c."timeEnd", 'venueId', c."venueId", 'room', c.room,
        'resultPublished', c.pub, 'note', c.note,
        'teamCount', (select count(*) from app.registrations x where x."competitionId" = c.id),
        'judgeCount', (select count(*) from app.judges j where j."competitionId" = c.id)
      ) order by app.code_key(c.code)) from comp c), '[]'),
    'venues', coalesce((select jsonb_agg(to_jsonb(v) order by v.name) from app.venues v), '[]'),
    'judges', coalesce((select jsonb_agg(jsonb_build_object('id', j.id, 'competitionId', j."competitionId",
        'name', trim(coalesce(j.prefix,'') || coalesce(j.name,'')), 'position', j.position, 'org', j.org, 'role', j.role)
        order by j.role, j.name) from app.judges j), '[]'),
    'teams', coalesce((select jsonb_agg(
        jsonb_build_object('id', t.id, 'competitionId', t."competitionId", 'schoolId', t."schoolId",
          'studentCount', jsonb_array_length(t.students), 'teacherCount', jsonb_array_length(t.teachers))
        || case when t.pub and t.sc is not null then jsonb_build_object('score', t.sc, 'rank', t.rnk, 'medal', t.medal,
             'students', app.names(t.students), 'teachers', app.names(t.teachers)) else '{}'::jsonb end) from tm t), '[]'),
    'summary', coalesce((select jsonb_agg(x order by (x->>'gold')::int desc, (x->>'silver')::int desc, (x->>'bronze')::int desc, (x->>'first')::int desc)
        from (select jsonb_build_object('schoolId', t."schoolId",
          'gold', count(*) filter (where t.medal = 'gold'), 'silver', count(*) filter (where t.medal = 'silver'),
          'bronze', count(*) filter (where t.medal = 'bronze'), 'participation', count(*) filter (where t.medal = 'participation'),
          'first', count(*) filter (where t.rnk = 1), 'total', count(*)) x
          from tm t where t.pub and t.sc is not null group by t."schoolId") s), '[]'),
    'news', coalesce((select jsonb_agg(to_jsonb(n) || jsonb_build_object('pinned', app.is_true(n.pinned))
        order by app.is_true(n.pinned) desc, n.date desc) from app.news n), '[]'),
    'documents', coalesce((select jsonb_agg(to_jsonb(d) order by d.date desc) from app.documents d), '[]'),
    'timeline', coalesce((select jsonb_agg(to_jsonb(t) || jsonb_build_object('highlight', app.is_true(t.highlight))
        order by t."dateStart") from app.timeline t), '[]'),
    'stats', jsonb_build_object(
        'schools', (select count(distinct "schoolId") from app.registrations),
        'schoolsAll', (select count(*) from app.schools),
        'competitions', (select count(*) from app.competitions),
        'teams', (select count(*) from app.registrations),
        'students', (select coalesce(sum(jsonb_array_length(students)),0) from app.registrations),
        'teachers', (select coalesce(sum(jsonb_array_length(teachers)),0) from app.registrations),
        'judges', (select count(*) from app.judges),
        'venues', (select count(*) from app.venues))
  ) into res;
  return res;
end $$;

create or replace function app.cert_entries(p_school text) returns setof jsonb language sql stable as $$
  with r as (select * from app.results())
  select jsonb_build_object('type', k.type, 'name', app.person_name(k.p),
      'certNo', k.pre || '-' || c.code || '-' || upper(left(g.id, 4)) || '-' || k.i,
      'competition', c.name, 'level', c.level, 'code', c.code, 'school', coalesce(s.name, ''),
      'medal', r.medal,
      'medalText', case r.medal when 'gold' then 'เหรียญทอง' when 'silver' then 'เหรียญเงิน' when 'bronze' then 'เหรียญทองแดง' else 'เข้าร่วม' end,
      'rank', r.rnk,
      'rankText', case r.rnk when 1 then 'ชนะเลิศ' when 2 then 'รองชนะเลิศอันดับ 1' when 3 then 'รองชนะเลิศอันดับ 2' else '' end,
      'score', r.score)
  from app.registrations g
  join app.competitions c on c.id = g."competitionId" and app.is_true(c."resultPublished")
  join r on r.reg_id = g.id
  left join app.schools s on s.id = g."schoolId"
  cross join lateral (
    select 'student' type, 'S' pre, p, i from jsonb_array_elements(g.students) with ordinality as a(p, i)
    union all
    select 'teacher', 'T', p, i from jsonb_array_elements(g.teachers) with ordinality as b(p, i)) k
  where p_school is null or g."schoolId" = p_school
  union all
  select jsonb_build_object('type', 'judge', 'name', trim(coalesce(j.prefix,'') || coalesce(j.name,'')),
      'school', coalesce(j.org, ''), 'competition', c.name, 'level', c.level, 'code', c.code,
      'role', coalesce(nullif(j.role, ''), 'กรรมการ'), 'certNo', 'J-' || c.code || '-' || upper(left(j.id, 4)))
  from app.judges j join app.competitions c on c.id = j."competitionId"
  where p_school is null
$$;

create or replace function app.search_certificates(q text) returns jsonb language plpgsql as $$
declare qq text := lower(regexp_replace(trim(coalesce(q,'')), '\s+', ' ', 'g'));
begin
  if not app.is_true((select value from app.settings where key = 'certOpen')) then perform app.fail('ยังไม่เปิดให้ดาวน์โหลดเกียรติบัตร'); end if;
  if length(qq) < 2 then perform app.fail('พิมพ์ชื่ออย่างน้อย 2 ตัวอักษร'); end if;
  return coalesce((select jsonb_agg(e) from (
    select e from app.cert_entries(null) e
    where strpos(lower(e->>'name'), qq) > 0 or strpos(replace(lower(e->>'name'), ' ', ''), replace(qq, ' ', '')) > 0
    limit 60) x), '[]');
end $$;

-- ---------------- auth ----------------
create or replace function app.login(p_user text, p_pass text) returns jsonb language plpgsql as $$
declare u app.users; tok text;
begin
  select * into u from app.users where lower(username) = lower(trim(coalesce(p_user,'')));
  if u.id is null or u."passHash" <> extensions.crypt(coalesce(p_pass,''), u."passHash") then
    perform pg_sleep(0.4);
    perform app.fail('ชื่อผู้ใช้หรือรหัสผ่านไม่ถูกต้อง');
  end if;
  if not app.is_true(u.active) then perform app.fail('บัญชีนี้ถูกปิดการใช้งาน'); end if;
  delete from app.sessions where expires < now();
  tok := encode(extensions.gen_random_bytes(24), 'hex');
  insert into app.sessions(token, "userId", expires) values (tok, u.id, now() + interval '12 hours');
  return jsonb_build_object('token', tok, 'user', app.safe_user(u));
end $$;

create or replace function app.logout(p_token text) returns jsonb language plpgsql as $$
begin delete from app.sessions where token = coalesce(p_token,''); return 'true'; end $$;

create or replace function app.change_password(p_token text, p_old text, p_new text) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token);
begin
  if u."passHash" <> extensions.crypt(coalesce(p_old,''), u."passHash") then perform app.fail('รหัสผ่านเดิมไม่ถูกต้อง'); end if;
  if length(coalesce(p_new,'')) < 6 then perform app.fail('รหัสผ่านใหม่ต้องยาวอย่างน้อย 6 ตัวอักษร'); end if;
  update app.users set "passHash" = extensions.crypt(p_new, extensions.gen_salt('bf', 8)) where id = u.id;
  return 'true';
end $$;

-- ---------------- school ----------------
create or replace function app.reg_json(g app.registrations) returns jsonb language sql immutable as
$$ select jsonb_build_object('id', g.id, 'competitionId', g."competitionId", 'schoolId', g."schoolId", 'students', g.students,
     'teachers', g.teachers, 'score', coalesce(g.score,''), 'createdAt', g."createdAt", 'updatedAt', g."updatedAt") $$;

create or replace function app.my_data(p_token text) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token);
begin
  if u.role not in ('school','admin') then perform app.fail('ไม่มีสิทธิ์'); end if;
  return jsonb_build_object(
    'user', app.safe_user(u),
    'school', (select to_jsonb(s) from app.schools s where s.id = u."schoolId"),
    'registrations', coalesce((select jsonb_agg(app.reg_json(g)) from app.registrations g where u.role = 'admin' or g."schoolId" = u."schoolId"), '[]'),
    'certificates', case when u.role = 'school' and app.is_true((select value from app.settings where key='certOpen'))
       then coalesce((select jsonb_agg(e) from app.cert_entries(u."schoolId") e), '[]') else '[]'::jsonb end);
end $$;

create or replace function app.clean_people(arr jsonb, mx int, label text, required boolean) returns jsonb language plpgsql as $$
declare out jsonb := '[]'; p jsonb; o jsonb;
begin
  if jsonb_typeof(arr) is distinct from 'array' then arr := '[]'; end if;
  for p in select * from jsonb_array_elements(arr) loop
    o := jsonb_build_object('prefix', trim(coalesce(p->>'prefix','')), 'first', trim(coalesce(p->>'first','')),
      'last', trim(coalesce(p->>'last','')), 'grade', trim(coalesce(p->>'grade','')), 'phone', trim(coalesce(p->>'phone','')));
    if o->>'first' = '' and o->>'last' = '' then continue; end if;
    if o->>'first' = '' or o->>'last' = '' then perform app.fail('กรุณากรอกชื่อและนามสกุล' || label || 'ให้ครบ'); end if;
    out := out || jsonb_build_array(o);
  end loop;
  if required and jsonb_array_length(out) < 1 then perform app.fail('ต้องมี' || label || 'อย่างน้อย 1 คน'); end if;
  if jsonb_array_length(out) > mx then perform app.fail(label || 'เกินจำนวนที่กำหนด (สูงสุด ' || mx || ' คน)'); end if;
  return out;
end $$;

create or replace function app.save_registration(p_token text, reg jsonb) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token); is_admin boolean; sid text; c app.competitions; ex app.registrations;
  st jsonb; te jsonb; rs jsonb; n int; rid text := coalesce(reg->>'id','');
begin
  is_admin := u.role = 'admin';
  sid := case when is_admin then coalesce(reg->>'schoolId','') else u."schoolId" end;
  if coalesce(sid,'') = '' then perform app.fail('ไม่พบโรงเรียน'); end if;
  if not is_admin then rs := app.reg_status(); if not (rs->>'open')::boolean then perform app.fail(rs->>'reason'); end if; end if;
  select * into c from app.competitions where id = reg->>'competitionId';
  if c.id is null then perform app.fail('ไม่พบรายการแข่งขัน'); end if;
  if app.is_true(c."resultPublished") and not is_admin then perform app.fail('รายการนี้ประกาศผลแล้ว แก้ไขไม่ได้'); end if;
  st := app.clean_people(reg->'students', app.num(c."maxStudents",1)::int, 'นักเรียน', true);
  te := app.clean_people(reg->'teachers', app.num(c."maxTeachers",1)::int, 'ครูผู้ฝึกสอน', false);
  if rid <> '' then
    select * into ex from app.registrations where id = rid;
    if ex.id is null then perform app.fail('ไม่พบข้อมูลทีม'); end if;
    if not is_admin and ex."schoolId" <> u."schoolId" then perform app.fail('ไม่มีสิทธิ์แก้ไขทีมนี้'); end if;
  end if;
  select count(*) into n from app.registrations where "competitionId" = c.id and "schoolId" = sid and id <> rid;
  if n >= app.num(c."teamsPerSchool",1) then perform app.fail('โรงเรียนนี้ส่งทีมในรายการนี้ครบ ' || app.num(c."teamsPerSchool",1) || ' ทีมแล้ว'); end if;
  if rid <> '' then
    update app.registrations set "competitionId" = c.id, "schoolId" = sid, students = st, teachers = te, "updatedAt" = app.now_text() where id = rid;
    return to_jsonb(rid);
  end if;
  insert into app.registrations("competitionId", "schoolId", students, teachers) values (c.id, sid, st, te) returning id into rid;
  return to_jsonb(rid);
end $$;

create or replace function app.delete_registration(p_token text, p_id text) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token); g app.registrations; rs jsonb;
begin
  select * into g from app.registrations where id = p_id;
  if g.id is null then perform app.fail('ไม่พบข้อมูลทีม'); end if;
  if u.role <> 'admin' then
    if g."schoolId" <> u."schoolId" then perform app.fail('ไม่มีสิทธิ์ลบทีมนี้'); end if;
    rs := app.reg_status(); if not (rs->>'open')::boolean then perform app.fail(rs->>'reason'); end if;
    if app.num(g.score, null) is not null then perform app.fail('ทีมนี้มีคะแนนแล้ว ลบไม่ได้'); end if;
  end if;
  delete from app.registrations where id = p_id;
  return 'true';
end $$;

-- ---------------- admin ----------------
create or replace function app.admin_tables() returns text[] language sql immutable as
$$ select array['schools','competitions','venues','judges','news','documents','timeline'] $$;

create or replace function app.admin_all(p_token text) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token, 'admin'); res jsonb; t text; rows jsonb;
begin
  res := jsonb_build_object('settings', app.settings_json());
  foreach t in array app.admin_tables() loop
    execute format('select coalesce(jsonb_agg(to_jsonb(x)), ''[]'') from app.%I x', t) into rows;
    res := res || jsonb_build_object(t, rows);
  end loop;
  res := res || jsonb_build_object(
    'users', coalesce((select jsonb_agg(app.safe_user(x) order by x.role, x.username) from app.users x), '[]'),
    'registrations', coalesce((select jsonb_agg(app.reg_json(g)) from app.registrations g), '[]'),
    'results', coalesce((select jsonb_object_agg(reg_id, jsonb_build_object('score', score, 'rank', rnk, 'medal', medal)) from app.results()), '{}'));
  return res;
end $$;

create or replace function app.admin_save(p_token text, p_table text, p_row jsonb) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token, 'admin'); rid text := coalesce(p_row->>'id',''); cols text; rcols text; defs jsonb; n int;
begin
  if not (p_table = any(app.admin_tables())) then perform app.fail('ตารางไม่ถูกต้อง'); end if;
  if p_table = 'schools' and coalesce(trim(p_row->>'name'),'') = '' then perform app.fail('กรุณากรอกชื่อโรงเรียน'); end if;
  if p_table = 'competitions' and coalesce(trim(p_row->>'name'),'') = '' then perform app.fail('กรุณากรอกชื่อรายการ'); end if;
  if p_table = 'news' and coalesce(trim(p_row->>'title'),'') = '' then perform app.fail('กรุณากรอกหัวข้อข่าว'); end if;
  -- keep only real columns, everything as trimmed text
  select jsonb_object_agg(k, trim(p_row->>k)) into p_row
    from information_schema.columns ic, lateral (select ic.column_name::text k) z
    where ic.table_schema = 'app' and ic.table_name = p_table and ic.column_name <> 'id' and p_row ? ic.column_name;
  p_row := coalesce(p_row, '{}');
  if rid <> '' then
    execute format('select count(*) from app.%I where id = $1', p_table) into n using rid;
    if n = 0 then perform app.fail('ไม่พบข้อมูล'); end if;
    select string_agg(quote_ident(column_name), ','), string_agg('r.' || quote_ident(column_name), ',') into cols, rcols
      from information_schema.columns where table_schema = 'app' and table_name = p_table and column_name <> 'id';
    execute format('update app.%I t set (%s) = (select %s from jsonb_populate_record(t, $1) r) where t.id = $2', p_table, cols, rcols)
      using p_row, rid;
    return to_jsonb(rid);
  end if;
  select jsonb_object_agg(column_name, '') into defs from information_schema.columns where table_schema = 'app' and table_name = p_table;
  rid := app.new_id();
  execute format('insert into app.%I select * from jsonb_populate_record(null::app.%I, $1)', p_table, p_table)
    using defs || p_row || jsonb_build_object('id', rid);
  return to_jsonb(rid);
end $$;

create or replace function app.admin_delete(p_token text, p_table text, p_id text) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token, 'admin');
begin
  if not (p_table = any(app.admin_tables())) then perform app.fail('ตารางไม่ถูกต้อง'); end if;
  if p_table = 'competitions' and exists(select 1 from app.registrations where "competitionId" = p_id) then perform app.fail('มีทีมลงทะเบียนในรายการนี้แล้ว ลบทีมก่อน'); end if;
  if p_table = 'schools' and exists(select 1 from app.registrations where "schoolId" = p_id) then perform app.fail('โรงเรียนนี้มีทีมลงทะเบียนแล้ว ลบทีมก่อน'); end if;
  execute format('delete from app.%I where id = $1', p_table) using p_id;
  return 'true';
end $$;

create or replace function app.save_settings(p_token text, obj jsonb) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token, 'admin');
begin
  update app.settings s set value = trim(obj->>s.key) where obj ? s.key;
  return app.settings_json();
end $$;

create or replace function app.save_scores(p_token text, list jsonb) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token, 'admin'); x jsonb; s text; v numeric;
begin
  for x in select * from jsonb_array_elements(coalesce(list,'[]')) loop
    s := trim(coalesce(x->>'score',''));
    if s <> '' then
      v := app.num(s, null);
      if v is null or v < 0 or v > 100 then perform app.fail('คะแนนต้องอยู่ระหว่าง 0–100'); end if;
      s := trim(trailing '.' from trim(trailing '0' from round(v, 2)::text));
    end if;
    update app.registrations set score = s where id = x->>'id' and coalesce(score,'') <> s;
  end loop;
  return 'true';
end $$;

create or replace function app.set_result_published(p_token text, p_comp text, flag boolean) returns jsonb language plpgsql as $$
declare u app.users := app.require_user(p_token, 'admin');
begin
  update app.competitions set "resultPublished" = case when flag then 'TRUE' else 'FALSE' end where id = p_comp;
  return 'true';
end $$;

create or replace function app.save_user(p_token text, r jsonb) returns jsonb language plpgsql as $$
declare me app.users := app.require_user(p_token, 'admin'); uname text := lower(trim(coalesce(r->>'username','')));
  rid text := coalesce(r->>'id',''); rl text; sid text; pw text := coalesce(r->>'password','');
  act text := case when lower(coalesce(r->>'active','')) in ('true','1') then 'TRUE' else 'FALSE' end;
begin
  if uname !~ '^[a-z0-9_.-]{3,32}$' then perform app.fail('ชื่อผู้ใช้ต้องเป็นอักษรอังกฤษ/ตัวเลข 3–32 ตัว'); end if;
  if exists(select 1 from app.users where lower(username) = uname and id <> rid) then perform app.fail('ชื่อผู้ใช้นี้มีอยู่แล้ว'); end if;
  rl := case when r->>'role' = 'admin' then 'admin' else 'school' end;
  sid := case when rl = 'school' then coalesce(r->>'schoolId','') else '' end;
  if rl = 'school' and sid = '' then perform app.fail('กรุณาเลือกโรงเรียนของบัญชีนี้'); end if;
  if pw <> '' and length(pw) < 6 then perform app.fail('รหัสผ่านต้องยาวอย่างน้อย 6 ตัวอักษร'); end if;
  if rid <> '' then
    if not exists(select 1 from app.users where id = rid) then perform app.fail('ไม่พบผู้ใช้'); end if;
    update app.users set username = uname, role = rl, "schoolId" = sid, name = trim(coalesce(r->>'name','')), active = act,
      "passHash" = case when pw <> '' then extensions.crypt(pw, extensions.gen_salt('bf', 8)) else "passHash" end where id = rid;
    if pw <> '' or act = 'FALSE' then delete from app.sessions where "userId" = rid and rid <> me.id; end if;
    return to_jsonb(rid);
  end if;
  if pw = '' then perform app.fail('กรุณาตั้งรหัสผ่าน'); end if;
  insert into app.users(username, "passHash", role, "schoolId", name, active)
    values (uname, extensions.crypt(pw, extensions.gen_salt('bf', 8)), rl, sid, trim(coalesce(r->>'name','')), act) returning id into rid;
  return to_jsonb(rid);
end $$;

create or replace function app.delete_user(p_token text, p_id text) returns jsonb language plpgsql as $$
declare me app.users := app.require_user(p_token, 'admin');
begin
  if me.id = p_id then perform app.fail('ลบบัญชีของตัวเองไม่ได้'); end if;
  delete from app.sessions where "userId" = p_id;
  delete from app.users where id = p_id;
  return 'true';
end $$;

create or replace function app.bulk_create_school_users(p_token text) returns jsonb language plpgsql as $$
declare me app.users := app.require_user(p_token, 'admin'); s record; n int := 1; un text; pw text; out jsonb := '[]';
begin
  for s in select * from app.schools sc where not exists(select 1 from app.users u where u."schoolId" = sc.id) order by sc.name loop
    loop
      un := 'school' || lpad(n::text, 2, '0'); n := n + 1;
      exit when not exists(select 1 from app.users where lower(username) = un);
    end loop;
    pw := encode(extensions.gen_random_bytes(4), 'hex');
    insert into app.users(username, "passHash", role, "schoolId", name) values (un, extensions.crypt(pw, extensions.gen_salt('bf', 8)), 'school', s.id, s.name);
    out := out || jsonb_build_array(jsonb_build_object('school', s.name, 'username', un, 'password', pw));
  end loop;
  return out;
end $$;

-- ---------------- the only public entry point ----------------
create or replace function public.api(name text, args jsonb default '[]'::jsonb)
returns jsonb language plpgsql security definer set search_path = app, extensions, public as $$
declare a jsonb := case when jsonb_typeof(args) = 'array' then args else '[]'::jsonb end; d jsonb;
begin
  if name in ('login','logout','changePassword','saveRegistration','deleteRegistration','adminSave','adminDelete',
              'saveSettings','saveScores','setResultPublished','saveUser','deleteUser','bulkCreateSchoolUsers') then
    perform pg_advisory_xact_lock(74074);
  end if;
  d := case name
    when 'getPublic' then app.get_public()
    when 'searchCertificates' then app.search_certificates(a->>0)
    when 'login' then app.login(a->>0, a->>1)
    when 'logout' then app.logout(a->>0)
    when 'me' then app.safe_user(app.require_user(a->>0))
    when 'changePassword' then app.change_password(a->>0, a->>1, a->>2)
    when 'myData' then app.my_data(a->>0)
    when 'saveRegistration' then app.save_registration(a->>0, a->1)
    when 'deleteRegistration' then app.delete_registration(a->>0, a->>1)
    when 'adminAll' then app.admin_all(a->>0)
    when 'adminSave' then app.admin_save(a->>0, a->>1, a->2)
    when 'adminDelete' then app.admin_delete(a->>0, a->>1, a->>2)
    when 'saveSettings' then app.save_settings(a->>0, a->1)
    when 'saveScores' then app.save_scores(a->>0, a->1)
    when 'setResultPublished' then app.set_result_published(a->>0, a->>1, coalesce((a->>2)::boolean, false))
    when 'saveUser' then app.save_user(a->>0, a->1)
    when 'deleteUser' then app.delete_user(a->>0, a->>1)
    when 'bulkCreateSchoolUsers' then app.bulk_create_school_users(a->>0)
    else null end;
  if d is null and name not in ('me') then
    if name not in ('getPublic','searchCertificates','login','logout','changePassword','myData','saveRegistration','deleteRegistration',
      'adminAll','adminSave','adminDelete','saveSettings','saveScores','setResultPublished','saveUser','deleteUser','bulkCreateSchoolUsers') then
      return jsonb_build_object('ok', false, 'error', 'ไม่รู้จักคำสั่ง ' || coalesce(name,''));
    end if;
  end if;
  return jsonb_build_object('ok', true, 'data', d);
exception when others then
  return jsonb_build_object('ok', false, 'error',
    case when sqlstate = 'P0001' then sqlerrm else 'เกิดข้อผิดพลาด: ' || sqlerrm end);
end $$;

revoke all on function public.api(text, jsonb) from public;
grant execute on function public.api(text, jsonb) to anon, authenticated;
notify pgrst, 'reload schema';
