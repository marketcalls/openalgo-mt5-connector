//+------------------------------------------------------------------+
//|                                                         Data.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OADataAPI: the market data methods of the Python SDK DataAPI     |
//| (openalgo/data.py), plus the API-only ticker endpoint.           |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_DATA_MQH
#define OPENALGO_DATA_MQH

// NOTE: data.py still routes every call through its own _make_request, which
// flattens a non-200 reply into {"message":"HTTP <code>: <text>",
// "error_type":"http_error"} and turns a 200 {"status":"error"} body into
// error_type "api_error". As the design contract requires, this module uses
// the newer BaseAPI._post semantics of Core (a non-200 JSON object is returned
// as the server sent it, with "code" added), so error responses can differ from
// the Python mixin. Success responses are identical.
// NOTE: where Python returns a pandas DataFrame (history, instruments) this
// module returns the API JSON, with the rows as an array under "data".

#include "Core/Base.mqh"

#ifndef OA_PARENT_DATAAPI
#define OA_PARENT_DATAAPI OABase
#endif

//+------------------------------------------------------------------+
//| OADataAPI                                                        |
//+------------------------------------------------------------------+
class OADataAPI : public OA_PARENT_DATAAPI
  {
protected:
   bool              _data_frame_empty(OAJson *data);
   bool              _data_history_tidy(OAJson *data);

public:
   //--- quotes: real-time quote (OHLC, LTP, bid/ask, volume, OI) for one symbol.
   //--- POST /api/v1/quotes
   //---   symbol    trading symbol, e.g. "RELIANCE" or "NIFTY30JAN25FUT"
   //---   exchange  exchange code, e.g. "NSE", "NFO"
   //--- Response:
   //---   {"status":"success","data":{"open":1172.0,"high":1196.6,"low":1163.3,
   //---    "ltp":1187.75,"ask":1188.0,"bid":1187.85,"prev_close":1165.7,
   //---    "volume":14414545,"oi":0}}
   OAJson           *quotes(const string symbol, const string exchange);

   //--- multiquotes: real-time quotes for several symbols in one request.
   //--- POST /api/v1/multiquotes
   //---   symbols   JSON array of {"symbol":..,"exchange":..} objects (only these
   //---             two keys per item), e.g.
   //---             OAJson s; s.Add().SetString("symbol","RELIANCE").SetString("exchange","NSE");
   //--- Response (each entry has "data" or "error"; failed symbols come first):
   //---   {"status":"success","results":[{"symbol":"RELIANCE","exchange":"NSE",
   //---    "data":{"open":1542.3,"high":1571.6,"low":1540.5,"ltp":1569.9,
   //---    "prev_close":1539.7,"ask":1569.9,"bid":0,"oi":0,"volume":14054299}}]}
   OAJson           *multiquotes(OAJson &symbols);

   //--- depth: market depth (order book) for one symbol.
   //--- POST /api/v1/depth
   //---   symbol    trading symbol, e.g. "SBIN"
   //---   exchange  exchange code, e.g. "NSE"
   //--- Response:
   //---   {"status":"success","data":{"open":760.0,"high":774.0,"low":758.15,
   //---    "ltp":769.6,"ltq":205,"prev_close":746.9,"volume":9362799,"oi":161265750,
   //---    "totalbuyqty":591351,"totalsellqty":835701,
   //---    "asks":[{"price":769.6,"quantity":767},{"price":769.65,"quantity":115}],
   //---    "bids":[{"price":769.4,"quantity":886},{"price":769.35,"quantity":212}]}}
   OAJson           *depth(const string symbol, const string exchange);

   //--- symbol: symbol details (token, lot size, tick size, expiry, strike).
   //--- POST /api/v1/symbol
   //---   symbol    trading symbol in OpenAlgo format, e.g. "RELIANCE"
   //---   exchange  exchange code, e.g. "NSE"
   //--- Response:
   //---   {"status":"success","data":{"id":979,"name":"RELIANCE","symbol":"RELIANCE",
   //---    "brsymbol":"RELIANCE-EQ","exchange":"NSE","brexchange":"NSE",
   //---    "instrumenttype":"","expiry":"","strike":-0.01,"lotsize":1,
   //---    "tick_size":0.05,"token":"2885"}}
   //--- Inside this method the parameter hides the method: call this.symbol().
   OAJson           *symbol(const string symbol, const string exchange);

   //--- search: search the instrument master.
   //--- POST /api/v1/search
   //---   query     search text, e.g. "NIFTY 26000 DEC CE"
   //---   exchange  optional exchange filter, e.g. "NFO"; "" searches every exchange
   //--- Response (no match is still "success" with an empty "data"):
   //---   {"status":"success","message":"Found 7 matching symbols","data":[
   //---    {"brexchange":"NSE_FO","brsymbol":"NIFTY 26000 CE 30 DEC 25","exchange":"NFO",
   //---    "expiry":"30-DEC-25","freeze_qty":1800,"instrumenttype":"CE","lotsize":65,
   //---    "name":"NIFTY","strike":26000,"symbol":"NIFTY30DEC2526000CE","tick_size":5,
   //---    "token":"NSE_FO|71399"}]}
   OAJson           *search(const string query, const string exchange = "");

   //--- history: historical OHLCV candles.
   //--- POST /api/v1/history
   //---   symbol      trading symbol, e.g. "SBIN"
   //---   exchange    exchange code, e.g. "NSE"
   //---   interval    1s 5s 10s 15s 30s 45s, 1m 2m 3m 5m 10m 15m 20m 30m, 1h 2h 3h 4h,
   //---               D W M Q Y (Q and Y only with source "db"); see intervals()
   //---   start_date  "YYYY-MM-DD"
   //---   end_date    "YYYY-MM-DD"
   //---   source      "api" (broker, default) or "db" (Historify/DuckDB store)
   //--- Python returns a DataFrame; this returns the API JSON with the candles
   //--- as an array under "data", timestamps as Unix epoch seconds. Like Python,
   //--- the rows are sorted by timestamp and duplicate timestamps are dropped
   //--- (first kept). Python's checks are mirrored: no rows ->
   //--- {"status":"error","message":"No data available for the specified period",
   //--- "error_type":"no_data"}; rows without "timestamp" -> error_type
   //--- "processing_error" with the rows under "raw_data". With source "db" and
   //--- nothing downloaded the server answers HTTP 404, returned as its JSON body
   //--- plus "code":404.
   //--- Response:
   //---   {"status":"success","data":[{"timestamp":1743480300,"open":766.50,
   //---    "high":774.00,"low":763.20,"close":772.50,"volume":318625,"oi":0},
   //---    {"timestamp":1743480600,"open":772.45,"high":774.95,"low":772.10,
   //---    "close":773.20,"volume":197189,"oi":0}]}
   OAJson           *history(const string symbol, const string exchange, const string interval,
                             const string start_date, const string end_date,
                             const string source = "api");

   //--- intervals: history intervals the connected broker supports.
   //--- POST /api/v1/intervals
   //--- Response:
   //---   {"status":"success","data":{"months":[],"weeks":[],"days":["D"],
   //---    "hours":["1h"],"minutes":["1m","3m","5m","10m","15m","30m"],"seconds":[]}}
   OAJson           *intervals(void);

   //--- interval: legacy alias of intervals() (Python keeps it for old code).
   //--- POST /api/v1/intervals. Response: as intervals().
   OAJson           *interval(void);

   //--- expiry: expiry dates of an underlying's futures or options.
   //--- POST /api/v1/expiry
   //---   symbol          underlying, e.g. "NIFTY"
   //---   exchange        derivatives exchange: NFO BFO MCX CDS NCO BCD NCDEX CRYPTO
   //---   instrumenttype  "futures" or "options" (lowercase)
   //--- Dates are DD-MMM-YY; strip the hyphens before passing one as an
   //--- expiry_date (DDMMMYY) to the option methods.
   //--- Response:
   //---   {"status":"success","message":"Found 18 expiry dates for NIFTY options in NFO",
   //---    "data":["10-JUL-25","17-JUL-25","24-JUL-25","31-JUL-25","07-AUG-25"]}
   OAJson           *expiry(const string symbol, const string exchange, const string instrumenttype);

   //--- instruments: download the instrument master.
   //--- GET /api/v1/instruments?apikey=..&exchange=..
   //---   exchange  exchange to download, e.g. "NSE", "NFO". "" (Python None)
   //---             downloads NSE, BSE, NFO, BFO, MCX, CDS, BCD, NSE_INDEX and
   //---             BSE_INDEX one by one, like Python, and merges the rows;
   //---             exchanges that fail are skipped. That is large: pass an
   //---             exchange whenever you can.
   //--- Python returns a DataFrame; this returns the API JSON with the rows as an
   //--- array under "data". Python's checks are mirrored: an empty exchange ->
   //--- {"status":"error","message":"No instruments available for the specified
   //--- exchange","error_type":"no_data"}; nothing from any exchange (merged mode)
   //--- -> {"status":"error","message":"Failed to fetch instruments from any
   //--- exchange","error_type":"no_data"}. The merged result is
   //--- {"status":"success","data":[...]}; last_status() and last_raw() then
   //--- describe the last exchange requested (BSE_INDEX).
   //--- Response:
   //---   {"status":"success","message":"Found 1 instruments","data":[
   //---    {"symbol":"NIFTY30JUL2625000CE","brsymbol":"NIFTY26JUL25000CE","name":"NIFTY",
   //---    "exchange":"NFO","brexchange":"NFO","token":"12345","expiry":"30-JUL-26",
   //---    "strike":25000,"lotsize":65,"instrumenttype":"CE","tick_size":0.05}]}
   OAJson           *instruments(const string exchange = "");

   //--- syntheticfuture: synthetic future price from the ATM call and put
   //--- (strike + call premium - put premium). Calculation only, no orders.
   //--- POST /api/v1/syntheticfuture
   //---   underlying   underlying symbol, e.g. "NIFTY", "RELIANCE"
   //---   exchange     underlying exchange, e.g. "NSE_INDEX", "BSE_INDEX", "NSE"
   //---   expiry_date  expiry in DDMMMYY, e.g. "25NOV25"
   //--- Response:
   //---   {"status":"success","underlying":"NIFTY","underlying_ltp":25910.05,
   //---    "expiry":"25NOV25","atm_strike":25900.0,"synthetic_future_price":25980.05}
   OAJson           *syntheticfuture(const string underlying, const string exchange,
                                     const string expiry_date);

   //--- ticker: broker history in a ticker-compatible shape, as JSON or text.
   //--- API-only: not in the Python SDK.
   //--- GET /api/v1/ticker/<EXCHANGE:SYMBOL>?apikey=..&interval=..&from=..&to=..&format=..
   //---   symbol    "EXCHANGE:SYMBOL", e.g. "NSE:RELIANCE" (exactly one colon;
   //---             anything else is refused here, because the server would
   //---             silently answer with NSE:RELIANCE)
   //---   interval  a history() interval, e.g. "D", "5m"; "" sends none and the
   //---             server uses "D"
   //---   from      start date "YYYY-MM-DD"
   //---   to        end date "YYYY-MM-DD"
   //---   format    "json" (default) or "txt"
   //--- The server trims long ranges (30 days intraday, 10 years for D/W/M) and
   //--- always reads the broker. With format "txt" the 200 text body is returned
   //--- as {"status":"success","data":"<text>"}, one row per line:
   //--- "NSE:RELIANCE,2026-07-01,1510.5,1532.0,1504.1,1528.4,6234100" (intraday
   //--- rows add the time after the date).
   //--- Response (json):
   //---   {"status":"success","data":[{"timestamp":1783296000,"open":1510.5,
   //---    "high":1532.0,"low":1504.1,"close":1528.4,"volume":6234100}]}
   OAJson           *ticker(const string symbol, const string interval, const string from,
                            const string to, const string format = "json");
  };

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
//--- True when pandas.DataFrame(data) would be empty: null, [], {}, or an
//--- array whose rows are all empty objects/arrays.
bool OADataAPI::_data_frame_empty(OAJson *data)
  {
   if(data.IsNull())
      return true;
   if(!data.IsArray() && !data.IsObject())
      return false;
   int n = data.Size();
   if(n == 0)
      return true;
   if(data.IsObject())
      return false;
   for(int i = 0; i < n; i++)
     {
      OAJson *row = data.At(i);
      if(!((row.IsObject() || row.IsArray()) && row.Size() == 0))
         return false;
     }
   return true;
  }

//--- Python history(): df.sort_index() then drop duplicated timestamps,
//--- keeping the first. Rows without a usable timestamp sort last (pandas
//--- NaT). Returns false when no row has "timestamp" (Python KeyError).
bool OADataAPI::_data_history_tidy(OAJson *data)
  {
   int n = data.Size();
   double ts[];
   ArrayResize(ts, n);
   bool any = false;
   bool ordered = true;
   for(int i = 0; i < n; i++)
     {
      OAJson *row = data.At(i);
      ts[i] = DBL_MAX;
      if(row.IsObject() && row.Has("timestamp"))
        {
         any = true;
         ts[i] = row.Dbl("timestamp", DBL_MAX);
        }
      if(i > 0 && !(ts[i] > ts[i - 1]))
         ordered = false;
     }
   if(!any)
      return false;
   if(ordered)
      return true;

   //--- stable bottom-up merge sort of the row indices by timestamp
   int idx[];
   int tmp[];
   ArrayResize(idx, n);
   ArrayResize(tmp, n);
   for(int i = 0; i < n; i++)
      idx[i] = i;
   for(int width = 1; width < n; width *= 2)
     {
      for(int lo = 0; lo < n; lo += 2 * width)
        {
         int mid = MathMin(lo + width, n);
         int hi = MathMin(lo + 2 * width, n);
         int a = lo;
         int b = mid;
         int k = lo;
         while(a < mid && b < hi)
           {
            if(ts[idx[b]] < ts[idx[a]])
              {
               tmp[k] = idx[b];
               b++;
              }
            else
              {
               tmp[k] = idx[a];
               a++;
              }
            k++;
           }
         while(a < mid)
           {
            tmp[k] = idx[a];
            a++;
            k++;
           }
         while(b < hi)
           {
            tmp[k] = idx[b];
            b++;
            k++;
           }
        }
      ArrayCopy(idx, tmp);
     }

   //--- rebuild without duplicate timestamps
   OAJson rows;
   rows.MakeArray();
   double last = 0.0;
   for(int k = 0; k < n; k++)
     {
      double t = ts[idx[k]];
      if(k > 0 && t == last)
         continue;
      rows.AppendJson(data.At(idx[k]));
      last = t;
     }
   data.Copy(rows);
   return true;
  }

//+------------------------------------------------------------------+
//| quotes                                                           |
//+------------------------------------------------------------------+
OAJson *OADataAPI::quotes(const string symbol, const string exchange)
  {
   OAJson payload;
   payload.SetString("symbol", symbol).SetString("exchange", exchange);
   return _post("quotes", payload);
  }

//+------------------------------------------------------------------+
//| multiquotes                                                      |
//+------------------------------------------------------------------+
OAJson *OADataAPI::multiquotes(OAJson &symbols)
  {
   OAJson payload;
   payload.SetJson("symbols", symbols);
   return _post("multiquotes", payload);
  }

//+------------------------------------------------------------------+
//| depth                                                            |
//+------------------------------------------------------------------+
OAJson *OADataAPI::depth(const string symbol, const string exchange)
  {
   OAJson payload;
   payload.SetString("symbol", symbol).SetString("exchange", exchange);
   return _post("depth", payload);
  }

//+------------------------------------------------------------------+
//| symbol                                                           |
//+------------------------------------------------------------------+
OAJson *OADataAPI::symbol(const string symbol, const string exchange)
  {
   OAJson payload;
   payload.SetString("symbol", symbol).SetString("exchange", exchange);
   return _post("symbol", payload);
  }

//+------------------------------------------------------------------+
//| search                                                           |
//+------------------------------------------------------------------+
OAJson *OADataAPI::search(const string query, const string exchange)
  {
   OAJson payload;
   payload.SetString("query", query);
   if(exchange != "")
      payload.SetString("exchange", exchange);
   return _post("search", payload);
  }

//+------------------------------------------------------------------+
//| history                                                          |
//+------------------------------------------------------------------+
OAJson *OADataAPI::history(const string symbol, const string exchange, const string interval,
                           const string start_date, const string end_date, const string source)
  {
   OAJson payload;
   payload.SetString("symbol", symbol)
   .SetString("exchange", exchange)
   .SetString("interval", interval)
   .SetString("start_date", start_date)
   .SetString("end_date", end_date)
   .SetString("source", source);
   OAJson *r = _post("history", payload);
   if(r.Str("status") != "success" || !r.Has("data"))
      return r;

   OAJson *data = r.Get("data");
   if(_data_frame_empty(data))
      return _error("No data available for the specified period", "no_data");
   //--- other shapes are returned as received
   if(!data.IsArray())
      return r;
   if(!_data_history_tidy(data))
     {
      //--- Python: KeyError('timestamp') -> processing_error with the raw rows
      OAJson raw;
      raw.Copy(data);
      _error("Failed to process historical data: 'timestamp'", "processing_error");
      m_response.SetJson("raw_data", raw);
     }
   return GetPointer(m_response);
  }

//+------------------------------------------------------------------+
//| intervals / interval                                             |
//+------------------------------------------------------------------+
OAJson *OADataAPI::intervals(void)
  {
   OAJson payload;
   payload.MakeObject();
   return _post("intervals", payload);
  }

OAJson *OADataAPI::interval(void)
  {
   return intervals();
  }

//+------------------------------------------------------------------+
//| expiry                                                           |
//+------------------------------------------------------------------+
OAJson *OADataAPI::expiry(const string symbol, const string exchange, const string instrumenttype)
  {
   OAJson payload;
   payload.SetString("symbol", symbol)
   .SetString("exchange", exchange)
   .SetString("instrumenttype", instrumenttype);
   return _post("expiry", payload);
  }

//+------------------------------------------------------------------+
//| instruments                                                      |
//+------------------------------------------------------------------+
// NOTE: the server needs "exchange" (an absent one fails validation with HTTP
// 400, see the instruments docs). Python works around that by fetching nine
// exchanges one by one when exchange is None; this mirrors it for "". The list
// is Python's: MCX_INDEX, NCDEX, NCO, GLOBAL_INDEX and CRYPTO are not in it.
// NOTE: the server also offers format=csv; Python's instruments() has no such
// parameter (and no **kwargs), so neither does this method.
OAJson *OADataAPI::instruments(const string exchange)
  {
   if(exchange != "")
     {
      string query = "";
      OAQueryAppend(query, "exchange", exchange);
      OAJson *r = _get("instruments", query);
      if(r.Str("status") == "success" && r.Has("data") && _data_frame_empty(r.Get("data")))
         return _error("No instruments available for the specified exchange", "no_data");
      return r;
     }

   string all_exchanges[] = {"NSE", "BSE", "NFO", "BFO", "MCX", "CDS", "BCD", "NSE_INDEX", "BSE_INDEX"};
   OAJson rows;
   rows.MakeArray();
   int count = ArraySize(all_exchanges);
   for(int i = 0; i < count; i++)
     {
      string query = "";
      OAQueryAppend(query, "exchange", all_exchanges[i]);
      OAJson *r = _get("instruments", query);
      if(r.Str("status") != "success" || !r.Has("data"))
         continue;
      OAJson *data = r.Get("data");
      if(!data.IsArray() || _data_frame_empty(data))
         continue;
      int n = data.Size();
      for(int k = 0; k < n; k++)
         rows.AppendJson(data.At(k));
     }
   if(rows.Size() == 0)
      return _error("Failed to fetch instruments from any exchange", "no_data");
   m_response.Clear();
   m_response.SetString("status", "success");
   m_response.SetJson("data", rows);
   return GetPointer(m_response);
  }

//+------------------------------------------------------------------+
//| syntheticfuture                                                  |
//+------------------------------------------------------------------+
OAJson *OADataAPI::syntheticfuture(const string underlying, const string exchange,
                                   const string expiry_date)
  {
   OAJson payload;
   payload.SetString("underlying", underlying)
   .SetString("exchange", exchange)
   .SetString("expiry_date", expiry_date);
   return _post("syntheticfuture", payload);
  }

//+------------------------------------------------------------------+
//| ticker (API-only)                                                |
//+------------------------------------------------------------------+
// NOTE: the route validates with HistorySchema, so interval takes the history()
// list; the narrower TickerSchema in data_schemas.py is not used by the route.
// "adjusted" and "sort" appear in the route's Swagger metadata but are never
// read, so they are not parameters here.
// NOTE: the docs list interval as optional (default "D") before the required
// from/to, so it is a required parameter here; "" leaves it out.
// NOTE: a path without exactly one colon makes the server fall back to
// NSE:RELIANCE without an error. This method refuses such a symbol with
// error_type "validation_error" instead of sending the request.
OAJson *OADataAPI::ticker(const string symbol, const string interval, const string from,
                          const string to, const string format)
  {
   string parts[];
   if(StringSplit(symbol, ':', parts) != 2 || parts[0] == "" || parts[1] == "")
     {
      //--- nothing is sent: clear the status and body of a previous request
      m_last_status = 0;
      m_last_raw = "";
      return _error("symbol must be in EXCHANGE:SYMBOL form, for example NSE:RELIANCE", "validation_error");
     }
   string path = "ticker/" + OAUrlEncode(parts[0]) + ":" + OAUrlEncode(parts[1]);
   string query = "";
   if(interval != "")
      OAQueryAppend(query, "interval", interval);
   OAQueryAppend(query, "from", from);
   OAQueryAppend(query, "to", to);
   OAQueryAppend(query, "format", format);
   return _get_text(path, query);
  }

#endif // OPENALGO_DATA_MQH
//+------------------------------------------------------------------+
