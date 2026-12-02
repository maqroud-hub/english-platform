-- منصة تعليم الإنجليزي — جداول Supabase
-- الصق هذا الملف كاملاً في: Supabase ← SQL Editor ← New query ← Run

-- 1) ملف كل مستخدم (طالب أو معلم)
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  role text not null default 'student' check (role in ('student','teacher')),
  created_at timestamptz not null default now()
);

-- 2) الكلمات التي حفظها الطالب
create table if not exists public.progress (
  user_id uuid not null references auth.users(id) on delete cascade,
  item_key text not null,          -- مثل verbs:go أو adjectives:big
  section text not null check (section in ('verbs','adjectives')),
  learned boolean not null default true,
  updated_at timestamptz not null default now(),
  primary key (user_id, item_key)
);

-- 3) نتائج الاختبارات
create table if not exists public.quiz_results (
  id bigint generated always as identity primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  section text not null check (section in ('verbs','adjectives')),
  score int not null check (score >= 0),
  total int not null check (total > 0),
  created_at timestamptz not null default now()
);

-- إنشاء ملف تلقائي لكل مستخدم جديد (دائماً كطالب)
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name', ''));
  return new;
end $$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- هل المستخدم الحالي معلم؟
create or replace function public.is_teacher()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'teacher');
$$;

-- منع الطالب من ترقية نفسه إلى معلم
create or replace function public.keep_role()
returns trigger language plpgsql as $$
begin
  if new.role <> old.role and auth.uid() is not null then
    new.role := old.role;
  end if;
  return new;
end $$;

drop trigger if exists profiles_keep_role on public.profiles;
create trigger profiles_keep_role
  before update on public.profiles
  for each row execute function public.keep_role();

-- الصلاحيات: كل واحد يشوف بياناته فقط، والمعلم يشوف بيانات الجميع
alter table public.profiles enable row level security;
alter table public.progress enable row level security;
alter table public.quiz_results enable row level security;

drop policy if exists "profiles read" on public.profiles;
create policy "profiles read" on public.profiles
  for select using (id = auth.uid() or public.is_teacher());
drop policy if exists "profiles update own" on public.profiles;
create policy "profiles update own" on public.profiles
  for update using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "progress read" on public.progress;
create policy "progress read" on public.progress
  for select using (user_id = auth.uid() or public.is_teacher());
drop policy if exists "progress write own" on public.progress;
create policy "progress write own" on public.progress
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "quiz read" on public.quiz_results;
create policy "quiz read" on public.quiz_results
  for select using (user_id = auth.uid() or public.is_teacher());
drop policy if exists "quiz insert own" on public.quiz_results;
create policy "quiz insert own" on public.quiz_results
  for insert with check (user_id = auth.uid());

-- لتحويل حسابك إلى معلم: Table Editor ← profiles ← غيّر role إلى teacher
