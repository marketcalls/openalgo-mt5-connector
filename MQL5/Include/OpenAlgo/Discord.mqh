//+------------------------------------------------------------------+
//|                                                      Discord.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OADiscordAPI: mirrors the Python SDK DiscordAPI (discord.py):    |
//| discord() posts a message to the Discord channel webhook saved   |
//| on OpenAlgo's /discord page.                                     |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_DISCORD_MQH
#define OPENALGO_DISCORD_MQH

#include "Core/Base.mqh"

#ifndef OA_PARENT_DISCORDAPI
#define OA_PARENT_DISCORDAPI OABase
#endif

//+------------------------------------------------------------------+
//| OADiscordAPI                                                     |
//+------------------------------------------------------------------+
class OADiscordAPI : public OA_PARENT_DISCORDAPI
  {
public:
   //--- discord(): post a message to your Discord channel through OpenAlgo.
   //--- Messages post only while Discord is switched on at OpenAlgo's /alerts
   //--- page. The SDK leaves the checks to the server, as Python does.
   //--- message: the text, at most 2000 characters (Discord's limit). Discord
   //---          markdown is kept; mentions never ping anybody.
   //--- wait_for_delivery: false (default) queues the message and returns at
   //---          once; true posts it first and reports whether Discord
   //---          accepted it.
   //--- POST /api/v1/discord/notify  {"apikey":"...",
   //---   "message":"**NIFTY breakout** above 24,200","wait_for_delivery":false}
   //--- Errors (server JSON body with "code"): 400 missing, empty or too long
   //--- message; 401 "Invalid or missing API key"; 409 Discord switched off or
   //--- no webhook saved; 429 more than 30 requests a minute; 502 Discord
   //--- refused the message (wait_for_delivery); 503 too many messages waiting.
   //--- Response (queued, the default):
   //---   {"status":"success","message":"Notification queued."}
   //--- Response (wait_for_delivery true):
   //---   {"status":"success","message":"Message sent to Discord."}
   OAJson           *discord(const string message, const bool wait_for_delivery = false);
  };

//+------------------------------------------------------------------+
//| discord                                                          |
//+------------------------------------------------------------------+
OAJson *OADiscordAPI::discord(const string message, const bool wait_for_delivery)
  {
   OAJson payload;
   payload.SetString("message", message);
   payload.SetBool("wait_for_delivery", wait_for_delivery);
   return _post("discord/notify", payload);
  }

#endif // OPENALGO_DISCORD_MQH
//+------------------------------------------------------------------+
