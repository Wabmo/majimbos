# Majimbo's (MJB)

A marketplace that helps South Africans find vehicle parts, spares and vehicles from local sellers. Buyers search by car, then WhatsApp the seller directly to agree a price and a place to meet.

## Pilot setup

The site is a static website (GitHub Pages) that reads its listings from a Google Sheet.

| File | What it is |
|---|---|
| `index.html` | The website. |
| `config.js` | **The only file you normally edit**: customer care numbers, site address and the Google Sheet links. |
| `legal.html` | Privacy policy (POPIA), terms of use and safety tips. Fill in the `[BRACKETED]` parts. |
| `photos/` | Shop, part and vehicle photos. Type the file name in the sheet's Photo column. |
| `CNAME` | Added once the .co.za domain is connected (contains just the domain, e.g. `majimbos.co.za`). |

### How it works during the pilot

- Businesses, listings, vehicles and private sellers come from four tabs of the Google Sheet, published to the web as CSV. Edit the sheet and the site updates within a few minutes.
- Buyers contact sellers with WhatsApp buttons that fill in a message (part name, reference and price).
- "Register your business", "Request a part", "Contact us" and "Report a listing" open WhatsApp to the customer care number set in `config.js`.
- Profiles and saved cars stay in the visitor's own browser. Real accounts and self-posting come in the next phase (Supabase).

### Updating listings

1. Open the Google Sheet and add or change rows (see its "How to use" tab).
2. Set Status to Sold or Hidden to remove a part; set Active to No to hide a business.
3. Refresh the website after a few minutes.

### Before sharing publicly

- Fill in `carePhone`, `careWhatsApp`, `careEmail` and `careHours` in `config.js`.
- Paste the four published sheet links into `config.js`.
- Set `showExamples` to `false`.
- Fill in the placeholders in `legal.html`.

## Private sellers and trust ratings

Private sellers live in the Sellers tab. A listing whose Seller matches a name there shows that seller's trust rating (out of 100): 10 for joining, phone confirmed 10, ID checked 20, address confirmed 10, photo 5, about section 5, buyer ratings up to 25 and completed sales up to 15. Buyers send ratings to customer care on WhatsApp; check them, then update Sales, Rating and Reviews. Set Status to Watch to show an "Under review" warning, or Suspended to hide the seller's listings.

## Accounts and admin approval (Supabase)

With `supabaseUrl` and `supabaseKey` set in `config.js`, the site switches from the Google Sheet to a real database:

- **Everyone** can create an account (`account.html`), save their cars, rate sellers and report listings.
- **Businesses** register their business and post parts and vehicles with photos. **Private sellers** post parts.
- **Nothing goes live until an admin approves it.** If an owner edits a live listing, it goes back for approval. Edits to an approved business keep it live but put it back in the admin queue.
- **Admins** use `admin.html`: approve or reject (with a message the owner sees), edit, feature, mark businesses Verified, set wallboard spots, tick private sellers' phone/ID/address checks, suspend people, approve ratings, close reports, add listings for walk-in shops, hand a business over to its owner, and add or remove other admins.

Security is enforced in the database (`supabase/schema.sql`), not just the pages: customers cannot approve, feature or verify anything, change their own trust details, or make themselves admin.

Setup:
1. Create a free project at supabase.com.
2. SQL Editor > New query: paste `supabase/schema.sql` and Run.
3. Authentication > URL Configuration: set Site URL to the live site address and add it under Redirect URLs.
4. Project Settings > API Keys: copy the Project URL and publishable key into `config.js`.
5. Create your own account on the site, then run in SQL Editor (with your email):
   `insert into public.admins (user_id) select id from auth.users where email = 'you@example.com';`

`supabase/tests/` holds the security test used during development (local Postgres only).
