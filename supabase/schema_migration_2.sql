-- ════════════════════════════════════════════════════════════════════════
-- ميزانيتي - إضافات السكيما (Migration 2)
-- نفّذ هذا الملف في Supabase SQL Editor بعد تنفيذ schema.sql الأصلي
-- هذا الملف إضافي فقط - لا يحذف أو يعدل الجداول الموجودة
-- ════════════════════════════════════════════════════════════════════════

-- ───────────────────────────────────────────────────────────────────────
-- 1) إضافة username لجدول profiles (مطلوب لشاشة التسجيل)
-- ───────────────────────────────────────────────────────────────────────
alter table profiles add column if not exists username text unique;

-- تحديث الدالة التي تنشئ profile تلقائياً لتشمل username
create or replace function handle_new_user()
returns trigger as $$
begin
  insert into public.profiles (id, full_name, username)
  values (
    new.id,
    new.raw_user_meta_data->>'full_name',
    new.raw_user_meta_data->>'username'
  );
  return new;
end;
$$ language plpgsql security definer;

-- ───────────────────────────────────────────────────────────────────────
-- 2) الدخل الثابت الشهري (الراتب) - يتكرر تلقائياً كل شهر
-- يُحفظ مرة واحدة "كقالب"، والتطبيق يعرضه في كل شهر، ويمكن لكل شهر
-- تعديل المبلغ الفعلي لذلك الشهر أو تعليمه "لم يُستلم" دون التأثير على القالب
-- ───────────────────────────────────────────────────────────────────────
create table recurring_income (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  name text not null default 'الراتب الشهري',
  amount numeric not null default 0,
  active boolean default true,    -- لو عطّلته يوقف عن الظهور بالأشهر القادمة
  start_year int not null,
  start_month int not null,        -- أول شهر يبدأ يظهر فيه
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- الحالة الفعلية لكل شهر (تعديل المبلغ أو "لم يُستلم") - تُنشأ فقط عند التعديل
-- إن لم يوجد صف هنا لشهر معين، يُفترض أن القالب الافتراضي ينطبق كما هو (مُستلم بالكامل)
create table recurring_income_overrides (
  id uuid primary key default uuid_generate_v4(),
  recurring_income_id uuid references recurring_income on delete cascade not null,
  user_id uuid references auth.users not null,
  year int not null,
  month int not null,
  actual_amount numeric,           -- null = استخدم المبلغ الافتراضي من القالب
  received boolean default true,   -- false = لم يُستلم هذا الشهر
  unique(recurring_income_id, year, month)
);

-- ───────────────────────────────────────────────────────────────────────
-- 3) تحديث جدول loans: تصنيف نوع الدين + ملاحظة توضيحية لعدد الدفعات
-- ───────────────────────────────────────────────────────────────────────
alter table loans add column if not exists debt_category text default 'أخرى';
-- القيم المقترحة: 'بطاقة ائتمانية', 'تابي', 'تمارا', 'مدفوع', 'أخرى'
-- لو "أخرى"، يُستخدم عمود debt_category_custom لتخزين النص المخصص
alter table loans add column if not exists debt_category_custom text;

-- يوم الدفع المتوقع من كل شهر (مثال: يوم 5 من كل شهر)
alter table loans add column if not exists payment_day_of_month int;

-- ───────────────────────────────────────────────────────────────────────
-- 4) دوائر السداد الشهرية لكل قرض - تُضغط يدوياً من المستخدم
-- ───────────────────────────────────────────────────────────────────────
create table loan_payments (
  id uuid primary key default uuid_generate_v4(),
  loan_id uuid references loans on delete cascade not null,
  user_id uuid references auth.users not null,
  year int not null,
  month int not null,
  is_paid boolean default false,
  paid_at timestamptz,
  unique(loan_id, year, month)
);

-- ───────────────────────────────────────────────────────────────────────
-- 5) فصل الديون الشخصية إلى جدولين منفصلين
-- (الجدول القديم personal_debts يبقى موجوداً لكن لن يُستخدم في الواجهة الجديدة)
-- ───────────────────────────────────────────────────────────────────────

-- ديون لي (أنا الدائن - أشخاص يدينون لي)
create table debts_owed_to_me (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  debtor_name text not null,       -- اسم المدين
  amount numeric not null,
  given_date date,
  due_date date,
  is_settled boolean default false,
  notes text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ديون عليّ (أنا المدين - أدين لأشخاص)
create table debts_i_owe (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  creditor_name text not null,     -- اسم الدائن
  amount numeric not null,
  received_date date,
  due_date date,
  is_settled boolean default false,
  notes text,
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);

-- ───────────────────────────────────────────────────────────────────────
-- 6) الرصيد الحالي والمدخرات السابقة (نقل من config محلي إلى قاعدة البيانات)
-- ───────────────────────────────────────────────────────────────────────
create table user_balance_config (
  user_id uuid references auth.users primary key,
  household_id uuid references households,
  start_month int default 0,
  start_year int not null default extract(year from now()),
  start_balance numeric default 0,
  updated_at timestamptz default now()
);

create table prior_savings_v2 (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid references auth.users not null,
  household_id uuid references households,
  name text not null,
  place text,
  amount numeric not null default 0,
  has_return boolean default false,
  return_pct numeric default 0,
  created_at timestamptz default now()
);

-- ════════════════════════════════════════════════════════════════════════
-- RLS للجداول الجديدة
-- ════════════════════════════════════════════════════════════════════════
alter table recurring_income enable row level security;
alter table recurring_income_overrides enable row level security;
alter table loan_payments enable row level security;
alter table debts_owed_to_me enable row level security;
alter table debts_i_owe enable row level security;
alter table user_balance_config enable row level security;
alter table prior_savings_v2 enable row level security;

-- recurring_income
create policy "select own or household recurring_income" on recurring_income for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own recurring_income" on recurring_income for insert with check (user_id = auth.uid());
create policy "update own or household recurring_income" on recurring_income for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household recurring_income" on recurring_income for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

-- recurring_income_overrides
create policy "select own recurring_income_overrides" on recurring_income_overrides for select
  using (user_id = auth.uid());
create policy "insert own recurring_income_overrides" on recurring_income_overrides for insert with check (user_id = auth.uid());
create policy "update own recurring_income_overrides" on recurring_income_overrides for update
  using (user_id = auth.uid());
create policy "delete own recurring_income_overrides" on recurring_income_overrides for delete
  using (user_id = auth.uid());

-- loan_payments
create policy "select own loan_payments" on loan_payments for select using (user_id = auth.uid());
create policy "insert own loan_payments" on loan_payments for insert with check (user_id = auth.uid());
create policy "update own loan_payments" on loan_payments for update using (user_id = auth.uid());
create policy "delete own loan_payments" on loan_payments for delete using (user_id = auth.uid());

-- debts_owed_to_me
create policy "select own or household debts_owed_to_me" on debts_owed_to_me for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own debts_owed_to_me" on debts_owed_to_me for insert with check (user_id = auth.uid());
create policy "update own or household debts_owed_to_me" on debts_owed_to_me for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household debts_owed_to_me" on debts_owed_to_me for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

-- debts_i_owe
create policy "select own or household debts_i_owe" on debts_i_owe for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own debts_i_owe" on debts_i_owe for insert with check (user_id = auth.uid());
create policy "update own or household debts_i_owe" on debts_i_owe for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household debts_i_owe" on debts_i_owe for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

-- user_balance_config
create policy "select own user_balance_config" on user_balance_config for select using (user_id = auth.uid());
create policy "insert own user_balance_config" on user_balance_config for insert with check (user_id = auth.uid());
create policy "update own user_balance_config" on user_balance_config for update using (user_id = auth.uid());

-- prior_savings_v2
create policy "select own or household prior_savings_v2" on prior_savings_v2 for select
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "insert own prior_savings_v2" on prior_savings_v2 for insert with check (user_id = auth.uid());
create policy "update own or household prior_savings_v2" on prior_savings_v2 for update
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));
create policy "delete own or household prior_savings_v2" on prior_savings_v2 for delete
  using (user_id = auth.uid() or (household_id is not null and is_household_member(household_id)));

-- ════════════════════════════════════════════════════════════════════════
-- INDEXES
-- ════════════════════════════════════════════════════════════════════════
create index idx_recurring_income_user on recurring_income(user_id);
create index idx_recurring_overrides_lookup on recurring_income_overrides(recurring_income_id, year, month);
create index idx_loan_payments_lookup on loan_payments(loan_id, year, month);
create index idx_debts_owed_to_me_user on debts_owed_to_me(user_id);
create index idx_debts_i_owe_user on debts_i_owe(user_id);

-- ════════════════════════════════════════════════════════════════════════
-- TRIGGERS: updated_at
-- ════════════════════════════════════════════════════════════════════════
create trigger trg_recurring_income_updated before update on recurring_income for each row execute function set_updated_at();
create trigger trg_debts_owed_to_me_updated before update on debts_owed_to_me for each row execute function set_updated_at();
create trigger trg_debts_i_owe_updated before update on debts_i_owe for each row execute function set_updated_at();

-- ════════════════════════════════════════════════════════════════════════
-- دالة "مسح السجل بالكامل" - تحذف كل بيانات المستخدم المالية من كل الجداول
-- لا تحذف الحساب نفسه (profiles)، فقط البيانات المالية
-- تُستدعى من الواجهة بعد تأكيد المستخدم مرتين
-- ════════════════════════════════════════════════════════════════════════
create or replace function delete_all_user_financial_data(target_user_id uuid)
returns void as $$
begin
  -- تأكد إن المستخدم يحذف بياناته فقط (حماية إضافية على مستوى الدالة)
  if target_user_id != auth.uid() then
    raise exception 'لا يمكنك حذف بيانات مستخدم آخر';
  end if;

  delete from income_entries where user_id = target_user_id;
  delete from fixed_expenses where user_id = target_user_id;
  delete from variable_expenses where user_id = target_user_id;
  delete from savings_entries where user_id = target_user_id;
  delete from month_settings where user_id = target_user_id;
  delete from loans where user_id = target_user_id;           -- سيحذف loan_payments تلقائياً (cascade)
  delete from personal_debts where user_id = target_user_id;
  delete from debts_owed_to_me where user_id = target_user_id;
  delete from debts_i_owe where user_id = target_user_id;
  delete from goals where user_id = target_user_id;
  delete from prior_savings where user_id = target_user_id;
  delete from prior_savings_v2 where user_id = target_user_id;
  delete from recurring_income where user_id = target_user_id; -- سيحذف recurring_income_overrides تلقائياً
  delete from user_balance_config where user_id = target_user_id;
end;
$$ language plpgsql security definer;
