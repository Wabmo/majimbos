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

- Businesses, listings and vehicles come from three tabs of the Google Sheet, published to the web as CSV. Edit the sheet and the site updates within a few minutes.
- Buyers contact sellers with WhatsApp buttons that fill in a message (part name, reference and price).
- "Register your business", "Request a part", "Contact us" and "Report a listing" open WhatsApp to the customer care number set in `config.js`.
- Profiles and saved cars stay in the visitor's own browser. Real accounts and self-posting come in the next phase (Supabase).

### Updating listings

1. Open the Google Sheet and add or change rows (see its "How to use" tab).
2. Set Status to Sold or Hidden to remove a part; set Active to No to hide a business.
3. Refresh the website after a few minutes.

### Before sharing publicly

- Fill in `carePhone`, `careWhatsApp`, `careEmail` and `careHours` in `config.js`.
- Paste the three published sheet links into `config.js`.
- Set `showExamples` to `false`.
- Fill in the placeholders in `legal.html`.
