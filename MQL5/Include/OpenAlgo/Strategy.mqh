//+------------------------------------------------------------------+
//|                                                     Strategy.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAStrategy: sends signals to an OpenAlgo strategy through its    |
//| public webhook. Mirrors the Python SDK Strategy class            |
//| (openalgo/strategy.py), renamed because Expert Advisors commonly |
//| declare "input string Strategy".                                 |
//|                                                                  |
//| It posts to POST <host>/strategy/webhook/<token>, which is not   |
//| under /api/v1 and takes no API key: the token in the URL is the  |
//| whole credential, so treat it like a password. The token is      |
//| shown once in the browser when the strategy is created or its    |
//| token rotated; no endpoint returns it. It is never printed here. |
//|                                                                  |
//| Two vocabularies, and each strategy kind refuses the other's:    |
//| - batch: start(mode) and stop(). A multi-leg spread entered and  |
//|   exited as a unit.                                              |
//| - signal: long_entry, long_exit, short_entry, short_exit. One    |
//|   alert moves one leg; the first signal after the session        |
//|   boundary opens the run and there is no mode.                   |
//|                                                                  |
//| Usage:                                                           |
//|   OAStrategy strat("http://127.0.0.1:5000", "", "oaws_...");     |
//|   OAJson *r = strat.long_entry(1);                               |
//|   Print(r.Str("result"));                                        |
//|                                                                  |
//| Every request method returns OAJson *: a pointer to the object-  |
//| owned last response. It is never NULL, must not be deleted, and  |
//| is overwritten by the next request. Keep a copy with             |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| Safety: requests are refused in the Strategy Tester and the      |
//| optimizer unless OPENALGO_ALLOW_IN_TESTER is defined before the  |
//| first include, as for the api class.                             |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_STRATEGY_MQH
#define OPENALGO_STRATEGY_MQH

#include "Core/Base.mqh"

// NOTE: Python raises ValueError from the constructor when no token is given.
// MQL5 has no exceptions: the error is printed once and every request then
// returns {"status":"error","message":<the Python text>,"error_type":"value_error"}
// without contacting the server.
// NOTE: Python webhook_token is keyword-only and wins over webhook_id when it
// is not None. Here both are positional and "" means None, so an empty
// webhook_token falls back to webhook_id.
// NOTE: Python None for leg_id is 0 here (leg ids start at 1); for symbol and
// exchange it is "". Both leave the field out of the payload.
// NOTE: Strategy.send reports a non-JSON body as "HTTP <code>: <text>" with
// error_type "http_error" even on HTTP 200 (unlike BaseAPI._post); that is
// mirrored here. A transport error that Python would raise (anything that is
// not an httpx timeout, connect or HTTP error) is returned as
// error_type "unknown_error", as in OABase.
// NOTE: the Python start() docstring calls the webhook mode "exact and
// case-sensitive on the server"; the webhook route actually trims and
// lower-cases action and mode (as webhook.md says). The /api/v1/strategy/start
// route is the exact one. mode is sent unchanged either way.
// NOTE: response(), last_status(), last_raw() and _init() are MQL5 additions
// matching OABase. Python's context-manager and __repr__ have no equivalent.

//+------------------------------------------------------------------+
//| OAStrategy                                                       |
//+------------------------------------------------------------------+
class OAStrategy
  {
protected:
   string            m_host_url;      // host with trailing '/' trimmed
   string            m_webhook_id;    // the webhook token (credential)
   string            m_webhook_url;   // host/strategy/webhook/<token>
   double            m_timeout;       // seconds
   OAJson            m_response;      // last response
   int               m_last_status;   // HTTP status, -1 transport failure, 0 none
   string            m_last_raw;      // raw body of the last response
   bool              m_closed;        // close() was called
   string            m_init_error;    // Python ValueError text when no token was given

   OAJson           *_error(const string message, const string error_type);
   string            _mask(const string text) const;
   int               _timeout_ms(void) const;

public:
   //--- Default constructor for use as a member; call _init() before sending.
                     OAStrategy(void);
   //--- Python Strategy(host_url, webhook_id=None, *, webhook_token=None, timeout=30.0)
   //---   host_url       OpenAlgo server URL, e.g. "http://127.0.0.1:5000"
   //---   webhook_id     the strategy's webhook token ("oaws_..."); the name
   //---                  is kept for backwards compatibility
   //---   webhook_token  the same value under its accurate name; wins over
   //---                  webhook_id when not ""
   //---   timeout        request timeout in seconds
                     OAStrategy(const string host_url, const string webhook_id = "",
                                const string webhook_token = "", const double timeout = 30.0);
                    ~OAStrategy(void) {}
   //--- Same as the parametric constructor, for an object built with the
   //--- default constructor.
   void              _init(const string host_url, const string webhook_id = "",
                           const string webhook_token = "", const double timeout = 30.0);

   //--- close: releases the client. Later requests fail with error_type
   //--- "unknown_error", as httpx does for a closed client.
   void              close(void) { m_closed = true; }

   //--- webhook_url: "<host>/strategy/webhook/<token>". It embeds the token,
   //--- so it is a credential: do not log it.
   string            webhook_url(void) const { return m_webhook_url; }

   //--- send: post a raw JSON payload to the webhook.
   //--- POST /strategy/webhook/<token>
   //---   payload  JSON object to send, e.g. {"action":"start","mode":"sandbox"}
   //--- Every documented outcome is returned, including rejections: the
   //--- "result" label is the contract. A non-200 reply keeps the server body
   //--- and adds "code". Only a transport failure or a non-JSON answer
   //--- produces a locally built error.
   //--- Response: {"status":"success","result":"ok","message":"Strategy start accepted",
   //---            "strategy_id":7,"run_id":42}
   //--- Result codes: ok (200), rejected_token (404), rejected_locked (403),
   //--- rejected_ip (403), rejected_payload (400), rejected_invalid_action (400),
   //--- rejected_live_disabled (403), rejected_dedupe (200),
   //--- rejected_cooling_off (409), rejected_engine_error (500), rate_limited (429).
   OAJson           *send(OAJson &payload);

   //--- start: start a batch strategy, entering every leg.
   //--- Sends {"action":"start","mode":mode}.
   //---   mode  "live" or "sandbox", sent as given (the webhook trims and
   //---         lower-cases it). Required; there is no default. "live" on a
   //---         strategy without live trading enabled answers 403
   //---         rejected_live_disabled.
   //--- Response: {"status":"success","result":"ok","message":"Strategy start accepted",
   //---            "strategy_id":7,"run_id":42}
   //--- Two identical starts within 60 seconds are one signal (rejected_dedupe,
   //--- a success); a start within 30 seconds of a stop answers 409
   //--- rejected_cooling_off.
   OAJson           *start(const string mode);

   //--- stop: stop a batch strategy, exiting every owned position at market.
   //--- Sends {"action":"stop"}.
   //--- Response: {"status":"success","result":"ok","message":"Strategy stop accepted",
   //---            "strategy_id":7,"run_id":42,"stop_pending":true,"exits":[{"leg_id":1,
   //---            "ok":true,"position_ref":"969bc536b1c14d15992f730c2c136d7a",
   //---            "exit_owner":"live","error":null}]}
   //--- stop_pending true: accepted, not yet confirmed flat.
   OAJson           *stop(void);

   //--- signal: send a signal-strategy action, naming the leg by id or by
   //--- symbol. Sends {"action":action[,"leg_id":..][,"symbol":..][,"exchange":..]}.
   //---   action    "long_entry", "long_exit", "short_entry" or "short_exit"
   //---   leg_id    configured leg id; wins over symbol/exchange (0 = not passed)
   //---   symbol    leg symbol, used when leg_id is absent ("" = not passed)
   //---   exchange  exchange for symbol ("" = not passed)
   //--- Docs request sample: {"action":"long_entry","leg_id":1}
   //--- Response (the docs show no signal response; fields per the docs,
   //--- message as the server writes it):
   //---   {"status":"success","result":"ok","message":"Signal accepted",
   //---    "strategy_id":7,"run_id":42}
   //--- A signal that changes nothing is a success with a note, e.g.
   //--- "Signal accepted (already_long)". A refused signal is a 400
   //--- rejected_invalid_action.
   OAJson           *signal(const string action, const long leg_id = 0, const string symbol = "",
                            const string exchange = "");
   //--- long_entry: open or reverse into a long on one leg. See signal().
   OAJson           *long_entry(const long leg_id = 0, const string symbol = "", const string exchange = "");
   //--- long_exit: close a long on one leg. See signal().
   OAJson           *long_exit(const long leg_id = 0, const string symbol = "", const string exchange = "");
   //--- short_entry: open or reverse into a short on one leg. See signal().
   OAJson           *short_entry(const long leg_id = 0, const string symbol = "", const string exchange = "");
   //--- short_exit: close a short on one leg. See signal().
   OAJson           *short_exit(const long leg_id = 0, const string symbol = "", const string exchange = "");

   //--- strategyorder: removed. The webhook it posted to no longer exists.
   //--- Python raises NotImplementedError; here nothing is sent and the
   //--- response is {"status":"error","message":<the Python text>,
   //--- "error_type":"not_implemented"}. Use start()/stop() for a batch
   //--- strategy, or long_entry()/long_exit()/short_entry()/short_exit() for a
   //--- signal strategy.
   OAJson           *strategyorder(const string symbol, const string action,
                                   const double position_size = EMPTY_VALUE);

   //--- last response, HTTP status (-1 transport failure, 0 none) and raw body
   OAJson           *response(void) { return GetPointer(m_response); }
   int               last_status(void) const { return m_last_status; }
   string            last_raw(void) const { return m_last_raw; }
  };

//+------------------------------------------------------------------+
//| Constructors                                                     |
//+------------------------------------------------------------------+
OAStrategy::OAStrategy(void)
  {
   m_host_url = "";
   m_webhook_id = "";
   m_webhook_url = "";
   m_timeout = 30.0;
   m_last_status = 0;
   m_last_raw = "";
   m_closed = false;
   m_init_error = "A webhook token is required. Pass webhook_token='oaws_...' - the "
                  "value shown once in the browser when the strategy was created or "
                  "its token rotated.";
  }

OAStrategy::OAStrategy(const string host_url, const string webhook_id, const string webhook_token,
                       const double timeout)
  {
   _init(host_url, webhook_id, webhook_token, timeout);
  }

//+------------------------------------------------------------------+
//| _init                                                            |
//+------------------------------------------------------------------+
void OAStrategy::_init(const string host_url, const string webhook_id, const string webhook_token,
                       const double timeout)
  {
   string token = (webhook_token != "") ? webhook_token : webhook_id;
   string h = host_url;
   while(StringLen(h) > 0 && StringGetCharacter(h, StringLen(h) - 1) == '/')
      h = StringSubstr(h, 0, StringLen(h) - 1);
   m_host_url = h;
   m_webhook_id = token;
   m_webhook_url = h + "/strategy/webhook/" + token;
   m_timeout = timeout;
   m_last_status = 0;
   m_last_raw = "";
   m_closed = false;
   m_response.Clear();
   m_init_error = "";
   if(token == "")
     {
      m_init_error = "A webhook token is required. Pass webhook_token='oaws_...' - the "
                     "value shown once in the browser when the strategy was created or "
                     "its token rotated.";
      Print("OpenAlgo: OAStrategy: ", m_init_error);
     }
  }

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
OAJson *OAStrategy::_error(const string message, const string error_type)
  {
   m_response.Clear();
   m_response.SetString("status", "error");
   m_response.SetString("message", message);
   if(error_type != "")
      m_response.SetString("error_type", error_type);
   return GetPointer(m_response);
  }

string OAStrategy::_mask(const string text) const
  {
   if(m_webhook_id == "")
      return text;
   string t = text;
   StringReplace(t, m_webhook_id, "***");
   return t;
  }

int OAStrategy::_timeout_ms(void) const
  {
   if(m_timeout <= 0.0 || m_timeout * 1000.0 >= 2147483647.0)
      return 2147483647;
   int ms = (int)MathRound(m_timeout * 1000.0);
   return (ms < 1) ? 1 : ms;
  }

//+------------------------------------------------------------------+
//| send: Python Strategy.send                                       |
//+------------------------------------------------------------------+
OAJson *OAStrategy::send(OAJson &payload)
  {
   m_response.Clear();
   m_last_status = 0;
   m_last_raw = "";
   if(m_init_error != "")
      return _error(m_init_error, "value_error");
#ifndef OPENALGO_ALLOW_IN_TESTER
   if(MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION))
      return _error("OpenAlgo requests are disabled in the Strategy Tester and optimizer, so a backtest "
                    "never reaches a live account. #define OPENALGO_ALLOW_IN_TESTER before including "
                    "OpenAlgo to allow them.", "tester_blocked");
#endif
   if(m_closed)
      return _error("An unexpected error occurred: Cannot send a request, as the client has been closed.",
                    "unknown_error");

   string text = "";
   string resp_headers = "";
   string err_msg = "";
   string err_type = "";
   int status = OAHttpRequest("POST", m_webhook_url, "Content-Type: application/json\r\n",
                              payload.ToString(), _timeout_ms(), text, resp_headers, err_msg, err_type);
   m_last_status = status;

   //--- transport failure: the same messages as Python
   if(status < 0)
     {
      string msg = "";
      if(err_type == "timeout_error")
         msg = "Request timed out. The server took too long to respond.";
      else
         if(err_type == "connection_error")
            msg = "Failed to connect to the server. Please check if the server is running.";
         else
            if(err_type == "http_error")
               msg = "HTTP error occurred: " + err_msg;
            else
               if(err_type == "permission_error")
                  msg = err_msg;
               else
                 {
                  err_type = "unknown_error";
                  msg = "An unexpected error occurred: " + err_msg;
                 }
      return _error(_mask(msg), err_type);
     }

   m_last_raw = text;

   //--- body is not JSON
   if(!m_response.Parse(text))
     {
      m_response.Clear();
      m_response.SetString("status", "error");
      m_response.SetString("message", "HTTP " + IntegerToString(status) + ": " + text);
      m_response.SetString("raw_response", text);
      m_response.SetInt("code", status);
      m_response.SetString("error_type", "http_error");
      return GetPointer(m_response);
     }

   //--- JSON that is not an object
   if(!m_response.IsObject())
     {
      OAJson raw;
      raw.Copy(m_response);
      m_response.Clear();
      m_response.SetString("status", "error");
      m_response.SetString("message", "Unexpected JSON response from server");
      m_response.SetJson("raw_response", raw);
      m_response.SetInt("code", status);
      m_response.SetString("error_type", "json_error");
      return GetPointer(m_response);
     }

   //--- non-200 JSON object: keep the server body, default status, add code
   if(status != 200)
     {
      if(!m_response.Has("status"))
         m_response.SetString("status", "error");
      m_response.SetInt("code", status);
     }
   return GetPointer(m_response);
  }

//+------------------------------------------------------------------+
//| Batch strategies                                                 |
//+------------------------------------------------------------------+
OAJson *OAStrategy::start(const string mode)
  {
   OAJson payload;
   payload.SetString("action", "start");
   payload.SetString("mode", mode);
   return send(payload);
  }

OAJson *OAStrategy::stop(void)
  {
   OAJson payload;
   payload.SetString("action", "stop");
   return send(payload);
  }

//+------------------------------------------------------------------+
//| Signal strategies                                                |
//+------------------------------------------------------------------+
OAJson *OAStrategy::signal(const string action, const long leg_id, const string symbol,
                           const string exchange)
  {
   OAJson payload;
   payload.SetString("action", action);
   if(leg_id != 0)
      payload.SetInt("leg_id", leg_id);
   if(symbol != "")
      payload.SetString("symbol", symbol);
   if(exchange != "")
      payload.SetString("exchange", exchange);
   return send(payload);
  }

OAJson *OAStrategy::long_entry(const long leg_id, const string symbol, const string exchange)
  {
   return signal("long_entry", leg_id, symbol, exchange);
  }

OAJson *OAStrategy::long_exit(const long leg_id, const string symbol, const string exchange)
  {
   return signal("long_exit", leg_id, symbol, exchange);
  }

OAJson *OAStrategy::short_entry(const long leg_id, const string symbol, const string exchange)
  {
   return signal("short_entry", leg_id, symbol, exchange);
  }

OAJson *OAStrategy::short_exit(const long leg_id, const string symbol, const string exchange)
  {
   return signal("short_exit", leg_id, symbol, exchange);
  }

//+------------------------------------------------------------------+
//| Removed                                                          |
//+------------------------------------------------------------------+
OAJson *OAStrategy::strategyorder(const string symbol, const string action, const double position_size)
  {
   m_last_status = 0;
   m_last_raw = "";
   return _error("Strategy.strategyorder() was removed: the webhook it posted to no longer "
                 "exists. Use start(mode)/stop() for a batch strategy, or long_entry()/"
                 "long_exit()/short_entry()/short_exit() for a signal strategy.", "not_implemented");
  }

#endif // OPENALGO_STRATEGY_MQH
//+------------------------------------------------------------------+
