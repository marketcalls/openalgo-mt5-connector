//+------------------------------------------------------------------+
//|                                                     OpenAlgo.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OpenAlgo MQL5 SDK: the umbrella include.                         |
//|                                                                  |
//| The MQL5 twin of the OpenAlgo Python SDK. class api has the same |
//| method names, the same parameter names in the same order and     |
//| sends the same JSON payloads as the Python api class:            |
//|                                                                  |
//|    #include <OpenAlgo/OpenAlgo.mqh>                              |
//|    api client("your_api_key", "http://127.0.0.1:5000");          |
//|    OAJson *r = client.placeorder("Python", "NHPC", "BUY", "NSE", |
//|                                  "MARKET", "MIS", 1);            |
//|    Print(r.ToString()); // {"orderid":"...","status":"success"}  |
//|    string id = r.Str("orderid");                                 |
//|                                                                  |
//| Every request method returns OAJson *: a pointer to the client-  |
//| owned last response. It is never NULL, must not be deleted, and  |
//| is overwritten by the next request. Keep a copy with             |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| Transport: MQL5 WebRequest() by default (add the OpenAlgo URL in |
//| Tools, Options, Expert Advisors, "Allow WebRequest for listed    |
//| URL"). #define OPENALGO_USE_WININET before this include to use   |
//| wininet.dll instead (needs "Allow DLL imports"; also works in    |
//| indicators). Requests are refused in the Strategy Tester unless  |
//| OPENALGO_ALLOW_IN_TESTER is defined before this include.         |
//|                                                                  |
//| Include this file before any single module file (Orders.mqh,     |
//| Data.mqh and so on): it sets the parent macros that chain the    |
//| modules into class api, and a module included earlier on its     |
//| own would keep its default parent (OABase).                      |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_MQH
#define OPENALGO_MQH

//--- Core: OABase (it defines OPENALGO_MQL5_VERSION, then includes
//--- Core/Json.mqh with OAJson and Core/Http.mqh with the transport) and
//--- the WebSocket client. Base.mqh comes first so the HTTP layer sees the
//--- version macro for its User-Agent.
#include "Core/Base.mqh"
#include "Core/Json.mqh"
#include "Core/Http.mqh"
#include "Core/WebSocket.mqh"

//--- Core/Base.mqh defines the SDK version; this is only a fallback.
#ifndef OPENALGO_MQL5_VERSION
#define OPENALGO_MQL5_VERSION "1.0.0"
#endif

//+------------------------------------------------------------------+
//| Parent chain. MQL5 has single inheritance, so the Python mixins  |
//| become one linear chain:                                         |
//|   OABase > OAOrderAPI > OAGTTAPI > OADataAPI > OAAccountAPI >    |
//|   OAOptionsAPI > OAStrategyAPI > OATelegramAPI > OAWhatsAppAPI > |
//|   OADiscordAPI > OASlackAPI > OAUtilitiesAPI > OAFeedAPI > api   |
//+------------------------------------------------------------------+
#define OA_PARENT_ORDERAPI     OABase
#define OA_PARENT_GTTAPI       OAOrderAPI
#define OA_PARENT_DATAAPI      OAGTTAPI
#define OA_PARENT_ACCOUNTAPI   OADataAPI
#define OA_PARENT_OPTIONSAPI   OAAccountAPI
#define OA_PARENT_STRATEGYAPI  OAOptionsAPI
#define OA_PARENT_TELEGRAMAPI  OAStrategyAPI
#define OA_PARENT_WHATSAPPAPI  OATelegramAPI
#define OA_PARENT_DISCORDAPI   OAWhatsAppAPI
#define OA_PARENT_SLACKAPI     OADiscordAPI
#define OA_PARENT_UTILITIESAPI OASlackAPI
#define OA_PARENT_FEEDAPI      OAUtilitiesAPI

//--- modules, in chain order
#include "Orders.mqh"
#include "Gtt.mqh"
#include "Data.mqh"
#include "Account.mqh"
#include "Options.mqh"
#include "StrategyAPI.mqh"
#include "Telegram.mqh"
#include "WhatsApp.mqh"
#include "Discord.mqh"
#include "Slack.mqh"
#include "Utilities.mqh"
#include "Feed.mqh"

//--- the public strategy webhook (Python openalgo.Strategy), outside the chain
#include "Strategy.mqh"

//+------------------------------------------------------------------+
//| api: the OpenAlgo client (Python openalgo.api)                   |
//+------------------------------------------------------------------+
class api : public OAFeedAPI
  {
public:
   //--- Python api(api_key, host="http://127.0.0.1:5000", version="v1",
   //--- timeout=120.0, ws_port=None, ws_url=None, verbose=False,
   //--- auto_reconnect=True).
   //---   api_key         the OpenAlgo API key (never printed)
   //---   host            OpenAlgo server URL; the REST base URL is
   //---                   host + "/api/" + version + "/"
   //---   version         API version
   //---   timeout         request timeout in seconds
   //---   ws_port         WebSocket port; 0 means not passed (Python None):
   //---                   8765, or wss://<host>/ws when host is https
   //---   ws_url          WebSocket URL; "" means not passed (derived from
   //---                   host and ws_port)
   //---   verbose         0 silent, 1 connection and failure lines, 2 every
   //---                   request and every feed update (key masked)
   //---   auto_reconnect  the feed reconnects and replays subscriptions
   //---                   after a drop (driven by poll())
                     api(const string api_key, const string host = "http://127.0.0.1:5000",
                         const string version = "v1", const double timeout = 120.0, const int ws_port = 0,
                         const string ws_url = "", const int verbose = 0, const bool auto_reconnect = true)
     {
      //--- Python: BaseAPI.__init__(...) then self._init_feed(...)
      _init(api_key, host, version, timeout, verbose);
      _init_feed(host, ws_port, ws_url, verbose, auto_reconnect);
     }
                    ~api(void) {}
  };

#endif // OPENALGO_MQH
//+------------------------------------------------------------------+
