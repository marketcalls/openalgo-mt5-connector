//+------------------------------------------------------------------+
//|                                        OpenAlgoOrderExamples.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Order examples: the order calls of the OpenAlgo Python SDK       |
//| README, written with the MQL5 SDK and the same example values.   |
//|                                                                  |
//|   placeorder, placesmartorder, modifyorder, cancelorder,         |
//|   basketorder, splitorder, optionsorder, closeposition,          |
//|   cancelallorder                                                 |
//|                                                                  |
//| SAFETY: this script sends nothing unless ConfirmLiveOrders is    |
//| set to true. The account-wide calls (closeposition squares off   |
//| every open position, cancelallorder cancels every open order)   |
//| also need RunCloseAndCancelAll. Switch OpenAlgo to analyzer      |
//| (sandbox) mode first, so the orders are simulated:               |
//|    client.analyzertoggle(true);                                  |
//| or use the Analyzer toggle in the OpenAlgo web UI.               |
//|                                                                  |
//| Before running: add the Host URL in Tools, Options, Expert       |
//| Advisors, "Allow WebRequest for listed URL".                     |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#property copyright   "Copyright 2024-2026, OpenAlgo"
#property link        "https://www.openalgo.in"
#property version     "1.00"
#property description "OpenAlgo order examples (Python SDK README values). Sends nothing unless ConfirmLiveOrders is true."
#property script_show_inputs

#include <OpenAlgo/OpenAlgo.mqh>

input string ApiKey               = "";                       // OpenAlgo API key
input string Host                 = "http://127.0.0.1:5000";  // OpenAlgo server URL
input bool   ConfirmLiveOrders    = false;                    // true: really send the example orders
input bool   RunCloseAndCancelAll = false;                    // true: also run closeposition and cancelallorder

//+------------------------------------------------------------------+
//| Prints one response.                                             |
//+------------------------------------------------------------------+
void Show(const string title, OAJson *r)
  {
   Print(title, ": ", r.ToString());
  }

//+------------------------------------------------------------------+
//| Script entry                                                     |
//+------------------------------------------------------------------+
void OnStart(void)
  {
   Print("OpenAlgoOrderExamples: recommendation: switch OpenAlgo to analyzer (sandbox) mode before running "
         "these examples, with client.analyzertoggle(true) or the Analyzer toggle in the OpenAlgo web UI, "
         "so the orders are simulated and never reach your broker.");
   if(!ConfirmLiveOrders)
     {
      Print("OpenAlgoOrderExamples: ConfirmLiveOrders is false, so nothing was sent. Set it to true to place "
            "the example orders.");
      return;
     }
   if(ApiKey == "")
     {
      Print("OpenAlgoOrderExamples: enter your OpenAlgo API key in the ApiKey input.");
      return;
     }

   api client(ApiKey, Host);

   //--- read-only: which mode is OpenAlgo in?
   OAJson *r = client.analyzerstatus();
   Show("analyzerstatus", r);
   if(r.Str("status") != "success")
     {
      Print("OpenAlgoOrderExamples: could not read the analyzer status, so no order was sent.");
      return;
     }
   if(r.Bool("data.analyze_mode"))
      Print("OpenAlgoOrderExamples: analyzer mode is ON: the orders below are simulated.");
   else
      Print("OpenAlgoOrderExamples: analyzer mode is OFF: the orders below go to your broker (LIVE).");

   //--- PlaceOrder: market order
   //--- Python: client.placeorder(strategy="Python", symbol="NHPC", action="BUY",
   //---         exchange="NSE", price_type="MARKET", product="MIS", quantity=1)
   r = client.placeorder("Python", "NHPC", "BUY", "NSE", "MARKET", "MIS", 1);
   Show("placeorder MARKET", r);

   //--- PlaceOrder: limit order
   //--- Python: client.placeorder(strategy="Python", symbol="YESBANK", action="BUY",
   //---         exchange="NSE", price_type="LIMIT", product="MIS", quantity="1",
   //---         price="16", trigger_price="0", disclosed_quantity="0")
   r = client.placeorder("Python", "YESBANK", "BUY", "NSE", "LIMIT", "MIS", 1, 16, 0, 0);
   Show("placeorder LIMIT", r);
   //--- the response is overwritten by the next call: keep the order id
   string limit_order_id = r.Str("orderid");

   //--- PlaceSmartOrder: target a net position of 5 (position_size)
   //--- Python: client.placesmartorder(strategy="Python", symbol="TATAMOTORS",
   //---         action="SELL", exchange="NSE", price_type="MARKET", product="MIS",
   //---         quantity=1, position_size=5)
   r = client.placesmartorder("Python", "TATAMOTORS", "SELL", "NSE", "MARKET", "MIS", 1, 5);
   Show("placesmartorder", r);

   //--- ModifyOrder: the README modifies order 250408001002736; here the
   //--- YESBANK limit order placed above is modified when it was accepted.
   //--- Python: client.modifyorder(order_id="250408001002736", strategy="Python",
   //---         symbol="YESBANK", action="BUY", exchange="NSE", price_type="LIMIT",
   //---         product="CNC", quantity=1, price=16.5)
   string order_id = (limit_order_id != "") ? limit_order_id : "250408001002736";
   r = client.modifyorder(order_id, "Python", "YESBANK", "BUY", "NSE", "LIMIT", "CNC", 1, 16.5);
   Show("modifyorder", r);

   //--- CancelOrder
   //--- Python: client.cancelorder(order_id="250408001002736", strategy="Python")
   r = client.cancelorder(order_id, "Python");
   Show("cancelorder", r);

   //--- BasketOrder: orders is a JSON array built with OAJson
   //--- Python: client.basketorder(orders=[{"symbol": "BHEL", ...}, {"symbol": "ZOMATO", ...}])
   OAJson orders;
   orders.Add().SetString("symbol", "BHEL").SetString("exchange", "NSE").SetString("action", "BUY")
   .SetInt("quantity", 1).SetString("pricetype", "MARKET").SetString("product", "MIS");
   orders.Add().SetString("symbol", "ZOMATO").SetString("exchange", "NSE").SetString("action", "SELL")
   .SetInt("quantity", 1).SetString("pricetype", "MARKET").SetString("product", "MIS");
   r = client.basketorder("Python", orders);
   Show("basketorder", r);
   OAJson *results = r.Get("results");
   for(int i = 0; i < results.Size(); i++)
      Print("  ", results.At(i).Str("symbol"), ": ", results.At(i).Str("status"), " ",
            results.At(i).Str("orderid"));

   //--- SplitOrder: 105 shares in orders of at most 20
   //--- Python: client.splitorder(symbol="YESBANK", exchange="NSE", action="SELL",
   //---         quantity=105, splitsize=20, price_type="MARKET", product="MIS")
   r = client.splitorder("Python", "YESBANK", "SELL", "NSE", 105, 20, "MARKET", "MIS");
   Show("splitorder", r);

   //--- OptionsOrder: NIFTY ATM call
   //--- Python: client.optionsorder(strategy="python", underlying="NIFTY",
   //---         exchange="NSE_INDEX", expiry_date="28OCT25", offset="ATM",
   //---         option_type="CE", action="BUY", quantity=75, pricetype="MARKET",
   //---         product="NRML", splitsize=0)
   //--- The README expiry (28OCT25) has passed and the NIFTY lot size changes
   //--- over time, so both are looked up first (read-only calls). strike_int is
   //--- 0 (not sent): MQL5 has no keyword arguments, so it stays in place.
   string expiry_date = "28OCT25";
   OAJson *e = client.expiry("NIFTY", "NFO", "options");
   if(e.Str("status") == "success" && e.Get("data").Size() > 0)
     {
      expiry_date = e.Str("data.0");          // "DD-MMM-YY"
      StringReplace(expiry_date, "-", "");    // orders want "DDMMMYY"
     }
   double quantity = 75;
   OAJson *s = client.optionsymbol("", "NIFTY", "NSE_INDEX", 0, "ATM", "CE", expiry_date);
   if(s.Str("status") == "success" && s.Int("lotsize") > 0)
      quantity = (double)s.Int("lotsize");
   Print("optionsorder: expiry ", expiry_date, ", quantity ", quantity, " (one lot)");
   r = client.optionsorder("python", "NIFTY", "NSE_INDEX", 0, "ATM", "CE", "BUY", quantity, expiry_date, "MARKET",
                           "NRML", 0);
   Show("optionsorder", r);

   //--- account-wide calls: need RunCloseAndCancelAll as well
   if(!RunCloseAndCancelAll)
     {
      Print("OpenAlgoOrderExamples: RunCloseAndCancelAll is false, so closeposition and cancelallorder were "
            "not sent.");
      client.close();
      return;
     }

   //--- ClosePosition: squares off every open position
   //--- Python: client.closeposition(strategy="Python")
   r = client.closeposition("Python");
   Show("closeposition", r);

   //--- CancelAllOrder: cancels every open order
   //--- Python: client.cancelallorder(strategy="Python")
   r = client.cancelallorder("Python");
   Show("cancelallorder", r);

   client.close();
  }
//+------------------------------------------------------------------+
