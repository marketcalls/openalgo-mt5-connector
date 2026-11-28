//+------------------------------------------------------------------+
//|                                           OpenAlgoQuickstart.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Quickstart: read-only calls against your OpenAlgo server.        |
//|                                                                  |
//| Runs ping, funds, quotes, depth, history and positionbook and    |
//| prints each response to the Experts tab. It never places,        |
//| modifies or cancels an order.                                    |
//|                                                                  |
//| Before running: add the Host URL in Tools, Options, Expert       |
//| Advisors, "Allow WebRequest for listed URL", then run the script |
//| from the Navigator (Scripts, OpenAlgo) and enter your API key.   |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2024-2026, OpenAlgo"
#property link        "https://www.openalgo.in"
#property version     "1.00"
#property description "OpenAlgo quickstart: read-only calls (ping, funds, quotes, depth, history, positionbook)."
#property script_show_inputs

#include <OpenAlgo/OpenAlgo.mqh>

input string ApiKey = "";                        // OpenAlgo API key
input string Host   = "http://127.0.0.1:5000";   // OpenAlgo server URL

//+------------------------------------------------------------------+
//| Prints one response, with a hint for the common setup errors.    |
//+------------------------------------------------------------------+
void Show(const string title, OAJson *r)
  {
   Print(title, ": ", r.ToString());
   string error_type = r.Str("error_type");
   if(error_type == "permission_error")
      Print("  Hint: add ", Host, " in Tools, Options, Expert Advisors, \"Allow WebRequest for listed URL\".");
   else
      if(error_type == "connection_error")
         Print("  Hint: is the OpenAlgo server running at ", Host, "?");
  }

//+------------------------------------------------------------------+
//| Script entry                                                     |
//+------------------------------------------------------------------+
void OnStart(void)
  {
   if(ApiKey == "")
     {
      Print("OpenAlgoQuickstart: enter your OpenAlgo API key in the ApiKey input (OpenAlgo web UI, API Key page).");
      return;
     }

   //--- Python: client = api(api_key="your_api_key_here", host="http://127.0.0.1:5000")
   api client(ApiKey, Host);
   Print("OpenAlgo MQL5 SDK ", OPENALGO_MQL5_VERSION, ", REST base URL ", client.base_url());

   //--- client.ping()
   Show("ping", client.ping());

   //--- client.funds()
   OAJson *r = client.funds();
   Show("funds", r);
   if(r.Str("status") == "success")
      Print("  available cash: ", r.Str("data.availablecash"));

   //--- client.quotes(symbol="RELIANCE", exchange="NSE")
   r = client.quotes("RELIANCE", "NSE");
   Show("quotes", r);
   if(r.Str("status") == "success")
      Print("  RELIANCE ltp: ", r.Dbl("data.ltp"));

   //--- client.depth(symbol="SBIN", exchange="NSE")
   Show("depth", client.depth("SBIN", "NSE"));

   //--- client.history(symbol="SBIN", exchange="NSE", interval="D", ...)
   //--- Daily candles for the last 10 days; MQL5 returns the JSON rows
   //--- (Python returns a DataFrame).
   datetime now = TimeLocal();
   string end_date = TimeToString(now, TIME_DATE);
   string start_date = TimeToString(now - 10 * 86400, TIME_DATE);
   StringReplace(end_date, ".", "-");
   StringReplace(start_date, ".", "-");
   r = client.history("SBIN", "NSE", "D", start_date, end_date);
   Show("history", r);
   //--- timestamps are Unix epoch seconds (UTC); +5:30 shows the IST date
   OAJson *candles = r.Get("data");
   for(int i = 0; i < candles.Size(); i++)
     {
      OAJson *bar = candles.At(i);
      datetime ist = (datetime)(bar.Int("timestamp") + 19800);
      Print("  ", TimeToString(ist, TIME_DATE), "  O ", bar.Dbl("open"), "  H ",
            bar.Dbl("high"), "  L ", bar.Dbl("low"), "  C ", bar.Dbl("close"), "  V ", bar.Int("volume"));
     }

   //--- client.positionbook()
   Show("positionbook", client.positionbook());

   client.close();
   Print("OpenAlgoQuickstart: done.");
  }
//+------------------------------------------------------------------+
