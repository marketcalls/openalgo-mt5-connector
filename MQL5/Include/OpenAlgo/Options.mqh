//+------------------------------------------------------------------+
//|                                                      Options.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAOptionsAPI: the options methods of the Python SDK OptionsAPI   |
//| (openalgo/options.py), plus the API-only multioptiongreeks       |
//| endpoint.                                                        |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| optionsorder and optionsmultiorder place real orders (or sandbox |
//| orders in Analyze mode).                                         |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_OPTIONS_MQH
#define OPENALGO_OPTIONS_MQH

// NOTE: options.py still routes every call through its own _make_request,
// which flattens a non-200 reply into {"message":"HTTP <code>: <text>",
// "error_type":"http_error"} and turns a 200 {"status":"error"} body into
// error_type "api_error". As the design contract requires, this module uses
// the newer BaseAPI._post semantics of Core (a non-200 JSON object is returned
// as the server sent it, with "code" added), so error responses can differ from
// the Python mixin. Success responses are identical.
// NOTE: Python None for an integer field (strike_int, strike_count) is 0 here:
// 0 is never valid for those fields (the server requires at least 1), so 0
// means "not sent". Python None for a double is EMPTY_VALUE, for a string "".
// NOTE: Python warns with DeprecationWarning when the deprecated strike_int (or
// optionsymbol's strategy) is passed. Here the same text is logged when the
// client's verbose level is 1 or more.

#include "Core/Base.mqh"

#ifndef OA_PARENT_OPTIONSAPI
#define OA_PARENT_OPTIONSAPI OABase
#endif

//+------------------------------------------------------------------+
//| OAOptionsAPI                                                     |
//+------------------------------------------------------------------+
class OAOptionsAPI : public OA_PARENT_OPTIONSAPI
  {
protected:
   void              _options_deprecated(const string name) const;
   void              _options_leg(OAJson *leg, OAJson *out) const;
   //--- Python **kwargs numeric field of optionsorder: sets key to
   //--- OANumStr(value) as a JSON string (Python str(value)), or leaves it out
   //--- when value is 0 (the server default) or EMPTY_VALUE (Python None).
   void              _options_opt_num(OAJson &payload, const string key, const double value) const;

public:
   //--- optiongreeks: Black-76 Greeks (delta, gamma, theta, vega, rho) and
   //--- implied volatility of one option.
   //--- POST /api/v1/optiongreeks
   //---   symbol               option symbol, e.g. "NIFTY25NOV2526000CE"
   //---   exchange             NFO BFO MCX CDS NCO BCD NCDEX CRYPTO
   //---   interest_rate        annual risk-free rate in percent, 0 to 100
   //---                        (EMPTY_VALUE: not sent, server uses 0)
   //---   forward_price        custom forward/synthetic futures price; skips the
   //---                        underlying fetch (EMPTY_VALUE: not sent)
   //---   underlying_symbol    e.g. "NIFTY" or "NIFTY30DEC25FUT" ("": auto)
   //---   underlying_exchange  e.g. "NSE_INDEX" or "NFO" ("": auto)
   //---   expiry_time          "HH:MM", e.g. "19:00" for MCX ("": exchange default)
   //--- Rate limited by GREEKS_RATE_LIMIT (30 per minute by default).
   //--- Response:
   //---   {"status":"success","symbol":"NIFTY25NOV2526000CE","exchange":"NFO",
   //---    "underlying":"NIFTY","strike":26000.0,"option_type":"CE",
   //---    "expiry_date":"25-Nov-2025","days_to_expiry":28.5071,"spot_price":25966.05,
   //---    "option_price":435,"interest_rate":0.0,"implied_volatility":15.6,
   //---    "greeks":{"delta":0.4967,"gamma":0.000352,"theta":-7.919,"vega":28.9489,
   //---    "rho":9.733994}}
   OAJson           *optiongreeks(const string symbol, const string exchange,
                                  const double interest_rate = EMPTY_VALUE,
                                  const double forward_price = EMPTY_VALUE,
                                  const string underlying_symbol = "",
                                  const string underlying_exchange = "",
                                  const string expiry_time = "");

   //--- optionsorder: place an option order; the contract is resolved from the
   //--- underlying, expiry and offset. PLACES AN ORDER.
   //--- POST /api/v1/optionsorder
   //---   strategy            strategy name (Python default "Python")
   //---   underlying          e.g. "NIFTY", "BANKNIFTY" or "NIFTY28OCT25FUT"
   //---   exchange            underlying exchange: NSE_INDEX NSE BSE_INDEX BSE NFO BFO
   //---   strike_int          DEPRECATED strike interval; 0 (recommended) = not sent,
   //---                       the server reads the real strikes. Python default None
   //---                       sits before required offset, so it is required here.
   //---   offset              "ATM", "ITM1".."ITM50", "OTM1".."OTM50"
   //---   option_type         "CE" or "PE"
   //---   action              "BUY" or "SELL"
   //---   quantity            multiple of the lot size
   //---   expiry_date         DDMMMYY, e.g. "28OCT25" ("" when underlying carries it)
   //---   price_type          MARKET LIMIT SL SL-M (sent as "pricetype")
   //---   product             MIS or NRML (CNC is rejected for options)
   //---   splitsize           split into orders of this size; 0 = no split (not sent)
   //---   price               limit price; 0 or EMPTY_VALUE = not sent
   //---   trigger_price       SL trigger; 0 or EMPTY_VALUE = not sent
   //---   disclosed_quantity  0 or EMPTY_VALUE = not sent
   //--- Numbers are sent as JSON strings, as Python does (str(value)).
   //--- Response (live; Analyze mode adds "mode":"analyze", Semi-Auto returns
   //--- "mode":"semi_auto" and "pending_order_id" without placing an order):
   //---   {"exchange":"NFO","offset":"ATM","option_type":"CE",
   //---    "orderid":"25102800000006","status":"success","symbol":"NIFTY28OCT2525950CE",
   //---    "underlying":"NIFTY28OCT25FUT","underlying_ltp":25966.05}
   //--- With splitsize > 0 "orderid" is replaced by "total_quantity", "split_size"
   //--- and "results":[{"order_num":1,"quantity":65,"status":"success",
   //--- "orderid":"25102800000006"}].
   OAJson           *optionsorder(const string strategy, const string underlying, const string exchange,
                                  const int strike_int, const string offset, const string option_type,
                                  const string action, const double quantity,
                                  const string expiry_date = "", const string price_type = "MARKET",
                                  const string product = "MIS", const int splitsize = 0,
                                  const double price = 0, const double trigger_price = 0,
                                  const double disclosed_quantity = 0);

   //--- optionsymbol: resolve an option symbol (with lot size and tick size)
   //--- from the underlying, expiry and offset, without placing an order.
   //--- POST /api/v1/optionsymbol
   //---   strategy     DEPRECATED, ignored by the server; "" = not sent. Python
   //---                default None sits before required underlying, so it is
   //---                required here.
   //---   underlying   e.g. "NIFTY" or "NIFTY28OCT25FUT"
   //---   exchange     underlying exchange: NSE_INDEX NSE BSE_INDEX BSE NFO BFO
   //---   strike_int   DEPRECATED strike interval; 0 (recommended) = not sent
   //---   offset       "ATM", "ITM1".."ITM50", "OTM1".."OTM50"
   //---   option_type  "CE" or "PE"
   //---   expiry_date  DDMMMYY, e.g. "30DEC25" ("" when underlying carries it)
   //--- Response:
   //---   {"status":"success","symbol":"NIFTY30DEC2525950CE","exchange":"NFO",
   //---    "lotsize":65,"tick_size":5,"freeze_qty":1800,"underlying_ltp":25966.4}
   OAJson           *optionsymbol(const string strategy, const string underlying, const string exchange,
                                  const int strike_int, const string offset, const string option_type,
                                  const string expiry_date = "");

   //--- optionsmultiorder: place 1 to 20 option legs on one underlying; BUY legs
   //--- are executed first. PLACES ORDERS.
   //--- POST /api/v1/optionsmultiorder
   //---   strategy     strategy name
   //---   underlying   e.g. "NIFTY"
   //---   exchange     underlying exchange: NSE_INDEX NSE BSE_INDEX BSE
   //---   legs         JSON array of legs. Required keys: offset, option_type,
   //---                action, quantity. Optional: expiry_date (per-leg, for
   //---                calendar/diagonal spreads), pricetype, product, price,
   //---                trigger_price, disclosed_quantity. Like Python, each leg is
   //---                rebuilt with only these keys: quantity and
   //---                disclosed_quantity become integers, price and
   //---                trigger_price numbers. Other keys (including splitsize)
   //---                are dropped.
   //---                OAJson legs;
   //---                legs.Add().SetString("offset","OTM6").SetString("option_type","CE")
   //---                    .SetString("action","BUY").SetInt("quantity",65);
   //---   expiry_date  common expiry DDMMMYY, e.g. "25NOV25" ("": not sent)
   //---   strike_int   DEPRECATED; 0 = not sent
   //--- Response:
   //---   {"status":"success","underlying":"NIFTY","underlying_ltp":26050.45,
   //---    "results":[{"action":"BUY","leg":1,"mode":"analyze","offset":"OTM6",
   //---    "option_type":"CE","orderid":"25111996859688","status":"success",
   //---    "symbol":"NIFTY25NOV2526350CE"}]}
   OAJson           *optionsmultiorder(const string strategy, const string underlying,
                                       const string exchange, OAJson &legs,
                                       const string expiry_date = "", const int strike_int = 0);

   //--- optionchain: option chain with live quotes (and optional Greeks) for
   //--- every strike of one expiry.
   //--- POST /api/v1/optionchain
   //---   underlying     e.g. "NIFTY", "RELIANCE" or "NIFTY30DEC25FUT"
   //---   exchange       underlying exchange, e.g. "NSE_INDEX", "NSE", "NFO"
   //---   expiry_date    DDMMMYY, e.g. "30DEC25". The server requires it, although
   //---                  Python lets it default to None ("" = not sent, HTTP 400).
   //---   strike_count   strikes above and below ATM, 1 to 100; 0 = all strikes
   //---   with_greeks    true adds implied_volatility, delta, gamma, theta, vega
   //---                  to every leg (false = not sent)
   //---   interest_rate  annual rate in percent for the Greeks (EMPTY_VALUE: not sent)
   //--- Response (ce/pe is null where no contract exists):
   //---   {"status":"success","underlying":"NIFTY","underlying_symbol":"NIFTY",
   //---    "underlying_exchange":"NSE_INDEX","underlying_ltp":26215.55,
   //---    "underlying_prev_close":26150.3,"expiry_date":"30DEC25",
   //---    "expiry_ts":1767087000,"server_ts":1766115900,"atm_strike":26200.0,
   //---    "quotes_included":true,"greeks_included":false,"forward_price":null,
   //---    "chain":[{"strike":26200.0,
   //---    "ce":{"symbol":"NIFTY30DEC2526200CE","label":"ATM","ltp":427,"bid":425.05,
   //---    "ask":427,"open":449.95,"high":503.5,"low":384,"prev_close":433.2,
   //---    "volume":2994000,"oi":0,"lotsize":65,"tick_size":0.05},
   //---    "pe":{"symbol":"NIFTY30DEC2526200PE","label":"ATM","ltp":227.4,"bid":227.35,
   //---    "ask":228.5,"open":251.9,"high":269.15,"low":205.95,"prev_close":251.9,
   //---    "volume":3745350,"oi":0,"lotsize":65,"tick_size":0.05}}]}
   OAJson           *optionchain(const string underlying, const string exchange,
                                 const string expiry_date = "", const int strike_count = 0,
                                 const bool with_greeks = false,
                                 const double interest_rate = EMPTY_VALUE);

   //--- multioptiongreeks: Greeks and implied volatility for 1 to 50 options in
   //--- one request.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/multioptiongreeks
   //---   symbols        JSON array of {"symbol":..,"exchange":..} objects, each with
   //---                  optional "underlying_symbol" and "underlying_exchange"
   //---                  (no other keys); exchange is NFO BFO MCX CDS NCO BCD NCDEX
   //---                  or CRYPTO
   //---   interest_rate  common annual rate in percent, 0 to 100 (EMPTY_VALUE: not sent)
   //---   expiry_time    common expiry time "HH:MM" ("": not sent)
   //--- The top-level status is "success", "partial" or "error", all with HTTP
   //--- 200: read "summary" and each item's "status". Failed items carry only
   //--- status, symbol, exchange and message.
   //--- Response:
   //---   {"status":"success","data":[{"status":"success","symbol":"NIFTY30JUL2625000CE",
   //---    "exchange":"NFO","underlying":"NIFTY","strike":25000.0,"option_type":"CE",
   //---    "expiry_date":"30-Jul-2026","days_to_expiry":28.5071,"spot_price":25966.05,
   //---    "option_price":435,"interest_rate":7.0,"implied_volatility":15.25,
   //---    "greeks":{"delta":0.52,"gamma":0.0001,"theta":-4.97,"vega":30.76,"rho":0.001}}],
   //---    "summary":{"total":2,"success":2,"failed":0}}
   OAJson           *multioptiongreeks(OAJson &symbols, const double interest_rate = EMPTY_VALUE,
                                       const string expiry_time = "");
  };

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
void OAOptionsAPI::_options_deprecated(const string name) const
  {
   _log(1, "DeprecationWarning: The '" + name + "' parameter is deprecated and will be removed in future versions.");
  }

void OAOptionsAPI::_options_opt_num(OAJson &payload, const string key, const double value) const
  {
   if(value == 0.0 || value == EMPTY_VALUE)
      return;
   payload.SetNumStr(key, value);
  }

//--- Python optionsmultiorder() leg processing: only the known keys, with
//--- int(quantity), float(price), float(trigger_price), int(disclosed_quantity).
// NOTE: Python drops "splitsize" (and any other key) from each leg, although
// the server and the docs accept a per-leg splitsize. The wire payload follows
// Python, so a leg splitsize is not sent.
// NOTE: Python raises KeyError when a required leg key is missing; here the key
// is left out and the server answers HTTP 400 naming the missing field.
void OAOptionsAPI::_options_leg(OAJson *leg, OAJson *out) const
  {
   out.MakeObject();
   if(leg.Has("offset"))
      out.SetJson("offset", leg.Get("offset"));
   if(leg.Has("option_type"))
      out.SetJson("option_type", leg.Get("option_type"));
   if(leg.Has("action"))
      out.SetJson("action", leg.Get("action"));
   if(leg.Has("quantity"))
      out.SetInt("quantity", leg.Int("quantity"));
   if(leg.Has("expiry_date"))
      out.SetJson("expiry_date", leg.Get("expiry_date"));
   if(leg.Has("pricetype"))
      out.SetJson("pricetype", leg.Get("pricetype"));
   if(leg.Has("product"))
      out.SetJson("product", leg.Get("product"));
   if(leg.Has("price"))
      out.SetDouble("price", leg.Dbl("price"));
   if(leg.Has("trigger_price"))
      out.SetDouble("trigger_price", leg.Dbl("trigger_price"));
   if(leg.Has("disclosed_quantity"))
      out.SetInt("disclosed_quantity", leg.Int("disclosed_quantity"));
  }

//+------------------------------------------------------------------+
//| optiongreeks                                                     |
//+------------------------------------------------------------------+
OAJson *OAOptionsAPI::optiongreeks(const string symbol, const string exchange,
                                   const double interest_rate, const double forward_price,
                                   const string underlying_symbol, const string underlying_exchange,
                                   const string expiry_time)
  {
   OAJson payload;
   payload.SetString("symbol", symbol).SetString("exchange", exchange);
   if(interest_rate != EMPTY_VALUE)
      payload.SetDouble("interest_rate", interest_rate);
   if(forward_price != EMPTY_VALUE)
      payload.SetDouble("forward_price", forward_price);
   if(underlying_symbol != "")
      payload.SetString("underlying_symbol", underlying_symbol);
   if(underlying_exchange != "")
      payload.SetString("underlying_exchange", underlying_exchange);
   if(expiry_time != "")
      payload.SetString("expiry_time", expiry_time);
   return _post("optiongreeks", payload);
  }

//+------------------------------------------------------------------+
//| optionsorder                                                     |
//+------------------------------------------------------------------+
// NOTE: the docs mark strategy mandatory while Python defaults it to "Python";
// it is required here anyway (rule: it precedes required parameters).
// NOTE: splitsize, price, trigger_price and disclosed_quantity reach the server
// through Python **kwargs (sent as str(value)); they are explicit trailing
// parameters here, in API-docs order.
// NOTE: Python sends strike_int as a string here but as an integer in
// optionsmultiorder; the server accepts both, and each method mirrors Python.
OAJson *OAOptionsAPI::optionsorder(const string strategy, const string underlying, const string exchange,
                                   const int strike_int, const string offset, const string option_type,
                                   const string action, const double quantity,
                                   const string expiry_date, const string price_type,
                                   const string product, const int splitsize,
                                   const double price, const double trigger_price,
                                   const double disclosed_quantity)
  {
   if(strike_int != 0)
      _options_deprecated("strike_int");
   OAJson payload;
   payload.SetString("strategy", strategy)
   .SetString("underlying", underlying)
   .SetString("exchange", exchange)
   .SetString("offset", offset)
   .SetString("option_type", option_type)
   .SetString("action", action)
   .SetNumStr("quantity", quantity)
   .SetString("pricetype", price_type)
   .SetString("product", product);
   if(strike_int != 0)
      payload.SetString("strike_int", IntegerToString(strike_int));
   if(expiry_date != "")
      payload.SetString("expiry_date", expiry_date);
   if(splitsize != 0)
      payload.SetString("splitsize", IntegerToString(splitsize));
   //--- Python drops a None kwarg; EMPTY_VALUE is None here
   _options_opt_num(payload, "price", price);
   _options_opt_num(payload, "trigger_price", trigger_price);
   _options_opt_num(payload, "disclosed_quantity", disclosed_quantity);
   return _post("optionsorder", payload);
  }

//+------------------------------------------------------------------+
//| optionsymbol                                                     |
//+------------------------------------------------------------------+
OAJson *OAOptionsAPI::optionsymbol(const string strategy, const string underlying, const string exchange,
                                   const int strike_int, const string offset, const string option_type,
                                   const string expiry_date)
  {
   if(strategy != "")
      _options_deprecated("strategy");
   if(strike_int != 0)
      _options_deprecated("strike_int");
   OAJson payload;
   payload.SetString("underlying", underlying)
   .SetString("exchange", exchange)
   .SetString("offset", offset)
   .SetString("option_type", option_type);
   if(strategy != "")
      payload.SetString("strategy", strategy);
   if(strike_int != 0)
      payload.SetString("strike_int", IntegerToString(strike_int));
   if(expiry_date != "")
      payload.SetString("expiry_date", expiry_date);
   return _post("optionsymbol", payload);
  }

//+------------------------------------------------------------------+
//| optionsmultiorder                                                |
//+------------------------------------------------------------------+
OAJson *OAOptionsAPI::optionsmultiorder(const string strategy, const string underlying,
                                        const string exchange, OAJson &legs,
                                        const string expiry_date, const int strike_int)
  {
   if(strike_int != 0)
      _options_deprecated("strike_int");
   OAJson processed;
   processed.MakeArray();
   int n = legs.Size();
   for(int i = 0; i < n; i++)
      _options_leg(legs.At(i), processed.Add());

   OAJson payload;
   payload.SetString("strategy", strategy)
   .SetString("underlying", underlying)
   .SetString("exchange", exchange)
   .SetJson("legs", processed);
   if(strike_int != 0)
      payload.SetInt("strike_int", strike_int);
   if(expiry_date != "")
      payload.SetString("expiry_date", expiry_date);
   return _post("optionsmultiorder", payload);
  }

//+------------------------------------------------------------------+
//| optionchain                                                      |
//+------------------------------------------------------------------+
// NOTE: Python makes expiry_date optional ("required unless underlying
// includes expiry"), but OptionChainSchema requires it and the docs mark it
// mandatory. The Python default is kept; leaving it "" gets HTTP 400.
// NOTE: with_greeks and interest_rate are server fields Python passes through
// **kwargs; they are explicit trailing parameters here, in API-docs order.
OAJson *OAOptionsAPI::optionchain(const string underlying, const string exchange,
                                  const string expiry_date, const int strike_count,
                                  const bool with_greeks, const double interest_rate)
  {
   OAJson payload;
   payload.SetString("underlying", underlying).SetString("exchange", exchange);
   if(expiry_date != "")
      payload.SetString("expiry_date", expiry_date);
   if(strike_count != 0)
      payload.SetInt("strike_count", strike_count);
   if(with_greeks)
      payload.SetBool("with_greeks", true);
   if(interest_rate != EMPTY_VALUE)
      payload.SetDouble("interest_rate", interest_rate);
   return _post("optionchain", payload);
  }

//+------------------------------------------------------------------+
//| multioptiongreeks (API-only)                                     |
//+------------------------------------------------------------------+
OAJson *OAOptionsAPI::multioptiongreeks(OAJson &symbols, const double interest_rate,
                                        const string expiry_time)
  {
   OAJson payload;
   payload.SetJson("symbols", symbols);
   if(interest_rate != EMPTY_VALUE)
      payload.SetDouble("interest_rate", interest_rate);
   if(expiry_time != "")
      payload.SetString("expiry_time", expiry_time);
   return _post("multioptiongreeks", payload);
  }

#endif // OPENALGO_OPTIONS_MQH
//+------------------------------------------------------------------+
