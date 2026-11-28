//+------------------------------------------------------------------+
//|                                              OpenAlgoFeedLTP.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Streams LTP ticks from the OpenAlgo WebSocket feed.              |
//|                                                                  |
//| Connects the feed, subscribes LTP for one instrument with a      |
//| callback and prints every tick to the Experts tab. MQL5 is       |
//| single threaded, so the EA calls client.poll() from OnTimer:     |
//| poll() reads the socket, answers pings, runs the callback and    |
//| reconnects (with subscription replay) after a drop. It never     |
//| places an order.                                                 |
//|                                                                  |
//| Before attaching: add the WebSocket host (for example            |
//| ws://127.0.0.1:8765, or the host of a wss:// URL) in Tools,      |
//| Options, Expert Advisors, "Allow WebRequest for listed URL".     |
//| Sockets work in Expert Advisors and scripts, not in indicators.  |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2024-2026, OpenAlgo"
#property link        "https://www.openalgo.in"
#property version     "1.00"
#property description "Streams OpenAlgo WebSocket LTP ticks for one instrument and prints them (read-only)."

#include <OpenAlgo/OpenAlgo.mqh>

input string ApiKey        = "";                        // OpenAlgo API key
input string Host          = "http://127.0.0.1:5000";   // OpenAlgo server URL
input string WsUrl         = "";                        // WebSocket URL ("" derives it from Host)
input string TradingSymbol = "RELIANCE";                // OpenAlgo symbol
input string Exchange      = "NSE";                     // OpenAlgo exchange
input int    PollMs        = 100;                       // Timer period in milliseconds
input int    Verbose       = 1;                         // Feed log level: 0, 1 or 2

api   *client = NULL;
OAJson watch_list;          // the instruments to stream (not "instruments":
                            // that name is a library parameter)

//+------------------------------------------------------------------+
//| LTP callback (Python on_data_received). data is                  |
//| {"type":"market_data","symbol":"RELIANCE","exchange":"NSE",      |
//|  "mode":1,"data":{"ltp":1424.0,"timestamp":1712345678901}}       |
//+------------------------------------------------------------------+
void OnLtpUpdate(OAJson &data)
  {
   long ms = data.Int("data.timestamp");
   datetime t = (datetime)(ms / 1000 + 19800);   // epoch ms (UTC) shown in IST
   Print(data.Str("exchange"), ":", data.Str("symbol"), "  ltp ", data.Dbl("data.ltp"), "  at ",
         TimeToString(t, TIME_DATE | TIME_SECONDS), " IST");
  }

//+------------------------------------------------------------------+
//| Connection hooks                                                 |
//+------------------------------------------------------------------+
void OnFeedConnect(OAJson &event)
  {
   Print("OpenAlgoFeedLTP: feed live (connection ", event.Int("seq"), event.Bool("reconnect") ? ", reconnect" : "",
         ")");
  }

void OnFeedDisconnect(OAJson &event)
  {
   Print("OpenAlgoFeedLTP: feed down (", event.Str("reason"), ")",
         event.Bool("will_reconnect") ? ", reconnecting" : "");
  }

void OnFeedError(OAJson &error, OAJson &context)
  {
   Print("OpenAlgoFeedLTP: feed error (", context.Str("kind"), "): ", error.Str("text"));
  }

//+------------------------------------------------------------------+
//| Expert initialization                                            |
//+------------------------------------------------------------------+
int OnInit(void)
  {
   if(ApiKey == "")
     {
      Print("OpenAlgoFeedLTP: enter your OpenAlgo API key in the ApiKey input.");
      return INIT_PARAMETERS_INCORRECT;
     }

   //--- Python: client = api(api_key=..., host=..., ws_url=..., verbose=...)
   client = new api(ApiKey, Host, "v1", 120.0, 0, WsUrl, Verbose);
   client.on_connect(OnFeedConnect);
   client.on_disconnect(OnFeedDisconnect);
   client.on_error(OnFeedError);

   Print("OpenAlgoFeedLTP: connecting to ", client.ws_url());
   if(!client.connect())
      Print("OpenAlgoFeedLTP: not connected yet; poll() keeps retrying (see the Experts log for the reason).");

   //--- Python: instruments = [{"exchange": "NSE", "symbol": "RELIANCE"}]
   watch_list.Clear();
   watch_list.Add().SetString("exchange", Exchange).SetString("symbol", TradingSymbol);
   //--- the subscription is recorded even while the socket is down and is
   //--- sent whenever the connection authenticates
   client.subscribe_ltp(watch_list, OnLtpUpdate);

   EventSetMillisecondTimer(MathMax(PollMs, 10));
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| Timer: service the feed                                          |
//+------------------------------------------------------------------+
void OnTimer(void)
  {
   if(client != NULL)
      client.poll();
  }

//+------------------------------------------------------------------+
//| Expert deinitialization                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   EventKillTimer();
   if(client == NULL)
      return;
   //--- the latest cached LTP (Python get_ltp())
   Print("OpenAlgoFeedLTP: last LTP cache ", client.get_ltp(Exchange, TradingSymbol).ToString());
   client.unsubscribe_ltp(watch_list);
   client.disconnect();
   delete client;
   client = NULL;
  }
//+------------------------------------------------------------------+
