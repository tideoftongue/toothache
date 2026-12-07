# toothache

overview: nation-state economy, diplomacy, and war platform that tracks real-time nation updates on admin or systematic discretion.

parts organization:
database: **supabase**, postgresql with RLS, establishes paradigms for CRUD endpoints
backend: **better auth** authenticated (primarly signs JWT tokens), **hono** framework adaptor to api, **kysely** ORM specs communication to better auth (via postgresql)
frontend: **vite spa** auth flow (user interaction), **vercel** website hosting and function use (serverless queries)

architecture: this app maintains authority over all processes in the data flow from database -> backend -> frontend, only handing off tasks to internal functions once their parameters have been expressly specified. primarly employing better auth as its means of secure information handling, the app mounts better auth on hono for CRUD endpoints (in `../index.js`), and exposes them for vercel serverless functions to read.

data structures:
-main struct is `nation` (owned by supabase in TABLE `nations`), which contains nation-specific data as well as the id of the user who owns it, and enforces RLS `authenticated` checks on the api (`auth.uid() == user_id`).
-an `actions` table is stored in each nation, responsible for holding the nation id, user id (for the aforesaid `authenticated` check), a `status` mutable variable that represents a union between "pending", "applied", "rejected", or "accepted". NOTE THAT a tick is scheduled weekly for actions to pass to the database, and if not officially reviewed by an admin, every action will default to "applied".
-principle for user auth: every user is a generic supabase client until proven otherwise. RLS policies enforce this--if the nation user id does not match the client id, then they cannot view nation data. with a signed JWT secret, the user and their data remains discreet and secure, but app interactions follow this principle, with specific exceptions.
