/*
  MAJIMBO'S SETTINGS
  ------------------
  This is the only file you need to edit to run the site.
  Change the values between the quote marks, then save (on GitHub: the pencil icon, then "Commit changes").
  Leave a value as "" if you don't have it yet.
*/
window.MJB_CONFIG = {

  // Customer care. Write numbers the normal way, e.g. "082 123 4567".
  carePhone: "083 536 8693",          // number people can call
  careWhatsApp: "083 536 8693",       // WhatsApp number for customer care (can be the same number)
  careEmail: "",          // e.g. "help@majimbos.co.za"
  careHours: "",          // e.g. "Mon to Sat, 08:00 to 17:00"

  // Your web address once the domain is set up, e.g. "https://majimbos.co.za/"
  // Used for the Share buttons on listings.
  siteUrl: "",

  // Google Sheet links. In Google Sheets: File > Share > Publish to web,
  // choose the tab, choose "Comma-separated values (.csv)", Publish, and paste the link here.
  sheets: {
    businesses: "",
    listings: "",
    vehicles: "",
    sellers: ""       // private sellers and their trust details
  },

  // Show example businesses and parts until the sheet links above are filled in.
  // Set to false before you start sharing the site with the public.
  showExamples: true,

  // Message in the blue bar at the top of the page. Leave "" for the standard pilot message.
  pilotNotice: "",

  // Optional visitor counting with GoatCounter (goatcounter.com).
  // Sign up, then put your site code here, e.g. "majimbos".
  goatcounter: ""
};
