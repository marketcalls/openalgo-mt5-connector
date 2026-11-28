//+------------------------------------------------------------------+
//|                                                       Orders.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAOrderAPI: order placement and management. Mirrors the Python   |
//| SDK OrderAPI (openalgo/orders.py): same method names, parameter  |
//| names in the same order, and the same JSON payload on the wire.  |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| Python keyword-only arguments become positional parameters in    |
//| Python signature order. A Python-optional argument that comes    |
//| before a required one has no default here (MQL5 only allows      |
//| trailing defaults). Fields Python takes through **kwargs and the |
//| server accepts (price, trigger_price, disclosed_quantity) are    |
//| explicit trailing parameters; 0 (the server default) leaves them |
//| out of the payload.                                              |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_ORDERS_MQH
#define OPENALGO_ORDERS_MQH

#include "Core/Base.mqh"

#ifndef OA_PARENT_ORDERAPI
#define OA_PARENT_ORDERAPI OABase
#endif

// NOTE: Python OrderAPI uses its own _make_request, which flattens a non-200
// reply into "HTTP <code>: <text>" and turns a 200 {"status":"error"} into
// error_type "api_error". Per the SDK design contract these methods use the
// newer BaseAPI._post semantics of Core (a non-200 JSON object is returned as
// sent, with "code" added). Success responses are identical.
// NOTE: Python sends every numeric order field as a JSON string
// ("quantity": str(quantity)). The modifyorder docs sample shows JSON numbers
// (1, 16.5); the server's marshmallow Float/Int fields accept both, so the
// wire follows Python and sends strings, formatted with OANumStr.
// NOTE: the placeorder and placesmartorder docstrings in Python list target,
// stoploss and trailing_sl as **kwargs. OrderSchema and SmartOrderSchema do
// not declare them and reject unknown fields with HTTP 400, so they are not
// offered here.
// NOTE: disclosed_quantity is an integer on the server (fields.Int). It is a
// double here to match the placeorder signature fixed by the design contract;
// OANumStr sends whole values without a decimal point ("0", "5").
// NOTE: OrderSchema also declares underlying_ltp. It is not in the placeorder
// docs: the options order path fills it internally as an execution
// reference, so it is not offered as a placeorder parameter.
// NOTE: basketorder converts numbers in each order to strings as Python
// str() does, except that a whole-number double prints without ".0" (1.0
// becomes "1", Python gives "1.0"); the server reads both the same way.

//+------------------------------------------------------------------+
//| OAOrderAPI                                                       |
//+------------------------------------------------------------------+
class OAOrderAPI : public OA_PARENT_ORDERAPI
  {
protected:
   //--- Python kwargs numeric field: sets key to OANumStr(value) as a JSON
   //--- string, or leaves it out when value is 0 (the server default) or
   //--- EMPTY_VALUE (Python None).
   void              _order_opt_num(OAJson &payload, const string key, const double value) const;

public:
   //--- placeorder: place a regular order.
   //--- POST /api/v1/placeorder
   //---   strategy            strategy label (Python default "Python")
   //---   symbol              OpenAlgo symbol, e.g. "NHPC", "NIFTY30JAN25FUT"
   //---   action              "BUY" or "SELL"
   //---   exchange            exchange code, e.g. "NSE", "NFO"
   //---   price_type          "MARKET", "LIMIT", "SL" or "SL-M" (sent as "pricetype")
   //---   product             "MIS", "CNC" or "NRML"
   //---   quantity            order quantity (fractional only on CRYPTO)
   //---   price               limit price for LIMIT and SL; 0 leaves it out
   //---   trigger_price       trigger for SL and SL-M; 0 leaves it out
   //---   disclosed_quantity  iceberg disclosed quantity; 0 leaves it out
   //--- Wire: every number is a JSON string, as Python sends it.
   //--- Response: {"orderid":"250408000989443","status":"success"}
   //--- Semi-Auto mode: {"status":"success","message":"Order queued for approval
   //--- in Action Center","mode":"semi_auto","pending_order_id":123}
   OAJson           *placeorder(const string strategy, const string symbol, const string action,
                                const string exchange, const string price_type = "MARKET",
                                const string product = "MIS", const double quantity = 1,
                                const double price = 0, const double trigger_price = 0,
                                const double disclosed_quantity = 0);

   //--- placesmartorder: place an order that reconciles the open position of
   //--- symbol/exchange/product to position_size.
   //--- POST /api/v1/placesmartorder
   //---   strategy            strategy label (Python default "Python")
   //---   symbol, action, exchange  as in placeorder
   //---   price_type          "MARKET", "LIMIT", "SL" or "SL-M" (Python default "MARKET")
   //---   product             "MIS", "CNC" or "NRML" (Python default "MIS")
   //---   quantity            signal quantity; 0 means reconcile only (Python default 1)
   //---   position_size       target net position, signed (+long, -short, 0 flat)
   //---   price, trigger_price, disclosed_quantity  as in placeorder; 0 leaves them out
   //--- price_type, product and quantity have no default here because the
   //--- required position_size follows them in the Python signature.
   //--- Response: {"orderid":"240307000616990","status":"success"}
   OAJson           *placesmartorder(const string strategy, const string symbol, const string action,
                                     const string exchange, const string price_type, const string product,
                                     const double quantity, const double position_size,
                                     const double price = 0, const double trigger_price = 0,
                                     const double disclosed_quantity = 0);

   //--- basketorder: place several orders in one call.
   //--- POST /api/v1/basketorder
   //---   strategy  strategy label (Python default "Python")
   //---   orders    JSON array of order objects, each with symbol, exchange,
   //---             action, quantity and optionally pricetype (default MARKET),
   //---             product (default MIS), price, trigger_price,
   //---             disclosed_quantity. Numbers in each order are converted to
   //---             JSON strings, as Python does. orders itself is not modified.
   //---   OAJson orders;
   //---   orders.Add().SetString("symbol","BHEL").SetString("exchange","NSE")
   //---         .SetString("action","BUY").SetInt("quantity",1)
   //---         .SetString("pricetype","MARKET").SetString("product","MIS");
   //--- Response:
   //--- {"status":"success","results":[{"symbol":"BHEL","exchange":"NSE",
   //---  "product":"MIS","status":"success","orderid":"250408000999544"},
   //---  {"symbol":"ZOMATO","exchange":"NSE","product":"MIS","status":"success",
   //---  "orderid":"250408000997545"}]}
   //--- Failed legs carry only symbol, status and message.
   OAJson           *basketorder(const string strategy, OAJson &orders);

   //--- splitorder: split a large order into orders of splitsize each (the
   //--- last one takes the remainder, at most 100 child orders).
   //--- POST /api/v1/splitorder
   //---   strategy            strategy label (Python default "Python")
   //---   symbol, action, exchange  as in placeorder
   //---   quantity            total quantity
   //---   splitsize           size of each child order (positive integer)
   //---   price_type          "MARKET", "LIMIT", "SL" or "SL-M" (sent as "pricetype")
   //---   product             "MIS", "CNC" or "NRML"
   //---   price, trigger_price, disclosed_quantity  as in placeorder; 0 leaves them out
   //--- Response:
   //--- {"status":"success","split_size":20,"total_quantity":105,"results":[
   //---  {"order_num":1,"orderid":"250408001021467","quantity":20,"status":"success"},
   //---  ...,
   //---  {"order_num":6,"orderid":"250408001021472","quantity":5,"status":"success"}]}
   OAJson           *splitorder(const string strategy, const string symbol, const string action,
                                const string exchange, const double quantity, const int splitsize,
                                const string price_type = "MARKET", const string product = "MIS",
                                const double price = 0, const double trigger_price = 0,
                                const double disclosed_quantity = 0);

   //--- orderstatus: current status of one order.
   //--- POST /api/v1/orderstatus
   //---   order_id  broker order id (sent as "orderid")
   //---   strategy  strategy label
   //--- Response:
   //--- {"status":"success","data":{"action":"BUY","average_price":18.95,
   //---  "exchange":"NSE","order_status":"complete","orderid":"250828000185002",
   //---  "price":0,"pricetype":"MARKET","product":"MIS","quantity":"1",
   //---  "symbol":"YESBANK","timestamp":"28-Aug-2025 09:59:10","trigger_price":0}}
   OAJson           *orderstatus(const string order_id, const string strategy = "Python");

   //--- openposition: net open quantity for one symbol/exchange/product.
   //--- POST /api/v1/openposition
   //---   strategy  strategy label (Python default "Python")
   //---   symbol    OpenAlgo symbol
   //---   exchange  exchange code
   //---   product   "MIS", "CNC" or "NRML"
   //--- Response: {"quantity":"-10","status":"success"}
   //--- No position: {"quantity":0,"status":"success"} (an integer, not a
   //--- string), so read it with r.Dbl("quantity").
   OAJson           *openposition(const string strategy, const string symbol, const string exchange,
                                  const string product);

   //--- modifyorder: modify an open order. All fields are required by the
   //--- server, so send the full order, not only what changes.
   //--- POST /api/v1/modifyorder
   //---   order_id            broker order id (sent as "orderid")
   //---   strategy            strategy label (Python default "Python")
   //---   symbol, action, exchange  as in placeorder
   //---   price_type          "MARKET", "LIMIT", "SL" or "SL-M" (Python default "LIMIT")
   //---   product             "MIS", "CNC" or "NRML"
   //---   quantity            new quantity
   //---   price               new price
   //---   disclosed_quantity  new disclosed quantity (always sent, default 0)
   //---   trigger_price       new trigger price (always sent, default 0)
   //--- Wire: quantity, price, disclosed_quantity and trigger_price are JSON strings.
   //--- Response: {"orderid":"250408001002736","status":"success"}
   OAJson           *modifyorder(const string order_id, const string strategy, const string symbol,
                                 const string action, const string exchange, const string price_type,
                                 const string product, const double quantity, const double price,
                                 const double disclosed_quantity = 0, const double trigger_price = 0);

   //--- cancelorder: cancel one open order.
   //--- POST /api/v1/cancelorder
   //---   order_id  broker order id (sent as "orderid")
   //---   strategy  strategy label
   //--- Response: {"orderid":"250408001002736","status":"success"}
   OAJson           *cancelorder(const string order_id, const string strategy = "Python");

   //--- closeposition: square off ALL open positions of the account.
   //--- WARNING: account-wide. strategy is a label for logging only; it does
   //--- not filter positions. To exit one position, send an opposite order.
   //--- POST /api/v1/closeposition
   //---   strategy  strategy label
   //--- Response: {"message":"All Open Positions Squared Off","status":"success"}
   //--- No positions: {"message":"No open positions to close","status":"success"}
   OAJson           *closeposition(const string strategy = "Python");

   //--- cancelallorder: cancel ALL open and trigger-pending orders of the
   //--- account, including stop-loss orders protecting other positions.
   //--- WARNING: account-wide. strategy is a label for logging only; it does
   //--- not filter orders. To cancel one order, use cancelorder().
   //--- POST /api/v1/cancelallorder
   //---   strategy  strategy label
   //--- Response:
   //--- {"status":"success","message":"Canceled 5 orders. Failed to cancel 0 orders.",
   //---  "canceled_orders":["250408001042620","250408001042667","250408001042642",
   //---  "250408001043015","250408001043386"],"failed_cancellations":[]}
   //--- failed_cancellations holds order id strings (live) or
   //--- {"orderid","message"} objects (analyzer mode).
   OAJson           *cancelallorder(const string strategy = "Python");
  };

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
void OAOrderAPI::_order_opt_num(OAJson &payload, const string key, const double value) const
  {
   if(value == 0.0 || value == EMPTY_VALUE)
      return;
   payload.SetNumStr(key, value);
  }

//+------------------------------------------------------------------+
//| placeorder                                                       |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::placeorder(const string strategy, const string symbol, const string action,
                               const string exchange, const string price_type, const string product,
                               const double quantity, const double price, const double trigger_price,
                               const double disclosed_quantity)
  {
   OAJson payload;
   payload.SetString("strategy", strategy);
   payload.SetString("symbol", symbol);
   payload.SetString("action", action);
   payload.SetString("exchange", exchange);
   payload.SetString("pricetype", price_type);
   payload.SetString("product", product);
   payload.SetNumStr("quantity", quantity);
   _order_opt_num(payload, "price", price);
   _order_opt_num(payload, "trigger_price", trigger_price);
   _order_opt_num(payload, "disclosed_quantity", disclosed_quantity);
   return _post("placeorder", payload);
  }

//+------------------------------------------------------------------+
//| placesmartorder                                                  |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::placesmartorder(const string strategy, const string symbol, const string action,
                                    const string exchange, const string price_type, const string product,
                                    const double quantity, const double position_size,
                                    const double price, const double trigger_price,
                                    const double disclosed_quantity)
  {
   OAJson payload;
   payload.SetString("strategy", strategy);
   payload.SetString("symbol", symbol);
   payload.SetString("action", action);
   payload.SetString("exchange", exchange);
   payload.SetString("pricetype", price_type);
   payload.SetString("product", product);
   payload.SetNumStr("quantity", quantity);
   payload.SetNumStr("position_size", position_size);
   _order_opt_num(payload, "price", price);
   _order_opt_num(payload, "trigger_price", trigger_price);
   _order_opt_num(payload, "disclosed_quantity", disclosed_quantity);
   return _post("placesmartorder", payload);
  }

//+------------------------------------------------------------------+
//| basketorder                                                      |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::basketorder(const string strategy, OAJson &orders)
  {
   OAJson payload;
   payload.SetString("strategy", strategy);
   if(!orders.IsArray())
     {
      //--- not a list: sent unchanged so the server reports it
      payload.SetJson("orders", orders);
      return _post("basketorder", payload);
     }
   payload.SetArray("orders");
   OAJson *list = payload.Get("orders");
   int n = orders.Size();
   for(int i = 0; i < n; i++)
     {
      OAJson *order = orders.At(i);
      if(!order.IsObject())
        {
         list.AppendJson(order);
         continue;
        }
      //--- Python: str(value) if isinstance(value, (int, float)) else value
      OAJson *item = list.Add();
      item.MakeObject();
      int m = order.Size();
      for(int j = 0; j < m; j++)
        {
         string key = order.KeyAt(j);
         OAJson *value = order.At(j);
         //--- a Python bool is an int too: str(True) is "True"
         if(value.IsBool())
            item.SetString(key, value.Bool() ? "True" : "False");
         else
            if(value.IsNumber())
               item.SetString(key, value.Str());
            else
               item.SetJson(key, value);
        }
     }
   return _post("basketorder", payload);
  }

//+------------------------------------------------------------------+
//| splitorder                                                       |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::splitorder(const string strategy, const string symbol, const string action,
                               const string exchange, const double quantity, const int splitsize,
                               const string price_type, const string product, const double price,
                               const double trigger_price, const double disclosed_quantity)
  {
   OAJson payload;
   payload.SetString("strategy", strategy);
   payload.SetString("symbol", symbol);
   payload.SetString("action", action);
   payload.SetString("exchange", exchange);
   payload.SetNumStr("quantity", quantity);
   payload.SetString("splitsize", IntegerToString(splitsize));
   payload.SetString("pricetype", price_type);
   payload.SetString("product", product);
   _order_opt_num(payload, "price", price);
   _order_opt_num(payload, "trigger_price", trigger_price);
   _order_opt_num(payload, "disclosed_quantity", disclosed_quantity);
   return _post("splitorder", payload);
  }

//+------------------------------------------------------------------+
//| orderstatus                                                      |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::orderstatus(const string order_id, const string strategy)
  {
   OAJson payload;
   payload.SetString("strategy", strategy);
   payload.SetString("orderid", order_id);
   return _post("orderstatus", payload);
  }

//+------------------------------------------------------------------+
//| openposition                                                     |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::openposition(const string strategy, const string symbol, const string exchange,
                                 const string product)
  {
   OAJson payload;
   payload.SetString("strategy", strategy);
   payload.SetString("symbol", symbol);
   payload.SetString("exchange", exchange);
   payload.SetString("product", product);
   return _post("openposition", payload);
  }

//+------------------------------------------------------------------+
//| modifyorder                                                      |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::modifyorder(const string order_id, const string strategy, const string symbol,
                                const string action, const string exchange, const string price_type,
                                const string product, const double quantity, const double price,
                                const double disclosed_quantity, const double trigger_price)
  {
   OAJson payload;
   payload.SetString("orderid", order_id);
   payload.SetString("strategy", strategy);
   payload.SetString("symbol", symbol);
   payload.SetString("action", action);
   payload.SetString("exchange", exchange);
   payload.SetString("pricetype", price_type);
   payload.SetString("product", product);
   payload.SetNumStr("quantity", quantity);
   payload.SetNumStr("price", price);
   payload.SetNumStr("disclosed_quantity", disclosed_quantity);
   payload.SetNumStr("trigger_price", trigger_price);
   return _post("modifyorder", payload);
  }

//+------------------------------------------------------------------+
//| cancelorder                                                      |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::cancelorder(const string order_id, const string strategy)
  {
   OAJson payload;
   payload.SetString("orderid", order_id);
   payload.SetString("strategy", strategy);
   return _post("cancelorder", payload);
  }

//+------------------------------------------------------------------+
//| closeposition                                                    |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::closeposition(const string strategy)
  {
   OAJson payload;
   payload.SetString("strategy", strategy);
   return _post("closeposition", payload);
  }

//+------------------------------------------------------------------+
//| cancelallorder                                                   |
//+------------------------------------------------------------------+
OAJson *OAOrderAPI::cancelallorder(const string strategy)
  {
   OAJson payload;
   payload.SetString("strategy", strategy);
   return _post("cancelallorder", payload);
  }

#endif // OPENALGO_ORDERS_MQH
//+------------------------------------------------------------------+
