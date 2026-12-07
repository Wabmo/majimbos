/*
  Majimbo's accounts and database (Supabase).
  Used by index.html, account.html and admin.html once supabaseUrl and supabaseKey are set in config.js.
  If they are empty, the site keeps working from the Google Sheet as before.
*/
(function () {
  'use strict';
  var CFG = window.MJB_CONFIG || {};
  var on = !!(CFG.supabaseUrl && CFG.supabaseKey && window.supabase && window.supabase.createClient);
  var sb = on ? window.supabase.createClient(CFG.supabaseUrl.replace(/\/+$/, ''), CFG.supabaseKey, { auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true } }) : null;

  var state = { user: null, profile: null, priv: null, admin: false, ready: false };
  var listeners = [];
  function emit() { listeners.forEach(function (f) { try { f(state); } catch (e) { console.error(e); } }); }

  function fail(res) { if (res && res.error) throw res.error; return res ? res.data : null; }
  function photoUrl(path) {
    if (!path) return '';
    if (/^https?:\/\//i.test(path)) return path;
    return CFG.supabaseUrl.replace(/\/+$/, '') + '/storage/v1/object/public/photos/' + String(path).split('/').map(encodeURIComponent).join('/');
  }
  function monthYear(d) { try { return new Date(d).toLocaleDateString('en-ZA', { month: 'short', year: 'numeric' }); } catch (e) { return ''; } }
  function splitList(v) { return String(v || '').split(/[;|\n,]/).map(function (x) { return x.trim(); }).filter(Boolean); }

  async function refresh() {
    if (!on) { state.ready = true; emit(); return state; }
    var s = await sb.auth.getSession();
    var user = s && s.data && s.data.session ? s.data.session.user : null;
    state.user = user; state.profile = null; state.priv = null; state.admin = false;
    if (user) {
      var r = await Promise.all([
        sb.from('profiles').select('*').eq('id', user.id).maybeSingle(),
        sb.from('profile_private').select('*').eq('id', user.id).maybeSingle(),
        sb.rpc('is_admin')
      ]);
      state.profile = r[0].data || null; state.priv = r[1].data || null; state.admin = r[2].data === true;
    }
    state.ready = true; emit();
    return state;
  }

  // ---- public data for the homepage, in the same shape the site already uses ----
  async function loadPublic() {
    var r = await Promise.all([
      sb.from('businesses').select('*').eq('status', 'approved').order('id'),
      sb.from('listings').select('*').eq('status', 'approved').order('id', { ascending: false }).limit(2000),
      sb.from('vehicles').select('*').eq('status', 'approved').order('id', { ascending: false }).limit(500)
    ]);
    r.forEach(fail);
    var biz = r[0].data.map(function (b) {
      return { id: 'b' + b.id, dbId: b.id, name: b.name, type: b.type, line: b.description, services: splitList(b.services), area: b.area, address: b.address, hours: b.hours, phone: b.phone, wa: b.whatsapp, tier: b.wallboard === 'main' ? 'hero' : b.wallboard === 'tile' ? 'tile' : '', verified: b.verified, photo: photoUrl(b.photo) };
    });
    var bizById = {}; biz.forEach(function (b) { bizById[b.dbId] = b; });
    var priv = r[1].data.filter(function (l) { return !l.business_id; });
    var uids = priv.map(function (l) { return l.owner_id; }).filter(function (v, i, a) { return a.indexOf(v) === i; });
    var sellers = [];
    if (uids.length) {
      var pr = await sb.from('profiles').select('id,full_name,area,about,photo,phone_ok,id_ok,addr_ok,sales,rating,reviews,status,created_at').in('id', uids);
      fail(pr);
      sellers = pr.data.map(function (p) {
        return { id: 's-' + p.id, uid: p.id, name: p.full_name || 'Private seller', area: p.area, about: p.about, photo: photoUrl(p.photo), phoneOk: p.phone_ok, idOk: p.id_ok, addrOk: p.addr_ok, joined: monthYear(p.created_at), sales: p.sales, rating: Number(p.rating), reviews: p.reviews, status: p.status, wa: '' };
      });
    }
    var sellerById = {}; sellers.forEach(function (s) { sellerById[s.uid] = s; });
    var listings = r[1].data.filter(function (l) {
      if (l.business_id) return !!bizById[l.business_id];
      var s = sellerById[l.owner_id]; return !s || s.status !== 'suspended';
    }).map(function (l) {
      var b = l.business_id ? bizById[l.business_id] : null, s = b ? null : sellerById[l.owner_id];
      return { id: l.ref, ref: l.ref, dbId: l.id, ownerId: l.owner_id, bizId: l.business_id, sellerUid: b ? null : l.owner_id, title: l.part, cat: l.category, make: l.make, model: l.model, y1: l.year_from || 0, y2: l.year_to || 0, cond: l.condition, price: Number(l.price), neg: l.negotiable, seller: b ? b.name : (s ? s.name : 'Private seller'), sellerWa: l.whatsapp || '', area: l.area || (b ? b.area : s ? s.area : ''), note: l.notes, partNo: l.part_number, featured: l.featured, photo: photoUrl(l.photos[0]), photos: l.photos.map(photoUrl), order: l.id };
    });
    var vehicles = r[2].data.filter(function (v) { return !!bizById[v.business_id]; }).map(function (v) {
      var b = bizById[v.business_id];
      return { id: 'v' + v.id, dbId: v.id, title: v.title, price: Number(v.price), km: v.mileage || 0, gear: v.gearbox, fuel: v.fuel, hist: v.service_history, area: v.area || b.area, dealer: b.name, photo: photoUrl(v.photos[0]), featured: v.featured };
    });
    return { businesses: biz, listings: listings, vehicles: vehicles, sellers: sellers };
  }

  // ---- photos: shrink on the phone before uploading, to save data ----
  function shrink(file, max) {
    max = max || 1600;
    return new Promise(function (resolve) {
      if (!/^image\//.test(file.type) || !window.createImageBitmap) return resolve(file);
      createImageBitmap(file).then(function (img) {
        var k = Math.min(1, max / Math.max(img.width, img.height));
        var c = document.createElement('canvas'); c.width = Math.round(img.width * k); c.height = Math.round(img.height * k);
        c.getContext('2d').drawImage(img, 0, 0, c.width, c.height);
        c.toBlob(function (b) { resolve(b || file); }, 'image/jpeg', 0.82);
      }, function () { resolve(file); });
    });
  }
  async function upload(file, folder) {
    if (!state.user) throw new Error('Sign in first.');
    var blob = await shrink(file);
    var path = (folder || state.user.id) + '/' + Date.now() + '-' + Math.random().toString(36).slice(2, 8) + '.jpg';
    var res = await sb.storage.from('photos').upload(path, blob, { contentType: 'image/jpeg', upsert: false });
    fail(res);
    return path;
  }

  function friendly(e) {
    var m = String((e && (e.message || e.error_description)) || e || '');
    if (/Invalid login credentials/i.test(m)) return 'That email and password don’t match. Check them, or reset your password.';
    if (/Email not confirmed/i.test(m)) return 'Confirm your email first: open the link we sent you, then sign in.';
    if (/already registered|already exists/i.test(m)) return 'There’s already an account with that email. Sign in instead.';
    if (/Password should be/i.test(m)) return 'Use a password of at least 8 characters.';
    if (/row-level security|permission denied/i.test(m)) return 'You don’t have permission to do that. If your account is suspended, contact customer care.';
    if (/rate limit/i.test(m)) return 'Too many tries. Wait a minute and try again.';
    if (/Failed to fetch|NetworkError/i.test(m)) return 'No connection. Check your internet and try again.';
    if (/ratings_once|duplicate key/i.test(m)) return 'You’ve already sent a rating for this.';
    return m || 'Something went wrong. Try again.';
  }

  var LISTS = {
    makes: ['Toyota', 'Volkswagen', 'Ford', 'Nissan', 'Hyundai', 'Kia', 'Suzuki', 'Renault', 'Isuzu', 'Mahindra', 'Chevrolet', 'Opel', 'BMW', 'Mercedes-Benz', 'Audi', 'Honda', 'Mazda', 'Haval', 'Chery', 'GWM', 'Datsun', 'Peugeot', 'Mitsubishi', 'Jeep', 'Other'],
    categories: ['Accessories', 'Body panels', 'Brakes', 'Cooling', 'Electrical', 'Engine', 'Fuel system', 'Gearbox and clutch', 'Interior', 'Lights', 'Suspension', 'Wheels and tyres', 'Other'],
    areas: ['Lenasia', 'Lenasia South', 'Ennerdale', 'Eldorado Park', 'Protea Glen', 'Lawley', 'Soweto', 'Johannesburg South', 'Johannesburg CBD', 'Roodepoort', 'Randburg', 'Midrand', 'Other'],
    types: ['Spares shop', 'Scrapyard', 'Dealership', 'Tyre centre', 'Panel beater', 'Mechanic', 'Auto electrician', 'Other'],
    conditions: [['used', 'Used original'], ['new', 'New'], ['after', 'Aftermarket']],
    sources: ['My own car', 'A car I stripped', 'Left over from a repair', 'Shop stock', 'Bought to resell', 'Other']
  };
  // Trust score out of 100, same rules as the homepage.
  function trust(p) {
    var rv = Math.max(0, p.reviews || 0), rt = Math.min(5, Math.max(1, Number(p.rating) || 1));
    var parts = [['Joined Majimbo’s', 10, 10], ['Phone number confirmed', p.phone_ok ? 10 : 0, 10], ['ID checked by our team', p.id_ok ? 20 : 0, 20], ['Address or area confirmed', p.addr_ok ? 10 : 0, 10], ['Profile photo', p.photo ? 5 : 0, 5], ['About section filled in', p.about ? 5 : 0, 5], ['Buyer ratings', rv ? Math.round(25 * (rt - 1) / 4 * Math.min(rv, 10) / 10) : 0, 25], ['Completed sales', Math.min(15, Math.round(Math.max(0, p.sales || 0) * 1.5)), 15]];
    return { parts: parts, score: parts.reduce(function (a, r) { return a + r[1]; }, 0) };
  }

  var api = {
    lists: LISTS, trust: trust, monthYear: monthYear,
    on: on, sb: sb, state: state, photoUrl: photoUrl, loadPublic: loadPublic, upload: upload, friendly: friendly, refresh: refresh,
    onChange: function (f) { listeners.push(f); if (state.ready) f(state); },
    signUp: async function (o) {
      var redirect = location.href.split('#')[0].split('?')[0];
      var res = await sb.auth.signUp({ email: o.email, password: o.password, options: { emailRedirectTo: redirect, data: { full_name: o.name, phone: o.phone || '', area: o.area || '' } } });
      fail(res); await refresh();
      return res.data;
    },
    signIn: async function (email, password) { fail(await sb.auth.signInWithPassword({ email: email, password: password })); return refresh(); },
    signOut: async function () { await sb.auth.signOut(); return refresh(); },
    resetPassword: async function (email) { fail(await sb.auth.resetPasswordForEmail(email, { redirectTo: location.href.split('#')[0].split('?')[0] + '?reset=1' })); },
    setPassword: async function (pw) { fail(await sb.auth.updateUser({ password: pw })); },
    saveGarage: async function (cars) { if (!state.user) return; await sb.from('profile_private').update({ garage: cars }).eq('id', state.user.id); }
  };
  if (on) {
    sb.auth.onAuthStateChange(function (ev) { if (ev === 'SIGNED_IN' || ev === 'SIGNED_OUT' || ev === 'USER_UPDATED') setTimeout(refresh, 0); if (ev === 'PASSWORD_RECOVERY') api.recovery = true; });
  }
  window.MJB_DB = api;
  api.ready = refresh();
})();
