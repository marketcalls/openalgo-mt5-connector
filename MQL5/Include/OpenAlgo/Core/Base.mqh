//+------------------------------------------------------------------+
//|                                                         Base.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OABase: mirrors the Python SDK BaseAPI (openalgo/base.py).       |
//|                                                                  |
//| Every request method returns OAJson *: a pointer to the client-  |
//| owned last response. It is never NULL, must not be deleted, and  |
//| is overwritten by the next request. Keep a copy with             |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| Safety: requests are refused in the Strategy Tester and the      |
//| optimizer unless OPENALGO_ALLOW_IN_TESTER is defined before the  |
//| first include. The API key is never printed.                     |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_CORE_BASE_MQH
#define OPENALGO_CORE_BASE_MQH

// NOTE: the Python mixins (orders.py, data.py, account.py, options.py,
// telegram.py, utilities.py, whatsapp.py) still carry older _make_request
// helpers that flatten a non-200 reply into "HTTP <code>: <text>" and turn a
// 200 {"status":"error"} into error_type "api_error". The design contract
// makes every MQL5 module use the newer BaseAPI._post semantics below (a
// non-200 JSON object is returned as sent, with "code" added), so a module
// response can differ from the matching Python mixin on error paths only.
// NOTE: Python builds base_url as f"{host}/api/{version}/" without trimming;
// here trailing slashes of host are trimmed so "http://host/" never yields
// "//api".
// NOTE: Python's verbose argument only drives the WebSocket feed. Here it also
// enables request logging (1: failures, 2: every request), key masked.

#define OPENALGO_MQL5_VERSION "1.0.0"

#include "Json.mqh"
#include "Http.mqh"

//+------------------------------------------------------------------+
//| OABase                                                           |
//+------------------------------------------------------------------+
class OABase
  {
protected:
   string            m_api_key;
   string            m_host;
   string            m_version;
   string            m_base_url;      // host (trailing '/' trimmed) + "/api/" + version + "/"
   double            m_timeout;       // seconds
   int               m_verbose;       // 0 silent, 1 failures, 2 every request
   OAJson            m_response;      // last response, returned by every request method
   int               m_last_status;   // HTTP status of the last request, -1 transport failure, 0 none
   string            m_last_raw;      // raw body text of the last response
   bool              m_closed;        // close() was called

public:
                     OABase(void);
                    ~OABase(void) {}

   //--- Python BaseAPI.__init__(api_key, host, version, timeout); verbose is the
   //--- api() verbose level, used here for request logging.
   void              _init(const string api_key, const string host = "http://127.0.0.1:5000",
                           const string version = "v1", const double timeout = 120.0,
                           const int verbose = 0);

   //--- POST payload as JSON to base_url + endpoint (Python BaseAPI._post).
   //--- "apikey" is added first when payload is a JSON object (or null) without
   //--- it; payload itself is not modified.
   OAJson           *_post(const string endpoint, const OAJson &payload);
   //--- GET base_url + endpoint with query (already URL-encoded, without "?";
   //--- build it with OAQueryAppend). When add_apikey is true and query has no
   //--- apikey parameter, "apikey=<key>" is put first. Same error semantics as
   //--- _post.
   OAJson           *_get(const string endpoint, const string query = "", const bool add_apikey = true);
   //--- Like _get for routes that may answer with text (CSV, plain text): a 200
   //--- body that is not a JSON object is returned as
   //--- {"status":"success","data":"<body text>"}.
   OAJson           *_get_text(const string endpoint, const string query = "", const bool add_apikey = true);
   //--- General request: method, endpoint, query (may be ""), body (may be ""),
   //--- content_type ("" sends no Content-Type header). text_ok as in _get_text.
   OAJson           *_request(const string method, const string endpoint, const string query,
                              const string body, const string content_type, const bool text_ok = false);
   //--- Replaces the last response with {"status":"error","message":message}
   //--- plus "error_type" when error_type is not "", and returns it. For
   //--- client-side validation errors in modules.
   OAJson           *_error(const string message, const string error_type = "");
   //--- Returns text with the API key replaced by "***".
   string            _mask(const string text) const;
   //--- Prints "OpenAlgo: <text>" (API key masked) when verbose >= level.
   void              _log(const int level, const string text) const;
   //--- Request timeout in milliseconds.
   int               _timeout_ms(void) const;

   //--- public surface
   //--- Raw escape hatch: POST any payload to any endpoint under base_url.
   OAJson           *post(const string endpoint, const OAJson &payload) { return _post(endpoint, payload); }
   OAJson           *response(void) { return GetPointer(m_response); }
   int               last_status(void) const { return m_last_status; }
   string            last_raw(void) const { return m_last_raw; }
   string            base_url(void) const { return m_base_url; }
   //--- Python close(): releases the HTTP client. Later requests fail with the
   //--- same unknown_error that httpx raises for a closed client.
   virtual void      close(void) { m_closed = true; }
  };

//+------------------------------------------------------------------+
//| Constructor                                                      |
//+------------------------------------------------------------------+
OABase::OABase(void)
  {
   _init("", "http://127.0.0.1:5000", "v1", 120.0, 0);
  }

//+------------------------------------------------------------------+
//| _init                                                            |
//+------------------------------------------------------------------+
void OABase::_init(const string api_key, const string host, const string version,
                   const double timeout, const int verbose)
  {
   m_api_key = api_key;
   m_host = host;
   m_version = version;
   m_timeout = timeout;
   m_verbose = verbose;
   m_last_status = 0;
   m_last_raw = "";
   m_closed = false;
   m_response.Clear();
   string h = host;
   StringTrimLeft(h);
   StringTrimRight(h);
   while(StringLen(h) > 0 && StringGetCharacter(h, StringLen(h) - 1) == '/')
      h = StringSubstr(h, 0, StringLen(h) - 1);
   m_base_url = h + "/api/" + version + "/";
  }

//+------------------------------------------------------------------+
//| Helpers                                                          |
//+------------------------------------------------------------------+
string OABase::_mask(const string text) const
  {
   if(m_api_key == "")
      return text;
   string t = text;
   StringReplace(t, m_api_key, "***");
   //--- the key as it appears in a query string and in a JSON body
   string enc = OAUrlEncode(m_api_key);
   if(enc != m_api_key)
      StringReplace(t, enc, "***");
   string quoted = OAJsonQuote(m_api_key);
   string json = StringSubstr(quoted, 1, StringLen(quoted) - 2);
   if(json != m_api_key && json != "")
      StringReplace(t, json, "***");
   return t;
  }

void OABase::_log(const int level, const string text) const
  {
   if(m_verbose >= level)
      Print("OpenAlgo: ", _mask(text));
  }

int OABase::_timeout_ms(void) const
  {
   if(m_timeout <= 0.0 || m_timeout * 1000.0 >= 2147483647.0)
      return 2147483647;
   int ms = (int)MathRound(m_timeout * 1000.0);
   return (ms < 1) ? 1 : ms;
  }

OAJson *OABase::_error(const string message, const string error_type)
  {
   m_response.Clear();
   m_response.SetString("status", "error");
   m_response.SetString("message", message);
   if(error_type != "")
      m_response.SetString("error_type", error_type);
   return GetPointer(m_response);
  }

//+------------------------------------------------------------------+
//| _request: transport plus Python BaseAPI._post response handling  |
//+------------------------------------------------------------------+
OAJson *OABase::_request(const string method, const string endpoint, const string query,
                         const string body, const string content_type, const bool text_ok)
  {
   m_response.Clear();
   m_last_status = 0;
   m_last_raw = "";
#ifndef OPENALGO_ALLOW_IN_TESTER
   if(MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION))
      return _error("OpenAlgo requests are disabled in the Strategy Tester and optimizer, so a backtest "
                    "never reaches a live account. #define OPENALGO_ALLOW_IN_TESTER before including "
                    "OpenAlgo to allow them.", "tester_blocked");
#endif
   if(m_closed)
      return _error("An unexpected error occurred: Cannot send a request, as the client has been closed.",
                    "unknown_error");

   string ep = endpoint;
   while(StringLen(ep) > 0 && StringGetCharacter(ep, 0) == '/')
      ep = StringSubstr(ep, 1);
   string url = m_base_url + ep;
   if(query != "")
      url += "?" + query;
   string headers = (content_type != "") ? "Content-Type: " + content_type + "\r\n" : "";

   if(m_verbose >= 2)
      _log(2, method + " " + url + ((body != "") ? " " + body : ""));

   string text = "";
   string resp_headers = "";
   string err_msg = "";
   string err_type = "";
   int status = OAHttpRequest(method, url, headers, body, _timeout_ms(), text, resp_headers, err_msg, err_type);
   m_last_status = status;

   //--- transport failure: the same messages as Python
   if(status < 0)
     {
      _log(1, method + " " + ep + " failed (" + err_type + "): " + err_msg);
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
   if(m_verbose >= 2)
      _log(2, "HTTP " + IntegerToString(status) + ", " + IntegerToString(StringLen(text)) + " chars");

   //--- body is not JSON
   if(!m_response.Parse(text))
     {
      m_response.Clear();
      if(text_ok && status == 200)
        {
         m_response.SetString("status", "success");
         m_response.SetString("data", text);
         return GetPointer(m_response);
        }
      m_response.SetString("status", "error");
      m_response.SetString("message", (status != 200) ? "HTTP " + IntegerToString(status) + ": " + text
                                                       : "Invalid JSON response from server");
      m_response.SetString("raw_response", text);
      m_response.SetInt("code", status);
      m_response.SetString("error_type", (status != 200) ? "http_error" : "json_error");
      return GetPointer(m_response);
     }

   //--- JSON that is not an object
   if(!m_response.IsObject())
     {
      if(text_ok && status == 200)
        {
         m_response.Clear();
         m_response.SetString("status", "success");
         m_response.SetString("data", text);
         return GetPointer(m_response);
        }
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
//| _post                                                            |
//+------------------------------------------------------------------+
OAJson *OABase::_post(const string endpoint, const OAJson &payload)
  {
   string body = "";
   if(payload.IsNull() || (payload.IsObject() && !payload.Has("apikey")))
     {
      //--- {"apikey":"...", <payload members>} without copying the payload
      body = "{\"apikey\":" + OAJsonQuote(m_api_key);
      if(payload.IsObject() && payload.Size() > 0)
        {
         string inner = payload.ToString();
         body += "," + StringSubstr(inner, 1);
        }
      else
         body += "}";
     }
   else
      body = payload.ToString();
   return _request("POST", endpoint, "", body, "application/json", false);
  }

//+------------------------------------------------------------------+
//| _get / _get_text                                                 |
//+------------------------------------------------------------------+
string _oa_query_with_key(const string query, const string api_key, const bool add_apikey)
  {
   if(!add_apikey)
      return query;
   if(StringFind(query, "apikey=") == 0 || StringFind(query, "&apikey=") >= 0)
      return query;
   string q = "apikey=" + OAUrlEncode(api_key);
   if(query != "")
      q += "&" + query;
   return q;
  }

OAJson *OABase::_get(const string endpoint, const string query, const bool add_apikey)
  {
   return _request("GET", endpoint, _oa_query_with_key(query, m_api_key, add_apikey), "", "", false);
  }

OAJson *OABase::_get_text(const string endpoint, const string query, const bool add_apikey)
  {
   return _request("GET", endpoint, _oa_query_with_key(query, m_api_key, add_apikey), "", "", true);
  }

#endif // OPENALGO_CORE_BASE_MQH
//+------------------------------------------------------------------+
