-- =====================================================================
-- MAJIMBO'S DATABASE
-- Run this once in Supabase: SQL Editor > New query > paste all of it > Run.
-- It is safe to run again on an empty project. It creates:
--   accounts (profiles), admins, businesses, listings, vehicles,
--   ratings, reports, admin-only check notes, and the photo bucket.
-- Nothing a customer posts appears on the site until an admin approves it.
-- =====================================================================

-- ---------- helpers ----------
create or replace function public.touch_updated_at() returns trigger
language plpgsql as $$ begin new.updated_at := now(); return new; end $$;

-- True while a trusted database function (not a customer) is making a change.
create or replace function public.mjb_system() returns boolean
language sql stable as $$ select coalesce(current_setting('mjb.system', true), '') = '1' $$;

-- ---------- accounts ----------
create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  full_name text not null default '' check (length(full_name) <= 80),
  area text not null default '' check (length(area) <= 60),
  about text not null default '' check (length(about) <= 300),
  photo text not null default '',
  -- trust details: only admins can change these
  phone_ok boolean not null default false,
  id_ok boolean not null default false,
  addr_ok boolean not null default false,
  sales int not null default 0,
  rating numeric(3,2) not null default 0,
  reviews int not null default 0,
  status text not null default 'active' check (status in ('active', 'watch', 'suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Private details: only the owner and admins can read these.
create table if not exists public.profile_private (
  id uuid primary key references public.profiles on delete cascade,
  email text not null default '',
  phone text not null default '' check (length(phone) <= 20),
  garage jsonb not null default '[]'::jsonb,
  updated_at timestamptz not null default now()
);

create table if not exists public.admins (
  user_id uuid primary key references public.profiles on delete cascade,
  added_by uuid references public.profiles on delete set null,
  created_at timestamptz not null default now()
);

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where user_id = auth.uid())
$$;

create or replace function public.not_suspended() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select status <> 'suspended' from public.profiles where id = auth.uid()), false)
$$;

-- New sign-ups get a profile automatically.
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.profiles (id, full_name, area)
  values (new.id, left(coalesce(new.raw_user_meta_data->>'full_name', ''), 80), left(coalesce(new.raw_user_meta_data->>'area', ''), 60))
  on conflict (id) do nothing;
  insert into public.profile_private (id, email, phone)
  values (new.id, coalesce(new.email, ''), left(coalesce(new.raw_user_meta_data->>'phone', ''), 20))
  on conflict (id) do nothing;
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Customers can edit their name, area, about and photo, but never their trust details.
create or replace function public.guard_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() or public.mjb_system() then return new; end if;
  new.id := old.id; new.created_at := old.created_at;
  new.phone_ok := old.phone_ok; new.id_ok := old.id_ok; new.addr_ok := old.addr_ok;
  new.sales := old.sales; new.rating := old.rating; new.reviews := old.reviews; new.status := old.status;
  return new;
end $$;
drop trigger if exists guard_profile on public.profiles;
create trigger guard_profile before update on public.profiles for each row execute function public.guard_profile();
drop trigger if exists touch_profiles on public.profiles;
create trigger touch_profiles before update on public.profiles for each row execute function public.touch_updated_at();

-- Changing your phone number means it has to be confirmed again.
create or replace function public.guard_private() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.id := old.id;
  if not public.is_admin() then
    new.email := old.email;
    if new.phone is distinct from old.phone then
      perform set_config('mjb.system', '1', true);
      update public.profiles set phone_ok = false where id = new.id;
      perform set_config('mjb.system', '', true);
    end if;
  end if;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists guard_private on public.profile_private;
create trigger guard_private before update on public.profile_private for each row execute function public.guard_private();

-- ---------- businesses ----------
create table if not exists public.businesses (
  id bigint generated always as identity primary key,
  owner_id uuid references public.profiles on delete set null default auth.uid(),
  name text not null check (length(name) between 2 and 80),
  type text not null default 'Spares shop' check (length(type) <= 40),
  description text not null default '' check (length(description) <= 300),
  services text not null default '' check (length(services) <= 300),
  area text not null default '' check (length(area) <= 60),
  address text not null default '' check (length(address) <= 160),
  hours text not null default '' check (length(hours) <= 80),
  phone text not null default '' check (length(phone) <= 20),
  whatsapp text not null default '' check (length(whatsapp) <= 20),
  photo text not null default '',
  -- admin-only fields
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'suspended')),
  verified boolean not null default false,
  wallboard text not null default '' check (wallboard in ('', 'main', 'tile')),
  needs_review boolean not null default true,
  review_note text not null default '' check (length(review_note) <= 300), -- shown to the owner
  reviewed_by uuid references public.profiles on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.owns_business(b bigint) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.businesses where id = b and owner_id = auth.uid())
$$;

create or replace function public.guard_business() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() or public.mjb_system() then
    if tg_op = 'UPDATE' and new.status is distinct from old.status then
      new.reviewed_by := auth.uid(); new.reviewed_at := now(); new.needs_review := false;
    elsif tg_op = 'INSERT' and new.status <> 'pending' then
      new.reviewed_by := auth.uid(); new.reviewed_at := now(); new.needs_review := false;
    end if;
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.owner_id := auth.uid(); new.status := 'pending'; new.verified := false; new.wallboard := '';
    new.needs_review := true; new.review_note := ''; new.reviewed_by := null; new.reviewed_at := null;
  else
    new.id := old.id; new.owner_id := old.owner_id; new.status := old.status; new.verified := old.verified;
    new.wallboard := old.wallboard; new.review_note := old.review_note;
    new.reviewed_by := old.reviewed_by; new.reviewed_at := old.reviewed_at; new.created_at := old.created_at;
    -- An approved business stays live after an edit, but goes back into the admin queue to be checked.
    new.needs_review := true;
    if old.status = 'rejected' then new.status := 'pending'; end if;
  end if;
  return new;
end $$;
drop trigger if exists guard_business on public.businesses;
create trigger guard_business before insert or update on public.businesses for each row execute function public.guard_business();
drop trigger if exists touch_businesses on public.businesses;
create trigger touch_businesses before update on public.businesses for each row execute function public.touch_updated_at();

-- ---------- listings (parts) and vehicles ----------
create table if not exists public.listings (
  id bigint generated always as identity (start with 1001) primary key,
  ref text generated always as ('MJB-' || id::text) stored,
  owner_id uuid not null references public.profiles on delete cascade default auth.uid(),
  business_id bigint references public.businesses on delete cascade, -- empty = private seller
  part text not null check (length(part) between 2 and 80),
  category text not null default 'Other' check (length(category) <= 40),
  make text not null default '' check (length(make) <= 40),
  model text not null default '' check (length(model) <= 40),
  year_from int check (year_from between 1950 and 2100),
  year_to int check (year_to between 1950 and 2100),
  condition text not null default 'used' check (condition in ('new', 'used', 'after')),
  price numeric(10,2) not null check (price >= 0 and price < 10000000),
  negotiable boolean not null default true,
  part_number text not null default '' check (length(part_number) <= 40),
  source text not null default '' check (length(source) <= 80),  -- where a used part came from
  notes text not null default '' check (length(notes) <= 500),
  area text not null default '' check (length(area) <= 60),
  whatsapp text not null default '' check (length(whatsapp) <= 20),
  photos text[] not null default '{}' check (cardinality(photos) <= 6),
  featured boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'sold', 'hidden')),
  review_note text not null default '' check (length(review_note) <= 300), -- shown to the owner
  reviewed_by uuid references public.profiles on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.vehicles (
  id bigint generated always as identity primary key,
  owner_id uuid not null references public.profiles on delete cascade default auth.uid(),
  business_id bigint not null references public.businesses on delete cascade,
  title text not null check (length(title) between 4 and 100),
  price numeric(12,2) not null check (price >= 0),
  mileage int check (mileage >= 0),
  gearbox text not null default '' check (length(gearbox) <= 20),
  fuel text not null default '' check (length(fuel) <= 20),
  service_history text not null default '' check (length(service_history) <= 20),
  notes text not null default '' check (length(notes) <= 500),
  area text not null default '' check (length(area) <= 60),
  photos text[] not null default '{}' check (cardinality(photos) <= 6),
  featured boolean not null default false,
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected', 'sold', 'hidden')),
  review_note text not null default '' check (length(review_note) <= 300),
  reviewed_by uuid references public.profiles on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Shared rules for parts and vehicles posted by customers.
create or replace function public.guard_item() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  meta text[] := array['id', 'ref', 'owner_id', 'business_id', 'featured', 'status', 'review_note', 'reviewed_by', 'reviewed_at', 'created_at', 'updated_at'];
begin
  if public.is_admin() or public.mjb_system() then
    if (tg_op = 'INSERT' and new.status <> 'pending') or (tg_op = 'UPDATE' and new.status is distinct from old.status and new.status in ('approved', 'rejected')) then
      new.reviewed_by := auth.uid(); new.reviewed_at := now();
    end if;
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.owner_id := auth.uid(); new.status := 'pending'; new.featured := false;
    new.review_note := ''; new.reviewed_by := null; new.reviewed_at := null;
    return new;
  end if;
  -- updates by the owner
  new.id := old.id; new.owner_id := old.owner_id; new.business_id := old.business_id; new.featured := old.featured;
  new.review_note := old.review_note; new.reviewed_by := old.reviewed_by; new.reviewed_at := old.reviewed_at; new.created_at := old.created_at;
  if (to_jsonb(new) - meta) is distinct from (to_jsonb(old) - meta) then
    new.status := 'pending';                                   -- any change to the item needs approval again
  elsif new.status is distinct from old.status then
    if old.status = 'approved' and new.status in ('sold', 'hidden') then null;   -- owner may take it down
    elsif old.status in ('sold', 'hidden', 'rejected') and new.status = 'pending' then null; -- or ask to relist
    else new.status := old.status;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists guard_listing on public.listings;
create trigger guard_listing before insert or update on public.listings for each row execute function public.guard_item();
drop trigger if exists guard_vehicle on public.vehicles;
create trigger guard_vehicle before insert or update on public.vehicles for each row execute function public.guard_item();
drop trigger if exists touch_listings on public.listings;
create trigger touch_listings before update on public.listings for each row execute function public.touch_updated_at();
drop trigger if exists touch_vehicles on public.vehicles;
create trigger touch_vehicles before update on public.vehicles for each row execute function public.touch_updated_at();

-- An approved item is only public while its seller is not suspended and its business is approved.
create or replace function public.item_live(o uuid, b bigint) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select status <> 'suspended' from public.profiles where id = o), false)
     and (b is null or exists (select 1 from public.businesses where id = b and status = 'approved'))
$$;

-- A private seller's public profile is visible while they have a live listing.
create or replace function public.seller_public(p uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.listings where owner_id = p and business_id is null and status = 'approved')
     and coalesce((select status <> 'suspended' from public.profiles where id = p), false)
$$;

-- ---------- ratings ----------
create table if not exists public.ratings (
  id bigint generated always as identity primary key,
  seller_id uuid not null references public.profiles on delete cascade,
  listing_id bigint references public.listings on delete set null,
  rater_id uuid not null references public.profiles on delete cascade default auth.uid(),
  stars int not null check (stars between 1 and 5),
  deal text not null default 'bought' check (deal in ('bought', 'met', 'no_show', 'chat')),
  comment text not null default '' check (length(comment) <= 400),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  reviewed_by uuid references public.profiles on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  check (seller_id <> rater_id)
);
create unique index if not exists ratings_once on public.ratings (seller_id, rater_id, coalesce(listing_id, 0));

create or replace function public.guard_rating() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if public.is_admin() then
    if tg_op = 'UPDATE' and new.status is distinct from old.status then new.reviewed_by := auth.uid(); new.reviewed_at := now(); end if;
    return new;
  end if;
  new.rater_id := auth.uid(); new.status := 'pending'; new.reviewed_by := null; new.reviewed_at := null;
  return new;
end $$;
drop trigger if exists guard_rating on public.ratings;
create trigger guard_rating before insert or update on public.ratings for each row execute function public.guard_rating();

-- Approved ratings update the seller's average, count and completed sales.
create or replace function public.refresh_seller() returns trigger
language plpgsql security definer set search_path = public as $$
declare s uuid := coalesce(new.seller_id, old.seller_id);
begin
  perform set_config('mjb.system', '1', true);
  update public.profiles p set
    rating = coalesce((select round(avg(stars)::numeric, 2) from public.ratings where seller_id = s and status = 'approved'), 0),
    reviews = (select count(*) from public.ratings where seller_id = s and status = 'approved'),
    sales = (select count(*) from public.ratings where seller_id = s and status = 'approved' and deal = 'bought')
  where p.id = s;
  perform set_config('mjb.system', '', true);
  return null;
end $$;
drop trigger if exists refresh_seller on public.ratings;
create trigger refresh_seller after insert or update or delete on public.ratings for each row execute function public.refresh_seller();

-- ---------- reports and admin notes ----------
create table if not exists public.reports (
  id bigint generated always as identity primary key,
  listing_id bigint references public.listings on delete set null,
  business_id bigint references public.businesses on delete set null,
  seller_id uuid references public.profiles on delete set null,
  reporter_id uuid references public.profiles on delete set null default auth.uid(),
  reason text not null check (length(reason) between 2 and 80),
  details text not null default '' check (length(details) <= 600),
  contact text not null default '' check (length(contact) <= 60),
  status text not null default 'open' check (status in ('open', 'closed')),
  created_at timestamptz not null default now()
);

-- Private notes for admins only, e.g. "Saw CIPC 2019/123456/07, visited shop 7 Dec".
create table if not exists public.checks (
  id bigint generated always as identity primary key,
  business_id bigint references public.businesses on delete cascade,
  profile_id uuid references public.profiles on delete cascade,
  note text not null check (length(note) between 1 and 600),
  created_by uuid references public.profiles on delete set null default auth.uid(),
  created_at timestamptz not null default now()
);

-- ---------- who can see and change what (row level security) ----------
alter table public.profiles enable row level security;
alter table public.profile_private enable row level security;
alter table public.admins enable row level security;
alter table public.businesses enable row level security;
alter table public.listings enable row level security;
alter table public.vehicles enable row level security;
alter table public.ratings enable row level security;
alter table public.reports enable row level security;
alter table public.checks enable row level security;

drop policy if exists profiles_read on public.profiles;
create policy profiles_read on public.profiles for select using (id = auth.uid() or public.is_admin() or public.seller_public(id));
drop policy if exists profiles_edit on public.profiles;
create policy profiles_edit on public.profiles for update using (id = auth.uid() or public.is_admin()) with check (id = auth.uid() or public.is_admin());
drop policy if exists profiles_delete on public.profiles;
create policy profiles_delete on public.profiles for delete using (public.is_admin());

drop policy if exists private_read on public.profile_private;
create policy private_read on public.profile_private for select using (id = auth.uid() or public.is_admin());
drop policy if exists private_edit on public.profile_private;
create policy private_edit on public.profile_private for update using (id = auth.uid() or public.is_admin()) with check (id = auth.uid() or public.is_admin());

drop policy if exists admins_read on public.admins;
create policy admins_read on public.admins for select using (user_id = auth.uid() or public.is_admin());
drop policy if exists admins_write on public.admins;
create policy admins_write on public.admins for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists biz_read on public.businesses;
create policy biz_read on public.businesses for select using (status = 'approved' or owner_id = auth.uid() or public.is_admin());
drop policy if exists biz_insert on public.businesses;
create policy biz_insert on public.businesses for insert with check (public.is_admin() or (auth.uid() is not null and public.not_suspended()));
drop policy if exists biz_update on public.businesses;
create policy biz_update on public.businesses for update using (public.is_admin() or (owner_id = auth.uid() and public.not_suspended())) with check (public.is_admin() or owner_id = auth.uid());
drop policy if exists biz_delete on public.businesses;
create policy biz_delete on public.businesses for delete using (public.is_admin());

drop policy if exists listings_read on public.listings;
create policy listings_read on public.listings for select using (owner_id = auth.uid() or public.is_admin() or (status = 'approved' and public.item_live(owner_id, business_id)));
drop policy if exists listings_insert on public.listings;
create policy listings_insert on public.listings for insert with check (public.is_admin() or (owner_id = auth.uid() and public.not_suspended() and (business_id is null or public.owns_business(business_id))));
drop policy if exists listings_update on public.listings;
create policy listings_update on public.listings for update using (public.is_admin() or (owner_id = auth.uid() and public.not_suspended())) with check (public.is_admin() or owner_id = auth.uid());
drop policy if exists listings_delete on public.listings;
create policy listings_delete on public.listings for delete using (public.is_admin() or owner_id = auth.uid());

drop policy if exists vehicles_read on public.vehicles;
create policy vehicles_read on public.vehicles for select using (owner_id = auth.uid() or public.is_admin() or (status = 'approved' and public.item_live(owner_id, business_id)));
drop policy if exists vehicles_insert on public.vehicles;
create policy vehicles_insert on public.vehicles for insert with check (public.is_admin() or (owner_id = auth.uid() and public.not_suspended() and public.owns_business(business_id)));
drop policy if exists vehicles_update on public.vehicles;
create policy vehicles_update on public.vehicles for update using (public.is_admin() or (owner_id = auth.uid() and public.not_suspended())) with check (public.is_admin() or owner_id = auth.uid());
drop policy if exists vehicles_delete on public.vehicles;
create policy vehicles_delete on public.vehicles for delete using (public.is_admin() or owner_id = auth.uid());

drop policy if exists ratings_read on public.ratings;
create policy ratings_read on public.ratings for select using (status = 'approved' or rater_id = auth.uid() or public.is_admin());
drop policy if exists ratings_insert on public.ratings;
create policy ratings_insert on public.ratings for insert with check (auth.uid() is not null and seller_id <> auth.uid() and public.not_suspended());
drop policy if exists ratings_admin on public.ratings;
create policy ratings_admin on public.ratings for update using (public.is_admin()) with check (public.is_admin());
drop policy if exists ratings_delete on public.ratings;
create policy ratings_delete on public.ratings for delete using (public.is_admin());

drop policy if exists reports_insert on public.reports;
create policy reports_insert on public.reports for insert with check (status = 'open' and (reporter_id is null or reporter_id = auth.uid()));
drop policy if exists reports_admin on public.reports;
create policy reports_admin on public.reports for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists checks_admin on public.checks;
create policy checks_admin on public.checks for all using (public.is_admin()) with check (public.is_admin());

grant select, insert, update, delete on all tables in schema public to authenticated;
grant select on public.profiles, public.businesses, public.listings, public.vehicles, public.ratings to anon;
grant insert on public.reports to anon;
revoke insert, delete on public.profiles, public.profile_private from anon, authenticated;

-- ---------- admin tools ----------
create or replace function public.add_admin(user_email text) returns text
language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  if not public.is_admin() then raise exception 'Only admins can add admins'; end if;
  select id into u from public.profile_private where lower(email) = lower(trim(user_email));
  if u is null then return 'No account uses that email yet. Ask them to create an account first.'; end if;
  insert into public.admins (user_id, added_by) values (u, auth.uid()) on conflict do nothing;
  return 'ok';
end $$;

create or replace function public.remove_admin(uid uuid) returns text
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'Only admins can remove admins'; end if;
  if uid = auth.uid() then return 'You can''t remove yourself. Ask another admin.'; end if;
  delete from public.admins where user_id = uid;
  return 'ok';
end $$;

create or replace function public.list_admins() returns table (user_id uuid, full_name text, email text, created_at timestamptz)
language sql stable security definer set search_path = public as $$
  select a.user_id, p.full_name, pp.email, a.created_at
  from public.admins a join public.profiles p on p.id = a.user_id join public.profile_private pp on pp.id = a.user_id
  where public.is_admin()
  order by a.created_at
$$;

-- Hand a business that an admin created over to its real owner, once they have an account.
create or replace function public.assign_business(bid bigint, user_email text) returns text
language plpgsql security definer set search_path = public as $$
declare u uuid;
begin
  if not public.is_admin() then raise exception 'Only admins can do this'; end if;
  select id into u from public.profile_private where lower(email) = lower(trim(user_email));
  if u is null then return 'No account uses that email yet.'; end if;
  perform set_config('mjb.system', '1', true);
  update public.businesses set owner_id = u where id = bid;
  update public.listings set owner_id = u where business_id = bid;
  update public.vehicles set owner_id = u where business_id = bid;
  perform set_config('mjb.system', '', true);
  return 'ok';
end $$;

-- Counts for the admin dashboard.
create or replace function public.admin_counts() returns json
language sql stable security definer set search_path = public as $$
  select case when public.is_admin() then json_build_object(
    'listings', (select count(*) from public.listings where status = 'pending'),
    'vehicles', (select count(*) from public.vehicles where status = 'pending'),
    'businesses', (select count(*) from public.businesses where status = 'pending' or needs_review),
    'ratings', (select count(*) from public.ratings where status = 'pending'),
    'reports', (select count(*) from public.reports where status = 'open')
  ) end
$$;

revoke execute on function public.add_admin(text), public.remove_admin(uuid), public.list_admins(), public.assign_business(bigint, text), public.admin_counts() from anon;

-- ---------- photos ----------
-- Public bucket; each account can only upload into its own folder. 5 MB limit, images only.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('photos', 'photos', true, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

drop policy if exists photos_upload on storage.objects;
create policy photos_upload on storage.objects for insert to authenticated
  with check (bucket_id = 'photos' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
drop policy if exists photos_change on storage.objects;
create policy photos_change on storage.objects for update to authenticated
  using (bucket_id = 'photos' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
drop policy if exists photos_delete on storage.objects;
create policy photos_delete on storage.objects for delete to authenticated
  using (bucket_id = 'photos' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- =====================================================================
-- LAST STEP: make yourself the first admin.
-- 1. Create your account on the website first (Sign in > Create account).
-- 2. Then run the line below in a new query, with your own email address:
--
--    insert into public.admins (user_id) select id from auth.users where email = 'you@example.com';
--
-- After that, add other admins from the Admins tab on the admin page.
-- =====================================================================
