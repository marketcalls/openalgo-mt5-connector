//+------------------------------------------------------------------+
//|                                                  StrategyAPI.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAStrategyAPI: the API-key surface of the OpenAlgo /strategy     |
//| module (Strategy RMS). Mirrors the Python SDK StrategyAPI        |
//| (openalgo/strategy_api.py): same method names, parameter names   |
//| in the same order and the same JSON payload on the wire.         |
//|                                                                  |
//| Lifecycle plus reads only. Building or editing a strategy,       |
//| enabling live trading, rotating a webhook token and deleting     |
//| stay in the browser at /strategy.                                |
//|                                                                  |
//| Rules worth knowing:                                             |
//| 1. mode on strategystart is required and never defaulted, here   |
//|    or on the server.                                             |
//| 2. Live is opt-in per strategy: mode "live" answers 409 until    |
//|    the operator enables live trading on the strategy page.       |
//| 3. A strategy that is not yours answers 404, the same as one     |
//|    that does not exist.                                          |
//| 4. An accepted stop is not proof of flatness: read stop_pending  |
//|    and the per-leg outcomes.                                     |
//| 5. No endpoint returns a webhook token.                          |
//|                                                                  |
//| Every route is a POST under /api/v1/strategy/ with the ids in    |
//| the JSON body. Every method returns OAJson *: a pointer to the   |
//| client-owned last response. It is never NULL, must not be        |
//| deleted, and is overwritten by the next request. Keep a copy     |
//| with  OAJson keep; keep.Copy(r);                                 |
//| A non-200 reply keeps the server body (stop_pending, exits, a    |
//| per-field message object) and adds "code".                       |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_STRATEGYAPI_MQH
#define OPENALGO_STRATEGYAPI_MQH

#include "Core/Base.mqh"

#ifndef OA_PARENT_STRATEGYAPI
#define OA_PARENT_STRATEGYAPI OABase
#endif

// NOTE: ids (strategy_id, leg_id, run_id) are long so a value read with
// r.Int(...) passes without a conversion warning; limit is int. Python None
// for the optional integer filters run_id and limit is 0 here ("not passed"):
// the server requires both to be at least 1, so 0 can never be a valid value.
// An explicit 0 in Python reaches the server and is refused with 400; here it
// is left out and the server default applies.
// NOTE: Python None for the optional text filters (status, q, kind,
// severity) is "" here and leaves the field out.

//+------------------------------------------------------------------+
//| OAStrategyAPI                                                    |
//+------------------------------------------------------------------+
class OAStrategyAPI : public OA_PARENT_STRATEGYAPI
  {
protected:
   //--- Python _strategy_request: POST payload to strategy/<endpoint>
   OAJson           *_strategy_request(const string endpoint, const OAJson &payload);

public:
   //--- strategylist: the strategies this API key owns, newest first.
   //--- POST /api/v1/strategy/list
   //---   status  filter: "stopped", "running", "paused" or "errored"
   //---           ("" = no filter; anything else is a 400)
   //---   q       case-insensitive substring of the name, at most 100
   //---           characters ("" = no filter)
   //--- Response:
   //--- {"status":"success","data":[{"id":7,"name":"NIFTY Short Straddle",
   //---  "strategy_kind":"batch","strategy_type":"intraday","product":"NRML",
   //---  "pricetype":"MARKET","overall_sl_mtm":-5000.0,"overall_target_mtm":8000.0,
   //---  "live_enabled":false,"status":"running","current_run_id":42,
   //---  "created_at":"2026-08-30T03:50:11.402118+00:00",
   //---  "last_finalized_run":{"id":41,"pnl_realized":1250.0,
   //---  "stopped_at":"2026-08-29T09:40:11.482913+00:00"}}]}
   //--- The list omits legs; call strategystatus for one strategy's legs.
   OAJson           *strategylist(const string status = "", const string q = "");

   //--- strategystatus: one strategy's configuration, legs and current run.
   //--- POST /api/v1/strategy/status
   //---   strategy_id  positive strategy id
   //--- Response:
   //--- {"status":"success","data":{"id":7,"name":"NIFTY Short Straddle",
   //---  "strategy_kind":"batch","status":"running","current_run_id":42,
   //---  "legs":[{"id":1,"segment":"options","position":"S","lots":1,
   //---  "option_type":"CE","expiry":"weekly"}]},
   //---  "run":{"id":42,"mode":"sandbox","broker":"sandbox",
   //---  "started_at":"2026-08-30T03:50:11.402118+00:00","stopped_at":null,
   //---  "stop_requested_at":null,"stop_requested_reason":null,"pnl_realized":0.0,
   //---  "pnl_peak":4880.0,"pnl_trough":-1220.25,"resolved_expiries":{"1":"04-SEP-26"}}}
   //--- run is null when the strategy has no current run.
   OAJson           *strategystatus(const long strategy_id);

   //--- strategystart: start a run of a batch strategy; every leg's entry
   //--- order is placed.
   //--- POST /api/v1/strategy/start
   //---   strategy_id  positive strategy id
   //---   mode         "live" or "sandbox", exact and case-sensitive, sent as
   //---                given. Required: there is no default anywhere.
   //--- Response:
   //--- {"status":"success","run_id":42,"mode":"sandbox","legs":[{"leg_id":1,
   //---  "ok":true,"acknowledged":true,"symbol":"NIFTY04SEP2624500CE",
   //---  "broker_order_id":"26083004118201","error":null}]}
   //--- Partial success is a 200: check every legs[].ok. A second start while
   //--- running is a 409; a run whose entries were all rejected is a 400.
   OAJson           *strategystart(const long strategy_id, const string mode);

   //--- strategystop: stop the current run, exiting every owned position at
   //--- market. The run is resolved from the strategy.
   //--- POST /api/v1/strategy/stop
   //---   strategy_id  positive strategy id
   //--- Response:
   //--- {"status":"success","run_id":42,"stop_pending":true,"exits":[{"leg_id":1,
   //---  "ok":true,"position_ref":"969bc536b1c14d15992f730c2c136d7a",
   //---  "exit_owner":"live","error":null}]}
   //--- stop_pending true: exits accepted, run still open until fills prove it
   //--- flat. A 409 can also carry stop_pending and exits: retry the stop.
   OAJson           *strategystop(const long strategy_id);

   //--- strategycloseall: close every leg of the current run, recording an
   //--- operator close-all (close_all_manual event). Same mechanics as
   //--- strategystop.
   //--- POST /api/v1/strategy/close_all
   //---   strategy_id  positive strategy id
   //--- Response:
   //--- {"status":"success","run_id":42,"stop_pending":true,"exits":[{"leg_id":1,
   //---  "ok":true,"position_ref":"969bc536b1c14d15992f730c2c136d7a",
   //---  "exit_owner":"live","error":null}]}
   OAJson           *strategycloseall(const long strategy_id);

   //--- strategycloseleg: exit one leg of the current run at market; the run
   //--- continues with the other legs.
   //--- POST /api/v1/strategy/close_leg
   //---   strategy_id  positive strategy id
   //---   leg_id       the leg's configuration id (data.legs[].id from
   //---                strategystatus), not an order or run id
   //--- Response:
   //--- {"status":"success","run_id":42,"leg_id":2,"run_stopped":false,
   //---  "exits":[{"leg_id":2,"ok":true,"position_ref":"80bb5fc9333f4922a582229f06a0fe45",
   //---  "exit_owner":"live","error":null}]}
   //--- A leg_id that names no open leg is a 409.
   OAJson           *strategycloseleg(const long strategy_id, const long leg_id);

   //--- strategyruns: every activation of a strategy, newest first.
   //--- POST /api/v1/strategy/runs
   //---   strategy_id  positive strategy id
   //---   limit        runs to return, 1 to 500 (0 = not passed, server default 100)
   //--- Response:
   //--- {"status":"success","data":[{"id":42,"strategy_id":7,"mode":"sandbox",
   //---  "broker":"sandbox","started_at":"2026-08-30T03:50:11.402118+00:00",
   //---  "stopped_at":"2026-08-30T09:40:02.771905+00:00","stop_reason":"overall_target",
   //---  "stop_requested_at":null,"stop_requested_reason":null,"pnl_realized":3140.5,
   //---  "pnl_peak":4880.0,"pnl_trough":-1220.25,"trigger_source":"manual",
   //---  "resolved_expiries":{"1":"04-SEP-26"}}]}
   OAJson           *strategyruns(const long strategy_id, const int limit = 0);

   //--- strategyorders: every order the engine placed across a strategy's
   //--- runs, oldest first.
   //--- POST /api/v1/strategy/orders
   //---   strategy_id  positive strategy id
   //---   run_id       narrow to one run (0 = not passed, all runs)
   //--- Response:
   //--- {"status":"success","data":[{"id":318,"run_id":42,"leg_id":1,"kind":"entry",
   //---  "position_ref":"969bc536b1c14d15992f730c2c136d7a",
   //---  "broker_order_id":"26083004118201","symbol":"NIFTY04SEP2624500CE",
   //---  "exchange":"NFO","action":"SELL","qty":65,"product":"NRML",
   //---  "pricetype":"MARKET","price":0.0,"trigger_price":0.0,"status":"complete",
   //---  "placed_at":"2026-08-30T03:50:11.610224+00:00",
   //---  "filled_at":"2026-08-30T03:50:12.004881+00:00","avg_fill_price":142.35,
   //---  "filled_qty":65,"reject_reason":null}]}
   OAJson           *strategyorders(const long strategy_id, const long run_id = 0);

   //--- strategyevents: the risk-event audit trail, newest first.
   //--- POST /api/v1/strategy/events
   //---   strategy_id  positive strategy id
   //---   run_id       narrow to one run (0 = not passed); excludes
   //---                configuration events, which have run_id null
   //---   kind         exact event kind ("" = not passed)
   //---   severity     "info", "warn" or "critical" ("" = not passed)
   //---   limit        events to return, 1 to 1000 (0 = not passed, server default 500)
   //--- Response:
   //--- {"status":"success","data":[{"id":2041,"run_id":42,"strategy_id":7,
   //---  "ts":"2026-08-30T06:21:40.104112+00:00","kind":"run_stop_failed",
   //---  "severity":"critical","leg_id":null,
   //---  "message":"Stop requested but an owned position remains managed","payload":null}]}
   OAJson           *strategyevents(const long strategy_id, const long run_id = 0, const string kind = "",
                                    const string severity = "", const int limit = 0);
  };

//+------------------------------------------------------------------+
//| _strategy_request                                                |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::_strategy_request(const string endpoint, const OAJson &payload)
  {
   return _post("strategy/" + endpoint, payload);
  }

//+------------------------------------------------------------------+
//| strategylist                                                     |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::strategylist(const string status, const string q)
  {
   OAJson payload;
   payload.MakeObject();
   if(status != "")
      payload.SetString("status", status);
   if(q != "")
      payload.SetString("q", q);
   return _strategy_request("list", payload);
  }

//+------------------------------------------------------------------+
//| strategystatus                                                   |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::strategystatus(const long strategy_id)
  {
   OAJson payload;
   payload.SetInt("strategy_id", strategy_id);
   return _strategy_request("status", payload);
  }

//+------------------------------------------------------------------+
//| strategystart                                                    |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::strategystart(const long strategy_id, const string mode)
  {
   OAJson payload;
   payload.SetInt("strategy_id", strategy_id);
   //--- passed through exactly as given: a typo is refused by the server
   //--- rather than quietly read as sandbox
   payload.SetString("mode", mode);
   return _strategy_request("start", payload);
  }

//+------------------------------------------------------------------+
//| strategystop                                                     |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::strategystop(const long strategy_id)
  {
   OAJson payload;
   payload.SetInt("strategy_id", strategy_id);
   return _strategy_request("stop", payload);
  }

//+------------------------------------------------------------------+
//| strategycloseall                                                 |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::strategycloseall(const long strategy_id)
  {
   OAJson payload;
   payload.SetInt("strategy_id", strategy_id);
   return _strategy_request("close_all", payload);
  }

//+------------------------------------------------------------------+
//| strategycloseleg                                                 |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::strategycloseleg(const long strategy_id, const long leg_id)
  {
   OAJson payload;
   payload.SetInt("strategy_id", strategy_id);
   payload.SetInt("leg_id", leg_id);
   return _strategy_request("close_leg", payload);
  }

//+------------------------------------------------------------------+
//| strategyruns                                                     |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::strategyruns(const long strategy_id, const int limit)
  {
   OAJson payload;
   payload.SetInt("strategy_id", strategy_id);
   if(limit != 0)
      payload.SetInt("limit", (long)limit);
   return _strategy_request("runs", payload);
  }

//+------------------------------------------------------------------+
//| strategyorders                                                   |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::strategyorders(const long strategy_id, const long run_id)
  {
   OAJson payload;
   payload.SetInt("strategy_id", strategy_id);
   if(run_id != 0)
      payload.SetInt("run_id", run_id);
   return _strategy_request("orders", payload);
  }

//+------------------------------------------------------------------+
//| strategyevents                                                   |
//+------------------------------------------------------------------+
OAJson *OAStrategyAPI::strategyevents(const long strategy_id, const long run_id, const string kind,
                                      const string severity, const int limit)
  {
   OAJson payload;
   payload.SetInt("strategy_id", strategy_id);
   if(run_id != 0)
      payload.SetInt("run_id", run_id);
   if(kind != "")
      payload.SetString("kind", kind);
   if(severity != "")
      payload.SetString("severity", severity);
   if(limit != 0)
      payload.SetInt("limit", (long)limit);
   return _strategy_request("events", payload);
  }

#endif // OPENALGO_STRATEGYAPI_MQH
//+------------------------------------------------------------------+
