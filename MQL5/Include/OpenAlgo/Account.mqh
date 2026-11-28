//+------------------------------------------------------------------+
//|                                                      Account.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAAccountAPI: mirrors the Python SDK AccountAPI (account.py):    |
//| ping, funds, orderbook, tradebook, positionbook, holdings,       |
//| analyzerstatus, analyzertoggle, margin and charges, plus the     |
//| API-only pnlsymbols and chart (chart preferences).               |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_ACCOUNT_MQH
#define OPENALGO_ACCOUNT_MQH

// NOTE: Python ping, funds, orderbook, tradebook, positionbook, holdings,
// analyzerstatus, analyzertoggle and margin take **kwargs and copy them into
// the payload, but the server schemas (PingSchema, FundsSchema, ...,
// MarginCalculatorSchema) declare only their own fields and answer any other
// field with HTTP 400. So no extra parameters are offered here.
// NOTE: Python AccountAPI._make_request flattens a non-200 reply into
// "HTTP <code>: <text>" and a 200 {"status":"error"} into error_type
// "api_error". Here every method uses the BaseAPI._post semantics of
// Core/Base.mqh (the server's JSON body is returned with "code" added), as the
// design contract requires. Success responses are identical.
// NOTE: margin converts quantity, price and trigger_price to strings as Python
// str() does, except that a whole-number double prints without ".0" (65.0
// becomes "65", Python gives "65.0"), which the server's integer check accepts.
// NOTE: API-only names follow the Python SDK convention of joining the path
// segments (analyzer/toggle -> analyzertoggle): pnl/symbols -> pnlsymbols.
// GET and POST /chart share one path, so chart() reads and
// chart(preferences) writes.

#include "Core/Base.mqh"

#ifndef OA_PARENT_ACCOUNTAPI
#define OA_PARENT_ACCOUNTAPI OABase
#endif

//+------------------------------------------------------------------+
//| OAAccountAPI                                                     |
//+------------------------------------------------------------------+
class OAAccountAPI : public OA_PARENT_ACCOUNTAPI
  {
public:
   //--- ping(): check that the API key is valid and see which broker OpenAlgo
   //--- is logged in to.
   //--- POST /api/v1/ping  {"apikey":"..."}
   //--- An unknown API key, or a broker session that was logged out, is
   //--- answered with HTTP 403 ("Invalid openalgo apikey").
   //--- Response:
   //---   {"status":"success","data":{"message":"pong","broker":"zerodha"}}
   OAJson           *ping(void);

   //--- funds(): funds and margin details of the trading account. Values are
   //--- strings.
   //--- POST /api/v1/funds  {"apikey":"..."}
   //--- Response:
   //---   {"status":"success","data":{"availablecash":"320.66","collateral":"0.00",
   //---    "m2mrealized":"3.27","m2munrealized":"-7.88","utiliseddebits":"679.34"}}
   OAJson           *funds(void);

   //--- orderbook(): every order of the trading day, with statistics.
   //--- POST /api/v1/orderbook  {"apikey":"..."}
   //--- Response:
   //---   {"status":"success","data":{"orders":[{"action":"BUY","symbol":"RELIANCE",
   //---    "exchange":"NSE","orderid":"250408000989443","product":"MIS","quantity":"1",
   //---    "price":1186.0,"pricetype":"MARKET","order_status":"complete",
   //---    "trigger_price":0.0,"timestamp":"08-Apr-2025 13:58:03"}, ...],
   //---    "statistics":{"total_buy_orders":2.0,"total_sell_orders":0.0,
   //---    "total_completed_orders":1.0,"total_open_orders":0.0,
   //---    "total_rejected_orders":0.0}}}
   OAJson           *orderbook(void);

   //--- tradebook(): every executed trade (fill) of the trading day.
   //--- POST /api/v1/tradebook  {"apikey":"..."}
   //--- Response:
   //---   {"status":"success","data":[{"action":"BUY","symbol":"RELIANCE",
   //---    "exchange":"NSE","orderid":"250408000989443","product":"MIS",
   //---    "quantity":1.0,"average_price":1180.1,"timestamp":"13:58:03",
   //---    "trade_value":1180.1}, ...]}
   OAJson           *tradebook(void);

   //--- positionbook(): every position of the day, closed ones included
   //--- (quantity "0"). A row may carry "average_price_basis" (for example
   //--- "carry_forward_valuation") when average_price is not an entry price.
   //--- POST /api/v1/positionbook  {"apikey":"..."}
   //--- Response:
   //---   {"status":"success","data":[{"symbol":"NHPC","exchange":"NSE",
   //---    "product":"MIS","quantity":"-1","average_price":"83.74","ltp":"83.72",
   //---    "pnl":"0.02"}, ...]}
   OAJson           *positionbook(void);

   //--- holdings(): delivery holdings with P&L and portfolio statistics.
   //--- POST /api/v1/holdings  {"apikey":"..."}
   //--- Response:
   //---   {"status":"success","data":{"holdings":[{"symbol":"RELIANCE",
   //---    "exchange":"NSE","product":"CNC","quantity":1,"pnl":-149.0,
   //---    "pnlpercent":-11.1}, ...],"statistics":{"totalholdingvalue":1768.0,
   //---    "totalinvvalue":2001.0,"totalprofitandloss":-233.15,
   //---    "totalpnlpercentage":-11.65}}}
   OAJson           *holdings(void);

   //--- analyzerstatus(): whether analyzer (sandbox) mode is on.
   //--- POST /api/v1/analyzer  {"apikey":"..."}
   //--- Response:
   //---   {"status":"success","data":{"analyze_mode":false,"mode":"live",
   //---    "total_logs":0}}
   OAJson           *analyzerstatus(void);

   //--- analyzertoggle(): switch analyzer (sandbox) mode on or off.
   //--- mode: true for analyze mode (simulated orders), false for live mode
   //---       (real orders). Sent as a JSON boolean.
   //--- POST /api/v1/analyzer/toggle  {"apikey":"...","mode":true}
   //--- Response:
   //---   {"status":"success","data":{"analyze_mode":true,
   //---    "message":"Analyzer mode switched to analyze","mode":"analyze",
   //---    "total_logs":2}}
   OAJson           *analyzertoggle(const bool mode);

   //--- margin(): margin required for a basket of 1 to 50 positions.
   //--- positions: JSON array of objects with symbol, exchange, action,
   //---            product, pricetype, quantity and optional price and
   //---            trigger_price. quantity, price and trigger_price may be
   //---            numbers or strings: they are sent as strings, and a
   //---            missing price or trigger_price is sent as "0", as Python
   //---            does. positions itself is not modified.
   //--- Client-side checks (as Python, error_type "validation_error"):
   //---   not an array -> "Positions must be an array"; empty -> "Positions
   //---   array cannot be empty"; more than 50 -> "Maximum 50 positions allowed".
   //--- POST /api/v1/margin  {"apikey":"...","positions":[{"symbol":
   //---   "NIFTY25NOV2525000CE","exchange":"NFO","action":"BUY","product":"NRML",
   //---   "pricetype":"MARKET","quantity":"65","price":"0","trigger_price":"0"}]}
   //--- Response:
   //---   {"status":"success","data":{"total_margin_required":91555.7625,
   //---    "span_margin":0.0,"exposure_margin":91555.7625}}
   //--- Example:
   //---   OAJson positions;
   //---   positions.Add().SetString("symbol", "SBIN").SetString("exchange", "NSE")
   //---      .SetString("action", "BUY").SetString("product", "MIS")
   //---      .SetString("pricetype", "LIMIT").SetString("quantity", "10")
   //---      .SetString("price", "750.50");
   //---   OAJson *r = client.margin(positions);
   OAJson           *margin(OAJson &positions);

   //--- charges(): brokerage and statutory charges for one order, before it
   //--- is placed (worked out by OpenAlgo; no broker is called).
   //--- symbol:   trading symbol in OpenAlgo format, e.g. "RELIANCE".
   //--- exchange: NSE, BSE, NFO, BFO, CDS, BCD, MCX, NCDEX, NCO or CRYPTO.
   //--- action:   BUY or SELL.
   //--- product:  MIS, CNC or NRML (on NSE and BSE it decides the segment).
   //--- quantity: units, never lots (one NIFTY lot of 65 is 65).
   //--- price:    price per unit, above zero (the premium for an option, the
   //---           last traded price for a MARKET order).
   //--- quantity and price are sent as JSON numbers.
   //--- POST /api/v1/charges  {"apikey":"...","symbol":"RELIANCE","exchange":"NSE",
   //---   "action":"BUY","product":"CNC","quantity":50,"price":1350}
   //--- Response:
   //---   {"status":"success","data":{"symbol":"RELIANCE","exchange":"NSE",
   //---    "product":"CNC","action":"BUY","quantity":50,"price":1350.0,
   //---    "segment":"Equity Delivery","trade_value":67500.0,"charges":{
   //---    "total":104.13,"brokerage":20.0,"taxes":{"gst":3.99,"stt":68.0,
   //---    "stamp_duty":10.0},"other_charges":{"transaction":2.0,"clearing":0.0,
   //---    "ipft":0.07,"sebi_turnover":0.07}}}}
   OAJson           *charges(const string symbol, const string exchange, const string action,
                              const string product, const double quantity, const double price);

   //--- pnlsymbols(): today's realized and unrealized P&L of open sandbox
   //--- positions, by symbol. Analyzer mode only: in live mode the server
   //--- answers HTTP 400 "This endpoint is only available in sandbox/analyzer
   //--- mode".
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/pnl/symbols  {"apikey":"..."}
   //--- Response:
   //---   {"status":"success","data":[{"symbol":"RELIANCE","exchange":"NSE",
   //---    "product":"MIS","quantity":10,"pnl":125.5,"unrealized_pnl":100.0,
   //---    "today_realized_pnl":25.5,"total_pnl_today":125.5}],"total_pnl":125.5,
   //---    "total_unrealized_pnl":100.0,"total_today_realized_pnl":25.5,
   //---    "total_pnl_today":125.5,"mode":"analyze"}
   OAJson           *pnlsymbols(void);

   //--- chart(): read every stored chart (TradingView workspace) preference.
   //--- API-only: not in the Python SDK.
   //--- GET /api/v1/chart?apikey=...  (the key is read from the query string only)
   //--- Response:
   //---   {"status":"success","data":{"tv_theme":"dark",
   //---    "tv_chart_layout":{"interval":"15m"}}}
   OAJson           *chart(void);

   //--- chart(preferences): update chart preferences (partial update: only the
   //--- keys sent are written).
   //--- preferences: JSON object of preference keys and values, at most 50
   //---              keys of up to 50 characters, each value at most 1 MiB as
   //---              JSON. Its members are sent next to "apikey"; a member
   //---              named "apikey" is ignored. An empty or non-object value
   //---              sends no preference and the server answers HTTP 400.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/chart  {"apikey":"...","tv_theme":"dark",
   //---   "tv_chart_layout":{"interval":"15m"}}
   //--- Response:
   //---   {"status":"success","message":"Preferences updated successfully"}
   OAJson           *chart(OAJson &preferences);
  };

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
//--- Python str(value) for margin's quantity, price and trigger_price.
string _oaacct_pystr(const OAJson *value)
  {
   if(value.IsBool())
      return value.Bool() ? "True" : "False";
   return value.Str();
  }

//+------------------------------------------------------------------+
//| Account methods                                                  |
//+------------------------------------------------------------------+
OAJson *OAAccountAPI::ping(void)
  {
   OAJson payload;
   return _post("ping", payload);
  }

OAJson *OAAccountAPI::funds(void)
  {
   OAJson payload;
   return _post("funds", payload);
  }

OAJson *OAAccountAPI::orderbook(void)
  {
   OAJson payload;
   return _post("orderbook", payload);
  }

OAJson *OAAccountAPI::tradebook(void)
  {
   OAJson payload;
   return _post("tradebook", payload);
  }

OAJson *OAAccountAPI::positionbook(void)
  {
   OAJson payload;
   return _post("positionbook", payload);
  }

OAJson *OAAccountAPI::holdings(void)
  {
   OAJson payload;
   return _post("holdings", payload);
  }

OAJson *OAAccountAPI::analyzerstatus(void)
  {
   OAJson payload;
   return _post("analyzer", payload);
  }

OAJson *OAAccountAPI::analyzertoggle(const bool mode)
  {
   OAJson payload;
   payload.SetBool("mode", mode);
   return _post("analyzer/toggle", payload);
  }

//+------------------------------------------------------------------+
//| margin                                                           |
//+------------------------------------------------------------------+
OAJson *OAAccountAPI::margin(OAJson &positions)
  {
   //--- same checks and messages as Python; nothing is sent, so the HTTP
   //--- status and raw body of a previous request are cleared
   int n = positions.Size();
   string problem = "";
   if(!positions.IsArray())
      problem = "Positions must be an array";
   else
      if(n == 0)
         problem = "Positions array cannot be empty";
      else
         if(n > 50)
            problem = "Maximum 50 positions allowed";
   if(problem != "")
     {
      m_last_status = 0;
      m_last_raw = "";
      return _error(problem, "validation_error");
     }

   OAJson payload;
   payload.SetArray("positions");
   OAJson *processed = payload.Get("positions");
   for(int i = 0; i < n; i++)
     {
      OAJson *position = positions.At(i);
      if(!position.IsObject())
        {
         //--- Python cannot process a non-object entry either; the server
         //--- answers HTTP 400 naming it
         processed.AppendJson(position);
         continue;
        }
      OAJson *item = processed.Add();
      item.MakeObject();
      int m = position.Size();
      for(int k = 0; k < m; k++)
        {
         string key = position.KeyAt(k);
         OAJson *value = position.At(k);
         if((key == "quantity" || key == "price" || key == "trigger_price") && !value.IsNull())
            item.SetString(key, _oaacct_pystr(value));
         else
            item.SetJson(key, value);
        }
      //--- defaults for the optional fields, as Python sets them
      if(!item.Has("price"))
         item.SetString("price", "0");
      if(!item.Has("trigger_price"))
         item.SetString("trigger_price", "0");
     }
   return _post("margin", payload);
  }

//+------------------------------------------------------------------+
//| charges                                                          |
//+------------------------------------------------------------------+
OAJson *OAAccountAPI::charges(const string symbol, const string exchange, const string action,
                              const string product, const double quantity, const double price)
  {
   OAJson payload;
   payload.SetString("symbol", symbol);
   payload.SetString("exchange", exchange);
   payload.SetString("action", action);
   payload.SetString("product", product);
   payload.SetDouble("quantity", quantity);
   payload.SetDouble("price", price);
   return _post("charges", payload);
  }

//+------------------------------------------------------------------+
//| API-only: pnl/symbols and chart                                  |
//+------------------------------------------------------------------+
OAJson *OAAccountAPI::pnlsymbols(void)
  {
   OAJson payload;
   return _post("pnl/symbols", payload);
  }

OAJson *OAAccountAPI::chart(void)
  {
   return _get("chart");
  }

OAJson *OAAccountAPI::chart(OAJson &preferences)
  {
   OAJson payload;
   payload.SetString("apikey", m_api_key);
   if(preferences.IsObject())
     {
      int n = preferences.Size();
      for(int i = 0; i < n; i++)
        {
         string key = preferences.KeyAt(i);
         if(key != "apikey")
            payload.SetJson(key, preferences.At(i));
        }
     }
   return _post("chart", payload);
  }

#endif // OPENALGO_ACCOUNT_MQH
//+------------------------------------------------------------------+
