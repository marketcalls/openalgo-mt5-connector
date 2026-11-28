//+------------------------------------------------------------------+
//|                                                          Gtt.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAGTTAPI: GTT (Good Till Triggered) orders. Mirrors the Python   |
//| SDK GTTAPI (openalgo/gtt.py): same method names, parameter names |
//| in the same order, the same client-side validation and the same  |
//| JSON payload on the wire.                                        |
//|                                                                  |
//| A GTT is a price trigger that sits with the broker until LTP     |
//| crosses the level, then the underlying order is placed.          |
//|                                                                  |
//| SINGLE: one trigger, one order. Exactly one of triggerprice_sl   |
//| (level below LTP) and triggerprice_tg (level above LTP) is set,  |
//| the other is 0. stoploss and target are not used.                |
//| OCO: two triggers, one fires and cancels the other.              |
//| triggerprice_sl is the stoploss leg trigger with stoploss as its |
//| limit, triggerprice_tg the target leg trigger with target as its |
//| limit; all four are required and triggerprice_sl must be below   |
//| triggerprice_tg.                                                 |
//|                                                                  |
//| GTT numeric fields go out as JSON numbers (not strings as in the |
//| rest of the order surface), because the server validates them as |
//| floats. Products: CNC or NRML only (MIS is refused).             |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_GTT_MQH
#define OPENALGO_GTT_MQH

#include "Core/Base.mqh"

#ifndef OA_PARENT_GTTAPI
#define OA_PARENT_GTTAPI OABase
#endif

// NOTE: Python None for stoploss and target is EMPTY_VALUE here. A SINGLE GTT
// always sends "stoploss": null and "target": null, as Python does.
// NOTE: SINGLE with both triggers positive: Python refuses it client-side
// ("SINGLE GTT takes exactly one ..."), while the server schema and the docs
// accept it and keep triggerprice_sl. The Python check is mirrored.
// NOTE: expires_at is a PlaceGTTOrderSchema field the docs list and Python
// passes through **kwargs; it is an explicit trailing parameter of
// placegttorder only ("" leaves it out). ModifyGTTOrderSchema has no
// expires_at, so modifygttorder does not offer it.
// NOTE: gttorderbook takes only **kwargs in Python; the one field the server
// accepts, status ("active" or "all"), is an explicit parameter ("" leaves it
// out, which the server reads as "active").

//+------------------------------------------------------------------+
//| OAGTTAPI                                                         |
//+------------------------------------------------------------------+
class OAGTTAPI : public OA_PARENT_GTTAPI
  {
protected:
   //--- Python _gtt_payload: validates the SINGLE/OCO combination and builds
   //--- the flat GTT body shared by place and modify. On a validation error it
   //--- sets the last response to {"status":"error","message":...,
   //--- "error_type":"validation_error"} and returns false.
   bool              _gtt_payload(OAJson &payload, const string strategy, const string trigger_type,
                                  const string symbol, const string action, const string exchange,
                                  const string product, const double quantity, const string price_type,
                                  const double price, const double triggerprice_sl,
                                  const double triggerprice_tg, const double stoploss,
                                  const double target);
   //--- client-side validation error: no request is sent
   OAJson           *_gtt_error(const string message);

public:
   //--- placegttorder: place a GTT trigger.
   //--- POST /api/v1/placegttorder
   //---   strategy         strategy label, used as broker correlation id where
   //---                    supported (Python default "Python")
   //---   symbol           OpenAlgo symbol
   //---   action           "BUY" or "SELL" (upper-cased); for OCO it applies to both legs
   //---   exchange         exchange code
   //---   trigger_type     "SINGLE" or "OCO" (upper-cased)
   //---   product          "CNC" or "NRML"
   //---   quantity         order quantity; whole values are sent as JSON integers
   //---   price_type       "LIMIT" or "MARKET" (sent as "pricetype")
   //---   price            SINGLE only: child order limit price, 0 for MARKET
   //---   triggerprice_sl  trigger below LTP (SINGLE) or stoploss leg trigger (OCO)
   //---   triggerprice_tg  trigger above LTP (SINGLE) or target leg trigger (OCO)
   //---   stoploss         OCO only: stoploss leg limit price (EMPTY_VALUE = None)
   //---   target           OCO only: target leg limit price (EMPTY_VALUE = None)
   //---   expires_at       requested expiry, for brokers that support one ("" leaves it out)
   //--- Client-side errors (error_type "validation_error", nothing sent):
   //---   "trigger_type must be 'SINGLE' or 'OCO'."
   //---   "Required for OCO: triggerprice_sl, stoploss, triggerprice_tg, target."
   //---   "Stoploss trigger must be less than target trigger (triggerprice_sl < triggerprice_tg)."
   //---   "SINGLE GTT requires a positive triggerprice_sl or triggerprice_tg."
   //---   "SINGLE GTT takes exactly one of triggerprice_sl or triggerprice_tg; set the other to 0."
   //--- Response: {"status":"success","trigger_id":"23132604291205"}
   //--- Save trigger_id: modify and cancel need it. Analyzer mode adds
   //--- "mode":"analyze" and a GTT-... trigger_id.
   OAJson           *placegttorder(const string strategy, const string symbol, const string action,
                                   const string exchange, const string trigger_type = "SINGLE",
                                   const string product = "CNC", const double quantity = 1,
                                   const string price_type = "LIMIT", const double price = 0,
                                   const double triggerprice_sl = 0, const double triggerprice_tg = 0,
                                   const double stoploss = EMPTY_VALUE, const double target = EMPTY_VALUE,
                                   const string expires_at = "");

   //--- modifygttorder: modify an active GTT. Modify is a full replacement,
   //--- not a patch: pass every field you want to keep. trigger_type,
   //--- symbol, exchange and action cannot change (cancel and re-place).
   //--- POST /api/v1/modifygttorder
   //---   trigger_id  trigger to modify, as returned by placegttorder
   //---   everything else as in placegttorder (no expires_at)
   //--- Client-side errors: as in placegttorder.
   //--- Response: {"status":"success","trigger_id":"23132604291205"}
   OAJson           *modifygttorder(const string trigger_id, const string strategy, const string symbol,
                                    const string action, const string exchange,
                                    const string trigger_type = "SINGLE", const string product = "CNC",
                                    const double quantity = 1, const string price_type = "LIMIT",
                                    const double price = 0, const double triggerprice_sl = 0,
                                    const double triggerprice_tg = 0, const double stoploss = EMPTY_VALUE,
                                    const double target = EMPTY_VALUE);

   //--- cancelgttorder: cancel an active GTT. Cancelling an OCO removes both
   //--- legs where the broker supports it; there is no per-leg cancel.
   //--- POST /api/v1/cancelgttorder
   //---   trigger_id  trigger to cancel
   //---   strategy    strategy label, recorded in event logs
   //--- Response: {"status":"success","trigger_id":"23132604291205"}
   OAJson           *cancelgttorder(const string trigger_id, const string strategy = "Python");

   //--- gttorderbook: list the user's GTT triggers.
   //--- POST /api/v1/gttorderbook
   //---   status  "active" (server default) or "all" (adds triggered,
   //---           cancelled, expired and rejected, active first); "" leaves
   //---           it out. Older servers refuse the field.
   //--- Response:
   //--- {"status":"success","data":[{"trigger_id":"23132604291205",
   //---  "trigger_type":"single","status":"active","symbol":"IDEA",
   //---  "exchange":"NSE","trigger_prices":[9.55],"last_price":9.50,
   //---  "legs":[{"action":"BUY","quantity":1,"price":9.50,"pricetype":"LIMIT",
   //---  "product":"CNC"}],"created_at":"2026-04-29 12:18:42","updated_at":"",
   //---  "expires_at":""}]}
   //--- An OCO entry has trigger_type "two-leg", two trigger_prices and two
   //--- legs, stoploss first.
   OAJson           *gttorderbook(const string status = "");
  };

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
OAJson *OAGTTAPI::_gtt_error(const string message)
  {
   m_last_status = 0;
   m_last_raw = "";
   return _error(message, "validation_error");
  }

bool OAGTTAPI::_gtt_payload(OAJson &payload, const string strategy, const string trigger_type,
                            const string symbol, const string action, const string exchange,
                            const string product, const double quantity, const string price_type,
                            const double price, const double triggerprice_sl,
                            const double triggerprice_tg, const double stoploss, const double target)
  {
   string tt = trigger_type;
   StringToUpper(tt);
   if(tt != "SINGLE" && tt != "OCO")
     {
      _gtt_error("trigger_type must be 'SINGLE' or 'OCO'.");
      return false;
     }

   //--- Python _num(): None (EMPTY_VALUE) is 0.0
   double sl_trigger = (triggerprice_sl == EMPTY_VALUE) ? 0.0 : triggerprice_sl;
   double tg_trigger = (triggerprice_tg == EMPTY_VALUE) ? 0.0 : triggerprice_tg;
   bool send_limits = false;

   if(tt == "OCO")
     {
      //--- Python: missing when "not value" (None or 0)
      string missing = "";
      if(sl_trigger == 0.0)
         missing += "triggerprice_sl";
      if(stoploss == EMPTY_VALUE || stoploss == 0.0)
         missing += ((missing != "") ? ", " : "") + "stoploss";
      if(tg_trigger == 0.0)
         missing += ((missing != "") ? ", " : "") + "triggerprice_tg";
      if(target == EMPTY_VALUE || target == 0.0)
         missing += ((missing != "") ? ", " : "") + "target";
      if(missing != "")
        {
         _gtt_error("Required for OCO: " + missing + ".");
         return false;
        }
      if(sl_trigger >= tg_trigger)
        {
         _gtt_error("Stoploss trigger must be less than target trigger "
                    "(triggerprice_sl < triggerprice_tg).");
         return false;
        }
      send_limits = true;
     }
   else
     {
      if(sl_trigger <= 0.0 && tg_trigger <= 0.0)
        {
         _gtt_error("SINGLE GTT requires a positive triggerprice_sl or triggerprice_tg.");
         return false;
        }
      if(sl_trigger > 0.0 && tg_trigger > 0.0)
        {
         _gtt_error("SINGLE GTT takes exactly one of triggerprice_sl or triggerprice_tg; "
                    "set the other to 0.");
         return false;
        }
      //--- SINGLE has no legs: the per-leg limits are sent as null
     }

   string act = action;
   StringToUpper(act);

   payload.SetString("strategy", strategy);
   payload.SetString("trigger_type", tt);
   payload.SetString("exchange", exchange);
   payload.SetString("symbol", symbol);
   payload.SetString("action", act);
   payload.SetString("product", product);
   //--- Python: float(quantity) if float(quantity) % 1 else int(quantity)
   if(MathMod(quantity, 1.0) != 0.0)
      payload.SetDouble("quantity", quantity);
   else
      payload.SetInt("quantity", (long)quantity);
   payload.SetString("pricetype", price_type);
   payload.SetDouble("price", (price == EMPTY_VALUE) ? 0.0 : price);
   payload.SetDouble("triggerprice_sl", sl_trigger);
   payload.SetDouble("triggerprice_tg", tg_trigger);
   if(send_limits)
     {
      payload.SetDouble("stoploss", stoploss);
      payload.SetDouble("target", target);
     }
   else
     {
      payload.SetNull("stoploss");
      payload.SetNull("target");
     }
   return true;
  }

//+------------------------------------------------------------------+
//| placegttorder                                                    |
//+------------------------------------------------------------------+
OAJson *OAGTTAPI::placegttorder(const string strategy, const string symbol, const string action,
                                const string exchange, const string trigger_type, const string product,
                                const double quantity, const string price_type, const double price,
                                const double triggerprice_sl, const double triggerprice_tg,
                                const double stoploss, const double target, const string expires_at)
  {
   OAJson payload;
   if(!_gtt_payload(payload, strategy, trigger_type, symbol, action, exchange, product, quantity,
                    price_type, price, triggerprice_sl, triggerprice_tg, stoploss, target))
      return GetPointer(m_response);
   if(expires_at != "")
      payload.SetString("expires_at", expires_at);
   return _post("placegttorder", payload);
  }

//+------------------------------------------------------------------+
//| modifygttorder                                                   |
//+------------------------------------------------------------------+
OAJson *OAGTTAPI::modifygttorder(const string trigger_id, const string strategy, const string symbol,
                                 const string action, const string exchange, const string trigger_type,
                                 const string product, const double quantity, const string price_type,
                                 const double price, const double triggerprice_sl,
                                 const double triggerprice_tg, const double stoploss, const double target)
  {
   OAJson payload;
   if(!_gtt_payload(payload, strategy, trigger_type, symbol, action, exchange, product, quantity,
                    price_type, price, triggerprice_sl, triggerprice_tg, stoploss, target))
      return GetPointer(m_response);
   payload.SetString("trigger_id", trigger_id);
   return _post("modifygttorder", payload);
  }

//+------------------------------------------------------------------+
//| cancelgttorder                                                   |
//+------------------------------------------------------------------+
OAJson *OAGTTAPI::cancelgttorder(const string trigger_id, const string strategy)
  {
   OAJson payload;
   payload.SetString("strategy", strategy);
   payload.SetString("trigger_id", trigger_id);
   return _post("cancelgttorder", payload);
  }

//+------------------------------------------------------------------+
//| gttorderbook                                                     |
//+------------------------------------------------------------------+
OAJson *OAGTTAPI::gttorderbook(const string status)
  {
   OAJson payload;
   if(status != "")
      payload.SetString("status", status);
   return _post("gttorderbook", payload);
  }

#endif // OPENALGO_GTT_MQH
//+------------------------------------------------------------------+
