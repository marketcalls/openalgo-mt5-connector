//+------------------------------------------------------------------+
//|                                         OpenAlgoEMACrossover.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| EMA crossover Expert Advisor that trades through OpenAlgo.       |
//|                                                                  |
//| The EMAs are computed on the chart's symbol and timeframe. On    |
//| each new bar the last two closed bars are compared:              |
//|  - fast EMA crosses above slow EMA: placesmartorder BUY with     |
//|    position_size = +Quantity (long)                              |
//|  - fast EMA crosses below slow EMA: placesmartorder SELL with    |
//|    position_size = -Quantity (short), or 0 (flat) when           |
//|    AllowShort is false                                           |
//| placesmartorder trades only the difference between the current   |
//| OpenAlgo position and position_size, so a reversal from short to |
//| long is one order.                                               |
//|                                                                  |
//| SAFETY: EnableOrders is false by default, so the EA only prints  |
//| its signals. Run it with OpenAlgo in analyzer (sandbox) mode     |
//| first. In the Strategy Tester the SDK refuses every request, so  |
//| a backtest never reaches the account.                            |
//|                                                                  |
//| Before attaching: add the Host URL in Tools, Options, Expert     |
//| Advisors, "Allow WebRequest for listed URL".                     |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2024-2026, OpenAlgo"
#property link        "https://www.openalgo.in"
#property version     "1.00"
#property description "EMA crossover EA that places OpenAlgo smart orders. Prints signals only until EnableOrders is true."

#include <OpenAlgo/OpenAlgo.mqh>

input string ApiKey        = "";                        // OpenAlgo API key
input string Host          = "http://127.0.0.1:5000";   // OpenAlgo server URL
input string Strategy      = "MT5 EMA Crossover";       // Strategy name sent to OpenAlgo
input string TradingSymbol = "RELIANCE";                // OpenAlgo symbol to trade
input string Exchange      = "NSE";                     // OpenAlgo exchange
input string Product       = "MIS";                     // Product: MIS, CNC or NRML
input double Quantity      = 1;                         // Quantity (shares or lots x lot size)
input int    FastEMA       = 9;                         // Fast EMA period
input int    SlowEMA       = 21;                        // Slow EMA period
input bool   AllowShort    = true;                      // Bearish cross: true goes short, false goes flat
input bool   EnableOrders  = false;                     // false: print signals only, send no order

api     *client = NULL;
int      fast_handle = INVALID_HANDLE;
int      slow_handle = INVALID_HANDLE;
datetime last_bar = 0;

//+------------------------------------------------------------------+
//| Expert initialization                                            |
//+------------------------------------------------------------------+
int OnInit(void)
  {
   if(ApiKey == "")
     {
      Print("OpenAlgoEMACrossover: enter your OpenAlgo API key in the ApiKey input.");
      return INIT_PARAMETERS_INCORRECT;
     }
   if(FastEMA < 1 || SlowEMA <= FastEMA || Quantity <= 0)
     {
      Print("OpenAlgoEMACrossover: need 1 <= FastEMA < SlowEMA and Quantity > 0.");
      return INIT_PARAMETERS_INCORRECT;
     }

   fast_handle = iMA(_Symbol, _Period, FastEMA, 0, MODE_EMA, PRICE_CLOSE);
   slow_handle = iMA(_Symbol, _Period, SlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   if(fast_handle == INVALID_HANDLE || slow_handle == INVALID_HANDLE)
     {
      Print("OpenAlgoEMACrossover: could not create the EMA indicators, error ", GetLastError());
      return INIT_FAILED;
     }

   client = new api(ApiKey, Host);
   last_bar = iTime(_Symbol, _Period, 0);   // act on the next new bar, not on the current one

   Print("OpenAlgoEMACrossover: EMA ", FastEMA, "/", SlowEMA, " on ", _Symbol, " ", EnumToString(_Period),
         ", trading ", Exchange, ":", TradingSymbol, " ", Product, " x ", Quantity, " as \"", Strategy, "\"");
   if(!EnableOrders)
      Print("OpenAlgoEMACrossover: EnableOrders is false: signals are printed, no order is sent.");
   else
     {
      OAJson *r = client.analyzerstatus();
      if(r.Str("status") == "success")
         Print("OpenAlgoEMACrossover: OpenAlgo mode is ", r.Str("data.mode"),
               r.Bool("data.analyze_mode") ? " (orders are simulated)" : " (LIVE orders)");
      else
         Print("OpenAlgoEMACrossover: analyzerstatus failed: ", r.ToString());
     }
   return INIT_SUCCEEDED;
  }

//+------------------------------------------------------------------+
//| Expert deinitialization                                          |
//+------------------------------------------------------------------+
void OnDeinit(const int reason)
  {
   if(fast_handle != INVALID_HANDLE)
      IndicatorRelease(fast_handle);
   if(slow_handle != INVALID_HANDLE)
      IndicatorRelease(slow_handle);
   fast_handle = INVALID_HANDLE;
   slow_handle = INVALID_HANDLE;
   if(client != NULL)
     {
      client.close();
      delete client;
      client = NULL;
     }
  }

//+------------------------------------------------------------------+
//| Sends the smart order for a signal (or only prints it).          |
//+------------------------------------------------------------------+
void Trade(const string action, const double position_size, const string reason)
  {
   Print("OpenAlgoEMACrossover: ", reason, ": ", action, " ", TradingSymbol, ", target position ", position_size);
   if(!EnableOrders)
      return;
   //--- Python: client.placesmartorder(strategy=..., symbol=..., action=...,
   //---         exchange=..., price_type="MARKET", product=..., quantity=...,
   //---         position_size=...)
   OAJson *r = client.placesmartorder(Strategy, TradingSymbol, action, Exchange, "MARKET", Product, Quantity,
                                      position_size);
   if(r.Str("status") == "success")
      Print("OpenAlgoEMACrossover: order accepted, orderid ", r.Str("orderid"), " ", r.Str("message"));
   else
      Print("OpenAlgoEMACrossover: order failed: ", r.ToString());
  }

//+------------------------------------------------------------------+
//| Expert tick                                                      |
//+------------------------------------------------------------------+
void OnTick(void)
  {
   //--- new-bar detection: work once per bar, on closed bars only
   datetime bar = iTime(_Symbol, _Period, 0);
   if(bar == 0 || bar == last_bar)
      return;
   if(last_bar == 0)
     {
      //--- the history was not ready in OnInit: this bar is the one the EA
      //--- started on, so do not act on a cross that happened before it
      last_bar = bar;
      return;
     }
   //--- the EMAs must already include the new bar, or index 1 would still be
   //--- the bar before the one that just closed
   int bars = Bars(_Symbol, _Period);
   if(BarsCalculated(fast_handle) < bars || BarsCalculated(slow_handle) < bars)
      return;   // not recalculated yet: try again on the next tick

   double fast[];
   double slow[];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   //--- index 0 is the bar that just opened, 1 and 2 the last two closed bars
   if(CopyBuffer(fast_handle, 0, 0, 3, fast) < 3 || CopyBuffer(slow_handle, 0, 0, 3, slow) < 3)
      return;   // indicator not ready: try again on the next tick
   last_bar = bar;

   bool bullish = (fast[1] > slow[1] && fast[2] <= slow[2]);
   bool bearish = (fast[1] < slow[1] && fast[2] >= slow[2]);
   if(bullish)
      Trade("BUY", Quantity, "bullish cross");
   else
      if(bearish)
         Trade("SELL", AllowShort ? -Quantity : 0, AllowShort ? "bearish cross" : "bearish cross (go flat)");
  }
//+------------------------------------------------------------------+
