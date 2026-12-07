-- Local test only: load supabase_stub.sql, then schema.sql, then this file into an empty Postgres database.
\set ON_ERROR_STOP 0
insert into auth.users (id, email, raw_user_meta_data) values
 ('aaaaaaaa-0000-0000-0000-000000000001','admin@x.co','{"full_name":"Admin A","phone":"0835368693"}'),
 ('bbbbbbbb-0000-0000-0000-000000000002','biz@x.co','{"full_name":"Biz B"}'),
 ('cccccccc-0000-0000-0000-000000000003','priv@x.co','{"full_name":"Priv C","phone":"0820000003"}'),
 ('dddddddd-0000-0000-0000-000000000004','buyer@x.co','{"full_name":"Buyer D"}'),
 ('eeeeeeee-0000-0000-0000-000000000005','evil@x.co','{"full_name":"Evil E"}');
insert into public.admins(user_id) values ('aaaaaaaa-0000-0000-0000-000000000001');
create or replace function pg_temp.as_user(u text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u, false); execute 'set role ' || case when u = '' then 'anon' else 'authenticated' end; end $$;
\echo '--- 3 B inserts business trying approved/verified'
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000002');
insert into businesses (name, status, verified, wallboard) values ('B Spares','approved',true,'main') returning id, status, verified, wallboard, owner_id;
\echo '--- 5 B listing trying approved/featured'
insert into listings (business_id, part, price, status, featured) values (1, 'Alternator', 1200, 'approved', true) returning ref, status, featured;
\echo '--- 6 E listing on B business (expect error)'
select pg_temp.as_user('eeeeeeee-0000-0000-0000-000000000005');
insert into listings (business_id, part, price) values (1, 'Fake', 1);
\echo '--- 6b E tries to spoof owner_id as B (expect owner E)'
insert into listings (owner_id, part, price) values ('bbbbbbbb-0000-0000-0000-000000000002','Spoof', 5) returning owner_id;
\echo '--- 4/7 anon sees (expect 0,0)'
reset role; select pg_temp.as_user('');
select (select count(*) from businesses) biz, (select count(*) from listings) lst;
\echo '--- 7 admin approves'
reset role; select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000001');
update businesses set status='approved' where id=1 returning status, reviewed_by is not null rb, needs_review;
update listings set status='approved' where ref='MJB-1001' returning status, reviewed_at is not null;
reset role; select pg_temp.as_user('');
\echo '--- anon sees (expect 1,1)'
select (select count(*) from businesses) biz, (select count(*) from listings) lst;
\echo '--- 8 B edits price -> pending'
reset role; select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000002');
update listings set price = 1100 where ref='MJB-1001' returning status;
reset role; select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000001');
update listings set status='approved' where ref='MJB-1001';
reset role; select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000002');
update listings set status='sold' where ref='MJB-1001' returning status;
update listings set status='approved' where ref='MJB-1001' returning 'sold->approved gives' , status;
update listings set status='pending' where ref='MJB-1001' returning 'relist gives', status;
\echo '--- 15 B edits business -> still approved, needs_review'
update businesses set description='New text', verified=true where id=1 returning status, needs_review, verified;
\echo '--- 9 private seller C'
reset role; select pg_temp.as_user('cccccccc-0000-0000-0000-000000000003');
insert into listings (part, price, whatsapp) values ('Headlight', 950, '0820000003') returning ref, business_id;
\echo '--- 10 C tries to raise own trust'
update profiles set id_ok=true, rating=5, reviews=99, status='active', full_name='Priv C2' where id=auth.uid() returning id_ok, rating, reviews, full_name;
reset role; select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000001');
update listings set status='approved' where part='Headlight';
update profiles set phone_ok=true where id='cccccccc-0000-0000-0000-000000000003' returning phone_ok;
reset role; select pg_temp.as_user('');
\echo '--- anon: profiles visible (expect only Priv C2), private (expect 0 or error)'
select full_name from profiles;
select count(*) from profile_private;
\echo '--- C changes phone -> phone_ok false'
reset role; select pg_temp.as_user('cccccccc-0000-0000-0000-000000000003');
update profile_private set phone='0821111111', email='hack@x.co' where id=auth.uid() returning phone, email;
select phone_ok from profiles where id=auth.uid();
\echo '--- 11 ratings'
reset role; select pg_temp.as_user('dddddddd-0000-0000-0000-000000000004');
insert into ratings (seller_id, listing_id, stars, deal, status) values ('cccccccc-0000-0000-0000-000000000003', 1003, 4, 'bought', 'approved') returning status, rater_id;
insert into ratings (seller_id, stars) values ('dddddddd-0000-0000-0000-000000000004', 5);
update ratings set status='approved' returning 'D self-approve rows';
reset role; select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000001');
update ratings set status='approved' returning status;
select rating, reviews, sales from profiles where id='cccccccc-0000-0000-0000-000000000003';
\echo '--- 12 D tries admin'
reset role; select pg_temp.as_user('dddddddd-0000-0000-0000-000000000004');
insert into admins(user_id) values ('dddddddd-0000-0000-0000-000000000004');
select public.add_admin('buyer@x.co');
select public.is_admin(), public.admin_counts();
select * from public.list_admins();
\echo '--- D cannot edit B listing (expect 0 rows)'
update listings set price=1 where ref='MJB-1001' returning ref;
delete from listings where ref='MJB-1001' returning ref;
reset role; select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000001');
select public.add_admin('buyer@x.co'); select public.remove_admin('aaaaaaaa-0000-0000-0000-000000000001'); select full_name, email from public.list_admins(); select public.admin_counts();
select public.remove_admin('dddddddd-0000-0000-0000-000000000004');
\echo '--- 13 suspend C'
update profiles set status='suspended' where id='cccccccc-0000-0000-0000-000000000003';
reset role; select pg_temp.as_user('');
select count(*) as anon_sees_c_listing from listings where part='Headlight';
reset role; select pg_temp.as_user('cccccccc-0000-0000-0000-000000000003');
insert into listings (part, price) values ('Another', 10);
\echo '--- 14 reports'
reset role; select pg_temp.as_user('');
insert into reports (listing_id, reason) values (1001, 'Looks stolen');
insert into reports (listing_id, reason, reporter_id) values (1001, 'spoof', 'dddddddd-0000-0000-0000-000000000004');
select count(*) anon_reports from reports;
\echo '--- 16 storage'
reset role; select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000002');
insert into storage.objects (bucket_id, name) values ('photos', 'bbbbbbbb-0000-0000-0000-000000000002/a.jpg') returning 'own ok';
insert into storage.objects (bucket_id, name) values ('photos', 'cccccccc-0000-0000-0000-000000000003/a.jpg');
\echo '--- anon cannot insert listing'
reset role; select pg_temp.as_user('');
insert into listings (part, price) values ('anon', 1);
\echo '--- admin creates business + approved listing on behalf, assigns'
reset role; select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000001');
insert into businesses (name, status, verified) values ('Walk-in Shop', 'approved', true) returning id, status, owner_id;
insert into listings (business_id, part, price, status) values (2, 'Radiator', 900, 'approved') returning ref, status, owner_id;
select public.assign_business(2, 'biz@x.co');
select owner_id from listings where business_id = 2;
