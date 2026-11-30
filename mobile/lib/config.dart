// The AvilonX Supabase project (same as the website, assets/js/config.js).
// Publishable credentials are safe in the app: row access is limited by
// Supabase Auth and the database rules.
const supabaseUrl = 'https://utfxtwgqdbjkbxlooolr.supabase.co';
const supabaseKey = 'sb_publishable_bUkPWYhRAP0nYd9yL01ObA__PJ3Q4v3';

/// The website, for what the app does not cover (club admin tools).
const websiteUrl = 'https://www.avilonx.site';

/// Members sign in with a username; Supabase Auth stores it as this email.
String loginEmail(String username) => '${username.trim().toLowerCase()}@users.mayma.invalid';
