-- ════════════════════════════════════════════════════════════════════════
-- ميزانيتي - Supabase Schema
-- نفّذ هذا الملف كاملاً في Supabase SQL Editor (Project > SQL Editor > New query)
-- ════════════════════════════════════════════════════════════════════════

-- تفعيل UUID
create extension if not exists "uuid-ossp";

-- ───────────────────────────────────────────────────────────────────────
-- 1) profiles - بيانات المستخدم والإعدادات العامة
-- ───────────────────────────────────────────────────────────────────────
create table profiles (
  id uuid references auth.users on delete cascade primary key,
  full_name text,
  currency text default 'SAR',
  start_month int default 0,          -- 0=يناير ... 11=ديسمبر
  start_year int default extract(year from now()),
  start_balance numeric default 0,    -- الرصيد الحالي عند بداية الاستخدام
  household_id uuid,                  -- لربط أفراد نفس العائلة/الفريق ببعض
  created_at timestamptz default now()
);

-- ───────────────────────────────────────────────────────────────────────
-- 2) households - لدعم المشاركة العائلية/الفريق (اختياري)
-- ───────────────────────────────────────────────────────────────────────
create table households (
  id uuid primary key default uuid_generate_v4(),
  name text not null,
  owner_id uuid references auth.users not null,
  created_at timestamptz default now()
);

create table household_members (
  household_id uuid references households on delete cascade,
  user_id uuid references auth.users on delete cascade,
  role text default 'member',  -- 'owner' | 'member'
  primary key (household_id, user_id)
);

-- ───────────────────────────────────────────────────────────────────────
-- 3) income_entries - جدول الدخل لكل شهر
-- ───────────────────────────────────────────────────────────────────────
create table income_entries (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  year int not null,
  month int not null,              -- 0-11
  name text not null,
  estimated numeric default 0,
  actual numeric default 0,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ───────────────────────────────────────────────────────────────────────
-- 4) fixed_expenses - الالتزامات الثابتة
-- ───────────────────────────────────────────────────────────────────────
create table fixed_expenses (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  year int not null,
  month int not null,
  name text not null,
  estimated numeric default 0,
  actual numeric default 0,
  is_loan_linked boolean default false,  -- true إذا كان مسحوب تلقائياً من جدول الديون
  loan_id uuid,                          -- مرجع اختياري للقرض المرتبط
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ───────────────────────────────────────────────────────────────────────
-- 5) variable_expenses - المصاريف المتغيرة (فيها تصنيف)
-- ───────────────────────────────────────────────────────────────────────
create table variable_expenses (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  year int not null,
  month int not null,
  name text not null,
  estimated numeric default 0,
  actual numeric default 0,
  category text,  -- بنزين / مطعم / بقالة / فواتير وخدمات / ... إلخ
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ───────────────────────────────────────────────────────────────────────
-- 6) savings_entries - المدخرات الشهرية (مع تفاصيل العائد)
-- ───────────────────────────────────────────────────────────────────────
create table savings_entries (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  year int not null,
  month int not null,
  name text not null,
  planned numeric default 0,
  actual numeric default 0,
  place text,                      -- مكان الادخار (بنك، صندوق، إلخ)
  has_return boolean default false,
  return_pct numeric default 0,
  start_date date,                 -- لو كانت وديعة لها مدة
  term_months int,                 -- مدة الوديعة بالأشهر
  distribution_type text,          -- شهري / ربع سنوي / نصف سنوي / سنوي / عند الاستحقاق
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ───────────────────────────────────────────────────────────────────────
-- 7) month_settings - إعدادات كل شهر (هدف الادخار، إلخ)
-- ───────────────────────────────────────────────────────────────────────
create table month_settings (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  year int not null,
  month int not null,
  savings_target_pct numeric default 0.20,
  unique(user_id, year, month)
);

-- ───────────────────────────────────────────────────────────────────────
-- 8) loans - الديون والقروض الرسمية (تقسيطات بمدة محددة)
-- ───────────────────────────────────────────────────────────────────────
create table loans (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  name text not null,
  total_amount numeric not null,
  start_date date not null,
  months_count int,                -- إدخال المستخدم (اختياري)
  monthly_payment_input numeric,   -- إدخال المستخدم (اختياري، البديل عن months_count)
  monthly_payment numeric,         -- محسوب: total_amount/months_count أو القيمة المدخلة
  end_date date,                   -- محسوب: start_date + months_count
  notes text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ───────────────────────────────────────────────────────────────────────
-- 9) personal_debts - ديون شخصية (لأشخاص، بدون تقسيط رسمي بالضرورة)
-- ───────────────────────────────────────────────────────────────────────
create table personal_debts (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  creditor_name text not null,
  amount numeric not null,
  received_date date,
  due_date date,
  is_paid boolean default false,
  notes text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ───────────────────────────────────────────────────────────────────────
-- 10) goals - الأهداف والمشتريات (قائمة أمنيات غير مرتبطة بشهر)
-- ───────────────────────────────────────────────────────────────────────
create table goals (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  name text not null,
  estimated_cost numeric default 0,
  category text,      -- احتياج / حاجة / رغبة
  priority text,       -- عالية / متوسطة / منخفضة
  status text default 'لم يُشترى',  -- لم يُشترى / قيد التوفير / تم الشراء
  notes text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ───────────────────────────────────────────────────────────────────────
-- 11) prior_savings - مدخرات سابقة قبل بدء استخدام التطبيق
-- ───────────────────────────────────────────────────────────────────────
create table prior_savings (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  name text not null,
  place text,
  amount numeric not null,
  has_return boolean default false,
  return_pct numeric default 0,
  created_at timestamptz default now()
);

-- ════════════════════════════════════════════════════════════════════════
-- ROW LEVEL SECURITY (RLS) - كل مستخدم يشوف بياناته فقط، أو بيانات عائلته
-- ════════════════════════════════════════════════════════════════════════

alter table profiles enable row level security;
alter table households enable row level security;
alter table household_members enable row level security;
alter table income_entries enable row level security;
alter table fixed_expenses enable row level security;
alter table variable_expenses enable row level security;
alter table savings_entries enable row level security;
alter table month_settings enable row level security;
alter table loans enable row level security;
alter table personal_debts enable row level security;
alter table goals enable row level security;
alter table prior_savings enable row level security;

-- دالة مساعدة: هل المستخدم عضو في نفس household لصاحب الصف؟
create or replace function is_household_member(target_household_id uuid)
returns boolean as $$
  select exists (
    select 1 from household_members
    where household_id = target_household_id
    and user_id = auth.uid()
  );
$$ language sql security definer stable;

-- profiles: كل مستخدم يدير ملفه فقط
create policy "select own profile" on profiles for select using (auth.uid() = id);
create policy "update own profile" on profiles for update using (auth.uid() = id);
create policy "insert own profile" on profiles for insert with check (auth.uid() = id);

-- households: الأعضاء يشوفون، المالك يعدّل
create policy "select household if member" on households for select
  using (owner_id = auth.uid() or is_household_member(id));
create policy "insert household" on households for insert with check (owner_id = auth.uid());
create policy "update household if owner" on households for update using (owner_id = auth.uid());

-- household_members
create policy "select members of own household" on household_members for select
  using (user_id = auth.uid() or is_household_member(household_id));
create policy "insert self as member" on household_members for insert with check (user_id = auth.uid());

-- نمط موحّد لباقي الجداول (income_entries, fixed_expenses, variable_expenses,
-- savings_entries, month_settings, loans, personal_debts, goals, prior_savings):
-- المستخدم يشوف/يعدّل صفوفه، أو صفوف household يكون عضو فيها

create policy "select own or household income" on income_entries for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own income" on income_entries for insert with check (user_id = auth.uid());
create policy "update own or household income" on income_entries for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household income" on income_entries for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

create policy "select own or household fixed" on fixed_expenses for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own fixed" on fixed_expenses for insert with check (user_id = auth.uid());
create policy "update own or household fixed" on fixed_expenses for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household fixed" on fixed_expenses for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

create policy "select own or household variable" on variable_expenses for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own variable" on variable_expenses for insert with check (user_id = auth.uid());
create policy "update own or household variable" on variable_expenses for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household variable" on variable_expenses for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

create policy "select own or household savings" on savings_entries for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own savings" on savings_entries for insert with check (user_id = auth.uid());
create policy "update own or household savings" on savings_entries for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household savings" on savings_entries for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

create policy "select own or household month_settings" on month_settings for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own month_settings" on month_settings for insert with check (user_id = auth.uid());
create policy "update own or household month_settings" on month_settings for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

create policy "select own or household loans" on loans for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own loans" on loans for insert with check (user_id = auth.uid());
create policy "update own or household loans" on loans for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household loans" on loans for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

create policy "select own or household personal_debts" on personal_debts for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own personal_debts" on personal_debts for insert with check (user_id = auth.uid());
create policy "update own or household personal_debts" on personal_debts for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household personal_debts" on personal_debts for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

create policy "select own or household goals" on goals for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own goals" on goals for insert with check (user_id = auth.uid());
create policy "update own or household goals" on goals for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household goals" on goals for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

create policy "select own or household prior_savings" on prior_savings for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own prior_savings" on prior_savings for insert with check (user_id = auth.uid());
create policy "update own or household prior_savings" on prior_savings for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household prior_savings" on prior_savings for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

-- ════════════════════════════════════════════════════════════════════════
-- INDEXES - لتسريع الاستعلامات الشائعة (جلب بيانات شهر/سنة معينة)
-- ════════════════════════════════════════════════════════════════════════
create index idx_income_user_year_month on income_entries(user_id, year, month);
create index idx_fixed_user_year_month on fixed_expenses(user_id, year, month);
create index idx_variable_user_year_month on variable_expenses(user_id, year, month);
create index idx_savings_user_year_month on savings_entries(user_id, year, month);
create index idx_loans_user on loans(user_id);
create index idx_loans_dates on loans(start_date, end_date);
create index idx_personal_debts_user on personal_debts(user_id);
create index idx_goals_user on goals(user_id);

-- ════════════════════════════════════════════════════════════════════════
-- TRIGGER: تحديث updated_at تلقائياً
-- ════════════════════════════════════════════════════════════════════════
create or replace function set_updated_at()
returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

create trigger trg_income_updated before update on income_entries for each row execute function set_updated_at();
create trigger trg_fixed_updated before update on fixed_expenses for each row execute function set_updated_at();
create trigger trg_variable_updated before update on variable_expenses for each row execute function set_updated_at();
create trigger trg_savings_updated before update on savings_entries for each row execute function set_updated_at();
create trigger trg_loans_updated before update on loans for each row execute function set_updated_at();
create trigger trg_personal_debts_updated before update on personal_debts for each row execute function set_updated_at();
create trigger trg_goals_updated before update on goals for each row execute function set_updated_at();

-- ════════════════════════════════════════════════════════════════════════
-- TRIGGER: إنشاء profile تلقائياً عند تسجيل مستخدم جديد
-- ════════════════════════════════════════════════════════════════════════
create or replace function handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, new.raw_user_meta_data->>'full_name');
  return new;
end;
$$ language plpgsql security definer;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function handle_new_user();
