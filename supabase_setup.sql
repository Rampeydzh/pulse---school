-- PULSE: complete Supabase schema and access policies
-- Run once in Supabase Dashboard -> SQL Editor. Safe to re-run.

create extension if not exists pgcrypto;

create table if not exists public.classes (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null default 'Ученик',
  class_id uuid null references public.classes(id) on delete set null,
  role text not null default 'student' check (role in ('student','admin')),
  created_at timestamptz not null default now()
);

create table if not exists public.schedule_lessons (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.classes(id) on delete cascade,
  weekday integer not null check (weekday between 1 and 7),
  lesson_number integer not null check (lesson_number between 1 and 12),
  subject text not null,
  room text,
  starts_at time not null,
  created_at timestamptz not null default now(),
  unique (class_id, weekday, lesson_number)
);

create table if not exists public.homework (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.classes(id) on delete cascade,
  subject text not null,
  task text not null,
  due_date date,
  created_at timestamptz not null default now()
);

create table if not exists public.announcements (
  id uuid primary key default gen_random_uuid(),
  class_id uuid null references public.classes(id) on delete cascade,
  title text not null,
  body text not null,
  is_published boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.chat_rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  room_type text not null check (room_type in ('class','school')),
  class_id uuid null references public.classes(id) on delete cascade,
  created_at timestamptz not null default now(),
  check ((room_type = 'class' and class_id is not null) or (room_type = 'school' and class_id is null))
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  room_id uuid not null references public.chat_rooms(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);

create index if not exists schedule_lessons_class_day_idx on public.schedule_lessons(class_id, weekday, lesson_number);
create index if not exists homework_class_due_idx on public.homework(class_id, due_date);
create index if not exists announcements_created_idx on public.announcements(created_at desc);
create index if not exists chat_rooms_class_idx on public.chat_rooms(class_id);
create index if not exists messages_room_created_idx on public.messages(room_id, created_at);

alter table public.classes enable row level security;

drop policy if exists "classes_read_authenticated" on public.classes;
create policy "classes_read_authenticated" on public.classes
for select to authenticated using (true);
alter table public.profiles enable row level security;
alter table public.schedule_lessons enable row level security;
alter table public.homework enable row level security;
alter table public.announcements enable row level security;
alter table public.chat_rooms enable row level security;
alter table public.messages enable row level security;

drop policy if exists "classes_read_public" on public.classes;
create policy "classes_read_public" on public.classes
for select to anon, authenticated using (true);

drop policy if exists "profiles_read_self" on public.profiles;
create policy "profiles_read_self" on public.profiles
for select to authenticated using (id = auth.uid());

drop policy if exists "profiles_insert_self" on public.profiles;
create policy "profiles_insert_self" on public.profiles
for insert to authenticated
with check (id = auth.uid() and role = 'student' and class_id is null);

drop policy if exists "profiles_update_self" on public.profiles;
create policy "profiles_update_self" on public.profiles
for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "schedule_read_own_class" on public.schedule_lessons;
create policy "schedule_read_own_class" on public.schedule_lessons
for select to authenticated using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.class_id = schedule_lessons.class_id)
);

drop policy if exists "schedule_admin_insert" on public.schedule_lessons;
create policy "schedule_admin_insert" on public.schedule_lessons
for insert to authenticated with check (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin' and p.class_id = schedule_lessons.class_id)
);

drop policy if exists "schedule_admin_update" on public.schedule_lessons;
create policy "schedule_admin_update" on public.schedule_lessons
for update to authenticated using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin' and p.class_id = schedule_lessons.class_id)
) with check (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin' and p.class_id = schedule_lessons.class_id)
);

drop policy if exists "schedule_admin_delete" on public.schedule_lessons;
create policy "schedule_admin_delete" on public.schedule_lessons
for delete to authenticated using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin' and p.class_id = schedule_lessons.class_id)
);

drop policy if exists "homework_read_own_class" on public.homework;
create policy "homework_read_own_class" on public.homework
for select to authenticated using (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.class_id = homework.class_id)
);

drop policy if exists "homework_admin_insert" on public.homework;
create policy "homework_admin_insert" on public.homework
for insert to authenticated with check (
  exists (select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin' and p.class_id = homework.class_id)
);

drop policy if exists "announcements_read_published" on public.announcements;
create policy "announcements_read_published" on public.announcements
for select to authenticated using (
  is_published = true and (
    class_id is null or exists (
      select 1 from public.profiles p where p.id = auth.uid() and p.class_id = announcements.class_id
    )
  )
);

drop policy if exists "announcements_admin_insert" on public.announcements;
create policy "announcements_admin_insert" on public.announcements
for insert to authenticated with check (
  exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'admin'
      and (announcements.class_id is null or p.class_id = announcements.class_id)
  )
);

drop policy if exists "chat_rooms_read_available" on public.chat_rooms;
create policy "chat_rooms_read_available" on public.chat_rooms
for select to authenticated using (
  room_type = 'school' or exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.class_id = chat_rooms.class_id
  )
);

drop policy if exists "chat_rooms_admin_insert" on public.chat_rooms;
create policy "chat_rooms_admin_insert" on public.chat_rooms
for insert to authenticated with check (
  exists (
    select 1 from public.profiles p where p.id = auth.uid() and p.role = 'admin'
      and (chat_rooms.room_type = 'school' or p.class_id = chat_rooms.class_id)
  )
);

drop policy if exists "messages_read_available_room" on public.messages;
create policy "messages_read_available_room" on public.messages
for select to authenticated using (
  exists (
    select 1 from public.chat_rooms r
    left join public.profiles p on p.id = auth.uid()
    where r.id = messages.room_id
      and (r.room_type = 'school' or r.class_id = p.class_id)
  )
);

drop policy if exists "messages_insert_as_self_in_available_room" on public.messages;
create policy "messages_insert_as_self_in_available_room" on public.messages
for insert to authenticated with check (
  sender_id = auth.uid() and exists (
    select 1 from public.chat_rooms r
    left join public.profiles p on p.id = auth.uid()
    where r.id = messages.room_id
      and (r.room_type = 'school' or r.class_id = p.class_id)
  )
);

grant usage on schema public to anon, authenticated;
grant select on public.classes to anon, authenticated;
grant select, insert on public.profiles to authenticated;
revoke update on public.profiles from authenticated;
grant update (display_name) on public.profiles to authenticated;
grant select on public.schedule_lessons, public.homework, public.announcements, public.chat_rooms, public.messages to authenticated;
grant insert, update, delete on public.schedule_lessons to authenticated;
grant insert on public.homework, public.announcements, public.chat_rooms, public.messages to authenticated;

-- Enable Supabase Realtime for live schedule, homework, announcements and chat.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'schedule_lessons'
  ) then alter publication supabase_realtime add table public.schedule_lessons; end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'homework'
  ) then alter publication supabase_realtime add table public.homework; end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'announcements'
  ) then alter publication supabase_realtime add table public.announcements; end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'messages'
  ) then alter publication supabase_realtime add table public.messages; end if;
end $;

-- Ensure a school-wide chat exists after the migration.
insert into public.chat_rooms (name, room_type, class_id)
select 'PULSE общий чат', 'school', null
where not exists (
  select 1 from public.chat_rooms where room_type = 'school' and name = 'PULSE общий чат'
);



-- PULSE production compatibility fixes (safe to re-run).
-- Create a student profile automatically when an Auth account is registered.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $
declare
  assigned_class uuid;
begin
  -- Assign the only existing class automatically; with multiple classes,
  -- a trusted school administrator must choose the correct class.
  select (array_agg(id))[1]
    into assigned_class
    from public.classes
   having count(*) = 1;

  insert into public.profiles (id, display_name, role, class_id)
  values (
    new.id,
    left(coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), nullif(split_part(coalesce(new.email,''), '@', 1), ''), 'Ученик'), 80),
    'student',
    assigned_class
  )
  on conflict (id) do nothing;
  return new;
end;
$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();
revoke all on function public.handle_new_user() from public, anon, authenticated;

-- Users may change only their display name, never their own class or role.
drop policy if exists profiles_update_self on public.profiles;
drop policy if exists pulse_profiles_update on public.profiles;
drop policy if exists profiles_update_self_display_name on public.profiles;
create policy profiles_update_self_display_name
on public.profiles for update to authenticated
using (id = (select auth.uid()))
with check (id = (select auth.uid()));

revoke update on public.profiles from authenticated;
grant update (display_name) on public.profiles to authenticated;

-- The homework form permits an optional due date.
alter table public.homework alter column due_date drop not null;

-- Keep privileged helper functions callable only by authenticated app users.
revoke all on function public.pulse_can_access_chat_room(uuid) from public, anon;
revoke all on function public.pulse_current_class_id() from public, anon;
revoke all on function public.pulse_is_admin() from public, anon;
grant execute on function public.pulse_can_access_chat_room(uuid) to authenticated;
grant execute on function public.pulse_current_class_id() to authenticated;
grant execute on function public.pulse_is_admin() to authenticated;


-- Seed the class groups listed on the school's public class pages.
-- These are class names only; no unverified lesson times or subjects are inserted.
insert into public.classes (name) values
  ('1а'),
  ('1б'),
  ('1в'),
  ('1г'),
  ('1д'),
  ('2а'),
  ('2в'),
  ('2г'),
  ('2д'),
  ('2е'),
  ('2ж'),
  ('3а'),
  ('3б'),
  ('3в'),
  ('3г'),
  ('3д'),
  ('3е'),
  ('4а'),
  ('4б'),
  ('4в'),
  ('4г'),
  ('4д'),
  ('5а'),
  ('5б'),
  ('5в'),
  ('5г'),
  ('5Ж'),
  ('6а'),
  ('6б'),
  ('6в'),
  ('6г'),
  ('7а'),
  ('7б'),
  ('7в'),
  ('7г'),
  ('8а'),
  ('8б'),
  ('8в'),
  ('9а'),
  ('9б'),
  ('9в'),
  ('9г'),
  ('10а'),
  ('10б'),
  ('10в'),
  ('11а'),
  ('11б'),
  ('11в')
on conflict (name) do nothing;


-- PULSE Android push tokens (Firebase Cloud Messaging).
create table if not exists public.push_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  token text not null,
  platform text not null default 'android' check (platform in ('android')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (user_id, token)
);
create index if not exists push_tokens_user_id_idx on public.push_tokens(user_id);
alter table public.push_tokens enable row level security;

drop policy if exists push_tokens_select_self on public.push_tokens;
create policy push_tokens_select_self on public.push_tokens
for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists push_tokens_insert_self on public.push_tokens;
create policy push_tokens_insert_self on public.push_tokens
for insert to authenticated with check (user_id = (select auth.uid()));

drop policy if exists push_tokens_update_self on public.push_tokens;
create policy push_tokens_update_self on public.push_tokens
for update to authenticated using (user_id = (select auth.uid()))
with check (user_id = (select auth.uid()));

drop policy if exists push_tokens_delete_self on public.push_tokens;
create policy push_tokens_delete_self on public.push_tokens
for delete to authenticated using (user_id = (select auth.uid()));

grant select, insert, update, delete on public.push_tokens to authenticated;


-- PULSE shared profiles, direct messages, owner role and winter advent event.
alter table public.profiles
  add column if not exists surname text not null default '',
  add column if not exists about text not null default '',
  add column if not exists avatar_id text not null default 'default';
alter table public.profiles drop constraint if exists profiles_role_check;
alter table public.profiles add constraint profiles_role_check
  check (role = any (array['student','teacher','admin','owner']));
alter table public.profiles drop constraint if exists profiles_avatar_id_check;
alter table public.profiles add constraint profiles_avatar_id_check
  check (avatar_id in ('default','👤','🐱','🐼','🦊','🐸','🐧','🐻','🦁','🐯','🐙','🦄','⭐','🌙','⚡','❄️'));
alter table public.profiles drop constraint if exists profiles_surname_length_check;
alter table public.profiles add constraint profiles_surname_length_check check (char_length(surname) <= 60);
alter table public.profiles drop constraint if exists profiles_about_length_check;
alter table public.profiles add constraint profiles_about_length_check check (char_length(about) <= 300);
grant update (display_name,surname,about,avatar_id,class_id) on public.profiles to authenticated;

create or replace function public.pulse_is_admin()
returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from public.profiles p where p.id=auth.uid() and p.role in ('admin','owner'));
$$;
create or replace function public.pulse_protect_profile_privileges()
returns trigger language plpgsql set search_path=public as $$
begin
  if auth.uid() is not null and new.role is distinct from old.role then
    raise exception 'Роль можно изменить только через доверенную настройку';
  end if;
  if auth.uid() is not null and new.class_id is distinct from old.class_id and not public.pulse_is_admin() then
    raise exception 'Класс назначает администратор';
  end if;
  if old.role='owner' and new.role is distinct from 'owner' then
    raise exception 'Роль владельца нельзя снять через профиль';
  end if;
  return new;
end;
$$;
drop trigger if exists pulse_protect_profile_privileges on public.profiles;
create trigger pulse_protect_profile_privileges before update on public.profiles
for each row execute function public.pulse_protect_profile_privileges();

drop policy if exists profiles_directory_authenticated on public.profiles;
create policy profiles_directory_authenticated on public.profiles for select to authenticated using (true);
update public.profiles set role='owner'
where id='95b88697-51f9-4a2a-b36d-ec0f9520c20e' and display_name='rampage (создатель)';

create table if not exists public.pulse_snowflake_wallets (
  user_id uuid primary key references auth.users(id) on delete cascade,
  balance bigint not null default 0 check (balance >= 0),
  updated_at timestamptz not null default now()
);
alter table public.pulse_snowflake_wallets enable row level security;
drop policy if exists pulse_snowflake_wallets_read_self on public.pulse_snowflake_wallets;
create policy pulse_snowflake_wallets_read_self on public.pulse_snowflake_wallets
for select to authenticated using (user_id=auth.uid());
grant select on public.pulse_snowflake_wallets to authenticated;

create table if not exists public.pulse_snowflake_claims (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  claim_date date not null,
  amount integer not null check (amount between 1 and 100),
  created_at timestamptz not null default now(),
  unique(user_id,claim_date)
);
alter table public.pulse_snowflake_claims enable row level security;
drop policy if exists pulse_snowflake_claims_read_self on public.pulse_snowflake_claims;
create policy pulse_snowflake_claims_read_self on public.pulse_snowflake_claims
for select to authenticated using (user_id=auth.uid());
grant select on public.pulse_snowflake_claims to authenticated;

create or replace function public.pulse_claim_snowflakes()
returns jsonb language plpgsql security definer set search_path=public as $$
declare
  v_uid uuid:=auth.uid();
  v_date date:=(now() at time zone 'Asia/Almaty')::date;
  v_amount integer;
  v_balance bigint;
  v_owner boolean;
begin
  if v_uid is null then raise exception 'Требуется вход в аккаунт'; end if;
  if extract(month from v_date)<>12 then raise exception 'Адвент-календарь работает в декабре'; end if;
  select role='owner' into v_owner from public.profiles where id=v_uid;
  if not found then raise exception 'Профиль не найден'; end if;
  insert into public.pulse_snowflake_claims(user_id,claim_date,amount)
  values(v_uid,v_date,floor(random()*100)::integer+1)
  on conflict(user_id,claim_date) do nothing returning amount into v_amount;
  if v_amount is null then
    select amount into v_amount from public.pulse_snowflake_claims where user_id=v_uid and claim_date=v_date;
    if v_owner then return jsonb_build_object('amount',v_amount,'balance',null,'unlimited',true,'already_claimed',true,'claim_date',v_date); end if;
    select balance into v_balance from public.pulse_snowflake_wallets where user_id=v_uid;
    return jsonb_build_object('amount',v_amount,'balance',coalesce(v_balance,0),'unlimited',false,'already_claimed',true,'claim_date',v_date);
  end if;
  if v_owner then return jsonb_build_object('amount',v_amount,'balance',null,'unlimited',true,'already_claimed',false,'claim_date',v_date); end if;
  insert into public.pulse_snowflake_wallets(user_id,balance) values(v_uid,v_amount)
  on conflict(user_id) do update set balance=public.pulse_snowflake_wallets.balance+excluded.balance,updated_at=now()
  returning balance into v_balance;
  return jsonb_build_object('amount',v_amount,'balance',v_balance,'unlimited',false,'already_claimed',false,'claim_date',v_date);
end;
$$;
revoke all on function public.pulse_claim_snowflakes() from public,anon;
grant execute on function public.pulse_claim_snowflakes() to authenticated;

create or replace function public.pulse_create_direct_chat(target_user uuid)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_room uuid;
begin
  if v_uid is null then raise exception 'Требуется вход в аккаунт'; end if;
  if target_user is null or target_user=v_uid then raise exception 'Выбери другого пользователя'; end if;
  if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Пользователь не найден'; end if;
  select r.id into v_room from public.chat_rooms r
  where r.room_type='direct'
    and exists(select 1 from public.chat_room_members m where m.room_id=r.id and m.user_id=v_uid)
    and exists(select 1 from public.chat_room_members m where m.room_id=r.id and m.user_id=target_user)
    and (select count(*) from public.chat_room_members m where m.room_id=r.id)=2
  order by r.created_at desc limit 1;
  if v_room is not null then return v_room; end if;
  insert into public.chat_rooms(name,room_type,class_id,created_by)
  values('Личный чат','direct',null,v_uid) returning id into v_room;
  insert into public.chat_room_members(room_id,user_id) values(v_room,v_uid),(v_room,target_user);
  return v_room;
end;
$$;
revoke all on function public.pulse_create_direct_chat(uuid) from public,anon;
grant execute on function public.pulse_create_direct_chat(uuid) to authenticated;

create or replace function public.pulse_direct_chat_partner(target_room uuid)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
  if v_uid is null or not public.pulse_can_access_chat_room(target_room) then raise exception 'Нет доступа к этому чату'; end if;
  if not exists(select 1 from public.chat_rooms where id=target_room and room_type='direct') then raise exception 'Это не личный чат'; end if;
  select jsonb_build_object('id',p.id,'display_name',p.display_name,'surname',p.surname,'avatar_id',p.avatar_id,'role',p.role)
  into v_result from public.chat_room_members m join public.profiles p on p.id=m.user_id
  where m.room_id=target_room and m.user_id<>v_uid limit 1;
  return v_result;
end;
$$;
revoke all on function public.pulse_direct_chat_partner(uuid) from public,anon;
grant execute on function public.pulse_direct_chat_partner(uuid) to authenticated;



-- PULSE messenger refresh: public avatars, gifts purchased with snowflakes, and game rankings.
alter table public.profiles add column if not exists avatar_url text not null default '';
grant update (avatar_url) on public.profiles to authenticated;

insert into storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
values ('pulse-avatars','pulse-avatars',true,5242880,array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=true,file_size_limit=5242880,allowed_mime_types=array['image/jpeg','image/png','image/webp'];
drop policy if exists pulse_avatar_public_read on storage.objects;
create policy pulse_avatar_public_read on storage.objects for select using (bucket_id='pulse-avatars');
drop policy if exists pulse_avatar_insert_own on storage.objects;
create policy pulse_avatar_insert_own on storage.objects for insert to authenticated
with check (bucket_id='pulse-avatars' and (storage.foldername(name))[1]=(select auth.uid())::text);
drop policy if exists pulse_avatar_update_own on storage.objects;
create policy pulse_avatar_update_own on storage.objects for update to authenticated
using (bucket_id='pulse-avatars' and (storage.foldername(name))[1]=(select auth.uid())::text)
with check (bucket_id='pulse-avatars' and (storage.foldername(name))[1]=(select auth.uid())::text);
drop policy if exists pulse_avatar_delete_own on storage.objects;
create policy pulse_avatar_delete_own on storage.objects for delete to authenticated
using (bucket_id='pulse-avatars' and (storage.foldername(name))[1]=(select auth.uid())::text);

create table if not exists public.pulse_gift_transfers (
 id bigint generated always as identity primary key,
 sender_id uuid not null references auth.users(id) on delete cascade,
 recipient_id uuid not null references auth.users(id) on delete cascade,
 gift_code text not null check (gift_code in ('rose','heart','teddy','cake','star','diamond','rocket','trophy')),
 snowflakes integer not null check (snowflakes > 0),
 created_at timestamptz not null default now(),
 check(sender_id <> recipient_id)
);
alter table public.pulse_gift_transfers enable row level security;
drop policy if exists pulse_gifts_read_participants on public.pulse_gift_transfers;
create policy pulse_gifts_read_participants on public.pulse_gift_transfers for select to authenticated
using (sender_id=(select auth.uid()) or recipient_id=(select auth.uid()));
grant select on public.pulse_gift_transfers to authenticated;

create or replace function public.pulse_send_gift(target_user uuid, gift_code text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_cost integer; v_balance bigint; v_owner boolean;
begin
 if v_uid is null then raise exception 'Требуется вход'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Нельзя отправить подарок самому себе'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Получатель не найден'; end if;
 v_cost:=case gift_code when 'rose' then 15 when 'heart' then 25 when 'teddy' then 40 when 'cake' then 60 when 'star' then 80 when 'diamond' then 150 when 'rocket' then 250 when 'trophy' then 400 else null end;
 if v_cost is null then raise exception 'Неизвестный подарок'; end if;
 select role='owner' into v_owner from public.profiles where id=v_uid;
 if not coalesce(v_owner,false) then
   update public.pulse_snowflake_wallets set balance=balance-v_cost,updated_at=now()
   where user_id=v_uid and balance>=v_cost returning balance into v_balance;
   if not found then raise exception 'Недостаточно снежинок'; end if;
 end if;
 insert into public.pulse_gift_transfers(sender_id,recipient_id,gift_code,snowflakes)
 values(v_uid,target_user,gift_code,v_cost);
 return jsonb_build_object('ok',true,'cost',v_cost,'balance',v_balance,'unlimited',coalesce(v_owner,false));
end;
$$;
revoke all on function public.pulse_send_gift(uuid,text) from public,anon;
grant execute on function public.pulse_send_gift(uuid,text) to authenticated;

create table if not exists public.pulse_game_scores (
 id bigint generated always as identity primary key,
 user_id uuid not null references auth.users(id) on delete cascade,
 game_code text not null check (game_code in ('2048','tic','memory','snake','reaction','quiz','chess')),
 score integer not null check (score between 0 and 10000000),
 created_at timestamptz not null default now()
);
create index if not exists pulse_game_scores_leaderboard_idx on public.pulse_game_scores(game_code,score desc,created_at);
alter table public.pulse_game_scores enable row level security;
drop policy if exists pulse_game_scores_read_all on public.pulse_game_scores;
create policy pulse_game_scores_read_all on public.pulse_game_scores for select to authenticated using (true);
drop policy if exists pulse_game_scores_insert_self on public.pulse_game_scores;
create policy pulse_game_scores_insert_self on public.pulse_game_scores for insert to authenticated with check (user_id=(select auth.uid()));
grant select,insert on public.pulse_game_scores to authenticated;

create or replace function public.pulse_direct_chat_partner(target_room uuid)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_result jsonb;
begin
 if v_uid is null or not public.pulse_can_access_chat_room(target_room) then raise exception 'Нет доступа к этому чату'; end if;
 if not exists(select 1 from public.chat_rooms where id=target_room and room_type='direct') then raise exception 'Это не личный чат'; end if;
 select jsonb_build_object('id',p.id,'display_name',p.display_name,'surname',p.surname,'avatar_id',p.avatar_id,'avatar_url',p.avatar_url,'role',p.role)
 into v_result from public.chat_room_members m join public.profiles p on p.id=m.user_id
 where m.room_id=target_room and m.user_id<>v_uid limit 1;
 return v_result;
end;
$$;
revoke all on function public.pulse_direct_chat_partner(uuid) from public,anon;
grant execute on function public.pulse_direct_chat_partner(uuid) to authenticated;



-- Online chess between classmates.
create table if not exists public.pulse_chess_matches (
 id uuid primary key default gen_random_uuid(),
 white_user_id uuid not null references auth.users(id) on delete cascade,
 black_user_id uuid not null references auth.users(id) on delete cascade,
 fen text not null default 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1',
 pgn text not null default '',
 turn text not null default 'w' check(turn in ('w','b')),
 status text not null default 'pending' check(status in ('pending','active','finished','rejected')),
 winner_id uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(white_user_id<>black_user_id),check(char_length(fen)<=300),check(char_length(pgn)<=12000)
);
alter table public.pulse_chess_matches enable row level security;
drop policy if exists pulse_chess_matches_read_participants on public.pulse_chess_matches;
create policy pulse_chess_matches_read_participants on public.pulse_chess_matches
for select to authenticated using (white_user_id=(select auth.uid()) or black_user_id=(select auth.uid()));
grant select on public.pulse_chess_matches to authenticated;
create or replace function public.pulse_create_chess_match(target_user uuid)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_id uuid;
begin
 if v_uid is null then raise exception 'Требуется вход'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Выбери другого игрока'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Игрок не найден'; end if;
 insert into public.pulse_chess_matches(white_user_id,black_user_id) values(v_uid,target_user) returning id into v_id;
 return v_id;
end;
$$;
revoke all on function public.pulse_create_chess_match(uuid) from public,anon;
grant execute on function public.pulse_create_chess_match(uuid) to authenticated;
create or replace function public.pulse_respond_chess_match(match_id uuid, accept boolean)
returns boolean language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_status text;
begin
 if v_uid is null then raise exception 'Требуется вход'; end if;
 update public.pulse_chess_matches set status=case when accept then 'active' else 'rejected' end,updated_at=now()
 where id=match_id and black_user_id=v_uid and status='pending' returning status into v_status;
 if not found then raise exception 'Приглашение не найдено или уже обработано'; end if;
 return accept;
end;
$$;
revoke all on function public.pulse_respond_chess_match(uuid,boolean) from public,anon;
grant execute on function public.pulse_respond_chess_match(uuid,boolean) to authenticated;
create or replace function public.pulse_chess_update(match_id uuid, p_fen text, p_pgn text, p_turn text, p_status text, p_winner uuid default null)
returns boolean language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_match public.pulse_chess_matches%rowtype;
begin
 if v_uid is null then raise exception 'Требуется вход'; end if;
 if char_length(coalesce(p_fen,''))>300 or char_length(coalesce(p_pgn,''))>12000 then raise exception 'Слишком длинная запись партии'; end if;
 if p_turn not in ('w','b') or p_status not in ('active','finished') then raise exception 'Некорректное состояние партии'; end if;
 select * into v_match from public.pulse_chess_matches where id=match_id for update;
 if not found or v_match.status<>'active' then raise exception 'Партия недоступна'; end if;
 if (v_match.turn='w' and v_match.white_user_id<>v_uid) or (v_match.turn='b' and v_match.black_user_id<>v_uid) then raise exception 'Сейчас ход другого игрока'; end if;
 if p_turn=v_match.turn then raise exception 'Передача хода не выполнена'; end if;
 if p_winner is not null and p_winner not in (v_match.white_user_id,v_match.black_user_id) then raise exception 'Некорректный победитель'; end if;
 update public.pulse_chess_matches set fen=p_fen,pgn=p_pgn,turn=p_turn,status=p_status,winner_id=p_winner,updated_at=now() where id=match_id;
 return true;
end;
$$;
revoke all on function public.pulse_chess_update(uuid,text,text,text,text,uuid) from public,anon;
grant execute on function public.pulse_chess_update(uuid,text,text,text,text,uuid) to authenticated;
do $$ begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='pulse_chess_matches') then
  alter publication supabase_realtime add table public.pulse_chess_matches;
 end if;
end $$;



-- PULSE usernames, in-app stars, NFT collectible and gift reliability.
alter table public.profiles add column if not exists username text;
update public.profiles set username='user_'||replace(left(id::text,8),'-','') where username is null or btrim(username)='';
alter table public.profiles alter column username set not null;
alter table public.profiles alter column username set default '';
create unique index if not exists profiles_username_lower_uidx on public.profiles(lower(username));
alter table public.profiles drop constraint if exists profiles_username_format;
alter table public.profiles add constraint profiles_username_format check (username ~ '^[a-zA-Z0-9_]{3,20}$');
grant update(username,display_name,surname,about,avatar_id,avatar_url) on public.profiles to authenticated;
create or replace function public.pulse_set_default_username()
returns trigger language plpgsql set search_path=public as $$
begin
 if new.username is null or btrim(new.username)='' then new.username:='user_'||replace(left(new.id::text,8),'-',''); end if;
 new.username:=lower(btrim(new.username)); return new;
end;
$$;
drop trigger if exists pulse_default_username on public.profiles;
create trigger pulse_default_username before insert or update of username on public.profiles for each row execute function public.pulse_set_default_username();

create table if not exists public.pulse_star_wallets(user_id uuid primary key references auth.users(id) on delete cascade,balance bigint not null default 1000 check(balance>=0),updated_at timestamptz not null default now());
alter table public.pulse_star_wallets enable row level security;
drop policy if exists pulse_star_wallets_read_self on public.pulse_star_wallets;
create policy pulse_star_wallets_read_self on public.pulse_star_wallets for select to authenticated using(user_id=(select auth.uid()));
grant select on public.pulse_star_wallets to authenticated;
insert into public.pulse_star_wallets(user_id,balance) select id,1000 from public.profiles on conflict(user_id) do nothing;
create or replace function public.pulse_init_star_wallet()
returns trigger language plpgsql security definer set search_path=public as $$
begin insert into public.pulse_star_wallets(user_id,balance) values(new.id,1000) on conflict(user_id) do nothing; return new; end;
$$;
drop trigger if exists pulse_init_star_wallet_after_profile on public.profiles;
create trigger pulse_init_star_wallet_after_profile after insert on public.profiles for each row execute function public.pulse_init_star_wallet();
revoke all on function public.pulse_init_star_wallet() from public,anon,authenticated;

create table if not exists public.pulse_nft_inventory(id bigint generated always as identity primary key,user_id uuid not null unique references auth.users(id) on delete cascade,nft_code text not null default 'pulse-genesis-01',purchased_at timestamptz not null default now(),paid_stars integer not null default 1000 check(paid_stars=1000));
alter table public.pulse_nft_inventory enable row level security;
drop policy if exists pulse_nft_inventory_read_all on public.pulse_nft_inventory;
create policy pulse_nft_inventory_read_all on public.pulse_nft_inventory for select to authenticated using(true);
grant select on public.pulse_nft_inventory to authenticated;
create or replace function public.pulse_buy_nft()
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_owner boolean; v_balance bigint;
begin
 if v_uid is null then raise exception 'Войди в аккаунт'; end if;
 if exists(select 1 from public.pulse_nft_inventory where user_id=v_uid) then raise exception 'Этот NFT уже есть в твоей коллекции'; end if;
 select role='owner' into v_owner from public.profiles where id=v_uid;
 if not found then raise exception 'Профиль не найден'; end if;
 if not coalesce(v_owner,false) then
  insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
  update public.pulse_star_wallets set balance=balance-1000,updated_at=now() where user_id=v_uid and balance>=1000 returning balance into v_balance;
  if not found then raise exception 'Нужно 1000 ⭐. Сейчас на балансе: %',coalesce((select balance from public.pulse_star_wallets where user_id=v_uid),0); end if;
 end if;
 insert into public.pulse_nft_inventory(user_id,nft_code,paid_stars) values(v_uid,'pulse-genesis-01',1000);
 return jsonb_build_object('ok',true,'balance',v_balance,'unlimited',coalesce(v_owner,false),'nft_code','pulse-genesis-01');
end;
$$;
revoke all on function public.pulse_buy_nft() from public,anon;
grant execute on function public.pulse_buy_nft() to authenticated;
create or replace function public.pulse_record_game_score(p_game_code text,p_score integer)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_old integer; v_award integer:=0; v_balance bigint;
begin
 if v_uid is null then raise exception 'Требуется вход'; end if;
 if p_game_code not in ('2048','tic','memory','snake','reaction','quiz','chess') or p_score<0 or p_score>10000000 then raise exception 'Некорректный результат'; end if;
 select max(score) into v_old from public.pulse_game_scores where user_id=v_uid and game_code=p_game_code;
 insert into public.pulse_game_scores(user_id,game_code,score) values(v_uid,p_game_code,p_score);
 if v_old is null or p_score>v_old then
  v_award:=25; insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
  update public.pulse_star_wallets set balance=balance+v_award,updated_at=now() where user_id=v_uid returning balance into v_balance;
 end if;
 return jsonb_build_object('ok',true,'new_record',v_award>0,'stars_awarded',v_award,'balance',v_balance);
end;
$$;
revoke all on function public.pulse_record_game_score(text,integer) from public,anon;
grant execute on function public.pulse_record_game_score(text,integer) to authenticated;



-- Gift wallet initialization and precise insufficient-balance feedback.
create or replace function public.pulse_send_gift(target_user uuid, gift_code text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_cost integer; v_balance bigint; v_owner boolean;
begin
 if v_uid is null then raise exception 'Требуется вход'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Нельзя отправить подарок самому себе'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Получатель не найден'; end if;
 v_cost:=case gift_code when 'rose' then 15 when 'heart' then 25 when 'teddy' then 40 when 'cake' then 60 when 'star' then 80 when 'diamond' then 150 when 'rocket' then 250 when 'trophy' then 400 else null end;
 if v_cost is null then raise exception 'Неизвестный подарок'; end if;
 select role='owner' into v_owner from public.profiles where id=v_uid;
 if not coalesce(v_owner,false) then
  insert into public.pulse_snowflake_wallets(user_id,balance) values(v_uid,0) on conflict(user_id) do nothing;
  update public.pulse_snowflake_wallets set balance=balance-v_cost,updated_at=now() where user_id=v_uid and balance>=v_cost returning balance into v_balance;
  if not found then raise exception 'Недостаточно снежинок: нужно %, у тебя %',v_cost,coalesce((select balance from public.pulse_snowflake_wallets where user_id=v_uid),0); end if;
 end if;
 insert into public.pulse_gift_transfers(sender_id,recipient_id,gift_code,snowflakes) values(v_uid,target_user,gift_code,v_cost);
 return jsonb_build_object('ok',true,'cost',v_cost,'balance',v_balance,'unlimited',coalesce(v_owner,false));
end;
$$;
revoke all on function public.pulse_send_gift(uuid,text) from public,anon;
grant execute on function public.pulse_send_gift(uuid,text) to authenticated;


 
-- PULSE stars-only economy, 1-10 daily advent reward, multiple 10k NFT cards.
insert into public.pulse_star_wallets(user_id,balance)
select user_id,balance from public.pulse_snowflake_wallets
on conflict(user_id) do update
set balance=public.pulse_star_wallets.balance+excluded.balance,updated_at=now();

create or replace function public.pulse_claim_snowflakes()
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_date date:=(now() at time zone 'Asia/Almaty')::date; v_amount integer; v_balance bigint; v_owner boolean;
begin
 if v_uid is null then raise exception 'Требуется вход в аккаунт'; end if;
 if extract(month from v_date)<>12 then raise exception 'Адвент-календарь работает в декабре'; end if;
 select role='owner' into v_owner from public.profiles where id=v_uid;
 if not found then raise exception 'Профиль не найден'; end if;
 insert into public.pulse_snowflake_claims(user_id,claim_date,amount)
 values(v_uid,v_date,floor(random()*10)::integer+1)
 on conflict(user_id,claim_date) do nothing returning amount into v_amount;
 if v_amount is null then
  select amount into v_amount from public.pulse_snowflake_claims where user_id=v_uid and claim_date=v_date;
  if v_owner then return jsonb_build_object('amount',v_amount,'balance',null,'unlimited',true,'already_claimed',true,'claim_date',v_date); end if;
  select balance into v_balance from public.pulse_star_wallets where user_id=v_uid;
  return jsonb_build_object('amount',v_amount,'balance',coalesce(v_balance,0),'unlimited',false,'already_claimed',true,'claim_date',v_date);
 end if;
 if v_owner then return jsonb_build_object('amount',v_amount,'balance',null,'unlimited',true,'already_claimed',false,'claim_date',v_date); end if;
 insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000)
 on conflict(user_id) do update set balance=public.pulse_star_wallets.balance+v_amount,updated_at=now()
 returning balance into v_balance;
 return jsonb_build_object('amount',v_amount,'balance',v_balance,'unlimited',false,'already_claimed',false,'claim_date',v_date);
end;
$$;
revoke all on function public.pulse_claim_snowflakes() from public,anon;
grant execute on function public.pulse_claim_snowflakes() to authenticated;

create or replace function public.pulse_send_gift(target_user uuid, gift_code text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_cost integer; v_balance bigint; v_owner boolean;
begin
 if v_uid is null then raise exception 'Требуется вход'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Нельзя отправить подарок самому себе'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Получатель не найден'; end if;
 v_cost:=case gift_code when 'rose' then 15 when 'heart' then 25 when 'teddy' then 40 when 'cake' then 60 when 'star' then 80 when 'diamond' then 150 when 'rocket' then 250 when 'trophy' then 400 else null end;
 if v_cost is null then raise exception 'Неизвестный подарок'; end if;
 select role='owner' into v_owner from public.profiles where id=v_uid;
 if not coalesce(v_owner,false) then
  insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
  update public.pulse_star_wallets set balance=balance-v_cost,updated_at=now()
  where user_id=v_uid and balance>=v_cost returning balance into v_balance;
  if not found then raise exception 'Недостаточно звёзд: нужно %, у тебя %',v_cost,coalesce((select balance from public.pulse_star_wallets where user_id=v_uid),0); end if;
 end if;
 insert into public.pulse_gift_transfers(sender_id,recipient_id,gift_code,snowflakes) values(v_uid,target_user,gift_code,v_cost);
 return jsonb_build_object('ok',true,'cost',v_cost,'balance',v_balance,'unlimited',coalesce(v_owner,false));
end;
$$;
revoke all on function public.pulse_send_gift(uuid,text) from public,anon;
grant execute on function public.pulse_send_gift(uuid,text) to authenticated;

alter table public.pulse_nft_inventory drop constraint if exists pulse_nft_inventory_user_id_key;
alter table public.pulse_nft_inventory drop constraint if exists pulse_nft_inventory_paid_stars_check;
alter table public.pulse_nft_inventory alter column paid_stars set default 10000;
alter table public.pulse_nft_inventory add constraint pulse_nft_inventory_paid_stars_check check(paid_stars=10000);
create unique index if not exists pulse_nft_inventory_user_code_uidx on public.pulse_nft_inventory(user_id,nft_code);

drop function if exists public.pulse_buy_nft();
create or replace function public.pulse_buy_nft(p_nft_code text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_owner boolean; v_balance bigint; v_name text;
begin
 if v_uid is null then raise exception 'Войди в аккаунт'; end if;
 v_name:=case p_nft_code when 'genesis' then 'PULSE Genesis' when 'ice' then 'Arctic' when 'neon' then 'Neon' when 'royal' then 'Royal' when 'shadow' then 'Shadow' when 'cosmic' then 'Cosmic' else null end;
 if v_name is null then raise exception 'Неизвестная NFT-карточка'; end if;
 if exists(select 1 from public.pulse_nft_inventory where user_id=v_uid and nft_code=p_nft_code) then raise exception 'Эта карточка уже есть в твоей коллекции'; end if;
 select role='owner' into v_owner from public.profiles where id=v_uid;
 if not found then raise exception 'Профиль не найден'; end if;
 if not coalesce(v_owner,false) then
  insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
  update public.pulse_star_wallets set balance=balance-10000,updated_at=now() where user_id=v_uid and balance>=10000 returning balance into v_balance;
  if not found then raise exception 'Нужно 10 000 ⭐. Сейчас на балансе: %',coalesce((select balance from public.pulse_star_wallets where user_id=v_uid),0); end if;
 end if;
 insert into public.pulse_nft_inventory(user_id,nft_code,paid_stars) values(v_uid,p_nft_code,10000);
 return jsonb_build_object('ok',true,'balance',v_balance,'unlimited',coalesce(v_owner,false),'nft_code',p_nft_code);
end;
$$;
revoke all on function public.pulse_buy_nft(text) from public,anon;
grant execute on function public.pulse_buy_nft(text) to authenticated;


-- PULSE profile customization, gift captions and transferable collectible cards.
alter table public.profiles add column if not exists profile_theme text not null default 'ocean';
do $$ begin
  if not exists (select 1 from pg_constraint where conname='profiles_profile_theme_check' and conrelid='public.profiles'::regclass) then
    alter table public.profiles add constraint profiles_profile_theme_check
      check (profile_theme in ('ocean','violet','rose','emerald','sunset','midnight'));
  end if;
end $$;
grant update(profile_theme) on public.profiles to authenticated;

alter table public.pulse_gift_transfers add column if not exists caption text not null default '';
drop policy if exists pulse_gifts_profile_history_read on public.pulse_gift_transfers;
create policy pulse_gifts_profile_history_read on public.pulse_gift_transfers
 for select to authenticated using (true);

drop function if exists public.pulse_send_gift(uuid,text);
create or replace function public.pulse_send_gift(target_user uuid, gift_code text, p_caption text default '')
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare v_uid uuid:=auth.uid(); v_cost integer; v_balance bigint; v_owner boolean; v_caption text;
begin
 if v_uid is null then raise exception 'Требуется вход'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Нельзя отправить подарок самому себе'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Получатель не найден'; end if;
 v_cost:=case gift_code when 'rose' then 15 when 'heart' then 25 when 'teddy' then 40 when 'cake' then 60 when 'star' then 80 when 'diamond' then 150 when 'rocket' then 250 when 'trophy' then 400 else null end;
 if v_cost is null then raise exception 'Неизвестный подарок'; end if;
 v_caption:=left(trim(coalesce(p_caption,'')),160);
 select role='owner' into v_owner from public.profiles where id=v_uid;
 if not coalesce(v_owner,false) then
   insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
   update public.pulse_star_wallets set balance=balance-v_cost,updated_at=now()
   where user_id=v_uid and balance>=v_cost returning balance into v_balance;
   if not found then raise exception 'Недостаточно звёзд: нужно %, у тебя %',v_cost,coalesce((select balance from public.pulse_star_wallets where user_id=v_uid),0); end if;
 end if;
 insert into public.pulse_gift_transfers(sender_id,recipient_id,gift_code,snowflakes,caption)
 values(v_uid,target_user,gift_code,v_cost,v_caption);
 return jsonb_build_object('ok',true,'cost',v_cost,'balance',v_balance,'unlimited',coalesce(v_owner,false));
end;
$function$;
revoke all on function public.pulse_send_gift(uuid,text,text) from public, anon;
grant execute on function public.pulse_send_gift(uuid,text,text) to authenticated;

create table if not exists public.pulse_nft_transfers (
 id bigint generated by default as identity primary key,
 sender_id uuid not null references public.profiles(id) on delete cascade,
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 nft_code text not null check (nft_code in ('genesis','ice','neon','royal','shadow','cosmic')),
 caption text not null default '',
 created_at timestamptz not null default now(),
 constraint pulse_nft_transfers_no_self check (sender_id <> recipient_id)
);
alter table public.pulse_nft_transfers enable row level security;
drop policy if exists pulse_nft_transfers_read_authenticated on public.pulse_nft_transfers;
create policy pulse_nft_transfers_read_authenticated on public.pulse_nft_transfers
 for select to authenticated using (true);
grant select on public.pulse_nft_transfers to authenticated;

create or replace function public.pulse_transfer_nft(target_user uuid, p_nft_code text, p_caption text default '')
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare v_uid uuid:=auth.uid(); v_item_id bigint; v_caption text:=left(trim(coalesce(p_caption,'')),160);
begin
 if v_uid is null then raise exception 'Войди в аккаунт'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Нельзя отправить NFT самому себе'; end if;
 if p_nft_code not in ('genesis','ice','neon','royal','shadow','cosmic') then raise exception 'Неизвестная NFT-карточка'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Получатель не найден'; end if;
 select id into v_item_id from public.pulse_nft_inventory where user_id=v_uid and nft_code=p_nft_code for update;
 if v_item_id is null then raise exception 'Этой NFT нет в твоей коллекции'; end if;
 delete from public.pulse_nft_inventory where id=v_item_id;
 insert into public.pulse_nft_inventory(user_id,nft_code,paid_stars) values(target_user,p_nft_code,0);
 insert into public.pulse_nft_transfers(sender_id,recipient_id,nft_code,caption) values(v_uid,target_user,p_nft_code,v_caption);
 return jsonb_build_object('ok',true,'nft_code',p_nft_code,'recipient_id',target_user);
end;
$function$;
revoke all on function public.pulse_transfer_nft(uuid,text,text) from public, anon;
grant execute on function public.pulse_transfer_nft(uuid,text,text) to authenticated;


-- Allow receiving multiple copies of the same NFT.
drop index if exists public.pulse_nft_inventory_user_code_uidx;


-- Chat gift delivery: gift transfer and visible chat message are one transaction.
create or replace function public.pulse_send_gift_in_chat(
  target_user uuid,
  gift_code text,
  p_caption text,
  p_room_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_result jsonb;
  v_username text;
  v_name text;
  v_icon text;
  v_caption text := left(trim(coalesce(p_caption, '')), 160);
begin
  if auth.uid() is null then raise exception 'Требуется вход'; end if;
  if p_room_id is null or not public.pulse_can_access_chat_room(p_room_id) then
    raise exception 'Нет доступа к этому чату';
  end if;
  if not exists (
    select 1 from public.chat_rooms r
    where r.id = p_room_id
      and (
        r.room_type = 'school'
        or (r.class_id is not null and exists (
          select 1 from public.profiles p where p.id = target_user and p.class_id = r.class_id
        ))
        or exists (select 1 from public.chat_room_members m where m.room_id = r.id and m.user_id = target_user)
      )
  ) then raise exception 'Получатель не состоит в этом чате'; end if;
  v_result := public.pulse_send_gift(target_user, gift_code, v_caption);
  select username into v_username from public.profiles where id = target_user;
  v_name := case gift_code when 'rose' then 'Роза' when 'heart' then 'Сердце' when 'teddy' then 'Мишка' when 'cake' then 'Торт' when 'star' then 'Звезда' when 'diamond' then 'Алмаз' when 'rocket' then 'Ракета' when 'trophy' then 'Кубок' else 'Подарок' end;
  v_icon := case gift_code when 'rose' then '🌹' when 'heart' then '❤️' when 'teddy' then '🧸' when 'cake' then '🎂' when 'star' then '⭐' when 'diamond' then '💎' when 'rocket' then '🚀' when 'trophy' then '🏆' else '🎁' end;
  insert into public.messages(room_id, sender_id, body)
  values (p_room_id, auth.uid(),
    '🎁 Подарок для @' || coalesce(nullif(v_username, ''), 'пользователя') ||
    ': ' || v_icon || ' ' || v_name ||
    case when v_caption <> '' then ' — «' || v_caption || '»' else '' end);
  return v_result;
end;
$function$;
revoke all on function public.pulse_send_gift_in_chat(uuid, text, text, uuid) from public, anon;
grant execute on function public.pulse_send_gift_in_chat(uuid, text, text, uuid) to authenticated;


-- Telegram-style NFT gifts: buy a fresh collectible with stars and deliver it to another profile atomically.
create or replace function public.pulse_send_nft_gift(
  target_user uuid,
  p_nft_code text,
  p_caption text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_owner boolean := false;
  v_balance bigint;
  v_caption text := left(trim(coalesce(p_caption, '')), 160);
begin
  if v_uid is null then raise exception 'Требуется вход в аккаунт'; end if;
  if target_user is null or target_user = v_uid then raise exception 'Нельзя отправить подарок самому себе'; end if;
  if p_nft_code not in ('genesis','ice','neon','royal','shadow','cosmic') then
    raise exception 'Неизвестная NFT-карточка';
  end if;
  if not exists(select 1 from public.profiles where id = target_user) then
    raise exception 'Получатель не найден';
  end if;

  select (role = 'owner') into v_owner from public.profiles where id = v_uid;
  if not found then raise exception 'Профиль отправителя не найден'; end if;

  if not coalesce(v_owner, false) then
    insert into public.pulse_star_wallets(user_id, balance)
    values(v_uid, 1000)
    on conflict(user_id) do nothing;

    update public.pulse_star_wallets
       set balance = balance - 10000, updated_at = now()
     where user_id = v_uid and balance >= 10000
     returning balance into v_balance;

    if not found then
      raise exception 'Недостаточно звёзд: для подарка нужно 10 000 ⭐';
    end if;
  end if;

  insert into public.pulse_nft_inventory(user_id, nft_code, paid_stars)
  values(target_user, p_nft_code, 10000);

  insert into public.pulse_nft_transfers(sender_id, recipient_id, nft_code, caption)
  values(v_uid, target_user, p_nft_code, v_caption);

  return jsonb_build_object(
    'ok', true,
    'nft_code', p_nft_code,
    'recipient_id', target_user,
    'cost', 10000,
    'balance', v_balance,
    'unlimited', coalesce(v_owner, false)
  );
end;
$function$;

revoke all on function public.pulse_send_nft_gift(uuid, text, text) from public, anon;
grant execute on function public.pulse_send_nft_gift(uuid, text, text) to authenticated;


-- PULSE gift catalog expansion and variable-priced collectible NFT series (Dec 2026)
alter table public.pulse_gift_transfers drop constraint if exists pulse_gift_transfers_gift_code_check;
alter table public.pulse_gift_transfers add constraint pulse_gift_transfers_gift_code_check
check (gift_code = any (array['rose','heart','teddy','cake','star','diamond','rocket','trophy','tulips','balloons','perfume','ring','crown']::text[]));

create or replace function public.pulse_send_gift(target_user uuid, gift_code text, p_caption text default '')
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_cost integer; v_balance bigint; v_owner boolean; v_caption text;
begin
 if v_uid is null then raise exception 'Требуется вход'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Нельзя отправить подарок самому себе'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Получатель не найден'; end if;
 v_cost:=case gift_code
  when 'rose' then 15 when 'heart' then 25 when 'teddy' then 40 when 'cake' then 60
  when 'star' then 80 when 'diamond' then 150 when 'rocket' then 250 when 'trophy' then 400
  when 'tulips' then 100 when 'balloons' then 125 when 'perfume' then 200
  when 'ring' then 350 when 'crown' then 500 else null end;
 if v_cost is null then raise exception 'Неизвестный подарок'; end if;
 v_caption:=left(trim(coalesce(p_caption,'')),160);
 select role='owner' into v_owner from public.profiles where id=v_uid;
 if not coalesce(v_owner,false) then
   insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
   update public.pulse_star_wallets set balance=balance-v_cost,updated_at=now()
   where user_id=v_uid and balance>=v_cost returning balance into v_balance;
   if not found then raise exception 'Недостаточно звёзд: нужно %, у тебя %',v_cost,coalesce((select balance from public.pulse_star_wallets where user_id=v_uid),0); end if;
 end if;
 insert into public.pulse_gift_transfers(sender_id,recipient_id,gift_code,snowflakes,caption) values(v_uid,target_user,gift_code,v_cost,v_caption);
 return jsonb_build_object('ok',true,'cost',v_cost,'balance',v_balance,'unlimited',coalesce(v_owner,false));
end;
$$;
revoke all on function public.pulse_send_gift(uuid,text,text) from public,anon;
grant execute on function public.pulse_send_gift(uuid,text,text) to authenticated;

alter table public.pulse_nft_transfers add column if not exists paid_stars integer not null default 10000;
alter table public.pulse_nft_inventory drop constraint if exists pulse_nft_inventory_paid_stars_check;
alter table public.pulse_nft_inventory add constraint pulse_nft_inventory_paid_stars_check check (paid_stars between 1 and 100000);

create or replace function public.pulse_buy_nft(p_nft_code text)
returns jsonb language plpgsql security definer set search_path=public as $function$
declare v_uid uuid:=auth.uid(); v_owner boolean; v_balance bigint; v_name text; v_cost integer;
begin
 if v_uid is null then raise exception 'Войди в аккаунт'; end if;
 v_name:=case p_nft_code when 'genesis' then 'PULSE Genesis' when 'ice' then 'Arctic' when 'neon' then 'Neon' when 'royal' then 'Royal' when 'shadow' then 'Shadow' when 'cosmic' then 'Cosmic' else null end;
 v_cost:=case p_nft_code when 'genesis' then 8000 when 'ice' then 12000 when 'neon' then 16000 when 'royal' then 22000 when 'shadow' then 26000 when 'cosmic' then 32000 else null end;
 if v_name is null then raise exception 'Неизвестная NFT-карточка'; end if;
 if exists(select 1 from public.pulse_nft_inventory where user_id=v_uid and nft_code=p_nft_code) then raise exception 'Эта карточка уже есть в твоей коллекции'; end if;
 select role='owner' into v_owner from public.profiles where id=v_uid;
 if not found then raise exception 'Профиль не найден'; end if;
 if not coalesce(v_owner,false) then
  insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
  update public.pulse_star_wallets set balance=balance-v_cost,updated_at=now() where user_id=v_uid and balance>=v_cost returning balance into v_balance;
  if not found then raise exception 'Нужно % ⭐. Сейчас на балансе: %',v_cost,coalesce((select balance from public.pulse_star_wallets where user_id=v_uid),0); end if;
 end if;
 insert into public.pulse_nft_inventory(user_id,nft_code,paid_stars) values(v_uid,p_nft_code,v_cost);
 return jsonb_build_object('ok',true,'balance',v_balance,'unlimited',coalesce(v_owner,false),'nft_code',p_nft_code,'cost',v_cost);
end;
$function$;
revoke all on function public.pulse_buy_nft(text) from public,anon;
grant execute on function public.pulse_buy_nft(text) to authenticated;

create or replace function public.pulse_send_nft_gift(target_user uuid,p_nft_code text,p_caption text default '')
returns jsonb language plpgsql security definer set search_path=public as $function$
declare v_uid uuid:=auth.uid(); v_owner boolean:=false; v_balance bigint; v_caption text:=left(trim(coalesce(p_caption,'')),160); v_cost integer;
begin
 if v_uid is null then raise exception 'Требуется вход в аккаунт'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Нельзя отправить подарок самому себе'; end if;
 v_cost:=case p_nft_code when 'genesis' then 8000 when 'ice' then 12000 when 'neon' then 16000 when 'royal' then 22000 when 'shadow' then 26000 when 'cosmic' then 32000 else null end;
 if v_cost is null then raise exception 'Неизвестная NFT-карточка'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Получатель не найден'; end if;
 select (role='owner') into v_owner from public.profiles where id=v_uid;
 if not found then raise exception 'Профиль отправителя не найден'; end if;
 if not coalesce(v_owner,false) then
  insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
  update public.pulse_star_wallets set balance=balance-v_cost,updated_at=now() where user_id=v_uid and balance>=v_cost returning balance into v_balance;
  if not found then raise exception 'Недостаточно звёзд: для этого подарка нужно % ⭐',v_cost; end if;
 end if;
 insert into public.pulse_nft_inventory(user_id,nft_code,paid_stars) values(target_user,p_nft_code,v_cost);
 insert into public.pulse_nft_transfers(sender_id,recipient_id,nft_code,caption,paid_stars) values(v_uid,target_user,p_nft_code,v_caption,v_cost);
 return jsonb_build_object('ok',true,'nft_code',p_nft_code,'recipient_id',target_user,'cost',v_cost,'balance',v_balance,'unlimited',coalesce(v_owner,false));
end;
$function$;
revoke all on function public.pulse_send_nft_gift(uuid,text,text) from public,anon;
grant execute on function public.pulse_send_nft_gift(uuid,text,text) to authenticated;


-- NFT gifts: create/open the direct chat, insert the collectible message, and return its room id.
create or replace function public.pulse_send_nft_gift_and_chat(
  target_user uuid,
  p_nft_code text,
  p_caption text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_result jsonb;
  v_room uuid;
  v_caption text := left(trim(coalesce(p_caption,'')),160);
begin
  if auth.uid() is null then raise exception 'Требуется вход в аккаунт'; end if;
  if target_user is null or target_user = auth.uid() then raise exception 'Нельзя отправить подарок самому себе'; end if;
  v_result := public.pulse_send_nft_gift(target_user, p_nft_code, v_caption);
  v_room := public.pulse_create_direct_chat(target_user);
  insert into public.messages(room_id,sender_id,body)
  values(v_room,auth.uid(),'[[PULSE_NFT:'||p_nft_code||']]'||
    case when v_caption<>'' then E'\\n'||v_caption else '' end);
  return v_result || jsonb_build_object('room_id',v_room);
end;
$function$;
revoke all on function public.pulse_send_nft_gift_and_chat(uuid,text,text) from public, anon;
grant execute on function public.pulse_send_nft_gift_and_chat(uuid,text,text) to authenticated;


-- Fix NFT transfers: preserve the original paid_stars value so the receiver
-- satisfies pulse_nft_inventory_paid_stars_check (paid_stars must be >= 1).
create or replace function public.pulse_transfer_nft(
  target_user uuid,
  p_nft_code text,
  p_caption text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $function$
declare
  v_uid uuid := auth.uid();
  v_item_id bigint;
  v_paid_stars integer;
  v_caption text := left(trim(coalesce(p_caption, '')), 160);
begin
  if v_uid is null then raise exception 'Войди в аккаунт'; end if;
  if target_user is null or target_user = v_uid then raise exception 'Нельзя отправить NFT самому себе'; end if;
  if p_nft_code not in ('genesis','ice','neon','royal','shadow','cosmic') then
    raise exception 'Неизвестная NFT-карточка';
  end if;
  if not exists(select 1 from public.profiles where id = target_user) then
    raise exception 'Получатель не найден';
  end if;

  select id, paid_stars
    into v_item_id, v_paid_stars
    from public.pulse_nft_inventory
   where user_id = v_uid and nft_code = p_nft_code
   order by purchased_at, id
   for update
   limit 1;

  if v_item_id is null then raise exception 'Этой NFT нет в твоей коллекции'; end if;

  delete from public.pulse_nft_inventory where id = v_item_id;

  insert into public.pulse_nft_inventory(user_id, nft_code, paid_stars)
  values(target_user, p_nft_code, greatest(coalesce(v_paid_stars, 1), 1));

  insert into public.pulse_nft_transfers(sender_id, recipient_id, nft_code, caption, paid_stars)
  values(v_uid, target_user, p_nft_code, v_caption, greatest(coalesce(v_paid_stars, 1), 1));

  return jsonb_build_object('ok', true, 'nft_code', p_nft_code, 'recipient_id', target_user);
end;
$function$;

revoke all on function public.pulse_transfer_nft(uuid, text, text) from public, anon;
grant execute on function public.pulse_transfer_nft(uuid, text, text) to authenticated;


-- Current NFT catalog and transfer fixes (includes "Ты мне нравишься" for 2,000 stars).
alter table public.pulse_nft_transfers drop constraint if exists pulse_nft_transfers_nft_code_check;
alter table public.pulse_nft_transfers add constraint pulse_nft_transfers_nft_code_check
  check (nft_code in ('genesis','ice','neon','royal','shadow','cosmic','like_you'));

create or replace function public.pulse_buy_nft(p_nft_code text)
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_owner boolean:=false; v_balance bigint; v_cost integer;
begin
 if v_uid is null then raise exception 'Войди в аккаунт'; end if;
 v_cost:=case p_nft_code when 'genesis' then 8000 when 'ice' then 12000 when 'neon' then 16000 when 'royal' then 22000 when 'shadow' then 26000 when 'cosmic' then 32000 when 'like_you' then 2000 else null end;
 if v_cost is null then raise exception 'Неизвестная NFT-карточка'; end if;
 select (role='owner') into v_owner from public.profiles where id=v_uid;
 if not found then raise exception 'Профиль не найден'; end if;
 if not coalesce(v_owner,false) then
  insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
  update public.pulse_star_wallets set balance=balance-v_cost,updated_at=now() where user_id=v_uid and balance>=v_cost returning balance into v_balance;
  if not found then raise exception 'Нужно % ⭐. Сейчас на балансе: %',v_cost,coalesce((select balance from public.pulse_star_wallets where user_id=v_uid),0); end if;
 end if;
 insert into public.pulse_nft_inventory(user_id,nft_code,paid_stars) values(v_uid,p_nft_code,v_cost);
 return jsonb_build_object('ok',true,'balance',v_balance,'unlimited',coalesce(v_owner,false),'nft_code',p_nft_code,'cost',v_cost);
end; $$;
revoke all on function public.pulse_buy_nft(text) from public,anon;
grant execute on function public.pulse_buy_nft(text) to authenticated;

create or replace function public.pulse_send_nft_gift(target_user uuid,p_nft_code text,p_caption text default '')
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_owner boolean:=false; v_balance bigint; v_caption text:=left(trim(coalesce(p_caption,'')),160); v_cost integer;
begin
 if v_uid is null then raise exception 'Требуется вход в аккаунт'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Нельзя отправить подарок самому себе'; end if;
 v_cost:=case p_nft_code when 'genesis' then 8000 when 'ice' then 12000 when 'neon' then 16000 when 'royal' then 22000 when 'shadow' then 26000 when 'cosmic' then 32000 when 'like_you' then 2000 else null end;
 if v_cost is null then raise exception 'Неизвестная NFT-карточка'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Получатель не найден'; end if;
 select (role='owner') into v_owner from public.profiles where id=v_uid;
 if not found then raise exception 'Профиль отправителя не найден'; end if;
 if not coalesce(v_owner,false) then
  insert into public.pulse_star_wallets(user_id,balance) values(v_uid,1000) on conflict(user_id) do nothing;
  update public.pulse_star_wallets set balance=balance-v_cost,updated_at=now() where user_id=v_uid and balance>=v_cost returning balance into v_balance;
  if not found then raise exception 'Недостаточно звёзд: для этого подарка нужно % ⭐',v_cost; end if;
 end if;
 insert into public.pulse_nft_inventory(user_id,nft_code,paid_stars) values(target_user,p_nft_code,v_cost);
 insert into public.pulse_nft_transfers(sender_id,recipient_id,nft_code,caption,paid_stars) values(v_uid,target_user,p_nft_code,v_caption,v_cost);
 return jsonb_build_object('ok',true,'nft_code',p_nft_code,'recipient_id',target_user,'cost',v_cost,'balance',v_balance,'unlimited',coalesce(v_owner,false));
end; $$;
revoke all on function public.pulse_send_nft_gift(uuid,text,text) from public,anon;
grant execute on function public.pulse_send_nft_gift(uuid,text,text) to authenticated;

create or replace function public.pulse_transfer_nft(target_user uuid,p_nft_code text,p_caption text default '')
returns jsonb language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_item_id bigint; v_paid_stars integer; v_caption text:=left(trim(coalesce(p_caption,'')),160);
begin
 if v_uid is null then raise exception 'Войди в аккаунт'; end if;
 if target_user is null or target_user=v_uid then raise exception 'Нельзя отправить NFT самому себе'; end if;
 if p_nft_code not in ('genesis','ice','neon','royal','shadow','cosmic','like_you') then raise exception 'Неизвестная NFT-карточка'; end if;
 if not exists(select 1 from public.profiles where id=target_user) then raise exception 'Получатель не найден'; end if;
 select id,paid_stars into v_item_id,v_paid_stars from public.pulse_nft_inventory
  where user_id=v_uid and nft_code=p_nft_code order by purchased_at,id limit 1 for update;
 if v_item_id is null then raise exception 'Этой NFT нет в твоей коллекции'; end if;
 delete from public.pulse_nft_inventory where id=v_item_id;
 insert into public.pulse_nft_inventory(user_id,nft_code,paid_stars) values(target_user,p_nft_code,greatest(coalesce(v_paid_stars,1),1));
 insert into public.pulse_nft_transfers(sender_id,recipient_id,nft_code,caption,paid_stars) values(v_uid,target_user,p_nft_code,v_caption,greatest(coalesce(v_paid_stars,1),1));
 return jsonb_build_object('ok',true,'nft_code',p_nft_code,'recipient_id',target_user);
end; $$;
revoke all on function public.pulse_transfer_nft(uuid,text,text) from public,anon;
grant execute on function public.pulse_transfer_nft(uuid,text,text) to authenticated;
