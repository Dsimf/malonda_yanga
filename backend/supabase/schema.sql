create extension if not exists pgcrypto;

create table if not exists public.shops (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references auth.users(id) on delete cascade,
  name text not null,
  owner_name text not null,
  phone text not null default '',
  location text not null,
  business_type text not null,
  created_at timestamptz not null default now()
);

alter table public.shops alter column phone set default '';

-- Optional shop contact channels shown on receipts and in Shop Information.
alter table public.shops
  add column if not exists contact_email text not null default '',
  add column if not exists facebook text not null default '',
  add column if not exists instagram text not null default '',
  add column if not exists tiktok text not null default '',
  add column if not exists whatsapp text not null default '',
  add column if not exists calls text not null default '';

-- Optional shop logo (public URL in the shop-logos bucket).
alter table public.shops
  add column if not exists logo_url text not null default '';

-- One row per payment recorded against a layby sale. Kept even after the
-- layby settles so the full payment history is always retrievable.
create table if not exists public.layby_payments (
  id uuid primary key default gen_random_uuid(),
  sale_id uuid not null references public.sales(id) on delete cascade,
  shop_id uuid not null references public.shops(id) on delete cascade,
  amount numeric(12, 2) not null check (amount > 0),
  paid_at timestamptz not null default now()
);

create index if not exists layby_payments_sale_idx on public.layby_payments (sale_id, paid_at);
create index if not exists layby_payments_shop_idx on public.layby_payments (shop_id, paid_at desc);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  name text not null,
  category text not null,
  sub_category text not null default '',
  sku text not null,
  size text not null default '',
  color text not null default '',
  cost numeric(12, 2) not null check (cost >= 0),
  price numeric(12, 2) not null check (price > 0),
  quantity integer not null check (quantity >= 0),
  created_at timestamptz not null default now(),
  unique (shop_id, sku)
);

alter table public.products
  add column if not exists image_url text not null default '';

-- Supplier recorded against each product for reorders.
alter table public.products
  add column if not exists supplier_name text not null default '';

alter table public.products
  add column if not exists unit_cost numeric(12, 2) not null default 0;

-- Optional sub category grouping within a main category.
alter table public.products
  add column if not exists sub_category text not null default '';

create table if not exists public.suppliers (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  name text not null,
  contact_name text not null default '',
  phone text not null default '',
  email text not null default '',
  address text not null default '',
  notes text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.sales (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  subtotal numeric(12, 2) not null check (subtotal >= 0),
  discount numeric(12, 2) not null default 0 check (discount >= 0),
  total numeric(12, 2) not null check (total >= 0),
  payment_method text not null,
  sold_at timestamptz not null default now(),
  layby_deposit numeric(12, 2) not null default 0 check (layby_deposit >= 0),
  layby_balance numeric(12, 2) not null default 0 check (layby_balance >= 0),
  layby_settled boolean not null default false,
  customer_name text not null default '',
  customer_phone text not null default ''
);

alter table public.sales
  add column if not exists layby_deposit numeric(12, 2) not null default 0,
  add column if not exists layby_balance numeric(12, 2) not null default 0,
  add column if not exists layby_settled boolean not null default false,
  add column if not exists customer_name text not null default '',
  add column if not exists customer_phone text not null default '';

-- Online vs walk-in channel recorded on every sale.
alter table public.sales
  add column if not exists sale_type text not null default 'Walk-in';

alter table public.sales
  add column if not exists sale_channel text not null default 'Walk-in';

-- Operating expenses feeding the net-profit report.
create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  category text not null,
  amount numeric(12, 2) not null check (amount > 0),
  note text not null default '',
  payment_method text not null default 'Cash Drawer',
  spent_on date not null default current_date,
  created_at timestamptz not null default now()
);

-- Existing installs: add the payment_method column to the expenses table.
alter table public.expenses
  add column if not exists payment_method text not null default 'Cash Drawer';

create index if not exists expenses_shop_period_idx on public.expenses (shop_id, spent_on);

-- Owner vs employee access. Employees get Sales + Daily Sales only.
create table if not exists public.shop_users (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  user_id uuid not null unique references auth.users(id) on delete cascade,
  role text not null default 'employee' check (role in ('owner', 'employee')),
  display_name text not null default '',
  login_email text not null default '',
  auth_email text not null default '',
  created_at timestamptz not null default now()
);

-- Staff logins may share the company email with the owner. Supabase still
-- needs a unique address per auth user, so `auth_email` keeps the internal
-- address while `login_email` is the shared address the staff member types.
alter table public.shop_users
  add column if not exists login_email text not null default '',
  add column if not exists auth_email text not null default '';
create index if not exists shop_users_login_email_idx on public.shop_users (login_email);

insert into public.shop_users (shop_id, user_id, role, display_name)
select id, owner_id, 'owner', owner_name from public.shops
on conflict (user_id) do nothing;

create index if not exists sales_open_layby_idx on public.sales (shop_id)
  where layby_balance > 0 and not layby_settled;

create table if not exists public.sale_items (
  id uuid primary key default gen_random_uuid(),
  sale_id uuid not null references public.sales(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  quantity integer not null check (quantity > 0),
  unit_price numeric(12, 2) not null check (unit_price > 0),
  unit_cost numeric(12, 2) not null check (unit_cost >= 0),
  size text not null default '',
  color text not null default ''
);

-- Make the product reference nullable for existing installs so deleting a
-- product does not violate the FK (sale history keeps product_name, so the
-- record stays readable after the product is gone).
alter table public.sale_items
  alter column product_id drop not null;
alter table public.sale_items
  drop constraint if exists sale_items_product_id_fkey;
alter table public.sale_items
  add constraint sale_items_product_id_fkey
  foreign key (product_id) references public.products(id) on delete set null;

alter table public.sale_items
  add column if not exists unit_cost numeric(12, 2);

update public.sale_items as items
set unit_cost = products.cost
from public.products as products
where items.product_id = products.id and items.unit_cost is null;

update public.sale_items set unit_cost = 0 where unit_cost is null;

alter table public.sale_items
  alter column unit_cost set default 0,
  alter column unit_cost set not null;

alter table public.shops enable row level security;
alter table public.products enable row level security;
alter table public.suppliers enable row level security;
alter table public.sales enable row level security;
alter table public.sale_items enable row level security;
alter table public.layby_payments enable row level security;
alter table public.expenses enable row level security;
alter table public.shop_users enable row level security;

grant usage on schema public to authenticated;
grant select, insert, update on public.shops to authenticated;
grant select, insert, update, delete on public.products to authenticated;
grant select, insert, update, delete on public.suppliers to authenticated;
grant select, insert, update, delete on public.sales, public.sale_items to authenticated;
grant select, insert, update, delete on public.expenses to authenticated;
grant select, insert on public.layby_payments to authenticated;

-- Owner-only management happens through the service role via the API;
-- employees need read on shop_users to know their own role.
grant select on public.shop_users to authenticated;

drop policy if exists "Shop owners manage layby payments" on public.layby_payments;
create policy "Shop owners manage layby payments" on public.layby_payments
  for all to authenticated
  using (
    exists (
      select 1 from public.shops
      where shops.id = layby_payments.shop_id and shops.owner_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1 from public.shops
      where shops.id = layby_payments.shop_id and shops.owner_id = auth.uid()
    )
  );

drop policy if exists "Shop owners read their shop" on public.shops;
create policy "Shop owners read their shop" on public.shops
  for select to authenticated using (owner_id = auth.uid());
drop policy if exists "Shop owners create their shop" on public.shops;
create policy "Shop owners create their shop" on public.shops
  for insert to authenticated with check (owner_id = auth.uid());
drop policy if exists "Shop owners update their shop" on public.shops;
create policy "Shop owners update their shop" on public.shops
  for update to authenticated using (owner_id = auth.uid())
  with check (owner_id = auth.uid());

drop policy if exists "Shop owners read their products" on public.products;
create policy "Shop owners read their products" on public.products
  for select to authenticated using (
    exists (
      select 1 from public.shops
      where shops.id = products.shop_id and shops.owner_id = auth.uid()
    )
  );
drop policy if exists "Shop owners add their products" on public.products;
create policy "Shop owners add their products" on public.products
  for insert to authenticated with check (
    exists (
      select 1 from public.shops
      where shops.id = products.shop_id and shops.owner_id = auth.uid()
    )
  );
drop policy if exists "Shop owners update their products" on public.products;
create policy "Shop owners update their products" on public.products
  for update to authenticated using (
    exists (
      select 1 from public.shops
      where shops.id = products.shop_id and shops.owner_id = auth.uid()
    )
  ) with check (
    exists (
      select 1 from public.shops
      where shops.id = products.shop_id and shops.owner_id = auth.uid()
    )
  );

drop policy if exists "Shop owners delete their products" on public.products;
create policy "Shop owners delete their products" on public.products
  for delete to authenticated using (
    exists (
      select 1 from public.shops
      where shops.id = products.shop_id and shops.owner_id = auth.uid()
    )
  );

drop policy if exists "Shop owners manage their suppliers" on public.suppliers;
create policy "Shop owners manage their suppliers" on public.suppliers
  for all to authenticated
  using (
    exists (
      select 1 from public.shops
      where shops.id = suppliers.shop_id and shops.owner_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1 from public.shops
      where shops.id = suppliers.shop_id and shops.owner_id = auth.uid()
    )
  );

insert into storage.buckets (id, name, public)
values ('product-images', 'product-images', true)
on conflict (id) do update set public = true;

insert into storage.buckets (id, name, public)
values ('shop-logos', 'shop-logos', true)
on conflict (id) do update set public = true;

-- Logos are uploaded with the owner's access token. The check runs as the
-- function owner so it does not depend on shops RLS being readable inside
-- storage.objects policies.
create or replace function public.shop_logo_owner(object_name text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.shops
    where shops.id::text = split_part(object_name, '/', 1)
      and shops.owner_id = auth.uid()
  );
$$;
revoke all on function public.shop_logo_owner(text) from public;
grant execute on function public.shop_logo_owner(text) to authenticated;

drop policy if exists "Shop owners read shop logos" on storage.objects;
create policy "Shop owners read shop logos" on storage.objects
  for select to authenticated using (
    bucket_id = 'shop-logos' and public.shop_logo_owner(name)
  );
drop policy if exists "Shop owners upload shop logos" on storage.objects;
create policy "Shop owners upload shop logos" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'shop-logos' and public.shop_logo_owner(name)
  );
drop policy if exists "Shop owners update shop logos" on storage.objects;
create policy "Shop owners update shop logos" on storage.objects
  for update to authenticated using (
    bucket_id = 'shop-logos' and public.shop_logo_owner(name)
  ) with check (
    bucket_id = 'shop-logos' and public.shop_logo_owner(name)
  );

-- ---------------- Expense policies (owner-only via the shops owner link) ----
drop policy if exists "Shop owners manage expenses" on public.expenses;
create policy "Shop owners manage expenses" on public.expenses
  for all to authenticated
  using (
    exists (
      select 1 from public.shops
      where shops.id = expenses.shop_id and shops.owner_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1 from public.shops
      where shops.id = expenses.shop_id and shops.owner_id = auth.uid()
    )
  );

drop policy if exists "Shop owners read product images" on storage.objects;
create policy "Shop owners read product images" on storage.objects
  for select to authenticated using (
    bucket_id = 'product-images'
    and exists (
      select 1 from public.shops
      where shops.id::text = split_part(name, '/', 1)
        and shops.owner_id = auth.uid()
    )
  );
drop policy if exists "Shop owners upload product images" on storage.objects;
create policy "Shop owners upload product images" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'product-images'
    and exists (
      select 1 from public.shops
      where shops.id::text = split_part(name, '/', 1)
        and shops.owner_id = auth.uid()
    )
  );
drop policy if exists "Shop owners update product images" on storage.objects;
create policy "Shop owners update product images" on storage.objects
  for update to authenticated using (
    bucket_id = 'product-images'
    and exists (
      select 1 from public.shops
      where shops.id::text = split_part(name, '/', 1)
        and shops.owner_id = auth.uid()
    )
  ) with check (
    bucket_id = 'product-images'
    and exists (
      select 1 from public.shops
      where shops.id::text = split_part(name, '/', 1)
        and shops.owner_id = auth.uid()
    )
  );

drop policy if exists "Shop owners read their sales" on public.sales;
create policy "Shop owners read their sales" on public.sales
  for select to authenticated using (
    exists (
      select 1 from public.shops
      where shops.id = sales.shop_id and shops.owner_id = auth.uid()
    )
  );
drop policy if exists "Shop owners create their sales" on public.sales;
create policy "Shop owners create their sales" on public.sales
  for insert to authenticated with check (
    exists (
      select 1 from public.shops
      where shops.id = sales.shop_id and shops.owner_id = auth.uid()
    )
  );

-- Required by the pay_layby() security-invoker function: without an UPDATE
-- policy, RLS rejects the row update even with the UPDATE privilege granted.
drop policy if exists "Shop owners update their sales" on public.sales;
create policy "Shop owners update their sales" on public.sales
  for update to authenticated
  using (
    exists (
      select 1 from public.shops
      where shops.id = sales.shop_id and shops.owner_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1 from public.shops
      where shops.id = sales.shop_id and shops.owner_id = auth.uid()
    )
  );

-- Owners can void / delete mistaken sales entirely.
drop policy if exists "Shop owners delete their sales" on public.sales;
create policy "Shop owners delete their sales" on public.sales
  for delete to authenticated using (
    exists (
      select 1 from public.shops
      where shops.id = sales.shop_id and shops.owner_id = auth.uid()
    )
  );

-- Cascading a sale delete removes its sale_items rows; RLS still applies to
-- the cascaded DELETE, so without this policy the sale delete itself fails.
drop policy if exists "Shop owners delete their sale items" on public.sale_items;
create policy "Shop owners delete their sale items" on public.sale_items
  for delete to authenticated using (
    exists (
      select 1 from public.sales
      join public.shops on shops.id = sales.shop_id
      where sales.id = sale_items.sale_id and shops.owner_id = auth.uid()
    )
  );

drop policy if exists "Shop owners read their sale items" on public.sale_items;
create policy "Shop owners read their sale items" on public.sale_items
  for select to authenticated using (
    exists (
      select 1 from public.sales
      join public.shops on shops.id = sales.shop_id
      where sales.id = sale_items.sale_id and shops.owner_id = auth.uid()
    )
  );
drop policy if exists "Shop owners create their sale items" on public.sale_items;
create policy "Shop owners create their sale items" on public.sale_items
  for insert to authenticated with check (
    exists (
      select 1 from public.sales
      join public.shops on shops.id = sales.shop_id
      where sales.id = sale_items.sale_id and shops.owner_id = auth.uid()
    )
  );

-- Employees (linked in shop_users) can read their shop's products and sales,
-- and create sales, but not manage inventory or suppliers.
-- Shop members read products and sales through their own shop_users rows.
-- Reading the shops row itself is owner-only (owner_id = auth.uid()).
-- A shops policy that references shop_users recurses with the shop_users
-- policy that references shops, causing "infinite recursion detected".
drop policy if exists "Shop members read their shop" on public.shops;

drop policy if exists "Shop members read products" on public.products;
create policy "Shop members read products" on public.products
  for select to authenticated using (
    exists (
      select 1 from public.shop_users
      where shop_users.shop_id = products.shop_id and shop_users.user_id = auth.uid()
    )
  );

drop policy if exists "Shop members read sales" on public.sales;
create policy "Shop members read sales" on public.sales
  for select to authenticated using (
    exists (
      select 1 from public.shop_users
      where shop_users.shop_id = sales.shop_id and shop_users.user_id = auth.uid()
    )
  );

drop policy if exists "Shop members create sales" on public.sales;
create policy "Shop members create sales" on public.sales
  for insert to authenticated with check (
    exists (
      select 1 from public.shop_users
      where shop_users.shop_id = sales.shop_id and shop_users.user_id = auth.uid()
    )
  );

drop policy if exists "Shop members read sale items" on public.sale_items;
create policy "Shop members read sale items" on public.sale_items
  for select to authenticated using (
    exists (
      select 1 from public.sales
      join public.shop_users on shop_users.shop_id = sales.shop_id
      where sales.id = sale_items.sale_id and shop_users.user_id = auth.uid()
    )
  );

drop policy if exists "Shop members create sale items" on public.sale_items;
create policy "Shop members create sale items" on public.sale_items
  for insert to authenticated with check (
    exists (
      select 1 from public.sales
      join public.shop_users on shop_users.shop_id = sales.shop_id
      where sales.id = sale_items.sale_id and shop_users.user_id = auth.uid()
    )
  );

drop policy if exists "Shop members read shop_users" on public.shop_users;
create policy "Shop members read shop_users" on public.shop_users
  for select to authenticated using (
    user_id = auth.uid()
    or exists (
      select 1 from public.shops
      where shops.id = shop_users.shop_id and shops.owner_id = auth.uid()
    )
  );

drop policy if exists "Shop owners manage shop_users" on public.shop_users;
create policy "Shop owners manage shop_users" on public.shop_users
  for all to authenticated
  using (
    exists (
      select 1 from public.shops
      where shops.id = shop_users.shop_id and shops.owner_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1 from public.shops
      where shops.id = shop_users.shop_id and shops.owner_id = auth.uid()
    )
  );

-- If an earlier version of this function exists with a different signature,
-- 'create or replace' would ADD an overload instead of replacing it, and
-- PostgREST would then fail every sale with PGRST203 ("Could not choose the
-- best candidate function"). Drop any stale overload first.
drop function if exists public.create_shop_sale(
  uuid, numeric, text, jsonb
);
drop function if exists public.create_shop_sale(
  uuid, numeric, text, jsonb, numeric, text, text
);
drop function if exists public.create_shop_sale(
  uuid, numeric, text, jsonb, numeric, text, text, text
);
drop function if exists public.create_shop_sale(
  uuid, numeric, text, jsonb, numeric, text, text, numeric, text
);
drop function if exists public.create_shop_sale(
  uuid, numeric, text, jsonb, numeric, text, text, text, numeric
);

create or replace function public.create_shop_sale(
  p_shop_id uuid,
  p_discount_percent numeric,
  p_payment_method text,
  p_items jsonb,
  p_layby_deposit numeric default 0,
  p_customer_name text default '',
  p_customer_phone text default '',
  p_discount_type text default 'percent',
  p_discount_value numeric default 0,
  p_sale_type text default 'Walk-in'
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item jsonb;
  v_product public.products%rowtype;
  v_sale public.sales%rowtype;
  v_quantity integer;
  v_subtotal numeric(12, 2) := 0;
  v_discount numeric(12, 2);
  v_sale_type text;
begin
  if auth.uid() is null or not exists (
    select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()
  ) and not exists (
    select 1 from public.shop_users
    where shop_users.shop_id = p_shop_id and shop_users.user_id = auth.uid()
  ) then
    raise exception 'Shop not found for the signed-in user.';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'A sale must contain at least one item.';
  end if;
  if p_discount_percent < 0 or p_discount_percent > 100 then
    raise exception 'Discount must be between zero and one hundred percent.';
  end if;
  if coalesce(trim(p_payment_method), '') = '' then
    raise exception 'Payment method is required.';
  end if;
  v_sale_type := case
    when lower(coalesce(p_sale_type, '')) like 'online%' then 'Online'
    else 'Walk-in'
  end;

  for v_product in
    select products.*
    from public.products
    where products.shop_id = p_shop_id
      and products.id in (
        select distinct (entry.item->>'product_id')::uuid
        from jsonb_array_elements(p_items) as entry(item)
      )
    order by products.id
    for update
  loop
    select coalesce(sum((item->>'quantity')::integer), 0)
      into v_quantity
      from jsonb_array_elements(p_items) as entry(item)
      where (entry.item->>'product_id')::uuid = v_product.id;
    if v_quantity <= 0 then
      raise exception 'Item quantity must be greater than zero.';
    end if;
    if v_product.quantity < v_quantity then
      raise exception 'Insufficient stock for product %.', v_product.name;
    end if;
    v_subtotal := v_subtotal + v_product.price * v_quantity;
  end loop;

  if exists (
    select 1
    from jsonb_array_elements(p_items) as entry(item)
    where not exists (
      select 1 from public.products
      where id = (entry.item->>'product_id')::uuid and shop_id = p_shop_id
    )
  ) then
    raise exception 'Product not found in this shop.';
  end if;

  if p_discount_type = 'value' then
    v_discount := least(round(greatest(p_discount_value, 0), 2), v_subtotal);
  else
    v_discount := round(v_subtotal * p_discount_percent / 100, 2);
  end if;
  insert into public.sales (
    shop_id, subtotal, discount, total, payment_method, sale_type,
    layby_deposit, layby_balance, layby_settled,
    customer_name, customer_phone
  )
  values (
    p_shop_id, v_subtotal, v_discount, v_subtotal - v_discount, p_payment_method, v_sale_type,
    round(greatest(p_layby_deposit, 0), 2),
    case
      when lower(p_payment_method) = 'layby'
      then greatest(round(v_subtotal - v_discount, 2) - round(greatest(p_layby_deposit, 0), 2), 0)
      else 0
    end,
    false,
    coalesce(trim(p_customer_name), ''),
    coalesce(trim(p_customer_phone), '')
  )
  returning * into v_sale;

  for v_item in select entry.item from jsonb_array_elements(p_items) as entry(item)
  loop
    v_quantity := (v_item->>'quantity')::integer;
    select * into v_product
    from public.products
    where id = (v_item->>'product_id')::uuid and shop_id = p_shop_id;
    insert into public.sale_items (
      sale_id, product_id, product_name, quantity, unit_price, unit_cost, size, color
    ) values (
      v_sale.id, v_product.id, v_product.name, v_quantity, v_product.price,
      v_product.cost, coalesce(v_item->>'size', v_product.size),
      coalesce(v_item->>'color', v_product.color)
    );
  end loop;

  update public.products as products
  set quantity = products.quantity - items.quantity
  from (
    select (entry.item->>'product_id')::uuid as product_id,
      sum((entry.item->>'quantity')::integer)::integer as quantity
    from jsonb_array_elements(p_items) as entry(item)
    group by (entry.item->>'product_id')::uuid
  ) as items
  where products.id = items.product_id and products.shop_id = p_shop_id;

  return to_jsonb(v_sale);
end;
$$;

revoke all on function public.create_shop_sale(uuid, numeric, text, jsonb, numeric, text, text, text, numeric, text)
  from public, anon;
grant execute on function public.create_shop_sale(uuid, numeric, text, jsonb, numeric, text, text, text, numeric, text)
  to authenticated;

-- Records a payment against an open layby sale, appends a row to
-- layby_payments so the history survives after settlement, and closes the
-- layby when the balance reaches zero. Returns the updated sale row.
create or replace function public.pay_layby(
  p_sale_id uuid,
  p_amount numeric
) returns jsonb
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_sale public.sales%rowtype;
  v_amount numeric(12, 2);
begin
  if auth.uid() is null or not exists (
    select 1 from public.shops
    where id = (select shop_id from public.sales where id = p_sale_id)
      and owner_id = auth.uid()
  ) then
    raise exception 'Sale not found for the signed-in user.';
  end if;

  select * into v_sale from public.sales where id = p_sale_id for update;
  if not found then
    raise exception 'Sale not found.';
  end if;
  if v_sale.layby_balance <= 0 or v_sale.layby_settled then
    raise exception 'This sale is not an open layby.';
  end if;

  v_amount := round(p_amount, 2);
  if v_amount <= 0 then
    raise exception 'Payment amount must be greater than zero.';
  end if;

  update public.sales
  set layby_deposit = layby_deposit + v_amount,
    layby_balance = greatest(layby_balance - v_amount, 0),
    layby_settled = (layby_balance - v_amount) <= 0
  where id = p_sale_id
  returning * into v_sale;

  insert into public.layby_payments (sale_id, shop_id, amount)
  values (p_sale_id, v_sale.shop_id, v_amount);

  return to_jsonb(v_sale);
end;
$$;

revoke all on function public.pay_layby(uuid, numeric) from public, anon;
grant execute on function public.pay_layby(uuid, numeric) to authenticated;

-- ============================================================================
-- Variant hierarchy upgrade
-- ----------------------------------------------------------------------------
-- The original schema stored size / colour / quantity directly on `products`.
-- This upgrade introduces a structured
--   Category -> Product (shared SKU) -> Variant (size x colour) -> Stock
-- hierarchy while keeping `products.quantity` as a denormalised total so the
-- dashboard, reports and any not-yet-migrated screen keep working unchanged.
-- The whole block is idempotent and can be re-applied safely.
-- ============================================================================

create table if not exists public.categories (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  name text not null,
  created_at timestamptz not null default now(),
  unique (shop_id, name)
);

create table if not exists public.product_variants (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  size text not null default '',
  color text not null default '',
  stock integer not null default 0 check (stock >= 0),
  created_at timestamptz not null default now(),
  unique (product_id, size, color)
);

create index if not exists product_variants_product_idx
  on public.product_variants (product_id);
create index if not exists product_variants_shop_idx
  on public.product_variants (shop_id);

create table if not exists public.stock_movements (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  variant_id uuid references public.product_variants(id) on delete set null,
  movement_type text not null default 'adjustment',
  quantity_delta integer not null default 0,
  reason text not null default '',
  note text not null default '',
  actor text not null default '',
  sale_id uuid references public.sales(id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists stock_movements_product_idx
  on public.stock_movements (product_id, created_at desc);
create index if not exists stock_movements_variant_idx
  on public.stock_movements (variant_id, created_at desc);
create index if not exists stock_movements_shop_idx
  on public.stock_movements (shop_id, created_at desc);

-- POS lines can point at the exact variant that was sold so checkout deducts
-- stock at the variant level.
alter table public.sale_items
  add column if not exists variant_id uuid
  references public.product_variants(id) on delete set null;
create index if not exists sale_items_variant_idx
  on public.sale_items (variant_id);

-- Migrate existing single-product rows into one variant each (idempotent).
insert into public.product_variants (shop_id, product_id, size, color, stock)
select p.shop_id, p.id, p.size, p.color, p.quantity
from public.products p
where not exists (
  select 1 from public.product_variants v where v.product_id = p.id
)
on conflict (product_id, size, color) do nothing;

-- Seed the categories table from existing products (idempotent).
insert into public.categories (shop_id, name)
select distinct p.shop_id, p.category
from public.products p
where coalesce(p.category, '') <> ''
on conflict (shop_id, name) do nothing;

alter table public.categories enable row level security;
alter table public.product_variants enable row level security;
alter table public.stock_movements enable row level security;

grant select, insert, update, delete on public.categories to authenticated;
grant select, insert, update, delete on public.product_variants to authenticated;
grant select, insert, update, delete on public.stock_movements to authenticated;

drop policy if exists "Shop owners manage categories" on public.categories;
create policy "Shop owners manage categories" on public.categories
  for all to authenticated
  using (exists (
    select 1 from public.shops
    where shops.id = categories.shop_id and shops.owner_id = auth.uid()
  ))
  with check (exists (
    select 1 from public.shops
    where shops.id = categories.shop_id and shops.owner_id = auth.uid()
  ));

drop policy if exists "Shop members read categories" on public.categories;
create policy "Shop members read categories" on public.categories
  for select to authenticated using (
    exists (
      select 1 from public.shop_users
      where shop_users.shop_id = categories.shop_id
        and shop_users.user_id = auth.uid()
    )
  );

drop policy if exists "Shop owners manage product variants" on public.product_variants;
create policy "Shop owners manage product variants" on public.product_variants
  for all to authenticated
  using (exists (
    select 1 from public.shops
    where shops.id = product_variants.shop_id and shops.owner_id = auth.uid()
  ))
  with check (exists (
    select 1 from public.shops
    where shops.id = product_variants.shop_id and shops.owner_id = auth.uid()
  ));

drop policy if exists "Shop members read product_variants" on public.product_variants;
create policy "Shop members read product_variants" on public.product_variants
  for select to authenticated using (
    exists (
      select 1 from public.shop_users
      where shop_users.shop_id = product_variants.shop_id
        and shop_users.user_id = auth.uid()
    )
  );

drop policy if exists "Shop owners manage stock movements" on public.stock_movements;
create policy "Shop owners manage stock movements" on public.stock_movements
  for all to authenticated
  using (exists (
    select 1 from public.shops
    where shops.id = stock_movements.shop_id and shops.owner_id = auth.uid()
  ))
  with check (exists (
    select 1 from public.shops
    where shops.id = stock_movements.shop_id and shops.owner_id = auth.uid()
  ));

drop policy if exists "Shop members read stock movements" on public.stock_movements;
create policy "Shop members read stock movements" on public.stock_movements
  for select to authenticated using (
    exists (
      select 1 from public.shop_users
      where shop_users.shop_id = stock_movements.shop_id
        and shop_users.user_id = auth.uid()
    )
  );

-- Variant-aware checkout: deducts products.quantity (kept as the denormalised
-- total) AND the exact product_variants row when a variant_id is supplied.
-- Existing callers that omit variant_id keep the original product-level path.
drop function if exists public.create_shop_sale(
  uuid, numeric, text, jsonb, numeric, text, text, text, numeric, text
);

create or replace function public.create_shop_sale(
  p_shop_id uuid,
  p_discount_percent numeric,
  p_payment_method text,
  p_items jsonb,
  p_layby_deposit numeric default 0,
  p_customer_name text default '',
  p_customer_phone text default '',
  p_discount_type text default 'percent',
  p_discount_value numeric default 0,
  p_sale_type text default 'Walk-in'
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_item jsonb;
  v_product public.products%rowtype;
  v_variant public.product_variants%rowtype;
  v_sale public.sales%rowtype;
  v_quantity integer;
  v_subtotal numeric(12, 2) := 0;
  v_discount numeric(12, 2);
  v_sale_type text;
begin
  if auth.uid() is null or not exists (
    select 1 from public.shops where id = p_shop_id and owner_id = auth.uid()
  ) and not exists (
    select 1 from public.shop_users
    where shop_users.shop_id = p_shop_id and shop_users.user_id = auth.uid()
  ) then
    raise exception 'Shop not found for the signed-in user.';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'A sale must contain at least one item.';
  end if;
  if p_discount_percent < 0 or p_discount_percent > 100 then
    raise exception 'Discount must be between zero and one hundred percent.';
  end if;
  if coalesce(trim(p_payment_method), '') = '' then
    raise exception 'Payment method is required.';
  end if;
  v_sale_type := case
    when lower(coalesce(p_sale_type, '')) like 'online%' then 'Online'
    else 'Walk-in'
  end;

  -- Validate products, aggregate per-product quantities and build the subtotal.
  for v_product in
    select products.*
    from public.products
    where products.shop_id = p_shop_id
      and products.id in (
        select distinct (entry.item->>'product_id')::uuid
        from jsonb_array_elements(p_items) as entry(item)
      )
    order by products.id
    for update
  loop
    select coalesce(sum((item->>'quantity')::integer), 0)
      into v_quantity
      from jsonb_array_elements(p_items) as entry(item)
      where (entry.item->>'product_id')::uuid = v_product.id;
    if v_quantity <= 0 then
      raise exception 'Item quantity must be greater than zero.';
    end if;
    if v_product.quantity < v_quantity then
      raise exception 'Insufficient stock for product %.', v_product.name;
    end if;
    v_subtotal := v_subtotal + v_product.price * v_quantity;
  end loop;

  if exists (
    select 1
    from jsonb_array_elements(p_items) as entry(item)
    where not exists (
      select 1 from public.products
      where id = (entry.item->>'product_id')::uuid and shop_id = p_shop_id
    )
  ) then
    raise exception 'Product not found in this shop.';
  end if;

  -- Validate and deduct the exact variants referenced by the cart.
  for v_variant in
    select v.*
    from public.product_variants v
    where v.shop_id = p_shop_id
      and v.id in (
        select distinct (entry.item->>'variant_id')::uuid
        from jsonb_array_elements(p_items) as entry(item)
        where coalesce(entry.item->>'variant_id', '') <> ''
      )
    order by v.id
    for update
  loop
    select coalesce(sum((item->>'quantity')::integer), 0)
      into v_quantity
      from jsonb_array_elements(p_items) as entry(item)
      where coalesce(entry.item->>'variant_id', '') <> ''
        and (entry.item->>'variant_id')::uuid = v_variant.id;
    if v_quantity <= 0 then
      raise exception 'Item quantity must be greater than zero.';
    end if;
    if v_variant.stock < v_quantity then
      raise exception 'Insufficient stock for variant % / %.',
        v_variant.size, v_variant.color;
    end if;
    update public.product_variants
    set stock = stock - v_quantity
    where id = v_variant.id;
  end loop;

  if p_discount_type = 'value' then
    v_discount := least(round(greatest(p_discount_value, 0), 2), v_subtotal);
  else
    v_discount := round(v_subtotal * p_discount_percent / 100, 2);
  end if;
  insert into public.sales (
    shop_id, subtotal, discount, total, payment_method, sale_type,
    layby_deposit, layby_balance, layby_settled,
    customer_name, customer_phone
  )
  values (
    p_shop_id, v_subtotal, v_discount, v_subtotal - v_discount, p_payment_method, v_sale_type,
    round(greatest(p_layby_deposit, 0), 2),
    case
      when lower(p_payment_method) = 'layby'
      then greatest(round(v_subtotal - v_discount, 2) - round(greatest(p_layby_deposit, 0), 2), 0)
      else 0
    end,
    false,
    coalesce(trim(p_customer_name), ''),
    coalesce(trim(p_customer_phone), '')
  )
  returning * into v_sale;

  for v_item in select entry.item from jsonb_array_elements(p_items) as entry(item)
  loop
    v_quantity := (v_item->>'quantity')::integer;
    select * into v_product
    from public.products
    where id = (v_item->>'product_id')::uuid and shop_id = p_shop_id;
    insert into public.sale_items (
      sale_id, product_id, product_name, quantity, unit_price, unit_cost,
      size, color, variant_id
    ) values (
      v_sale.id, v_product.id, v_product.name, v_quantity, v_product.price,
      v_product.cost, coalesce(v_item->>'size', v_product.size),
      coalesce(v_item->>'color', v_product.color),
      nullif(v_item->>'variant_id', '')::uuid
    );
  end loop;

  update public.products as products
  set quantity = products.quantity - items.quantity
  from (
    select (entry.item->>'product_id')::uuid as product_id,
      sum((entry.item->>'quantity')::integer)::integer as quantity
    from jsonb_array_elements(p_items) as entry(item)
    group by (entry.item->>'product_id')::uuid
  ) as items
  where products.id = items.product_id and products.shop_id = p_shop_id;

  -- Record a stock movement per variant line for the audit history.
  insert into public.stock_movements (
    shop_id, product_id, variant_id, movement_type, quantity_delta,
    reason, note, actor, sale_id
  )
  select
    p_shop_id,
    (entry.item->>'product_id')::uuid,
    nullif(entry.item->>'variant_id', '')::uuid,
    'sale',
    -((entry.item->>'quantity')::integer),
    'Sale ' || v_sale.id::text,
    '',
    coalesce(trim(p_customer_name), ''),
    v_sale.id
  from jsonb_array_elements(p_items) as entry(item)
  where coalesce(entry.item->>'variant_id', '') <> '';

  return to_jsonb(v_sale);
end;
$$;

revoke all on function public.create_shop_sale(uuid, numeric, text, jsonb, numeric, text, text, text, numeric, text)
  from public, anon;
grant execute on function public.create_shop_sale(uuid, numeric, text, jsonb, numeric, text, text, text, numeric, text)
  to authenticated;

-- ============================================================================
-- Returns & Exchanges Feature
-- ============================================================================

-- Main return transaction record
create table if not exists public.sales_returns (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  original_sale_id uuid not null references public.sales(id) on delete cascade,
  return_reference text not null unique,
  customer_name text not null default '',
  customer_phone text not null default '',
  return_type text not null check (return_type in ('refund', 'exchange', 'store_credit', 'mixed')),
  status text not null default 'pending' check (status in ('pending', 'completed', 'failed', 'cancelled')),
  total_refund_amount numeric(12, 2) not null default 0 check (total_refund_amount >= 0),
  total_exchange_amount numeric(12, 2) not null default 0 check (total_exchange_amount >= 0),
  store_credit_amount numeric(12, 2) not null default 0 check (store_credit_amount >= 0),
  cashier_name text not null default '',
  approved_by text,
  approved_at timestamptz,
  notes text not null default '',
  created_at timestamptz not null default now(),
  completed_at timestamptz
);

create index if not exists sales_returns_shop_idx on public.sales_returns (shop_id, created_at desc);
create index if not exists sales_returns_original_sale_idx on public.sales_returns (original_sale_id);
create index if not exists sales_returns_reference_idx on public.sales_returns (return_reference);

alter table public.sales_returns enable row level security;

-- Individual items being returned, linked to original sale items
create table if not exists public.sales_return_items (
  id uuid primary key default gen_random_uuid(),
  return_id uuid not null references public.sales_returns(id) on delete cascade,
  original_sale_item_id uuid not null references public.sale_items(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  variant_id uuid references public.product_variants(id) on delete set null,
  product_name text not null,
  size text not null default '',
  color text not null default '',
  original_quantity integer not null check (original_quantity > 0),
  previously_returned_quantity integer not null default 0 check (previously_returned_quantity >= 0),
  return_quantity integer not null check (return_quantity > 0),
  return_type text not null check (return_type in ('refund', 'exchange', 'store_credit')),
  unit_price numeric(12, 2) not null check (unit_price >= 0),
  line_refund_amount numeric(12, 2) not null default 0,
  return_reason text not null check (return_reason in (
    'wrong_size', 'wrong_colour', 'wrong_product', 'defective', 'damaged', 'changed_mind', 'other'
  )),
  return_reason_note text not null default '',
  item_condition text not null check (item_condition in (
    'good', 'needs_inspection', 'damaged', 'return_to_supplier'
  )),
  stock_destination text not null check (stock_destination in (
    'available', 'inspection', 'damaged', 'supplier_return'
  )),
  created_at timestamptz not null default now()
);

create index if not exists sales_return_items_return_idx on public.sales_return_items (return_id);
create index if not exists sales_return_items_original_item_idx on public.sales_return_items (original_sale_item_id);

alter table public.sales_return_items enable row level security;

-- Add per-item resolution support to existing installations.
alter table public.sales_returns
  drop constraint if exists sales_returns_return_type_check;
alter table public.sales_returns
  add constraint sales_returns_return_type_check
  check (return_type in ('refund', 'exchange', 'store_credit', 'mixed'));

alter table public.sales_return_items
  add column if not exists return_type text;
update public.sales_return_items item
set return_type = sales_returns.return_type
from public.sales_returns
where item.return_id = sales_returns.id
  and item.return_type is null
  and sales_returns.return_type in ('refund', 'exchange', 'store_credit');
alter table public.sales_return_items
  alter column return_type set not null;
alter table public.sales_return_items
  drop constraint if exists sales_return_items_return_type_check;
alter table public.sales_return_items
  add constraint sales_return_items_return_type_check
  check (return_type in ('refund', 'exchange', 'store_credit'));

-- Refund payment details for each return
create table if not exists public.return_refunds (
  id uuid primary key default gen_random_uuid(),
  return_id uuid not null references public.sales_returns(id) on delete cascade,
  amount numeric(12, 2) not null check (amount > 0),
  payment_method text not null,
  payment_reference text not null default '',
  status text not null default 'pending' check (status in ('pending', 'completed', 'failed', 'cancelled')),
  processed_by text not null default '',
  processed_at timestamptz,
  created_at timestamptz not null default now()
);

create index if not exists return_refunds_return_idx on public.return_refunds (return_id);

alter table public.return_refunds enable row level security;

-- Exchange/replacement items
create table if not exists public.sales_exchanges (
  id uuid primary key default gen_random_uuid(),
  return_id uuid not null references public.sales_returns(id) on delete cascade,
  return_item_id uuid not null references public.sales_return_items(id) on delete cascade,
  replacement_product_id uuid not null references public.products(id) on delete cascade,
  replacement_variant_id uuid references public.product_variants(id) on delete set null,
  replacement_product_name text not null,
  replacement_size text not null default '',
  replacement_color text not null default '',
  replacement_quantity integer not null check (replacement_quantity > 0),
  replacement_unit_price numeric(12, 2) not null check (replacement_unit_price >= 0),
  price_difference numeric(12, 2) not null default 0,
  status text not null default 'pending' check (status in ('pending', 'completed', 'cancelled')),
  new_sale_id uuid references public.sales(id) on delete set null,
  created_at timestamptz not null default now()
);

create index if not exists sales_exchanges_return_idx on public.sales_exchanges (return_id);

alter table public.sales_exchanges enable row level security;

-- Customer store credit ledger
create table if not exists public.store_credit_transactions (
  id uuid primary key default gen_random_uuid(),
  shop_id uuid not null references public.shops(id) on delete cascade,
  customer_name text not null,
  customer_phone text not null default '',
  return_id uuid references public.sales_returns(id) on delete set null,
  transaction_type text not null check (transaction_type in ('issued', 'redeemed', 'expired', 'adjusted')),
  amount numeric(12, 2) not null,
  balance_after numeric(12, 2) not null,
  reference text not null default '',
  notes text not null default '',
  created_by text not null default '',
  created_at timestamptz not null default now()
);

create index if not exists store_credit_transactions_shop_customer_idx on public.store_credit_transactions (shop_id, customer_name, customer_phone);
create index if not exists store_credit_transactions_return_idx on public.store_credit_transactions (return_id);

alter table public.store_credit_transactions enable row level security;

-- Add return reference to stock movements for audit trail
alter table public.stock_movements
  add column if not exists return_id uuid references public.sales_returns(id) on delete set null;

create index if not exists stock_movements_return_idx on public.stock_movements (return_id);

-- Shop setting for refund approval limit
alter table public.shops
  add column if not exists max_refund_without_approval numeric(12, 2) not null default 500;

-- ============================================================================
-- RLS Policies for Returns & Exchanges
-- ============================================================================

-- Sales Returns
drop policy if exists "Shop owners manage sales returns" on public.sales_returns;
create policy "Shop owners manage sales returns" on public.sales_returns
  for all to authenticated
  using (exists (select 1 from public.shops where shops.id = sales_returns.shop_id and shops.owner_id = auth.uid()))
  with check (exists (select 1 from public.shops where shops.id = sales_returns.shop_id and shops.owner_id = auth.uid()));

drop policy if exists "Shop members read sales returns" on public.sales_returns;
create policy "Shop members read sales returns" on public.sales_returns
  for select to authenticated using (
    exists (select 1 from public.shop_users where shop_users.shop_id = sales_returns.shop_id and shop_users.user_id = auth.uid())
  );

drop policy if exists "Shop members create sales returns" on public.sales_returns;
create policy "Shop members create sales returns" on public.sales_returns
  for insert to authenticated with check (
    exists (select 1 from public.shop_users where shop_users.shop_id = sales_returns.shop_id and shop_users.user_id = auth.uid())
  );

-- Sales Return Items
drop policy if exists "Shop owners manage return items" on public.sales_return_items;
create policy "Shop owners manage return items" on public.sales_return_items
  for all to authenticated
  using (exists (
    select 1 from public.sales_returns sr
    join public.shops s on s.id = sr.shop_id
    where sr.id = sales_return_items.return_id and s.owner_id = auth.uid()
  ))
  with check (exists (
    select 1 from public.sales_returns sr
    join public.shops s on s.id = sr.shop_id
    where sr.id = sales_return_items.return_id and s.owner_id = auth.uid()
  ));

drop policy if exists "Shop members read return items" on public.sales_return_items;
create policy "Shop members read return items" on public.sales_return_items
  for select to authenticated using (
    exists (
      select 1 from public.sales_returns sr
      join public.shop_users su on su.shop_id = sr.shop_id
      where sr.id = sales_return_items.return_id and su.user_id = auth.uid()
    )
  );

drop policy if exists "Shop members create return items" on public.sales_return_items;
create policy "Shop members create return items" on public.sales_return_items
  for insert to authenticated with check (
    exists (
      select 1 from public.sales_returns sr
      join public.shop_users su on su.shop_id = sr.shop_id
      where sr.id = sales_return_items.return_id and su.user_id = auth.uid()
    )
  );

-- Return Refunds
drop policy if exists "Shop owners manage return refunds" on public.return_refunds;
create policy "Shop owners manage return refunds" on public.return_refunds
  for all to authenticated
  using (exists (
    select 1 from public.sales_returns sr
    join public.shops s on s.id = sr.shop_id
    where sr.id = return_refunds.return_id and s.owner_id = auth.uid()
  ))
  with check (exists (
    select 1 from public.sales_returns sr
    join public.shops s on s.id = sr.shop_id
    where sr.id = return_refunds.return_id and s.owner_id = auth.uid()
  ));

drop policy if exists "Shop members read return refunds" on public.return_refunds;
create policy "Shop members read return refunds" on public.return_refunds
  for select to authenticated using (
    exists (
      select 1 from public.sales_returns sr
      join public.shop_users su on su.shop_id = sr.shop_id
      where sr.id = return_refunds.return_id and su.user_id = auth.uid()
    )
  );

drop policy if exists "Shop members create return refunds" on public.return_refunds;
create policy "Shop members create return refunds" on public.return_refunds
  for insert to authenticated with check (
    exists (
      select 1 from public.sales_returns sr
      join public.shop_users su on su.shop_id = sr.shop_id
      where sr.id = return_refunds.return_id and su.user_id = auth.uid()
    )
  );

-- Sales Exchanges
drop policy if exists "Shop owners manage exchanges" on public.sales_exchanges;
create policy "Shop owners manage exchanges" on public.sales_exchanges
  for all to authenticated
  using (exists (
    select 1 from public.sales_returns sr
    join public.shops s on s.id = sr.shop_id
    where sr.id = sales_exchanges.return_id and s.owner_id = auth.uid()
  ))
  with check (exists (
    select 1 from public.sales_returns sr
    join public.shops s on s.id = sr.shop_id
    where sr.id = sales_exchanges.return_id and s.owner_id = auth.uid()
  ));

drop policy if exists "Shop members read exchanges" on public.sales_exchanges;
create policy "Shop members read exchanges" on public.sales_exchanges
  for select to authenticated using (
    exists (
      select 1 from public.sales_returns sr
      join public.shop_users su on su.shop_id = sr.shop_id
      where sr.id = sales_exchanges.return_id and su.user_id = auth.uid()
    )
  );

drop policy if exists "Shop members create exchanges" on public.sales_exchanges;
create policy "Shop members create exchanges" on public.sales_exchanges
  for insert to authenticated with check (
    exists (
      select 1 from public.sales_returns sr
      join public.shop_users su on su.shop_id = sr.shop_id
      where sr.id = sales_exchanges.return_id and su.user_id = auth.uid()
    )
  );

-- Store Credit Transactions
drop policy if exists "Shop owners manage store credit" on public.store_credit_transactions;
create policy "Shop owners manage store credit" on public.store_credit_transactions
  for all to authenticated
  using (exists (select 1 from public.shops where shops.id = store_credit_transactions.shop_id and shops.owner_id = auth.uid()))
  with check (exists (select 1 from public.shops where shops.id = store_credit_transactions.shop_id and shops.owner_id = auth.uid()));

drop policy if exists "Shop members read store credit" on public.store_credit_transactions;
create policy "Shop members read store credit" on public.store_credit_transactions
  for select to authenticated using (
    exists (select 1 from public.shop_users where shop_users.shop_id = store_credit_transactions.shop_id and shop_users.user_id = auth.uid())
  );

drop policy if exists "Shop members create store credit" on public.store_credit_transactions;
create policy "Shop members create store credit" on public.store_credit_transactions
  for insert to authenticated with check (
    exists (select 1 from public.shop_users where shop_users.shop_id = store_credit_transactions.shop_id and shop_users.user_id = auth.uid())
  );

-- Grants for new tables
grant select, insert, update, delete on public.sales_returns to authenticated;
grant select, insert, update, delete on public.sales_return_items to authenticated;
grant select, insert, update, delete on public.return_refunds to authenticated;
grant select, insert, update, delete on public.sales_exchanges to authenticated;
grant select, insert, update, delete on public.store_credit_transactions to authenticated;

-- ============================================================================
-- Helper Functions for Returns
-- ============================================================================

-- Generate unique return reference (e.g., RET-000123)
create or replace function public.generate_return_reference(p_shop_id uuid)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_count integer;
  v_reference text;
begin
  select count(*) + 1 into v_count
  from public.sales_returns
  where shop_id = p_shop_id;
  v_reference := 'RET-' || lpad(v_count::text, 6, '0');
  return v_reference;
end;
$$;

revoke all on function public.generate_return_reference(uuid) from public, anon;
grant execute on function public.generate_return_reference(uuid) to authenticated;

-- Calculate eligible return quantities for a sale
create or replace function public.get_return_eligibility(p_sale_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_result jsonb := '[]'::jsonb;
  v_item record;
  v_returned integer;
  v_eligible integer;
begin
  for v_item in
    select
      si.id as sale_item_id,
      si.product_id,
      si.variant_id,
      si.product_name,
      si.quantity as original_quantity,
      si.unit_price,
      si.size,
      si.color,
      p.category,
      p.sub_category
    from public.sale_items si
    left join public.products p on p.id = si.product_id
    where si.sale_id = p_sale_id
  loop
    select coalesce(sum(ri.return_quantity), 0) into v_returned
    from public.sales_return_items ri
    where ri.original_sale_item_id = v_item.sale_item_id;
    
    v_eligible := v_item.original_quantity - v_returned;
    
    v_result := v_result || jsonb_build_object(
      'sale_item_id', v_item.sale_item_id,
      'product_id', v_item.product_id,
      'variant_id', v_item.variant_id,
      'product_name', v_item.product_name,
      'category', v_item.category,
      'sub_category', v_item.sub_category,
      'original_quantity', v_item.original_quantity,
      'previously_returned', v_returned,
      'eligible_quantity', greatest(v_eligible, 0),
      'unit_price', v_item.unit_price,
      'size', v_item.size,
      'color', v_item.color
    );
  end loop;
  
  return v_result;
end;
$$;

revoke all on function public.get_return_eligibility(uuid) from public, anon;
grant execute on function public.get_return_eligibility(uuid) to authenticated;

-- Complete a return: update stock, create movements, mark complete
create or replace function public.complete_return(p_return_id uuid, p_cashier_name text default '')
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_return public.sales_returns%rowtype;
  v_item public.sales_return_items%rowtype;
  v_delta integer;
  v_movement_type text;
  v_reason text;
begin
  select * into v_return from public.sales_returns where id = p_return_id for update;
  if not found then
    raise exception 'Return not found.';
  end if;
  if v_return.status <> 'pending' then
    raise exception 'Return is not in pending status.';
  end if;

  for v_item in
    select * from public.sales_return_items where return_id = p_return_id
  loop
    -- Determine stock movement based on condition and destination
    if v_item.stock_destination = 'available' and v_item.product_id is not null then
      v_delta := v_item.return_quantity;
      v_movement_type := 'return_good';
      v_reason := 'Return to available stock: ' || v_return.return_reference;
      update public.products
      set quantity = quantity + v_delta
      where id = v_item.product_id;
      if v_item.variant_id is not null then
        update public.product_variants
        set stock = stock + v_delta
        where id = v_item.variant_id;
      end if;
    elsif v_item.stock_destination = 'inspection' then
      v_delta := 0;
      v_movement_type := 'return_inspection';
      v_reason := 'Return to inspection: ' || v_return.return_reference;
    elsif v_item.stock_destination = 'damaged' then
      v_delta := 0;
      v_movement_type := 'return_damaged';
      v_reason := 'Return marked damaged: ' || v_return.return_reference;
    elsif v_item.stock_destination = 'supplier_return' and v_item.product_id is not null then
      v_delta := -v_item.return_quantity;
      v_movement_type := 'return_supplier';
      v_reason := 'Return to supplier: ' || v_return.return_reference;
      update public.products
      set quantity = quantity + v_delta
      where id = v_item.product_id;
      if v_item.variant_id is not null then
        update public.product_variants
        set stock = stock + v_delta
        where id = v_item.variant_id;
      end if;
    else
      v_delta := 0;
      v_movement_type := 'return_other';
      v_reason := 'Return processed: ' || v_return.return_reference;
    end if;

    -- Create stock movement record
    insert into public.stock_movements (
      shop_id, product_id, variant_id, movement_type, quantity_delta,
      reason, note, actor, sale_id, return_id
    ) values (
      v_return.shop_id,
      v_item.product_id,
      v_item.variant_id,
      v_movement_type,
      v_delta,
      v_reason,
      'Condition: ' || v_item.item_condition || ', Destination: ' || v_item.stock_destination,
      v_return.cashier_name,
      v_return.original_sale_id,
      v_return.id
    );
  end loop;

  update public.sales_returns
  set status = 'completed', completed_at = now()
  where id = p_return_id
  returning * into v_return;

  return to_jsonb(v_return);
end;
$$;

revoke all on function public.complete_return(uuid, text) from public, anon;
grant execute on function public.complete_return(uuid, text) to authenticated;
