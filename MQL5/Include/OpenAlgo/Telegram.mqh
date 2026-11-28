//+------------------------------------------------------------------+
//|                                                     Telegram.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OATelegramAPI: mirrors the Python SDK TelegramAPI (telegram.py): |
//| telegram() sends an alert to a linked OpenAlgo user. The rest of |
//| the documented /telegram namespace (config, start, stop, users,  |
//| broadcast, stats, preferences) is API-only.                      |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_TELEGRAM_MQH
#define OPENALGO_TELEGRAM_MQH

// NOTE: Python telegram() takes **kwargs. The server's notify route also
// reads "wait_for_delivery" (documented in the request example), so it is an
// explicit optional parameter here; it defaults to false, the server default,
// and is sent only when true. No other field is read by the server.
// NOTE: the Python telegram() docstring says a stopped bot gives "Failed to
// send notification"; the server and the docs answer HTTP 409 "Telegram bot
// is stopped. Start the bot to send notifications.". The server is followed.
// NOTE: Python TelegramAPI._make_request flattens a non-200 reply into
// "HTTP <code>: <text>"; here the BaseAPI._post semantics of Core/Base.mqh
// apply (server JSON body returned with "code" added), per the design
// contract.
// NOTE: POST /telegram/webhook is not wrapped: Telegram itself calls it,
// authenticated by the X-Telegram-Bot-Api-Secret-Token header, not by the
// OpenAlgo API key.
// NOTE: GET /telegram/config masks "bot_token" but the server also returns
// the same token unmasked under its "token" alias (database get_bot_config),
// although the docs say the token is masked. Do not log that response.
// NOTE: API-only names join the path segments as the Python SDK does
// (analyzer/toggle -> analyzertoggle): telegram/config -> telegramconfig.
// Where GET and POST share a path, the overload without the JSON argument
// reads and the one with it writes (telegramconfig, telegrampreferences).
// The POST bodies of /telegram/config and /telegram/preferences are partial
// updates of optional fields, so they are taken as an OAJson object rather
// than as parameters that could not express "not sent" for a bool.

#include "Core/Base.mqh"

#ifndef OA_PARENT_TELEGRAMAPI
#define OA_PARENT_TELEGRAMAPI OABase
#endif

//+------------------------------------------------------------------+
//| OATelegramAPI                                                    |
//+------------------------------------------------------------------+
class OATelegramAPI : public OA_PARENT_TELEGRAMAPI
  {
public:
   //--- telegram(): send an alert message to a linked Telegram user. The bot
   //--- must be running and the user linked with /link in Telegram.
   //--- username: OpenAlgo login username (not the Telegram username).
   //--- message:  text, up to 4096 characters (Telegram limit); markdown and
   //---           line breaks ("\n") are supported.
   //--- priority: 1 to 10, higher is more urgent (default 5; the server uses
   //---           5 for a value outside 1 to 10).
   //--- wait_for_delivery: false (default) queues the message and returns at
   //---           once; true waits for one delivery attempt (a failed attempt
   //---           is queued for retry and still answers "queued").
   //--- POST /api/v1/telegram/notify  {"apikey":"...","username":"openalgo-user",
   //---   "message":"Strategy alert","priority":5}
   //--- Errors: 400 "Username and message are required", 401 "Invalid or
   //--- missing API key", 404 "User not found or not linked to Telegram",
   //--- 409 "Telegram bot is stopped. Start the bot to send notifications.",
   //--- 429 more than 30 requests per minute.
   //--- Response (messages from the server route; the docs page shows only
   //--- the request):
   //---   {"status":"success","message":"Notification queued for delivery"}
   //---   {"status":"success","message":"Notification sent successfully"}
   OAJson           *telegram(const string username, const string message, const int priority = 5,
                               const bool wait_for_delivery = false);

   //--- telegramconfig(): read the bot configuration.
   //--- API-only: not in the Python SDK.
   //--- GET /api/v1/telegram/config?apikey=...
   //--- Response (shape from the server route; the docs page has no example):
   //---   {"status":"success","data":{"bot_token":"1234567890...","token":"...",
   //---    "is_active":true,"bot_username":"my_openalgo_bot",
   //---    "max_message_length":4096,"rate_limit_per_minute":30,
   //---    "broadcast_enabled":true,"created_at":"...","updated_at":"..."}}
   OAJson           *telegramconfig(void);

   //--- telegramconfig(config): update the bot configuration.
   //--- config: JSON object with any of "token" (string), "webhook_url"
   //---         (string), "polling_mode" (bool), "broadcast_enabled" (bool),
   //---         "rate_limit_per_minute" (integer 1 to 120). Its members are
   //---         sent next to "apikey"; a member named "apikey" is ignored.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/telegram/config  {"apikey":"...","polling_mode":true}
   //--- Response (shape from the server route):
   //---   {"status":"success","message":"Bot configuration updated"}
   OAJson           *telegramconfig(OAJson &config);

   //--- telegramstart(): start the bot from the stored configuration (polling
   //--- mode, or initialize it for webhook mode).
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/telegram/start  {"apikey":"..."}
   //--- Errors: 400 "Bot token not configured", 500 when the bot cannot start.
   //--- Response (shape from the server route):
   //---   {"status":"success","message":"<message from the bot service>"}
   OAJson           *telegramstart(void);

   //--- telegramstop(): stop the bot. While it is stopped telegram() is
   //--- refused with HTTP 409.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/telegram/stop  {"apikey":"..."}
   //--- Response (shape from the server route):
   //---   {"status":"success","message":"<message from the bot service>"}
   OAJson           *telegramstop(void);

   //--- telegramusers(): list the linked Telegram users.
   //--- broker:                optional filter on the user's broker ("" for all).
   //--- notifications_enabled: optional filter: "true" or "false" ("" for all).
   //--- API-only: not in the Python SDK.
   //--- GET /api/v1/telegram/users?apikey=...&broker=...&notifications_enabled=...
   //--- Response (shape from the server route):
   //---   {"status":"success","data":[{"id":1,"telegram_id":123456789,
   //---    "openalgo_username":"openalgo-user","first_name":"...","last_name":"...",
   //---    "telegram_username":"...","broker":"zerodha","notifications_enabled":true,
   //---    "created_at":"...","last_command_at":"..."}],"count":1}
   OAJson           *telegramusers(const string broker = "", const string notifications_enabled = "");

   //--- telegrambroadcast(): broadcast a message to linked users. The server
   //--- validates the request (message required, at most 4096 characters,
   //--- broadcast enabled) but currently delivers to nobody and reports zero.
   //--- Limited to 5 requests per minute.
   //--- message: the text to broadcast.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/telegram/broadcast  {"apikey":"...","message":"..."}
   //--- Response (shape from the server route):
   //---   {"status":"success","message":"Broadcast sent to 0 users, failed for 0 users",
   //---    "success_count":0,"fail_count":0}
   OAJson           *telegrambroadcast(const string message);

   //--- telegramstats(): bot command statistics.
   //--- days: period in days, 1 to 365 (the server clamps it; default 7).
   //--- API-only: not in the Python SDK.
   //--- GET /api/v1/telegram/stats?apikey=...&days=7
   //--- Response (shape from the server route):
   //---   {"status":"success","data":{"total_commands":42,"commands_by_type":
   //---    {"orderbook":20,"positions":22},"active_users":1,
   //---    "top_users":[["my_handle",42]],"period_days":7}}
   OAJson           *telegramstats(const int days = 7);

   //--- telegrampreferences(telegram_id): read a linked user's notification
   //--- preferences.
   //--- telegram_id: the user's numeric Telegram ID.
   //--- API-only: not in the Python SDK.
   //--- GET /api/v1/telegram/preferences?apikey=...&telegram_id=123456789
   //--- Response (shape from the server route):
   //---   {"status":"success","data":{"order_notifications":true,
   //---    "trade_notifications":true,"pnl_notifications":true,
   //---    "daily_summary":true,"summary_time":"18:00","language":"en",
   //---    "timezone":"Asia/Kolkata"}}
   OAJson           *telegrampreferences(const long telegram_id);

   //--- telegrampreferences(telegram_id, preferences): update a linked user's
   //--- notification preferences.
   //--- telegram_id: the user's numeric Telegram ID (sent as a JSON integer).
   //--- preferences: JSON object with any of "order_notifications",
   //---              "trade_notifications", "pnl_notifications",
   //---              "daily_summary" (bools), "summary_time" ("HH:MM"),
   //---              "language", "timezone" (strings). Members named "apikey"
   //---              or "telegram_id" are ignored.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/telegram/preferences  {"apikey":"...","telegram_id":123456789,
   //---   "daily_summary":false}
   //--- Response (shape from the server route):
   //---   {"status":"success","message":"Preferences updated successfully"}
   OAJson           *telegrampreferences(const long telegram_id, OAJson &preferences);
  };

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
//--- Copies the members of src (an object) into payload, skipping the names
//--- in skip1 and skip2.
void _oatg_merge(OAJson &payload, OAJson &src, const string skip1, const string skip2)
  {
   if(!src.IsObject())
      return;
   int n = src.Size();
   for(int i = 0; i < n; i++)
     {
      string key = src.KeyAt(i);
      if(key == skip1 || key == skip2)
         continue;
      payload.SetJson(key, src.At(i));
     }
  }

//+------------------------------------------------------------------+
//| telegram (POST /telegram/notify)                                 |
//+------------------------------------------------------------------+
OAJson *OATelegramAPI::telegram(const string username, const string message, const int priority,
                                const bool wait_for_delivery)
  {
   OAJson payload;
   payload.SetString("username", username);
   payload.SetString("message", message);
   payload.SetInt("priority", priority);
   if(wait_for_delivery)
      payload.SetBool("wait_for_delivery", true);
   return _post("telegram/notify", payload);
  }

//+------------------------------------------------------------------+
//| API-only Telegram resources                                      |
//+------------------------------------------------------------------+
OAJson *OATelegramAPI::telegramconfig(void)
  {
   return _get("telegram/config");
  }

OAJson *OATelegramAPI::telegramconfig(OAJson &config)
  {
   OAJson payload;
   payload.SetString("apikey", m_api_key);
   _oatg_merge(payload, config, "apikey", "apikey");
   return _post("telegram/config", payload);
  }

OAJson *OATelegramAPI::telegramstart(void)
  {
   OAJson payload;
   return _post("telegram/start", payload);
  }

OAJson *OATelegramAPI::telegramstop(void)
  {
   OAJson payload;
   return _post("telegram/stop", payload);
  }

OAJson *OATelegramAPI::telegramusers(const string broker, const string notifications_enabled)
  {
   string query = "";
   if(broker != "")
      OAQueryAppend(query, "broker", broker);
   if(notifications_enabled != "")
      OAQueryAppend(query, "notifications_enabled", notifications_enabled);
   return _get("telegram/users", query);
  }

OAJson *OATelegramAPI::telegrambroadcast(const string message)
  {
   OAJson payload;
   payload.SetString("message", message);
   return _post("telegram/broadcast", payload);
  }

OAJson *OATelegramAPI::telegramstats(const int days)
  {
   string query = "";
   OAQueryAppend(query, "days", IntegerToString(days));
   return _get("telegram/stats", query);
  }

OAJson *OATelegramAPI::telegrampreferences(const long telegram_id)
  {
   string query = "";
   OAQueryAppend(query, "telegram_id", IntegerToString(telegram_id));
   return _get("telegram/preferences", query);
  }

OAJson *OATelegramAPI::telegrampreferences(const long telegram_id, OAJson &preferences)
  {
   OAJson payload;
   payload.SetString("apikey", m_api_key);
   payload.SetInt("telegram_id", telegram_id);
   _oatg_merge(payload, preferences, "apikey", "telegram_id");
   return _post("telegram/preferences", payload);
  }

#endif // OPENALGO_TELEGRAM_MQH
//+------------------------------------------------------------------+
