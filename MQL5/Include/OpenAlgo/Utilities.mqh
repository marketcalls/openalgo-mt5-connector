//+------------------------------------------------------------------+
//|                                                    Utilities.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAUtilitiesAPI: mirrors the Python SDK UtilitiesAPI              |
//| (utilities.py): holidays and timings, plus the API-only SIP      |
//| backtester (sipfrequencies, sipbacktest), portfolio analytics    |
//| (portfoliobenchmarks, portfoliobacktest, portfoliotearsheet,     |
//| portfolioholdings) and sector rotation (sectorrotationoptions,   |
//| sectorrotation). None of these place orders.                     |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| The optional "charges" object of sipbacktest and the portfolio   |
//| methods is a pointer defaulting to NULL, because an MQL5         |
//| reference parameter cannot have a default: pass &obj or          |
//| GetPointer(obj), or NULL to omit it.                             |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_UTILITIES_MQH
#define OPENALGO_UTILITIES_MQH

// NOTE: Python UtilitiesAPI._make_request flattens a non-200 reply into
// "HTTP <code>: <text>"; here the BaseAPI._post semantics of Core/Base.mqh
// apply (server JSON body returned with "code" added), per the design
// contract.
// NOTE: holidays(year): Python's year=None becomes 0 here (outside the
// server's 2020 to 2050 range), meaning "not passed": the field is omitted
// and the server uses the current year.
// NOTE: timings(date): the docs list date as mandatory; Python makes it
// optional and sends today's local date (datetime.now()) when it is None.
// Python is followed: "" sends today's date from TimeLocal().
// NOTE: the Python timings docstring says an empty data array means the
// market is closed; the docs add that a weekend still returns the CRYPTO
// session, so only a full holiday returns an empty array.
// NOTE: sip-backtest docs list "exchange" (optional, default NSE) before the
// required start_date, so exchange has no default here (design rule 3).
// NOTE: API-only names follow the Python SDK convention of joining the path
// segments (analyzer/toggle -> analyzertoggle): sip/backtest -> sipbacktest,
// portfolio/benchmarks -> portfoliobenchmarks, sectorrotation/options ->
// sectorrotationoptions.
// NOTE: GET /sip/frequencies and GET /sectorrotation/options need no API
// key (docs and server), so none is sent with them.

#include "Core/Base.mqh"

#ifndef OA_PARENT_UTILITIESAPI
#define OA_PARENT_UTILITIESAPI OABase
#endif

//+------------------------------------------------------------------+
//| OAUtilitiesAPI                                                   |
//+------------------------------------------------------------------+
class OAUtilitiesAPI : public OA_PARENT_UTILITIESAPI
  {
protected:
   //--- fills the shared portfoliobacktest / portfoliotearsheet fields
   void              _portfolio_fill(OAJson &payload, OAJson &holdings, const string start_date,
                                     const string end_date, const string benchmark,
                                     const string benchmark_exchange, const string rebalance,
                                     const double drift_band, const string cost_model,
                                     const double brokerage_pct, const string cost_exchange,
                                     const OAJson *charges, const double gst_rate,
                                     const double cost_bps, const double slippage,
                                     const double initial_capital, const double risk_free_rate,
                                     const string source);

public:
   //--- holidays(): market holidays of a year, with every exchange's status.
   //--- year: 2020 to 2050; 0 (default) means the current year (not sent).
   //--- POST /api/v1/market/holidays  {"apikey":"...","year":2026}
   //--- Response:
   //---   {"status":"success","year":2026,"timezone":"Asia/Kolkata","data":[
   //---    {"date":"2026-01-26","description":"Republic Day",
   //---    "holiday_type":"TRADING_HOLIDAY","closed_exchanges":["NSE","BSE",
   //---    "NFO","BFO","CDS","BCD","MCX"],"open_exchanges":[]},
   //---    {"date":"2026-03-10","description":"Holi","holiday_type":"TRADING_HOLIDAY",
   //---    "closed_exchanges":["NSE","BSE","NFO","BFO","CDS","BCD"],
   //---    "open_exchanges":[{"exchange":"MCX","start_time":1741624200000,
   //---    "end_time":1741677900000}]}, ...]}
   //--- Times are epoch milliseconds.
   OAJson           *holidays(const int year = 0);

   //--- timings(): market timings of every exchange for one date.
   //--- date: "YYYY-MM-DD" (2020-01-01 to 2050-12-31); "" (default) sends
   //---       today's local date, as Python does.
   //--- POST /api/v1/market/timings  {"apikey":"...","date":"2025-12-19"}
   //--- Response (epoch milliseconds; a full holiday returns "data":[]):
   //---   {"status":"success","data":[{"exchange":"NSE","start_time":1766115900000,
   //---    "end_time":1766138400000},{"exchange":"BSE","start_time":1766115900000,
   //---    "end_time":1766138400000}, ...,{"exchange":"CRYPTO",
   //---    "start_time":1766082600000,"end_time":1766168999000}]}
   OAJson           *timings(const string date = "");

   //--- sipfrequencies(): the SIP schedules the backtester accepts. No API key
   //--- is needed or sent.
   //--- API-only: not in the Python SDK.
   //--- GET /api/v1/sip/frequencies
   //--- Response (shape from the server; the docs list the four values):
   //---   {"status":"success","data":[{"value":"monthly","label":"Monthly"},
   //---    {"value":"fortnightly","label":"Fortnightly"},
   //---    {"value":"weekly","label":"Weekly"},
   //---    {"value":"quarterly","label":"Quarterly"}]}
   OAJson           *sipfrequencies(void);

   //--- sipbacktest(): backtest a systematic investment plan on history and
   //--- compare it with a lumpsum over the same window. Never places orders.
   //--- symbol:            instrument, 1 to 64 characters.
   //--- exchange:          "NSE" or "BSE" ("" sends nothing: server default NSE).
   //--- start_date:        "YYYY-MM-DD".
   //--- end_date:          "YYYY-MM-DD" (span at most 30 years).
   //--- amount:            installment amount, 1 to 10,000,000.
   //--- frequency:         "monthly", "fortnightly", "weekly" or "quarterly".
   //--- day_of_month:      installment day, 1 to 28.
   //--- step_up_percent:   annual increase of the installment, 0 to 100.
   //--- cost_model:        "indian_equity" or "flat_bps".
   //--- cost_exchange:     "NSE" or "BSE", whose charge schedule applies.
   //--- brokerage_percent: percentage points, 0 to 5.
   //--- brokerage_flat:    flat brokerage per order, 0 to 10,000.
   //--- charges:           optional charge overrides object (portfolio format,
   //---                    e.g. {"stt":{"rate":0.001}}); NULL omits it.
   //--- gst_rate:          GST rate 0 to 1; EMPTY_VALUE (default) omits it
   //---                    (built-in rate).
   //--- cost_bps:          basis points for "flat_bps", 0 to 1000.
   //--- slippage:          fraction, 0 to 0.1.
   //--- benchmark:         index symbol to compare against ("" for none).
   //--- benchmark_exchange: "NSE_INDEX", "BSE_INDEX" or "GLOBAL_INDEX".
   //--- source:            "db" (local Historify data) or "api" (broker history,
   //---                    needs a broker session).
   //--- include_grids:     include the start-date sensitivity grids.
   //--- Strings equal to "" and numbers equal to EMPTY_VALUE are not sent.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/sip/backtest  {"apikey":"...","symbol":"RELIANCE",
   //---   "exchange":"NSE","start_date":"2020-01-01","end_date":"2025-01-01",
   //---   "amount":10000,"frequency":"monthly","day_of_month":1,
   //---   "step_up_percent":10,"benchmark":"NIFTY","benchmark_exchange":"NSE_INDEX"}
   //--- Response (the docs give no example; keys from the server):
   //---   {"status":"success","request":{...},"headline":{...},"underwater":...,
   //---    "drawdown":...,"yearly":...,"monthly_heatmap":...,"lumpsum":...,
   //---    "charges":{"total":..,"per_installment":..,"drag":..,"breakdown":..,
   //---    "model":"indian_equity","exchange":"NSE"},"frequency_comparison":...,
   //---    "curves":{"value":[{"date":"2020-01-01","value":10000.0}, ...],
   //---    "invested":[...]},"installments":[{"requested":"2020-01-01",
   //---    "executed":"2020-01-01","amount":10000.0}, ...],"warnings":[...]}
   //---   plus "rolling_xirr", "start_date_heatmap", "crisis" and
   //---   "sip_date_heatmap" with include_grids, and "benchmark" with a benchmark.
   OAJson           *sipbacktest(const string symbol, const string exchange, const string start_date,
                                  const string end_date, const double amount,
                                  const string frequency = "monthly", const int day_of_month = 1,
                                  const double step_up_percent = 0,
                                  const string cost_model = "indian_equity",
                                  const string cost_exchange = "NSE",
                                  const double brokerage_percent = 0, const double brokerage_flat = 0,
                                  const OAJson *charges = NULL, const double gst_rate = EMPTY_VALUE,
                                  const double cost_bps = 0, const double slippage = 0,
                                  const string benchmark = "",
                                  const string benchmark_exchange = "NSE_INDEX",
                                  const string source = "db", const bool include_grids = true);

   //--- portfoliobenchmarks(): index symbols usable as a portfolio benchmark,
   //--- read from the downloaded instrument master (varies by broker).
   //--- API-only: not in the Python SDK.
   //--- GET /api/v1/portfolio/benchmarks?apikey=...
   //--- Response:
   //---   {"status":"success","data":[{"symbol":"NIFTY","exchange":"NSE_INDEX",
   //---    "name":"Nifty 50"}]}
   OAJson           *portfoliobenchmarks(void);

   //--- portfoliobacktest(): backtest a weighted portfolio and return the full
   //--- analysis. Read-only, never places orders.
   //--- holdings:          JSON array of 1 to 50 unique {"symbol":"INFY",
   //---                    "exchange":"NSE","weight":40}; exchange optional
   //---                    ("NSE" or "BSE"); weights are normalized by ratio.
   //--- start_date, end_date: date strings, e.g. "2021-01-01".
   //--- benchmark:         index symbol ("" for none).
   //--- benchmark_exchange: "NSE_INDEX", "BSE_INDEX" or "GLOBAL_INDEX".
   //--- rebalance:         "never", "monthly", "quarterly" or "yearly".
   //--- drift_band:        fraction 0 to 0.99 that forces a rebalance.
   //--- cost_model:        "indian_equity" or "flat_bps".
   //--- brokerage_pct:     brokerage as a fraction, 0 to 0.05.
   //--- cost_exchange:     "NSE" or "BSE".
   //--- charges:           optional per-charge overrides, e.g.
   //---                    {"brokerage":{"flat":10,"cap":20},"stt":{"rate":0.001}};
   //---                    NULL omits it.
   //--- gst_rate:          fraction 0 to 1; EMPTY_VALUE (default) omits it.
   //--- cost_bps:          0 to 1000 basis points.
   //--- slippage:          fraction 0 to 0.1.
   //--- initial_capital:   at least 1.
   //--- risk_free_rate:    fraction 0 to 0.5.
   //--- source:            "db" (Historify) or "api" (broker history).
   //--- Strings equal to "" and numbers equal to EMPTY_VALUE are not sent.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/portfolio/backtest  {"apikey":"...","holdings":[
   //---   {"symbol":"INFY","exchange":"NSE","weight":40},{"symbol":"HDFCBANK",
   //---   "exchange":"NSE","weight":60}],"start_date":"2021-01-01",
   //---   "end_date":"2026-01-01","benchmark":"NIFTY","benchmark_exchange":"NSE_INDEX",
   //---   "rebalance":"quarterly","drift_band":0.05,"cost_model":"indian_equity",
   //---   "cost_exchange":"NSE","slippage":0.0005,"initial_capital":100000,
   //---   "risk_free_rate":0.06,"source":"db"}
   //--- Response: the analysis fields at the top level (not under "data"):
   //---   "meta" (with total_return_basis "price" and data_warnings), equity,
   //---   benchmark, metrics, holding contributions, correlations,
   //---   diversification, allocation, costs, rebalancing, walk-forward, Monte
   //---   Carlo, crisis, health and insight sections. The docs give no example.
   OAJson           *portfoliobacktest(OAJson &holdings, const string start_date, const string end_date,
                                        const string benchmark = "",
                                        const string benchmark_exchange = "NSE_INDEX",
                                        const string rebalance = "never", const double drift_band = 0,
                                        const string cost_model = "indian_equity",
                                        const double brokerage_pct = 0,
                                        const string cost_exchange = "NSE",
                                        const OAJson *charges = NULL,
                                        const double gst_rate = EMPTY_VALUE,
                                        const double cost_bps = 0, const double slippage = 0,
                                        const double initial_capital = 100000,
                                        const double risk_free_rate = 0, const string source = "db");

   //--- portfoliotearsheet(): the same request as portfoliobacktest, answered
   //--- with a self-contained HTML tearsheet (Content-Disposition attachment
   //--- "portfolio-tearsheet.html"). The HTML is returned as
   //---   {"status":"success","data":"<!DOCTYPE html>..."}
   //--- (also in last_raw()); errors come back as JSON as usual. Save it with
   //--- FileOpen/FileWriteString. Limited to 5 requests per minute.
   //--- Parameters: as portfoliobacktest.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/portfolio/tearsheet  (same body as /portfolio/backtest)
   OAJson           *portfoliotearsheet(OAJson &holdings, const string start_date, const string end_date,
                                         const string benchmark = "",
                                         const string benchmark_exchange = "NSE_INDEX",
                                         const string rebalance = "never", const double drift_band = 0,
                                         const string cost_model = "indian_equity",
                                         const double brokerage_pct = 0,
                                         const string cost_exchange = "NSE",
                                         const OAJson *charges = NULL,
                                         const double gst_rate = EMPTY_VALUE,
                                         const double cost_bps = 0, const double slippage = 0,
                                         const double initial_capital = 100000,
                                         const double risk_free_rate = 0, const string source = "db");

   //--- portfolioholdings(): analyse the holdings actually held at the broker
   //--- (needs an active broker session) as a historical scenario of today's
   //--- allocation.
   //--- lookback_days:     history window, 60 to 3650.
   //--- benchmark:         index symbol (default "NIFTY"); "" sends JSON null,
   //---                    meaning no benchmark.
   //--- benchmark_exchange: "NSE_INDEX", "BSE_INDEX" or "GLOBAL_INDEX".
   //--- risk_free_rate:    fraction 0 to 0.5.
   //--- source:            "db" or "api" (where the price history comes from).
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/portfolio/holdings  {"apikey":"...","lookback_days":365,
   //---   "benchmark":"NIFTY","benchmark_exchange":"NSE_INDEX",
   //---   "risk_free_rate":0.06,"source":"db"}
   //--- Response: a current-holdings summary and analysis (the docs give no
   //--- example). 403 without a broker session, 422 without usable holdings.
   OAJson           *portfolioholdings(const int lookback_days = 365, const string benchmark = "NIFTY",
                                        const string benchmark_exchange = "NSE_INDEX",
                                        const double risk_free_rate = 0, const string source = "db");

   //--- sectorrotationoptions(): benchmarks, timeframes, exchanges and sectors
   //--- the rotation map supports. No API key is needed or sent.
   //--- API-only: not in the Python SDK.
   //--- GET /api/v1/sectorrotation/options
   //--- Response:
   //---   {"status":"success","data":{"benchmarks":[{"symbol":"NIFTY",
   //---    "exchange":"NSE_INDEX","label":"..."}, ...],"timeframes":["daily",
   //---    "weekly"],"exchanges":[...],"max_instruments":40,"sectors":[...],
   //---    "optional_sectors":[...],"max_tail":30}}
   OAJson           *sectorrotationoptions(void);

   //--- sectorrotation(): relative rotation map (ratio, momentum, quadrant,
   //--- run length and trail) of sectors or symbols against a benchmark.
   //--- benchmark:   "NIFTY", "NIFTY500", "BANKNIFTY", "SENSEX", "NIFTYNXT50",
   //---              "MIDCPNIFTY" or "FINNIFTY" (its exchange is implied).
   //--- timeframe:   "daily" or "weekly".
   //--- source:      "db" (Historify) or "api" (broker history).
   //--- Without instruments the default NSE sector set is mapped; the
   //--- overload below sends a list.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/sectorrotation  {"apikey":"...","benchmark":"NIFTY",
   //---   "timeframe":"daily","source":"db"}
   //--- Response:
   //---   {"status":"success","data":{"benchmark":"NIFTY",
   //---    "benchmark_exchange":"NSE_INDEX","benchmark_label":"...",
   //---    "timeframe":"daily","source":"db","as_of":"...","max_tail":30,
   //---    "instruments":[...],"unavailable":[...]}}
   //--- Check "unavailable" even on success; 422 when nothing can be placed.
   OAJson           *sectorrotation(const string benchmark = "NIFTY", const string timeframe = "daily",
                                     const string source = "db");

   //--- sectorrotation(benchmark, timeframe, source, instruments): the same map
   //--- for a list of symbols.
   //--- instruments: JSON array of up to 40 {"symbol":"NIFTYIT",
   //---              "exchange":"NSE_INDEX","label":"IT"}; exchange is NSE, BSE,
   //---              NSE_INDEX, BSE_INDEX, MCX_INDEX or GLOBAL_INDEX; label is
   //---              optional. An empty array maps the default sector set.
   //--- API-only: not in the Python SDK.
   //--- POST /api/v1/sectorrotation  {"apikey":"...","benchmark":"NIFTY",
   //---   "timeframe":"daily","source":"db","instruments":[{"symbol":"NIFTYIT",
   //---   "exchange":"NSE_INDEX","label":"IT"},{"symbol":"RELIANCE","exchange":"NSE"}]}
   //--- Response: as above.
   //--- Example:
   //---   OAJson list;
   //---   list.Add().SetString("symbol", "NIFTYIT").SetString("exchange", "NSE_INDEX")
   //---       .SetString("label", "IT");
   //---   client.sectorrotation("NIFTY", "daily", "db", list);
   OAJson           *sectorrotation(const string benchmark, const string timeframe,
                                     const string source, OAJson &instruments);
  };

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
//--- sets a string member unless it is "" (Python None)
void _oautil_str(OAJson &payload, const string key, const string value)
  {
   if(value != "")
      payload.SetString(key, value);
  }

//--- sets a number member unless it is EMPTY_VALUE (Python None)
void _oautil_num(OAJson &payload, const string key, const double value)
  {
   if(value != EMPTY_VALUE)
      payload.SetDouble(key, value);
  }

//+------------------------------------------------------------------+
//| holidays / timings                                               |
//+------------------------------------------------------------------+
OAJson *OAUtilitiesAPI::holidays(const int year)
  {
   OAJson payload;
   if(year != 0)
      payload.SetInt("year", year);
   return _post("market/holidays", payload);
  }

OAJson *OAUtilitiesAPI::timings(const string date)
  {
   string day = date;
   if(day == "")
     {
      //--- Python: datetime.now().strftime("%Y-%m-%d")
      day = TimeToString(TimeLocal(), TIME_DATE);
      StringReplace(day, ".", "-");
     }
   OAJson payload;
   payload.SetString("date", day);
   return _post("market/timings", payload);
  }

//+------------------------------------------------------------------+
//| API-only: SIP backtester                                         |
//+------------------------------------------------------------------+
OAJson *OAUtilitiesAPI::sipfrequencies(void)
  {
   return _get("sip/frequencies", "", false);
  }

OAJson *OAUtilitiesAPI::sipbacktest(const string symbol, const string exchange, const string start_date,
                                    const string end_date, const double amount,
                                    const string frequency, const int day_of_month,
                                    const double step_up_percent, const string cost_model,
                                    const string cost_exchange, const double brokerage_percent,
                                    const double brokerage_flat, const OAJson *charges,
                                    const double gst_rate, const double cost_bps,
                                    const double slippage, const string benchmark,
                                    const string benchmark_exchange, const string source,
                                    const bool include_grids)
  {
   OAJson payload;
   _oautil_str(payload, "symbol", symbol);
   _oautil_str(payload, "exchange", exchange);
   _oautil_str(payload, "start_date", start_date);
   _oautil_str(payload, "end_date", end_date);
   _oautil_num(payload, "amount", amount);
   _oautil_str(payload, "frequency", frequency);
   payload.SetInt("day_of_month", day_of_month);
   _oautil_num(payload, "step_up_percent", step_up_percent);
   _oautil_str(payload, "cost_model", cost_model);
   _oautil_str(payload, "cost_exchange", cost_exchange);
   _oautil_num(payload, "brokerage_percent", brokerage_percent);
   _oautil_num(payload, "brokerage_flat", brokerage_flat);
   if(charges != NULL)
      payload.SetJson("charges", charges);
   _oautil_num(payload, "gst_rate", gst_rate);
   _oautil_num(payload, "cost_bps", cost_bps);
   _oautil_num(payload, "slippage", slippage);
   _oautil_str(payload, "benchmark", benchmark);
   _oautil_str(payload, "benchmark_exchange", benchmark_exchange);
   _oautil_str(payload, "source", source);
   payload.SetBool("include_grids", include_grids);
   return _post("sip/backtest", payload);
  }

//+------------------------------------------------------------------+
//| API-only: portfolio analytics                                    |
//+------------------------------------------------------------------+
OAJson *OAUtilitiesAPI::portfoliobenchmarks(void)
  {
   return _get("portfolio/benchmarks");
  }

void OAUtilitiesAPI::_portfolio_fill(OAJson &payload, OAJson &holdings, const string start_date,
                                     const string end_date, const string benchmark,
                                     const string benchmark_exchange, const string rebalance,
                                     const double drift_band, const string cost_model,
                                     const double brokerage_pct, const string cost_exchange,
                                     const OAJson *charges, const double gst_rate,
                                     const double cost_bps, const double slippage,
                                     const double initial_capital, const double risk_free_rate,
                                     const string source)
  {
   payload.SetJson("holdings", holdings);
   _oautil_str(payload, "start_date", start_date);
   _oautil_str(payload, "end_date", end_date);
   _oautil_str(payload, "benchmark", benchmark);
   _oautil_str(payload, "benchmark_exchange", benchmark_exchange);
   _oautil_str(payload, "rebalance", rebalance);
   _oautil_num(payload, "drift_band", drift_band);
   _oautil_str(payload, "cost_model", cost_model);
   _oautil_num(payload, "brokerage_pct", brokerage_pct);
   _oautil_str(payload, "cost_exchange", cost_exchange);
   if(charges != NULL)
      payload.SetJson("charges", charges);
   _oautil_num(payload, "gst_rate", gst_rate);
   _oautil_num(payload, "cost_bps", cost_bps);
   _oautil_num(payload, "slippage", slippage);
   _oautil_num(payload, "initial_capital", initial_capital);
   _oautil_num(payload, "risk_free_rate", risk_free_rate);
   _oautil_str(payload, "source", source);
  }

OAJson *OAUtilitiesAPI::portfoliobacktest(OAJson &holdings, const string start_date, const string end_date,
                                          const string benchmark, const string benchmark_exchange,
                                          const string rebalance, const double drift_band,
                                          const string cost_model, const double brokerage_pct,
                                          const string cost_exchange, const OAJson *charges,
                                          const double gst_rate, const double cost_bps,
                                          const double slippage, const double initial_capital,
                                          const double risk_free_rate, const string source)
  {
   OAJson payload;
   _portfolio_fill(payload, holdings, start_date, end_date, benchmark, benchmark_exchange, rebalance,
                   drift_band, cost_model, brokerage_pct, cost_exchange, charges, gst_rate, cost_bps,
                   slippage, initial_capital, risk_free_rate, source);
   return _post("portfolio/backtest", payload);
  }

OAJson *OAUtilitiesAPI::portfoliotearsheet(OAJson &holdings, const string start_date, const string end_date,
                                           const string benchmark, const string benchmark_exchange,
                                           const string rebalance, const double drift_band,
                                           const string cost_model, const double brokerage_pct,
                                           const string cost_exchange, const OAJson *charges,
                                           const double gst_rate, const double cost_bps,
                                           const double slippage, const double initial_capital,
                                           const double risk_free_rate, const string source)
  {
   OAJson payload;
   payload.SetString("apikey", m_api_key);
   _portfolio_fill(payload, holdings, start_date, end_date, benchmark, benchmark_exchange, rebalance,
                   drift_band, cost_model, brokerage_pct, cost_exchange, charges, gst_rate, cost_bps,
                   slippage, initial_capital, risk_free_rate, source);
   //--- the success body is HTML, not JSON: text_ok wraps it as
   //--- {"status":"success","data":"<html>"}
   return _request("POST", "portfolio/tearsheet", "", payload.ToString(), "application/json", true);
  }

OAJson *OAUtilitiesAPI::portfolioholdings(const int lookback_days, const string benchmark,
                                          const string benchmark_exchange, const double risk_free_rate,
                                          const string source)
  {
   OAJson payload;
   payload.SetInt("lookback_days", lookback_days);
   //--- the server default is NIFTY, so "" is sent as null (no benchmark)
   if(benchmark != "")
      payload.SetString("benchmark", benchmark);
   else
      payload.SetNull("benchmark");
   _oautil_str(payload, "benchmark_exchange", benchmark_exchange);
   _oautil_num(payload, "risk_free_rate", risk_free_rate);
   _oautil_str(payload, "source", source);
   return _post("portfolio/holdings", payload);
  }

//+------------------------------------------------------------------+
//| API-only: sector rotation                                        |
//+------------------------------------------------------------------+
OAJson *OAUtilitiesAPI::sectorrotationoptions(void)
  {
   return _get("sectorrotation/options", "", false);
  }

OAJson *OAUtilitiesAPI::sectorrotation(const string benchmark, const string timeframe,
                                       const string source)
  {
   OAJson payload;
   _oautil_str(payload, "benchmark", benchmark);
   _oautil_str(payload, "timeframe", timeframe);
   _oautil_str(payload, "source", source);
   return _post("sectorrotation", payload);
  }

OAJson *OAUtilitiesAPI::sectorrotation(const string benchmark, const string timeframe,
                                       const string source, OAJson &instruments)
  {
   OAJson payload;
   _oautil_str(payload, "benchmark", benchmark);
   _oautil_str(payload, "timeframe", timeframe);
   _oautil_str(payload, "source", source);
   payload.SetJson("instruments", instruments);
   return _post("sectorrotation", payload);
  }

#endif // OPENALGO_UTILITIES_MQH
//+------------------------------------------------------------------+
