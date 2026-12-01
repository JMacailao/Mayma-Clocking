# Telegram bot: clock by Telegram, and results

With the AvilonX Telegram bot:

- **Every member** can connect their Telegram and **clock a pigeon by sending the sticker's
  scratch code** to the bot. The bot answers at once: *Clocked* (with arrival time, flying
  time and speed), *Already clocked*, or why it was not clocked.
- **Loft reader owners** also get a message each time one of their pigeons is clocked, by
  any means.

The same rules apply as on Clocking → Sticker:

- The race is found from the sticker.
- The arrival time is when AvilonX receives the message.
- 10 wrong codes pause clocking for 30 minutes.

Every code is in the Clock log as **Telegram**, with the time Telegram says it was sent.
A club can turn chat clocking off in **Club settings → Clocking by chat**.

## Setup (once, Super Admin)

1. **Create the bot.** In Telegram, open **@BotFather**, send `/newbot`, and choose a name
   and a username that ends in `bot` (for example `AvilonXBot`). Copy the **token**.
2. **Deploy the function.** In Supabase → Edge Functions, deploy
   `supabase/functions/avilonx-telegram` as **avilonx-telegram**, with **Verify JWT off**.
   Telegram cannot sign in to Supabase; the function checks its own secret instead.
3. **Save the bot.** On AvilonX → Super Admin → **Setup** → **Telegram bot**, enter the bot
   username and keep the Edge Function address. Press **Save**. A **secret** appears.
4. **Add the secrets.** In Supabase → Edge Functions → **Secrets**, add:
   - `TELEGRAM_BOT_TOKEN`: the token from @BotFather.
   - `AVILONX_TELEGRAM_SECRET`: the secret shown on the Setup page.
5. **Connect.** Press **Connect the bot** on the Setup page. The page should say
   "Connected".

The database (`avilonx-update.sql`, which includes `telegram.sql` and `chat-clock.sql`) must
be up to date.

## Members

On **Settings → Clock by Telegram**:

1. Press **Connect Telegram**. Telegram opens the bot.
2. Press **Start**. The bot says *Connected*.
3. In the chat, send the scratch code of an arriving pigeon, for example `A7K2Q9`.

`/stop` in the chat disconnects it. Members can also disconnect on the Settings page.

## How it works

- The bot sends each message to the `avilonx-telegram` Edge Function.
- `/start <code>` connects the chat with a one-time code that works for 30 minutes.
- Any other short text is treated as a scratch code: the function calls
  `telegram_sticker_clock`. Only the service role can call it.
- That function clocks as the connected member, through the same
  `submit_member_sticker_clock` that the website uses, and logs it as `telegram`.

The bot token stays in the Edge Function secrets, never in the website or the database.
