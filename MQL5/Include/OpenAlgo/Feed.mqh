//+------------------------------------------------------------------+
//|                                                         Feed.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAFeedAPI: the OpenAlgo WebSocket market data feed. Mirrors the  |
//| Python SDK FeedAPI (openalgo/feed.py and _feed_*.py): LTP, quote |
//| and depth streams, account order updates, the latest-value       |
//| caches, connection hooks and automatic reconnect with            |
//| subscription replay.                                             |
//|                                                                  |
//| MQL5 is single threaded, so nothing runs in the background as it |
//| does in Python. Call poll() (MQL5-only) regularly, for example   |
//| from OnTimer: it reads the socket, answers pings, runs the data  |
//| callbacks and hooks, updates the get_* caches and drives the     |
//| automatic reconnect. Data callbacks and hooks therefore run      |
//| inside poll() (and inside connect() and disconnect()).           |
//|                                                                  |
//| Requirements of the terminal:                                    |
//|  - The feed uses MQL5 sockets, which work only in Expert         |
//|    Advisors and scripts (not in indicators).                     |
//|  - The WebSocket host must be in Tools, Options, Expert          |
//|    Advisors, "Allow WebRequest for listed URL" (sockets use the  |
//|    same list as WebRequest).                                     |
//|  - In the Strategy Tester and the optimizer no connection is     |
//|    opened unless OPENALGO_ALLOW_IN_TESTER is defined before the  |
//|    first include.                                                |
//|                                                                  |
//| Example (Expert Advisor):                                        |
//|    #include <OpenAlgo/OpenAlgo.mqh>                              |
//|    api client("your_api_key", "http://127.0.0.1:5000");          |
//|    void OnLtp(OAJson &data)                                      |
//|      {                                                           |
//|       Print(data.Str("symbol"), " ", data.Dbl("data.ltp"));      |
//|      }                                                           |
//|    int OnInit()                                                  |
//|      {                                                           |
//|       client.connect();                                          |
//|       OAJson instruments;                                        |
//|       instruments.Add().SetString("exchange", "NSE")             |
//|                        .SetString("symbol", "RELIANCE");         |
//|       client.subscribe_ltp(instruments, OnLtp);                  |
//|       EventSetMillisecondTimer(100);                             |
//|       return INIT_SUCCEEDED;                                     |
//|      }                                                           |
//|    void OnTimer() { client.poll(); }                             |
//|    void OnDeinit(const int reason)                               |
//|      {                                                           |
//|       EventKillTimer();                                          |
//|       client.disconnect();                                       |
//|      }                                                           |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_FEED_MQH
#define OPENALGO_FEED_MQH

#include "Core/Base.mqh"
#include "Core/WebSocket.mqh"

#ifndef OA_PARENT_FEEDAPI
#define OA_PARENT_FEEDAPI OABase
#endif

// NOTE: Python callbacks become MQL5 function pointers. A data callback
// receives its own copy of the update (editing it does not change the
// caches). MQL5 has no exceptions, so the on_error kinds "callback" and
// "hook" of the Python SDK never occur here; a runtime error inside a
// callback stops the MQL5 program, as any MQL5 runtime error does.
// NOTE: Python's on_error receives an exception object. Here the error is
// an OAJson: {"type": <Python exception class name>, "text": <str(error)>}
// and, for a FeedServerError, also "code" and "message".
// NOTE: Python hooks run on the WebSocket thread and the reconnect loop has
// a thread of its own. Here both run inside poll(); without poll() calls no
// data is read and no reconnect happens.
// NOTE: connect() blocks for at most 5 s (socket and handshake) plus 5 s
// (authentication), as Python's connect() waits. The reconnect attempts
// made by poll() block only for the socket and handshake part; the
// authentication reply is then awaited across later poll() calls.
// NOTE: an instruments argument that is a single JSON object (not an
// array) is taken as a list of one instrument. Python iterates a dict's
// keys and fails on them.

//--- Data callback of subscribe_ltp / subscribe_quote / subscribe_depth /
//--- subscribe_orders (Python on_data_received / on_order_update).
typedef void (*OAFeedCallback)(OAJson &data);
//--- Hook of on_connect / on_disconnect / on_reconnect: receives the event.
typedef void (*OAFeedHook)(OAJson &event);
//--- Hook of on_error: receives the error and its context.
typedef void (*OAFeedErrorHook)(OAJson &error, OAJson &context);

#define OA_FEED_DEFAULT_WS_PORT 8765      // Python _feed_url.DEFAULT_WS_PORT
#define OA_FEED_TLS_PATH        "/ws"     // Python _feed_url.TLS_PATH
#define OA_FEED_ORDER_HISTORY   500       // get_orders() keeps this many updates
#define OA_FEED_DEPTH_LEVEL     5         // depth level sent with every subscribe

//--- Where the connection stands (Python _feed_state.Phase).
enum ENUM_OAFEED_PHASE
  {
   OAFEED_IDLE = 0,      // no socket: never connected, between attempts, or dropped and not retried
   OAFEED_STOPPED,       // no socket, and disconnect() asked for none: attempts are refused
   OAFEED_CONNECTING,    // a socket is being opened
   OAFEED_OPEN,          // the socket is open and the API key was sent
   OAFEED_LIVE           // the server accepted the API key
  };

#define OAFEED_EV_CONNECT    0
#define OAFEED_EV_DISCONNECT 1
#define OAFEED_EV_RECONNECT  2
#define OAFEED_EV_ERROR      3

//+------------------------------------------------------------------+
//| Free helpers (internal)                                          |
//+------------------------------------------------------------------+
//--- Python str() of a JSON value: None, True/False, 1424.0, text.
string _oafeed_pystr(OAJson *v)
  {
   if(v == NULL)
      return "None";
   switch(v.Type())
     {
      case OAJSON_NULL:
         return "None";
      case OAJSON_BOOL:
         return v.Bool() ? "True" : "False";
      case OAJSON_STRING:
         return v.Str();
      case OAJSON_DOUBLE:
        {
         double d = v.Dbl();
         string s = OANumStr(d);
         if(MathIsValidNumber(d) && StringFind(s, ".") < 0 && StringFind(s, "e") < 0)
            s += ".0";
         return s;
        }
      default:
         break;
     }
   return v.Str();
  }

//--- Python truthiness of a JSON value.
bool _oafeed_truthy(OAJson *v)
  {
   if(v == NULL)
      return false;
   switch(v.Type())
     {
      case OAJSON_NULL:
         return false;
      case OAJSON_BOOL:
         return v.Bool();
      case OAJSON_INT:
         return v.Int() != 0;
      case OAJSON_DOUBLE:
         return v.Dbl() != 0.0;
      case OAJSON_STRING:
         return StringLen(v.Str()) > 0;
      default:
         break;
     }
   return v.Size() > 0;
  }

//--- True when v is the JSON string s.
bool _oafeed_is(OAJson *v, const string s)
  {
   return v != NULL && v.IsString() && v.Str() == s;
  }

//--- Python type name of a JSON value (for AttributeError texts).
string _oafeed_typename(OAJson *v)
  {
   switch(v.Type())
     {
      case OAJSON_NULL:
         return "NoneType";
      case OAJSON_BOOL:
         return "bool";
      case OAJSON_INT:
         return "int";
      case OAJSON_DOUBLE:
         return "float";
      case OAJSON_STRING:
         return "str";
      case OAJSON_ARRAY:
         return "list";
      default:
         break;
     }
   return "dict";
  }

//--- Left-justifies s to width (Python f"{s:<width}").
string _oafeed_ljust(const string s, const int width)
  {
   string out = s;
   int pad = width - StringLen(out);
   if(pad > 0)
     {
      string sp = "";
      StringInit(sp, pad, ' ');
      out += sp;
     }
   return out;
  }

//--- Last index of sub in text (Python str.rfind), -1 when absent.
int _oafeed_rfind(const string text, const string sub)
  {
   int n = StringLen(text);
   int m = StringLen(sub);
   if(m == 0)
      return n;
   for(int i = n - m; i >= 0; i--)
      if(StringSubstr(text, i, m) == sub)
         return i;
   return -1;
  }

//--- Substring that is "" whenever the range is empty (len < 0: to the end).
string _oafeed_sub(const string text, const int start, const int len = -1)
  {
   int n = StringLen(text);
   if(start < 0 || start >= n)
      return "";
   int count = (len < 0) ? n - start : MathMin(len, n - start);
   if(count <= 0)
      return "";
   return StringSubstr(text, start, count);
  }

//--- Python text.split(sep): one part more than separators, empty ones kept.
int _oafeed_split(const string text, const ushort sep, string &parts[])
  {
   ArrayResize(parts, 0);
   int n = StringLen(text);
   int count = 0;
   int start = 0;
   for(int i = 0; i <= n; i++)
     {
      if(i < n && StringGetCharacter(text, i) != sep)
         continue;
      ArrayResize(parts, count + 1, 16);
      parts[count] = _oafeed_sub(text, start, i - start);
      count++;
      start = i + 1;
     }
   return count;
  }

//--- Python ipaddress.IPv4Address(text) accepts text: four decimal octets,
//--- 0 to 255, no leading zeros.
bool _oafeed_ipv4_ok(const string text)
  {
   if(text == "" || StringFind(text, "/") >= 0)
      return false;
   string octets[];
   if(_oafeed_split(text, '.', octets) != 4)
      return false;
   for(int i = 0; i < 4; i++)
     {
      string o = octets[i];
      int n = StringLen(o);
      if(n == 0 || n > 3)
         return false;
      for(int k = 0; k < n; k++)
        {
         ushort c = StringGetCharacter(o, k);
         if(c < '0' || c > '9')
            return false;
        }
      if(n > 1 && StringGetCharacter(o, 0) == '0')
         return false;
      if(StringToInteger(o) > 255)
         return false;
     }
   return true;
  }

//--- Python ipaddress _parse_hextet: 1 to 4 hex digits.
bool _oafeed_hextet_ok(const string h)
  {
   int n = StringLen(h);
   if(n == 0 || n > 4)
      return false;
   for(int i = 0; i < n; i++)
     {
      ushort c = StringGetCharacter(h, i);
      if(!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')))
         return false;
     }
   return true;
  }

//--- Python ipaddress.IPv6Address(text) accepts text: the same checks
//--- (scope id, length, parts, IPv4 suffix, one "::").
bool _oafeed_ipv6_ok(const string text)
  {
   if(StringFind(text, "/") >= 0)
      return false;
   string addr = text;
   int pct = StringFind(text, "%");
   if(pct >= 0)
     {
      string scope = _oafeed_sub(text, pct + 1);
      if(scope == "" || StringFind(scope, "%") >= 0)
         return false;
      addr = _oafeed_sub(text, 0, pct);
     }
   int n = StringLen(addr);
   if(n == 0 || n > 45)
      return false;
   string parts[];
   int count = _oafeed_split(addr, ':', parts);
   if(count < 3)
      return false;
   if(StringFind(parts[count - 1], ".") >= 0)
     {
      //--- an IPv4 suffix stands for two hextets
      if(!_oafeed_ipv4_ok(parts[count - 1]))
         return false;
      parts[count - 1] = "0";
      ArrayResize(parts, count + 1);
      parts[count] = "0";
      count++;
     }
   if(count > 9)
      return false;
   int skip = -1;
   for(int i = 1; i < count - 1; i++)
     {
      if(parts[i] != "")
         continue;
      if(skip >= 0)
         return false;
      skip = i;
     }
   int hi = count;
   int lo = 0;
   if(skip >= 0)
     {
      hi = skip;
      lo = count - skip - 1;
      if(parts[0] == "")
        {
         hi--;
         if(hi != 0)
            return false;
        }
      if(parts[count - 1] == "")
        {
         lo--;
         if(lo != 0)
            return false;
        }
      if(8 - (hi + lo) < 1)
         return false;
     }
   else
      if(count != 8 || parts[0] == "" || parts[count - 1] == "")
         return false;
   for(int j = 0; j < hi; j++)
      if(!_oafeed_hextet_ok(parts[j]))
         return false;
   for(int k = count - lo; k < count; k++)
      if(!_oafeed_hextet_ok(parts[k]))
         return false;
   return true;
  }

//--- Python urllib _check_bracketed_host: "v<hex>.<text>", or an IPv6
//--- address (ipaddress.ip_address; an IPv4 address is refused in brackets).
bool _oafeed_valid_bracketed(const string h)
  {
   int n = StringLen(h);
   if(n > 0 && (StringGetCharacter(h, 0) == 'v' || StringGetCharacter(h, 0) == 'V'))
     {
      int dot = StringFind(h, ".");
      if(dot < 2 || dot >= n - 1)
         return false;
      for(int i = 1; i < dot; i++)
        {
         ushort c = StringGetCharacter(h, i);
         if(!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')))
            return false;
        }
      return true;
     }
   return _oafeed_ipv6_ok(h);
  }

//--- Python urllib _check_bracketed_netloc: nothing before the '[' of the
//--- host, only ":port" after its ']', and a valid bracketed host.
bool _oafeed_valid_bracketed_netloc(const string netloc)
  {
   string hp = netloc;
   int at = _oafeed_rfind(hp, "@");
   if(at >= 0)
      hp = _oafeed_sub(hp, at + 1);
   string hostname = "";
   int lb = StringFind(hp, "[");
   if(lb >= 0)
     {
      if(lb > 0)
         return false;
      string bracketed = _oafeed_sub(hp, 1);
      int rb = StringFind(bracketed, "]");
      string port = "";
      if(rb >= 0)
        {
         hostname = _oafeed_sub(bracketed, 0, rb);
         port = _oafeed_sub(bracketed, rb + 1);
        }
      else
         hostname = bracketed;
      if(port != "" && StringGetCharacter(port, 0) != ':')
         return false;
     }
   else
     {
      int c = StringFind(hp, ":");
      hostname = (c >= 0) ? _oafeed_sub(hp, 0, c) : hp;
     }
   return _oafeed_valid_bracketed(hostname);
  }

//--- Python _feed_url.derive_ws_url(host, ws_port): ws_port 0 means "not
//--- passed" (Python None).
//---  - http://<host>, or a host without a scheme: ws://<host>:<ws_port>
//---    (8765 unless ws_port is passed)
//---  - https://<host>: wss://<host>/ws
//---  - https://<host> with ws_port passed: ws://<host>:<ws_port>
//--- Only the hostname of host is used (its port and path belong to the
//--- REST API); its capitalisation is kept, an IPv6 literal gets brackets.
//--- Text that Python's urlsplit refuses (an unbalanced or an invalid
//--- bracketed host) is kept as it is: ws://<host>:<port>.
// NOTE: urlsplit's NFKC check of a non-ASCII network location is not
// reproduced (MetaTrader hosts are ASCII).
void OAFeedDeriveWsUrl(const string host, const int ws_port, string &ws_host, string &ws_url)
  {
   int port = (ws_port == 0) ? OA_FEED_DEFAULT_WS_PORT : ws_port;
   string text = (StringFind(host, "://") >= 0) ? host : "//" + host;
   //--- urlsplit drops leading C0 controls and spaces, and tabs and line
   //--- breaks anywhere
   int lead = 0;
   int tl = StringLen(text);
   while(lead < tl && StringGetCharacter(text, lead) <= ' ')
      lead++;
   text = _oafeed_sub(text, lead);
   StringReplace(text, "\t", "");
   StringReplace(text, "\r", "");
   StringReplace(text, "\n", "");
   //--- urlsplit: scheme
   string scheme = "";
   string rest = text;
   int colon = StringFind(text, ":");
   if(colon > 0)
     {
      bool ok = true;
      for(int i = 0; i < colon; i++)
        {
         ushort c = StringGetCharacter(text, i);
         bool alpha = ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'));
         bool other = ((c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.');
         if((i == 0 && !alpha) || (i > 0 && !alpha && !other))
           {
            ok = false;
            break;
           }
        }
      if(ok)
        {
         scheme = _oafeed_sub(text, 0, colon);
         StringToLower(scheme);
         rest = _oafeed_sub(text, colon + 1);
        }
     }
   //--- urlsplit: network location
   string netloc = "";
   if(_oafeed_sub(rest, 0, 2) == "//")
     {
      int rn = StringLen(rest);
      int end = rn;
      for(int j = 2; j < rn; j++)
        {
         ushort c = StringGetCharacter(rest, j);
         if(c == '/' || c == '?' || c == '#')
           {
            end = j;
            break;
           }
        }
      netloc = _oafeed_sub(rest, 2, end - 2);
     }
   //--- urlsplit raises ValueError here: the feed then keeps the text as it is
   bool open_br = (StringFind(netloc, "[") >= 0);
   bool close_br = (StringFind(netloc, "]") >= 0);
   if(open_br != close_br || (open_br && !_oafeed_valid_bracketed_netloc(netloc)))
     {
      ws_host = host;
      ws_url = "ws://" + host + ":" + IntegerToString(port);
      return;
     }
   //--- SplitResult.hostname
   string hostinfo = netloc;
   int at = _oafeed_rfind(hostinfo, "@");
   if(at >= 0)
      hostinfo = _oafeed_sub(hostinfo, at + 1);
   string hostname = "";
   int lb = StringFind(hostinfo, "[");
   if(lb >= 0)
     {
      string bracketed = _oafeed_sub(hostinfo, lb + 1);
      int rb = StringFind(bracketed, "]");
      hostname = (rb >= 0) ? _oafeed_sub(bracketed, 0, rb) : bracketed;
     }
   else
     {
      int hc = StringFind(hostinfo, ":");
      hostname = (hc >= 0) ? _oafeed_sub(hostinfo, 0, hc) : hostinfo;
     }
   //--- lower-cased, except an IPv6 zone id after '%'
   int pct = StringFind(hostname, "%");
   string head = (pct >= 0) ? _oafeed_sub(hostname, 0, pct) : hostname;
   StringToLower(head);
   hostname = head + ((pct >= 0) ? _oafeed_sub(hostname, pct) : "");
   //--- cut the same text out of netloc, keeping the caller's capitalisation;
   //--- when it is not found (a zone id with capitals) Python's slice is empty
   string lower_netloc = netloc;
   StringToLower(lower_netloc);
   int start = _oafeed_rfind(lower_netloc, hostname);
   ws_host = (start >= 0) ? _oafeed_sub(netloc, start, StringLen(hostname)) : "";
   if(StringFind(ws_host, ":") >= 0)
      ws_host = "[" + ws_host + "]";
   if(scheme == "https" && ws_port == 0)
      ws_url = "wss://" + ws_host + OA_FEED_TLS_PATH;
   else
      ws_url = "ws://" + ws_host + ":" + IntegerToString(port);
  }

//--- Removes every occurrence of cb from list. True when one was there.
bool _oafeed_remove_hook(OAFeedHook &list[], OAFeedHook cb)
  {
   int n = ArraySize(list);
   int k = 0;
   for(int i = 0; i < n; i++)
     {
      if(list[i] == cb)
         continue;
      list[k] = list[i];
      k++;
     }
   ArrayResize(list, k);
   return k != n;
  }

bool _oafeed_remove_error_hook(OAFeedErrorHook &list[], OAFeedErrorHook cb)
  {
   int n = ArraySize(list);
   int k = 0;
   for(int i = 0; i < n; i++)
     {
      if(list[i] == cb)
         continue;
      list[k] = list[i];
      k++;
     }
   ArrayResize(list, k);
   return k != n;
  }

void _oafeed_free(OAJson *p)
  {
   if(CheckPointer(p) == POINTER_DYNAMIC)
      delete p;
  }

//+------------------------------------------------------------------+
//| OAFeedAPI                                                        |
//+------------------------------------------------------------------+
class OAFeedAPI : public OA_PARENT_FEEDAPI
  {
protected:
   //--- configuration (Python ws_port, ws_host, ws_url, auto_reconnect)
   int               m_feed_ws_port;
   string            m_feed_ws_host;
   string            m_feed_ws_url;
   bool              m_feed_auto_reconnect;
   //--- waiting times in milliseconds (Python _feed_state.Timing)
   int               m_feed_t_connect;
   int               m_feed_t_authenticate;
   int               m_feed_t_disconnect;
   int               m_feed_t_replay_ack;
   int               m_feed_t_ping_interval;
   int               m_feed_t_ping_timeout;
   int               m_feed_backoff[];          // seconds before each reconnect attempt
   //--- connection state (Python Link)
   OAWebSocket       m_feed_ws;
   ENUM_OAFEED_PHASE m_feed_phase;
   long              m_feed_seq;
   bool              m_feed_restoring;
   ulong             m_feed_link_gen;           // grows with every state change
   OAJson            m_feed_transport_error;    // null when none
   //--- requested subscriptions: arrays of {"symbol":..,"exchange":..}
   OAJson            m_feed_subs_ltp;
   OAJson            m_feed_subs_quote;
   OAJson            m_feed_subs_depth;
   bool              m_feed_orders_subscribed;
   //--- data callbacks
   OAFeedCallback    m_feed_ltp_callback;
   OAFeedCallback    m_feed_quote_callback;
   OAFeedCallback    m_feed_depth_callback;
   OAFeedCallback    m_feed_order_callback;
   //--- latest values, keyed "EXCHANGE:SYMBOL"
   OAJson            m_feed_ltp_data;           // {"price":..,"timestamp":..}
   OAJson            m_feed_quotes_data;
   OAJson            m_feed_depth_data;
   OAJson            m_feed_order_data;         // order_update messages, oldest first
   //--- values returned by the get_* methods
   OAJson            m_feed_view_subscriptions;
   OAJson            m_feed_view_orders;
   OAJson            m_feed_view_ltp;
   OAJson            m_feed_view_quotes;
   OAJson            m_feed_view_depth;
   //--- hooks
   OAFeedHook        m_feed_hooks_connect[];
   OAFeedHook        m_feed_hooks_disconnect[];
   OAFeedHook        m_feed_hooks_reconnect[];
   OAFeedErrorHook   m_feed_hooks_error[];
   //--- queued hook events (Python HookRegistry)
   int               m_feed_q_event[];
   OAJson           *m_feed_q_a[];
   OAJson           *m_feed_q_b[];
   long              m_feed_q_gen[];            // -1: always current
   bool              m_feed_q_unheard[];        // log the error when nobody listens
   int               m_feed_q_head;
   bool              m_feed_delivering;
   //--- a replay that awaits the server's answers (Python PendingReplay)
   bool              m_feed_replay_active;
   OAJson            m_feed_replay_waiting;     // {"ltp":[..],"quote":[..],"depth":[..]}
   bool              m_feed_replay_orders_waiting;
   OAJson            m_feed_replay_accepted;
   OAJson            m_feed_replay_payload;
   long              m_feed_replay_gen;
   ulong             m_feed_replay_deadline;    // 0: none
   //--- reconnect loop (Python _reconnect_loop)
   bool              m_feed_rc_active;
   int               m_feed_rc_attempt;
   bool              m_feed_rc_awaiting_auth;
   ulong             m_feed_rc_next;
   ulong             m_feed_rc_auth_until;
   //--- poll() re-entrancy guard
   bool              m_feed_polling;

   //--- logging and errors
   void              _feed_log(const int level, const string category, const string message) const;
   void              _feed_log_error(OAJson &error, OAJson &context);
   void              _feed_server_error(OAJson &out, const string code, const string message);
   void              _feed_report(OAJson &error, const string line, OAJson &context);
   bool              _feed_blocked(void);
   long              _feed_now_ms(void) const;
   //--- hooks
   int               _feed_listener_count(const int event) const;
   void              _feed_post(const int event, OAJson *a, OAJson *b, const long gen, const bool unheard);
   void              _feed_drain(void);
   void              _feed_deliver(const int event, OAJson *a, OAJson *b, const long gen);
   void              _feed_clear_queue(void);
   //--- state
   void              _feed_set_link(const ENUM_OAFEED_PHASE phase);
   OAJson           *_feed_store(const int mode);
   OAJson           *_feed_cache(const int mode);
   string            _feed_mode_label(const int mode) const;
   string            _feed_mode_key(const int mode) const;
   int               _feed_find(OAJson &list, OAJson *exchange, OAJson *symbol);
   void              _feed_build_subscriptions(OAJson &out);
   void              _feed_clear_requests(void);
   //--- connection
   bool              _feed_send(OAJson &msg, string &error_text);
   bool              _feed_send_subscribe(const int mode, OAJson &instruments);
   bool              _feed_send_unsubscribe(const int mode, OAJson &instruments);
   void              _feed_replay_subscriptions(void);
   void              _feed_authenticate(void);
   bool              _feed_do_connect(const bool wait_auth);
   void              _feed_on_ws_close(const bool has_code, const int code, const string reason);
   void              _feed_socket_ended(void);
   void              _feed_post_disconnect(const long seq, const bool has_code, const int code, const string reason,
                                           const bool has_reason, OAJson *error, const bool will_reconnect);
   void              _feed_schedule_reconnect(void);
   void              _feed_rc_schedule_next(void);
   bool              _feed_reconnect_finished(void) const;
   void              _feed_rc_service(void);
   int               _feed_pump(const int max_ms);
   //--- messages
   void              _feed_process_message(const string text);
   void              _feed_surface_rejection(OAJson &message);
   void              _feed_on_auth_reply(OAJson &message);
   void              _feed_on_authenticated(OAJson &message);
   bool              _feed_replay_done(void);
   void              _feed_settle_replay(const bool expired);
   void              _feed_replay_take_subscribe(OAJson &reply);
   string            _feed_replay_answered_key(OAJson *exchange, OAJson *symbol, OAJson *mode);
   void              _feed_on_orders_reply(OAJson &message);
   void              _feed_on_subscribe_reply(OAJson &message);
   void              _feed_on_order_update(OAJson &message);
   void              _feed_on_market_data(OAJson &message);
   void              _feed_print_depth_ladder(OAJson &update);
   //--- requests
   void              _feed_valid_instruments(OAJson &instruments, OAJson &valid);
   void              _feed_log_not_ready(void);
   bool              _feed_subscribe(const int mode, OAJson &instruments, OAFeedCallback on_data_received);
   bool              _feed_unsubscribe(const int mode, OAJson &instruments);

   //--- Python FeedAPI._init_feed(host, ws_port, ws_url, verbose,
   //--- auto_reconnect): sets up the WebSocket state of the client. The api
   //--- constructor calls it after _init(). ws_port 0 means "not passed"
   //--- (Python None); ws_url "" means "not passed".
   void              _init_feed(const string host, const int ws_port = 0, const string ws_url = "",
                                const int verbose = 0, const bool auto_reconnect = true);

public:
   //--- Defaults: host http://127.0.0.1:5000, feed ws://127.0.0.1:8765.
                     OAFeedAPI(void);
   //--- Python FeedAPI(api_key, host, version, ws_port, ws_url, verbose,
   //--- auto_reconnect). The REST timeout is the BaseAPI default, 120 s.
                     OAFeedAPI(const string api_key, const string host = "http://127.0.0.1:5000",
                               const string version = "v1", const int ws_port = 0, const string ws_url = "",
                               const int verbose = 0, const bool auto_reconnect = true);
                    ~OAFeedAPI(void);

   //--- Connect to the WebSocket server and authenticate with the API key.
   //--- Blocks until the server accepts the key (at most 5 s to open the
   //--- socket plus 5 s for the answer); connect hooks may run meanwhile.
   //--- Returns true when connected and authenticated; true at once when
   //--- the feed is already live. With auto_reconnect a failed attempt is
   //--- retried by poll() with backoff 1, 2, 5, 10, 30, 60 s.
   //--- Sends {"action":"authenticate","api_key":"..."}; the server answers
   //--- {"type":"auth","status":"success","message":"Authentication
   //--- successful","broker":"zerodha","user_id":"openalgo-user",
   //--- "supported_features":{"ltp":true,"quote":true,"depth":true}}.
   bool              connect(void);
   //--- Disconnect from the WebSocket server. Stops the automatic reconnect
   //--- and forgets the requested subscriptions: after a later connect()
   //--- nothing is subscribed until the application subscribes again. The
   //--- disconnect hooks of a live connection run before it returns.
   void              disconnect(void);

   //--- Subscribe to LTP updates (mode 1) for instruments: a JSON array of
   //--- {"exchange":"NSE","symbol":"RELIANCE"} (or "exchange_token" instead
   //--- of "symbol"). on_data_received (optional) replaces the LTP callback
   //--- and receives {"type":"market_data","symbol":"RELIANCE","exchange":
   //--- "NSE","mode":1,"data":{"ltp":1424.0,"timestamp":1712345678901}}
   //--- ("data" also has "ltt" when the server sent it).
   //--- Sends {"action":"subscribe","symbols":[...],"mode":1,"depth":5}.
   //--- Returns true if the subscription frame was sent, false otherwise
   //--- (for example while the socket is down). The requested set is
   //--- updated either way: it is sent whenever the connection
   //--- authenticates, so also after a reconnect.
   bool              subscribe_ltp(OAJson &instruments, OAFeedCallback on_data_received = NULL);
   //--- Unsubscribe from LTP updates for instruments (same format) and drop
   //--- their cached LTP. Sends {"action":"unsubscribe","symbols":[{"symbol":
   //--- "RELIANCE","exchange":"NSE","mode":1}]}. Returns true if the frame
   //--- was sent; the requested set is updated either way, so the
   //--- instruments are not replayed.
   bool              unsubscribe_ltp(OAJson &instruments);
   //--- Subscribe to Quote updates (mode 2). The callback receives
   //--- {"type":"market_data","symbol":..,"exchange":..,"mode":2,"data":
   //--- {"open":..,"high":..,"low":..,"close":..,"ltp":..,"volume":..,
   //--- "last_trade_quantity":..,"avg_trade_price":..,"change":..,
   //--- "change_percent":..,"ltt":..,"total_buy_quantity":..,
   //--- "total_sell_quantity":..,"oi":..,"timestamp":..}}. The server's
   //--- average_price and last_quantity are read into avg_trade_price and
   //--- last_trade_quantity; a field the server did not send is 0.
   //--- Return value and requested set as subscribe_ltp.
   bool              subscribe_quote(OAJson &instruments, OAFeedCallback on_data_received = NULL);
   //--- Unsubscribe from Quote updates (mode 2); see unsubscribe_ltp.
   bool              unsubscribe_quote(OAJson &instruments);
   //--- Subscribe to Market Depth updates (mode 3). The callback receives
   //--- {"type":"market_data","symbol":..,"exchange":..,"mode":3,"data":
   //--- {"ltp":..,"timestamp":..,"depth":{"buy":[{"price":..,"quantity":..,
   //--- "orders":..},...],"sell":[...]}}}.
   //--- Return value and requested set as subscribe_ltp.
   bool              subscribe_depth(OAJson &instruments, OAFeedCallback on_data_received = NULL);
   //--- Unsubscribe from Market Depth updates (mode 3); see unsubscribe_ltp.
   bool              unsubscribe_depth(OAJson &instruments);
   //--- Subscribe to real-time order updates of the authenticated account
   //--- (fills, partial fills, rejections, cancellations; no symbols).
   //--- on_order_update (optional) receives each message, for example
   //--- {"type":"order_update","user_id":"openalgo-user","mode":"live",
   //--- "broker":"upstox","orderid":"240221025997024","symbol":"RELIANCE",
   //--- "exchange":"NSE","action":"BUY","quantity":10,"price":1424.0,
   //--- "trigger_price":0,"pricetype":"LIMIT","product":"MIS",
   //--- "order_status":"complete","filled_quantity":10,"pending_quantity":0,
   //--- "average_price":1423.85,"rejection_reason":""}.
   //--- Sends {"action":"subscribe_orders"}. Returns true if the frame was
   //--- sent; the request is recorded either way and sent whenever the
   //--- connection authenticates.
   bool              subscribe_orders(OAFeedCallback on_order_update = NULL);
   //--- Unsubscribe from order updates. Sends {"action":"unsubscribe_orders"}.
   //--- Returns true if the frame was sent; the request is recorded either
   //--- way, so the stream is not replayed.
   bool              unsubscribe_orders(void);

   //--- The requested subscriptions: what subscribe and unsubscribe calls
   //--- asked for so far, whether or not their frames could be sent. It is
   //--- what the SDK sends whenever the connection authenticates, and
   //--- disconnect() empties it.
   //--- {"ltp":[{"symbol":"RELIANCE","exchange":"NSE"}],"quote":[],
   //---  "depth":[],"orders":false}
   //--- Returns a client-owned value, overwritten by the next call.
   OAJson           *get_subscriptions(void);
   //--- The order updates received so far, most recent first (at most 500):
   //--- {"orders":[{...order_update message...},...]}. Client-owned,
   //--- overwritten by the next call.
   OAJson           *get_orders(void);
   //--- The latest LTPs, optionally filtered by exchange and symbol (""
   //--- means no filter): {"ltp":{"NSE":{"RELIANCE":{"timestamp":
   //--- 1712345678901,"ltp":1424.0}}}}. Client-owned, overwritten by the
   //--- next call.
   OAJson           *get_ltp(const string exchange = "", const string symbol = "");
   //--- The latest quotes: {"quote":{"NSE":{"RELIANCE":{"timestamp":..,
   //--- "open":..,"high":..,"low":..,"close":..,"ltp":..,"volume":..,
   //--- "last_trade_quantity":..,"avg_trade_price":..,"change":..,
   //--- "change_percent":..,"ltt":..,"total_buy_quantity":..,
   //--- "total_sell_quantity":..,"oi":..}}}}. Filters as get_ltp.
   OAJson           *get_quotes(const string exchange = "", const string symbol = "");
   //--- The latest market depth: {"depth":{"NSE":{"RELIANCE":{"timestamp":..,
   //--- "ltp":..,"buyBook":{"1":{"price":1424.0,"qty":100,"orders":3},...},
   //--- "sellBook":{"1":{...},...}}}}}; each book has at least levels "1" to
   //--- "5" (missing ones are {"price":0.0,"qty":0,"orders":0}). Filters as
   //--- get_ltp.
   OAJson           *get_depth(const string exchange = "", const string symbol = "");

   //--- Register a hook for "the feed is usable": once for every connection,
   //--- the automatic reconnects included, when the server has accepted the
   //--- API key and the requested subscriptions have been sent. It receives
   //--- {"event":"connect","seq":<connection number>,"url":<WebSocket URL>,
   //--- "reconnect":<true when this connection restores a lost session>,
   //--- "broker":..,"user_id":..}. Hooks run one at a time in the order
   //--- things happened; a hook may call any feed method. Returns callback.
   OAFeedHook        on_connect(OAFeedHook callback);
   //--- Register a hook for "the feed is down": once for every connection
   //--- that had been accepted by the server, whether the socket dropped or
   //--- disconnect() was called. It receives {"event":"disconnect","seq":..,
   //--- "url":..,"code":<close code or null>,"reason":<close reason, else
   //--- the transport error text, or null>,"error":<transport error or
   //--- null>,"requested":<true when disconnect() caused it>,
   //--- "will_reconnect":<true when the SDK reconnects by itself>}.
   //--- Returns callback.
   OAFeedHook        on_disconnect(OAFeedHook callback);
   //--- Register a hook for "the session is restored": after a connection
   //--- was lost, a new one is up and the server has answered the replay of
   //--- the requested subscriptions (or 10 s passed without an answer). It
   //--- follows the connect hooks of that connection and receives the
   //--- connect event with "event":"reconnect" plus "subscriptions": what
   //--- the server accepted, in the get_subscriptions() format. Missed ticks
   //--- and order updates are not replayed by the server. Returns callback.
   OAFeedHook        on_reconnect(OAFeedHook callback);
   //--- Register a hook that receives every error the feed catches, as
   //--- callback(error, context). error: {"type":"FeedServerError",
   //--- "code":..,"message":..,"text":"<code>: <message>"} or {"type":..,
   //--- "text":..}. context["kind"]: "frame" (a frame could not be
   //--- processed; context["message"] is the raw text), "authentication"
   //--- (the server refused the API key) or "server" (the server rejected
   //--- something else; context["code"] is its code, context["message"] its
   //--- frame, plus "rejected" for refused subscribe/unsubscribe entries or
   //--- "unanswered" for a replay the server did not answer). Every context
   //--- carries "seq" and "callback" (null). Without an error hook the
   //--- error is printed to the Experts log. Returns callback.
   OAFeedErrorHook   on_error(OAFeedErrorHook callback);
   //--- Remove a hook registered with on_connect, on_disconnect or
   //--- on_reconnect (from every event). True if it was registered.
   bool              remove_hook(OAFeedHook callback);
   //--- Remove a hook registered with on_error. True if it was registered.
   bool              remove_hook(OAFeedErrorHook callback);

   //--- MQL5-only (no Python equivalent): services the feed. Reads the data
   //--- the socket has without waiting, answers pings, sends keepalive
   //--- pings (every 20 s, 10 s pong timeout), runs the data callbacks and
   //--- hooks, updates the get_* caches and drives the automatic reconnect
   //--- (backoff 1, 2, 5, 10, 30, 60 s) and the subscription replay. Call
   //--- it often, for example from OnTimer with EventSetMillisecondTimer(100):
   //--- ticks wait in the socket until poll() reads them, and the server
   //--- drops a client that leaves its ping (every 20 s) unanswered for
   //--- 20 s. max_ms bounds the time spent on queued messages (<= 0: no
   //--- bound); a reconnect attempt may block for up to 5 s. Returns the
   //--- number of messages processed. Does nothing in the Strategy Tester
   //--- unless OPENALGO_ALLOW_IN_TESTER is defined.
   int               poll(const int max_ms = 100);

   //--- Python attributes, read-only here: the socket is open
   //--- (self.connected), the server accepted the API key
   //--- (self.authenticated), the feed URL (self.ws_url) and port
   //--- (self.ws_port, 8765 when not passed).
   bool              connected(void) const { return m_feed_phase == OAFEED_OPEN || m_feed_phase == OAFEED_LIVE; }
   bool              authenticated(void) const { return m_feed_phase == OAFEED_LIVE; }
   string            ws_url(void) const { return m_feed_ws_url; }
   int               ws_port(void) const { return m_feed_ws_port; }
  };

//+------------------------------------------------------------------+
//| Construction                                                     |
//+------------------------------------------------------------------+
OAFeedAPI::OAFeedAPI(void)
  {
   m_feed_link_gen = 0;
   m_feed_q_head = 0;
   m_feed_delivering = false;
   m_feed_polling = false;
   _init_feed("http://127.0.0.1:5000", 0, "", 0, true);
  }

OAFeedAPI::OAFeedAPI(const string api_key, const string host, const string version, const int ws_port,
                     const string ws_url, const int verbose, const bool auto_reconnect)
  {
   m_feed_link_gen = 0;
   m_feed_q_head = 0;
   m_feed_delivering = false;
   m_feed_polling = false;
   _init(api_key, host, version, 120.0, verbose);
   _init_feed(host, ws_port, ws_url, verbose, auto_reconnect);
  }

OAFeedAPI::~OAFeedAPI(void)
  {
   if(m_feed_ws.State() != OAWS_NONE)
      m_feed_ws.Close(1000, "", 0);
   _feed_clear_queue();
  }

void OAFeedAPI::_init_feed(const string host, const int ws_port, const string ws_url, const int verbose,
                           const bool auto_reconnect)
  {
   //--- verbosity: 0 silent, 1 connection/auth/subscription lines, 2 every update
   m_verbose = verbose;
   m_feed_ws_port = (ws_port == 0) ? OA_FEED_DEFAULT_WS_PORT : ws_port;
   m_feed_ws_host = "";
   if(ws_url != "")
      m_feed_ws_url = ws_url;
   else
      OAFeedDeriveWsUrl(host, ws_port, m_feed_ws_host, m_feed_ws_url);
   m_feed_auto_reconnect = auto_reconnect;

   m_feed_t_connect = 5000;
   m_feed_t_authenticate = 5000;
   m_feed_t_disconnect = 1000;
   m_feed_t_replay_ack = 10000;
   m_feed_t_ping_interval = 20000;
   m_feed_t_ping_timeout = 10000;
   ArrayResize(m_feed_backoff, 6);
   m_feed_backoff[0] = 1;
   m_feed_backoff[1] = 2;
   m_feed_backoff[2] = 5;
   m_feed_backoff[3] = 10;
   m_feed_backoff[4] = 30;
   m_feed_backoff[5] = 60;

   m_feed_ws.Abort();
   m_feed_phase = OAFEED_IDLE;
   m_feed_seq = 0;
   m_feed_restoring = false;
   m_feed_link_gen++;
   m_feed_transport_error.Clear();

   m_feed_subs_ltp.MakeArray();
   m_feed_subs_quote.MakeArray();
   m_feed_subs_depth.MakeArray();
   m_feed_orders_subscribed = false;

   m_feed_ltp_callback = NULL;
   m_feed_quote_callback = NULL;
   m_feed_depth_callback = NULL;
   m_feed_order_callback = NULL;

   m_feed_ltp_data.MakeObject();
   m_feed_quotes_data.MakeObject();
   m_feed_depth_data.MakeObject();
   m_feed_order_data.MakeArray();
   m_feed_view_subscriptions.Clear();
   m_feed_view_orders.Clear();
   m_feed_view_ltp.Clear();
   m_feed_view_quotes.Clear();
   m_feed_view_depth.Clear();

   ArrayResize(m_feed_hooks_connect, 0);
   ArrayResize(m_feed_hooks_disconnect, 0);
   ArrayResize(m_feed_hooks_reconnect, 0);
   ArrayResize(m_feed_hooks_error, 0);
   _feed_clear_queue();
   m_feed_delivering = false;

   m_feed_replay_active = false;
   m_feed_replay_waiting.Clear();
   m_feed_replay_orders_waiting = false;
   m_feed_replay_accepted.Clear();
   m_feed_replay_payload.Clear();
   m_feed_replay_gen = -1;
   m_feed_replay_deadline = 0;

   m_feed_rc_active = false;
   m_feed_rc_attempt = 0;
   m_feed_rc_awaiting_auth = false;
   m_feed_rc_next = 0;
   m_feed_rc_auth_until = 0;
   m_feed_polling = false;
  }

//+------------------------------------------------------------------+
//| Logging and errors                                               |
//+------------------------------------------------------------------+
//--- Python FeedAPI._log: "[CAT]    message" when verbose >= level.
void OAFeedAPI::_feed_log(const int level, const string category, const string message) const
  {
   if(m_verbose < level)
      return;
   Print(_oafeed_ljust("[" + category + "]", 8) + " " + _mask(message));
  }

//--- Python ErrorReporter.log: an error nobody listens to goes to the log.
void OAFeedAPI::_feed_log_error(OAJson &error, OAJson &context)
  {
   string kind = context.Str("kind");
   string callback = _oafeed_pystr(context.Get("callback"));
   string where = "a message from the server could not be processed";
   if(kind == "callback")
      where = "unhandled exception in the " + callback + " callback";
   else
      if(kind == "hook")
         where = "unhandled exception in an " + callback + " hook";
      else
         if(kind == "authentication")
            where = "the server rejected the API key";
         else
            if(kind == "server")
               where = "the server reported an error";
   Print(_mask("OpenAlgo feed: " + where + ": " + error.Str("type") + ": " + error.Str("text")));
  }

//--- Python FeedServerError(code, message) as JSON.
void OAFeedAPI::_feed_server_error(OAJson &out, const string code, const string message)
  {
   out.Clear();
   out.SetString("type", "FeedServerError");
   out.SetString("code", code);
   out.SetString("message", message);
   out.SetString("text", code + ": " + message);
  }

//--- Python FeedAPI._report: the verbose line, then the error hooks (or the
//--- log). context is copied after "seq".
void OAFeedAPI::_feed_report(OAJson &error, const string line, OAJson &context)
  {
   _feed_log(1, "ERROR", line);
   OAJson *a = new OAJson();
   a.Copy(error);
   OAJson *b = new OAJson();
   b.SetInt("seq", m_feed_seq);
   int n = context.Size();
   for(int i = 0; i < n; i++)
      b.SetJson(context.KeyAt(i), context.At(i));
   _feed_post(OAFEED_EV_ERROR, a, b, -1, true);
   _feed_drain();
  }

//--- The Core tester guard: true (with a printed reason) when no connection
//--- may be opened.
bool OAFeedAPI::_feed_blocked(void)
  {
#ifndef OPENALGO_ALLOW_IN_TESTER
   if(MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION))
     {
      Print("OpenAlgo feed: WebSocket connections are disabled in the Strategy Tester and optimizer, so a backtest "
            "never reaches a live account. #define OPENALGO_ALLOW_IN_TESTER before including OpenAlgo to allow them.");
      return true;
     }
#endif
   return false;
  }

//--- Local time in epoch milliseconds (Python int(time.time() * 1000)).
long OAFeedAPI::_feed_now_ms(void) const
  {
   return (long)TimeGMT() * 1000;
  }

//+------------------------------------------------------------------+
//| Hooks: ordered delivery (Python HookRegistry)                    |
//+------------------------------------------------------------------+
int OAFeedAPI::_feed_listener_count(const int event) const
  {
   switch(event)
     {
      case OAFEED_EV_CONNECT:
         return ArraySize(m_feed_hooks_connect);
      case OAFEED_EV_DISCONNECT:
         return ArraySize(m_feed_hooks_disconnect);
      case OAFEED_EV_RECONNECT:
         return ArraySize(m_feed_hooks_reconnect);
      case OAFEED_EV_ERROR:
         return ArraySize(m_feed_hooks_error);
      default:
         break;
     }
   return 0;
  }

//--- Queues an event; takes ownership of a and b (heap values or NULL).
//--- gen >= 0: the listeners still to be called are skipped once the
//--- connection state has changed since. unheard: an error nobody listens
//--- to is logged instead.
void OAFeedAPI::_feed_post(const int event, OAJson *a, OAJson *b, const long gen, const bool unheard)
  {
   if(_feed_listener_count(event) == 0)
     {
      if(unheard && a != NULL && b != NULL)
         _feed_log_error(a, b);
      _oafeed_free(a);
      _oafeed_free(b);
      return;
     }
   int n = ArraySize(m_feed_q_event);
   ArrayResize(m_feed_q_event, n + 1, 16);
   ArrayResize(m_feed_q_a, n + 1, 16);
   ArrayResize(m_feed_q_b, n + 1, 16);
   ArrayResize(m_feed_q_gen, n + 1, 16);
   ArrayResize(m_feed_q_unheard, n + 1, 16);
   m_feed_q_event[n] = event;
   m_feed_q_a[n] = a;
   m_feed_q_b[n] = b;
   m_feed_q_gen[n] = gen;
   m_feed_q_unheard[n] = unheard;
  }

//--- Delivers the queued events, unless a delivery is already under way
//--- further up the stack (that one delivers the new events afterwards).
void OAFeedAPI::_feed_drain(void)
  {
   if(m_feed_delivering)
      return;
   m_feed_delivering = true;
   while(m_feed_q_head < ArraySize(m_feed_q_event))
     {
      int i = m_feed_q_head;
      m_feed_q_head++;
      int event = m_feed_q_event[i];
      OAJson *a = m_feed_q_a[i];
      OAJson *b = m_feed_q_b[i];
      long gen = m_feed_q_gen[i];
      bool unheard = m_feed_q_unheard[i];
      m_feed_q_a[i] = NULL;
      m_feed_q_b[i] = NULL;
      if(_feed_listener_count(event) > 0 || !unheard)
         _feed_deliver(event, a, b, gen);
      else
         if(a != NULL && b != NULL)
            _feed_log_error(a, b);
      _oafeed_free(a);
      _oafeed_free(b);
     }
   ArrayResize(m_feed_q_event, 0);
   ArrayResize(m_feed_q_a, 0);
   ArrayResize(m_feed_q_b, 0);
   ArrayResize(m_feed_q_gen, 0);
   ArrayResize(m_feed_q_unheard, 0);
   m_feed_q_head = 0;
   m_feed_delivering = false;
  }

//--- Calls the listeners registered now; each gets its own copy.
void OAFeedAPI::_feed_deliver(const int event, OAJson *a, OAJson *b, const long gen)
  {
   OAJson first;
   OAJson second;
   if(event == OAFEED_EV_ERROR)
     {
      int n = ArraySize(m_feed_hooks_error);
      OAFeedErrorHook list[];
      ArrayResize(list, n);
      for(int i = 0; i < n; i++)
         list[i] = m_feed_hooks_error[i];
      for(int k = 0; k < n; k++)
        {
         if(gen >= 0 && (long)m_feed_link_gen != gen)
            return;
         OAFeedErrorHook fn = list[k];
         if(fn == NULL)
            continue;
         first.Clear();
         second.Clear();
         if(a != NULL)
            first.Copy(a);
         if(b != NULL)
            second.Copy(b);
         fn(first, second);
        }
      return;
     }
   int count = 0;
   OAFeedHook hooks[];
   if(event == OAFEED_EV_CONNECT)
     {
      count = ArraySize(m_feed_hooks_connect);
      ArrayResize(hooks, count);
      for(int i = 0; i < count; i++)
         hooks[i] = m_feed_hooks_connect[i];
     }
   else
      if(event == OAFEED_EV_DISCONNECT)
        {
         count = ArraySize(m_feed_hooks_disconnect);
         ArrayResize(hooks, count);
         for(int i = 0; i < count; i++)
            hooks[i] = m_feed_hooks_disconnect[i];
        }
      else
        {
         count = ArraySize(m_feed_hooks_reconnect);
         ArrayResize(hooks, count);
         for(int i = 0; i < count; i++)
            hooks[i] = m_feed_hooks_reconnect[i];
        }
   for(int k = 0; k < count; k++)
     {
      if(gen >= 0 && (long)m_feed_link_gen != gen)
         return;
      OAFeedHook fn = hooks[k];
      if(fn == NULL)
         continue;
      first.Clear();
      if(a != NULL)
         first.Copy(a);
      fn(first);
     }
  }

void OAFeedAPI::_feed_clear_queue(void)
  {
   int n = ArraySize(m_feed_q_event);
   for(int i = 0; i < n; i++)
     {
      if(i < ArraySize(m_feed_q_a))
         _oafeed_free(m_feed_q_a[i]);
      if(i < ArraySize(m_feed_q_b))
         _oafeed_free(m_feed_q_b[i]);
     }
   ArrayResize(m_feed_q_event, 0);
   ArrayResize(m_feed_q_a, 0);
   ArrayResize(m_feed_q_b, 0);
   ArrayResize(m_feed_q_gen, 0);
   ArrayResize(m_feed_q_unheard, 0);
   m_feed_q_head = 0;
  }

//+------------------------------------------------------------------+
//| State helpers                                                    |
//+------------------------------------------------------------------+
//--- Python _set_link: every change of the phase goes through here (seq
//--- and restoring are set by the caller just before).
void OAFeedAPI::_feed_set_link(const ENUM_OAFEED_PHASE phase)
  {
   m_feed_phase = phase;
   m_feed_link_gen++;
  }

OAJson *OAFeedAPI::_feed_store(const int mode)
  {
   if(mode == 1)
      return GetPointer(m_feed_subs_ltp);
   if(mode == 2)
      return GetPointer(m_feed_subs_quote);
   return GetPointer(m_feed_subs_depth);
  }

OAJson *OAFeedAPI::_feed_cache(const int mode)
  {
   if(mode == 1)
      return GetPointer(m_feed_ltp_data);
   if(mode == 2)
      return GetPointer(m_feed_quotes_data);
   return GetPointer(m_feed_depth_data);
  }

string OAFeedAPI::_feed_mode_label(const int mode) const
  {
   if(mode == 1)
      return "LTP";
   if(mode == 2)
      return "Quote";
   return "Depth";
  }

string OAFeedAPI::_feed_mode_key(const int mode) const
  {
   if(mode == 1)
      return "ltp";
   if(mode == 2)
      return "quote";
   return "depth";
  }

//--- Index of the {"symbol","exchange"} entry of list that matches the pair
//--- (same JSON values), or -1.
int OAFeedAPI::_feed_find(OAJson &list, OAJson *exchange, OAJson *symbol)
  {
   string ex = exchange.ToString();
   string sym = symbol.ToString();
   int n = list.Size();
   for(int i = 0; i < n; i++)
     {
      OAJson *entry = list.At(i);
      if(entry.Get("exchange").ToString() == ex && entry.Get("symbol").ToString() == sym)
         return i;
     }
   return -1;
  }

void OAFeedAPI::_feed_build_subscriptions(OAJson &out)
  {
   out.Clear();
   for(int mode = 1; mode <= 3; mode++)
     {
      string key = _feed_mode_key(mode);
      out.SetArray(key);
      OAJson *list = out.Get(key);
      OAJson *store = _feed_store(mode);
      int n = store.Size();
      for(int i = 0; i < n; i++)
         list.AppendJson(store.At(i));
     }
   out.SetBool("orders", m_feed_orders_subscribed);
  }

void OAFeedAPI::_feed_clear_requests(void)
  {
   m_feed_subs_ltp.MakeArray();
   m_feed_subs_quote.MakeArray();
   m_feed_subs_depth.MakeArray();
   m_feed_orders_subscribed = false;
  }

//+------------------------------------------------------------------+
//| Sending                                                          |
//+------------------------------------------------------------------+
bool OAFeedAPI::_feed_send(OAJson &msg, string &error_text)
  {
   error_text = "";
   if(!m_feed_ws.IsOpen())
     {
      error_text = "Connection is already closed.";
      return false;
     }
   if(!m_feed_ws.SendText(msg.ToString()))
     {
      error_text = m_feed_ws.LastError();
      return false;
     }
   return true;
  }

//--- One bulk subscribe frame for all instruments of a mode.
bool OAFeedAPI::_feed_send_subscribe(const int mode, OAJson &instruments)
  {
   if(m_feed_ws.State() == OAWS_NONE)
      return false;
   OAJson msg;
   msg.SetString("action", "subscribe");
   msg.SetJson("symbols", instruments);
   msg.SetInt("mode", mode);
   msg.SetInt("depth", OA_FEED_DEPTH_LEVEL);
   string err = "";
   if(!_feed_send(msg, err))
     {
      _feed_log(1, "ERROR", "Error sending bulk subscribe: " + err);
      return false;
     }
   return true;
  }

//--- One bulk unsubscribe frame; every entry carries its own mode.
bool OAFeedAPI::_feed_send_unsubscribe(const int mode, OAJson &instruments)
  {
   if(m_feed_ws.State() == OAWS_NONE)
      return false;
   OAJson msg;
   msg.SetString("action", "unsubscribe");
   msg.SetArray("symbols");
   OAJson *symbols = msg.Get("symbols");
   int n = instruments.Size();
   for(int i = 0; i < n; i++)
     {
      OAJson *entry = instruments.At(i);
      OAJson *item = symbols.Add();
      item.SetJson("symbol", entry.Get("symbol"));
      item.SetJson("exchange", entry.Get("exchange"));
      item.SetInt("mode", mode);
     }
   string err = "";
   if(!_feed_send(msg, err))
     {
      _feed_log(1, "ERROR", "Error sending bulk unsubscribe: " + err);
      return false;
     }
   return true;
  }

//--- Re-issues every requested subscription, one bulk frame per mode, then
//--- the order-update subscription.
void OAFeedAPI::_feed_replay_subscriptions(void)
  {
   for(int mode = 1; mode <= 3; mode++)
     {
      OAJson *store = _feed_store(mode);
      int n = store.Size();
      if(n == 0)
         continue;
      _feed_log(1, "SUB", "Replaying " + IntegerToString(n) + " " + _feed_mode_label(mode) +
                " subscription(s) after reconnect");
      OAJson instruments;
      instruments.Copy(store);
      _feed_send_subscribe(mode, instruments);
     }
   if(m_feed_orders_subscribed && m_feed_ws.State() != OAWS_NONE)
     {
      _feed_log(1, "SUB", "Replaying order-update subscription after reconnect");
      OAJson msg;
      msg.SetString("action", "subscribe_orders");
      string err = "";
      if(!_feed_send(msg, err))
         _feed_log(1, "ERROR", "Error replaying order subscription: " + err);
     }
  }

void OAFeedAPI::_feed_authenticate(void)
  {
   if(m_feed_phase != OAFEED_OPEN && m_feed_phase != OAFEED_LIVE)
     {
      _feed_log(1, "ERROR", "Cannot authenticate: not connected");
      return;
     }
   OAJson msg;
   msg.SetString("action", "authenticate");
   msg.SetString("api_key", m_api_key);
   //--- no part of the key is printed
   _feed_log(1, "AUTH", "Authenticating with the API key...");
   string err = "";
   if(!_feed_send(msg, err))
      _feed_log(1, "ERROR", "WebSocket error: " + err);
  }

//+------------------------------------------------------------------+
//| Connection lifecycle                                             |
//+------------------------------------------------------------------+
//--- Python _do_connect: opens one connection and sends the API key. With
//--- wait_auth it waits (pumping the socket) for the server's answer.
bool OAFeedAPI::_feed_do_connect(const bool wait_auth)
  {
   if(m_feed_phase == OAFEED_LIVE)
      return true;
   if(m_feed_phase == OAFEED_STOPPED)
      return false;
   if(m_feed_phase != OAFEED_IDLE)
     {
      //--- an attempt that is still under way is replaced; its close is not reported
      m_feed_ws.Close(1000, "", 0);
      _feed_log(1, "WS", "Disconnected from " + m_feed_ws_url);
     }
   else
      if(m_feed_ws.State() != OAWS_NONE)
         m_feed_ws.Abort();
   m_feed_transport_error.Clear();
   m_feed_seq++;
   _feed_set_link(OAFEED_CONNECTING);

   if(!m_feed_ws.Connect(m_feed_ws_url, m_feed_t_connect, ""))
     {
      //--- websocket-client reports a failed open as on_error, then on_close
      m_feed_transport_error.Clear();
      m_feed_transport_error.SetString("type", m_feed_ws.ErrorType());
      m_feed_transport_error.SetString("text", m_feed_ws.LastError());
      if(m_feed_ws.ErrorType() == "PermissionError")
         Print("OpenAlgo feed: ", _mask(m_feed_ws.LastError()));
      _feed_log(1, "ERROR", "WebSocket error: " + m_feed_ws.LastError());
      _feed_on_ws_close(false, 0, "");
      _feed_log(1, "ERROR", "Failed to connect to WebSocket server at " + m_feed_ws_url +
                ". If the feed is served at another URL, pass ws_url= to the client.");
      return false;
     }
   _feed_set_link(OAFEED_OPEN);
   _feed_log(1, "WS", "Connected to " + m_feed_ws_url);
   _feed_authenticate();
   if(!wait_auth)
      return m_feed_phase == OAFEED_LIVE;

   ulong deadline = GetTickCount64() + (ulong)m_feed_t_authenticate;
   while(m_feed_phase == OAFEED_OPEN && GetTickCount64() < deadline && !IsStopped())
     {
      //--- bounded: once live, the ticks that follow wait for poll()
      _feed_pump(100);
      if(m_feed_phase != OAFEED_OPEN)
         break;
      Sleep(10);
     }
   return m_feed_phase == OAFEED_LIVE;
  }

//--- The socket ended by itself (close frame, failure or ping timeout).
void OAFeedAPI::_feed_socket_ended(void)
  {
   bool received = m_feed_ws.CloseReceived();
   int code = m_feed_ws.CloseCode();
   string reason = m_feed_ws.CloseReason();
   bool has_code = (received && code >= 0);
   if(!received)
     {
      m_feed_transport_error.Clear();
      m_feed_transport_error.SetString("type", m_feed_ws.ErrorType());
      m_feed_transport_error.SetString("text", m_feed_ws.LastError());
      _feed_log(1, "ERROR", "WebSocket error: " + m_feed_ws.LastError());
     }
   m_feed_ws.Reset();
   _feed_on_ws_close(has_code, code, reason);
  }

//--- Python _on_ws_close.
void OAFeedAPI::_feed_on_ws_close(const bool has_code, const int code, const string reason)
  {
   _feed_log(1, "WS", "Disconnected from " + m_feed_ws_url);
   if(m_feed_phase == OAFEED_IDLE || m_feed_phase == OAFEED_STOPPED)
      return;
   bool retry = m_feed_auto_reconnect;
   bool was_live = (m_feed_phase == OAFEED_LIVE);
   long was_seq = m_feed_seq;
   bool was_restoring = m_feed_restoring;
   m_feed_restoring = (retry && (was_live || was_restoring));
   _feed_set_link(OAFEED_IDLE);
   m_feed_replay_active = false;
   if(!retry)
      //--- nothing restores this session: what was requested in it is not
      //--- sent again by a later connect()
      _feed_clear_requests();
   if(was_live)
     {
      //--- with a close code there was no transport failure
      OAJson *error = NULL;
      if(!has_code && !m_feed_transport_error.IsNull())
         error = GetPointer(m_feed_transport_error);
      string text = reason;
      bool has_reason = (reason != "");
      if(!has_reason && error != NULL)
        {
         text = error.Str("text");
         has_reason = true;
        }
      _feed_post_disconnect(was_seq, has_code, code, text, has_reason, error, retry);
     }
   if(retry)
      _feed_schedule_reconnect();
   _feed_drain();
  }

void OAFeedAPI::_feed_post_disconnect(const long seq, const bool has_code, const int code, const string reason,
                                      const bool has_reason, OAJson *error, const bool will_reconnect)
  {
   OAJson *p = new OAJson();
   p.SetString("event", "disconnect");
   p.SetInt("seq", seq);
   p.SetString("url", m_feed_ws_url);
   if(has_code)
      p.SetInt("code", code);
   else
      p.SetNull("code");
   if(has_reason)
      p.SetString("reason", reason);
   else
      p.SetNull("reason");
   if(error != NULL)
      p.SetJson("error", error);
   else
      p.SetNull("error");
   //--- only disconnect() leaves the feed stopped, and it never reconnects
   p.SetBool("requested", m_feed_phase == OAFEED_STOPPED);
   p.SetBool("will_reconnect", will_reconnect);
   _feed_post(OAFEED_EV_DISCONNECT, p, NULL, -1, false);
  }

//+------------------------------------------------------------------+
//| Automatic reconnect (driven by poll)                             |
//+------------------------------------------------------------------+
void OAFeedAPI::_feed_schedule_reconnect(void)
  {
   if(m_feed_phase == OAFEED_STOPPED || !m_feed_auto_reconnect)
      return;
   if(m_feed_rc_active)
      return;
   m_feed_rc_active = true;
   m_feed_rc_attempt = 0;
   _feed_rc_schedule_next();
  }

void OAFeedAPI::_feed_rc_schedule_next(void)
  {
   int last = ArraySize(m_feed_backoff) - 1;
   int delay = m_feed_backoff[MathMin(m_feed_rc_attempt, last)];
   _feed_log(1, "WS", "Reconnect attempt " + IntegerToString(m_feed_rc_attempt + 1) + " in " +
             IntegerToString(delay) + "s...");
   m_feed_rc_awaiting_auth = false;
   m_feed_rc_next = GetTickCount64() + (ulong)delay * 1000;
  }

//--- The loop has nothing left to do: live again, or no longer wanted.
bool OAFeedAPI::_feed_reconnect_finished(void) const
  {
   return m_feed_phase == OAFEED_LIVE || m_feed_phase == OAFEED_STOPPED || !m_feed_auto_reconnect;
  }

void OAFeedAPI::_feed_rc_service(void)
  {
   if(!m_feed_rc_active)
      return;
   if(m_feed_rc_awaiting_auth)
     {
      if(m_feed_phase == OAFEED_LIVE)
        {
         _feed_log(1, "WS", "Reconnected and re-authenticated.");
         m_feed_rc_awaiting_auth = false;
         m_feed_rc_active = false;
         return;
        }
      if(m_feed_phase == OAFEED_OPEN && GetTickCount64() < m_feed_rc_auth_until)
         return;
      //--- the attempt is over: refused, dropped or not answered in time
      m_feed_rc_awaiting_auth = false;
      m_feed_rc_attempt++;
      if(_feed_reconnect_finished())
        {
         m_feed_rc_active = false;
         return;
        }
      _feed_rc_schedule_next();
      return;
     }
   if(_feed_reconnect_finished())
     {
      m_feed_rc_active = false;
      return;
     }
   if(GetTickCount64() < m_feed_rc_next)
      return;
   _feed_do_connect(false);
   if(m_feed_phase == OAFEED_LIVE)
     {
      _feed_log(1, "WS", "Reconnected and re-authenticated.");
      m_feed_rc_active = false;
      return;
     }
   if(m_feed_phase == OAFEED_OPEN)
     {
      m_feed_rc_awaiting_auth = true;
      m_feed_rc_auth_until = GetTickCount64() + (ulong)m_feed_t_authenticate;
      return;
     }
   m_feed_rc_attempt++;
   if(_feed_reconnect_finished())
     {
      m_feed_rc_active = false;
      return;
     }
   _feed_rc_schedule_next();
  }

//--- Reads and processes the messages the socket has (max_ms <= 0: all),
//--- sends keepalive pings and reports an ended socket. Returns the number
//--- of messages processed.
int OAFeedAPI::_feed_pump(const int max_ms)
  {
   if(m_feed_ws.State() == OAWS_NONE)
      return 0;
   ulong gen = m_feed_ws.Generation();
   ulong start = GetTickCount64();
   int handled = 0;
   bool budget_hit = false;
   while(m_feed_ws.State() == OAWS_OPEN && m_feed_ws.Generation() == gen)
     {
      string text = "";
      int r = m_feed_ws.ReceiveText(text);
      if(r <= 0)
         break;
      handled++;
      _feed_process_message(text);
      if(max_ms > 0 && GetTickCount64() - start >= (ulong)max_ms)
        {
         budget_hit = true;
         break;
        }
     }
   //--- a callback may have closed or replaced the socket meanwhile
   if(m_feed_ws.Generation() != gen)
      return handled;
   if(m_feed_ws.State() == OAWS_OPEN && !budget_hit)
      m_feed_ws.KeepAlive(m_feed_t_ping_interval, m_feed_t_ping_timeout);
   if(m_feed_ws.State() == OAWS_CLOSED)
      _feed_socket_ended();
   return handled;
  }

//+------------------------------------------------------------------+
//| Incoming messages                                                |
//+------------------------------------------------------------------+
//--- Python _process_message.
void OAFeedAPI::_feed_process_message(const string text)
  {
   OAJson message;
   if(!message.Parse(text))
     {
      OAJson err;
      err.SetString("type", "JSONDecodeError");
      err.SetString("text", message.ParseError());
      OAJson ctx;
      ctx.SetString("kind", "frame");
      ctx.SetNull("callback");
      ctx.SetString("message", text);
      _feed_report(err, "Invalid JSON message: " + StringSubstr(text, 0, 100) + "...", ctx);
      return;
     }
   _feed_surface_rejection(message);
   if(!message.IsObject())
     {
      OAJson err;
      err.SetString("type", "AttributeError");
      err.SetString("text", "'" + _oafeed_typename(GetPointer(message)) + "' object has no attribute 'get'");
      OAJson ctx;
      ctx.SetString("kind", "frame");
      ctx.SetNull("callback");
      ctx.SetString("message", text);
      _feed_report(err, "Error handling message: " + err.Str("text"), ctx);
      return;
     }
   OAJson *type_value = message.Get("type");
   string kind = type_value.IsString() ? type_value.Str() : "";
   if(kind == "auth")
      _feed_on_auth_reply(message);
   else
      if(kind == "subscribe_orders" || kind == "unsubscribe_orders")
         _feed_on_orders_reply(message);
      else
         if(kind == "order_update")
            _feed_on_order_update(message);
         else
            if(kind == "subscribe")
               _feed_on_subscribe_reply(message);
            else
               if(kind == "market_data")
                  _feed_on_market_data(message);
  }

//--- Python server_rejection + _surface_rejection: reports a frame in which
//--- the server rejects something.
void OAFeedAPI::_feed_surface_rejection(OAJson &message)
  {
   if(!message.IsObject())
      return;
   OAJson *type_value = message.Get("type");
   string frame_type = type_value.IsString() ? type_value.Str() : "";
   OAJson *message_value = message.Get("message");
   string text = _oafeed_truthy(message_value) ? _oafeed_pystr(message_value) : "Unknown error";
   OAJson err;
   OAJson ctx;
   if(frame_type == "auth")
     {
      if(_oafeed_is(message.Get("status"), "success"))
         return;
      OAJson *code_value = message.Get("code");
      string code = _oafeed_truthy(code_value) ? _oafeed_pystr(code_value) : "AUTHENTICATION_ERROR";
      _feed_server_error(err, code, text);
      ctx.SetString("kind", "authentication");
      ctx.SetNull("callback");
      ctx.SetString("code", code);
      ctx.SetJson("message", message);
      _feed_report(err, "Authentication failed: " + text, ctx);
      return;
     }

   OAJson rejected;
   rejected.MakeArray();
   if(frame_type == "subscribe")
     {
      OAJson *entries = message.Get("subscriptions");
      int n = entries.IsArray() ? entries.Size() : 0;
      for(int i = 0; i < n; i++)
        {
         OAJson *entry = entries.At(i);
         if(entry.IsObject() && _oafeed_is(entry.Get("status"), "error"))
            rejected.AppendJson(entry);
        }
     }
   else
      if(frame_type == "unsubscribe")
        {
         OAJson *failed = message.Get("failed");
         if(failed.IsArray())
            rejected.Copy(failed);
        }
   if(rejected.Size() > 0)
     {
      string names = "";
      int n = rejected.Size();
      for(int i = 0; i < n; i++)
        {
         OAJson *entry = rejected.At(i);
         if(i > 0)
            names += ", ";
         names += _oafeed_pystr(entry.Get("exchange")) + ":" + _oafeed_pystr(entry.Get("symbol"));
        }
      string upper = frame_type;
      StringToUpper(upper);
      string code = upper + "_REJECTED";
      string msg = "not accepted: " + names;
      _feed_server_error(err, code, msg);
      ctx.SetString("kind", "server");
      ctx.SetNull("callback");
      ctx.SetString("code", code);
      ctx.SetJson("message", message);
      ctx.SetJson("rejected", rejected);
      _feed_report(err, "Server error: " + code + ": " + msg, ctx);
      return;
     }

   if(!_oafeed_is(message.Get("status"), "error"))
      return;
   OAJson *code_value = message.Get("code");
   string code = _oafeed_truthy(code_value) ? _oafeed_pystr(code_value) : "SERVER_ERROR";
   string kind = (code == "AUTHENTICATION_ERROR") ? "authentication" : "server";
   _feed_server_error(err, code, text);
   ctx.SetString("kind", kind);
   ctx.SetNull("callback");
   ctx.SetString("code", code);
   ctx.SetJson("message", message);
   _feed_report(err, (kind == "authentication") ? "Authentication failed: " + text
                                                 : "Server error: " + code + ": " + text, ctx);
  }

void OAFeedAPI::_feed_on_auth_reply(OAJson &message)
  {
   //--- a refusal was reported by _feed_surface_rejection
   if(!_oafeed_is(message.Get("status"), "success"))
      return;
   string broker = message.Has("broker") ? _oafeed_pystr(message.Get("broker")) : "unknown";
   string user_id = message.Has("user_id") ? _oafeed_pystr(message.Get("user_id")) : "unknown";
   _feed_log(1, "AUTH", "Success | Broker: " + broker + " | User: " + user_id);
   _feed_log(2, "AUTH", "Full response: " + message.ToString());
   _feed_on_authenticated(message);
  }

//--- Python _on_authenticated: the connection goes live, the requested
//--- subscriptions are sent, the connect hook (and, when a session is being
//--- restored, the reconnect hook) is queued.
void OAFeedAPI::_feed_on_authenticated(OAJson &message)
  {
   if(m_feed_phase != OAFEED_OPEN)
      return;
   bool restoring = m_feed_restoring;
   m_feed_restoring = false;
   _feed_set_link(OAFEED_LIVE);
   long live_gen = (long)m_feed_link_gen;
   long live_seq = m_feed_seq;

   OAJson requested;
   _feed_build_subscriptions(requested);
   _feed_replay_subscriptions();

   OAJson *payload = new OAJson();
   payload.SetString("event", "connect");
   payload.SetInt("seq", live_seq);
   payload.SetString("url", m_feed_ws_url);
   payload.SetBool("reconnect", restoring);
   payload.SetJson("broker", message.Get("broker"));
   payload.SetJson("user_id", message.Get("user_id"));
   if(restoring)
     {
      //--- Python ReplayTracker(requested)
      m_feed_replay_waiting.Clear();
      m_feed_replay_waiting.SetJson("ltp", requested.Get("ltp"));
      m_feed_replay_waiting.SetJson("quote", requested.Get("quote"));
      m_feed_replay_waiting.SetJson("depth", requested.Get("depth"));
      m_feed_replay_orders_waiting = requested.Bool("orders");
      m_feed_replay_accepted.Clear();
      m_feed_replay_accepted.SetArray("ltp");
      m_feed_replay_accepted.SetArray("quote");
      m_feed_replay_accepted.SetArray("depth");
      m_feed_replay_accepted.SetBool("orders", false);
      m_feed_replay_payload.Copy(payload);
      m_feed_replay_payload.SetString("event", "reconnect");
      m_feed_replay_gen = live_gen;
      m_feed_replay_active = true;
      //--- do not wait for ever for a server that does not answer
      m_feed_replay_deadline = _feed_replay_done() ? 0 : GetTickCount64() + (ulong)m_feed_t_replay_ack;
     }
   _feed_post(OAFEED_EV_CONNECT, payload, NULL, live_gen, false);
   _feed_settle_replay(false);
  }

bool OAFeedAPI::_feed_replay_done(void)
  {
   if(m_feed_replay_orders_waiting)
      return false;
   return m_feed_replay_waiting.Get("ltp").Size() == 0 && m_feed_replay_waiting.Get("quote").Size() == 0 &&
          m_feed_replay_waiting.Get("depth").Size() == 0;
  }

//--- Python _settle_replay: queues the reconnect hook once the server has
//--- answered the whole replay, or when the wait is over (expired), and
//--- delivers the queued hooks.
void OAFeedAPI::_feed_settle_replay(const bool expired)
  {
   bool report = false;
   OAJson unanswered;
   if(m_feed_replay_active && (_feed_replay_done() || expired))
     {
      m_feed_replay_active = false;
      m_feed_replay_deadline = 0;
      if(!_feed_replay_done())
        {
         report = true;
         unanswered.SetJson("ltp", m_feed_replay_waiting.Get("ltp"));
         unanswered.SetJson("quote", m_feed_replay_waiting.Get("quote"));
         unanswered.SetJson("depth", m_feed_replay_waiting.Get("depth"));
         unanswered.SetBool("orders", m_feed_replay_orders_waiting);
        }
      OAJson *p = new OAJson();
      p.Copy(m_feed_replay_payload);
      p.SetJson("subscriptions", m_feed_replay_accepted);
      _feed_post(OAFEED_EV_RECONNECT, p, NULL, m_feed_replay_gen, false);
     }
   if(report)
     {
      OAJson err;
      _feed_server_error(err, "REPLAY_NOT_ACKNOWLEDGED", "the server did not answer");
      OAJson ctx;
      ctx.SetString("kind", "server");
      ctx.SetNull("callback");
      ctx.SetString("code", "REPLAY_NOT_ACKNOWLEDGED");
      ctx.SetNull("message");
      ctx.SetJson("unanswered", unanswered);
      _feed_report(err, "Server error: REPLAY_NOT_ACKNOWLEDGED: the server did not answer", ctx);
     }
   _feed_drain();
  }

//--- Python ReplayTracker._answered_key: the mode an entry answers, or "".
//--- A refused entry carries no mode: it counts for the first mode still
//--- waiting for that instrument (replies arrive in the order sent).
string OAFeedAPI::_feed_replay_answered_key(OAJson *exchange, OAJson *symbol, OAJson *mode)
  {
   if(!mode.IsNull())
     {
      string label = _oafeed_pystr(mode);
      StringToLower(label);
      string key = "";
      if(label == "ltp" || label == "1")
         key = "ltp";
      else
         if(label == "quote" || label == "2")
            key = "quote";
         else
            if(label == "depth" || label == "3")
               key = "depth";
      if(key != "" && _feed_find(m_feed_replay_waiting.Get(key), exchange, symbol) >= 0)
         return key;
      return "";
     }
   for(int m = 1; m <= 3; m++)
     {
      string k = _feed_mode_key(m);
      if(_feed_find(m_feed_replay_waiting.Get(k), exchange, symbol) >= 0)
         return k;
     }
   return "";
  }

//--- Python ReplayTracker.subscribe_reply.
void OAFeedAPI::_feed_replay_take_subscribe(OAJson &reply)
  {
   OAJson *entries = reply.Get("subscriptions");
   int n = entries.IsArray() ? entries.Size() : 0;
   for(int i = 0; i < n; i++)
     {
      OAJson *entry = entries.At(i);
      if(!entry.IsObject())
         continue;
      OAJson *exchange = entry.Get("exchange");
      OAJson *symbol = entry.Get("symbol");
      string key = _feed_replay_answered_key(exchange, symbol, entry.Get("mode"));
      if(key == "")
         continue;
      OAJson *waiting = m_feed_replay_waiting.Get(key);
      int idx = _feed_find(waiting, exchange, symbol);
      if(idx >= 0)
         waiting.RemoveAt(idx);
      if(_oafeed_is(entry.Get("status"), "success"))
        {
         OAJson *accepted = m_feed_replay_accepted.Get(key).Add();
         accepted.SetJson("symbol", symbol);
         accepted.SetJson("exchange", exchange);
        }
     }
  }

void OAFeedAPI::_feed_on_orders_reply(OAJson &message)
  {
   string status = message.Has("status") ? _oafeed_pystr(message.Get("status")) : "?";
   _feed_log(1, "SUB", "Order updates | " + _oafeed_pystr(message.Get("type")) + " | Status: " + status);
   _feed_log(2, "SUB", "Full response: " + message.ToString());
   if(_oafeed_is(message.Get("type"), "subscribe_orders"))
     {
      //--- Python ReplayTracker.orders_reply
      if(m_feed_replay_active && m_feed_replay_orders_waiting)
        {
         m_feed_replay_orders_waiting = false;
         m_feed_replay_accepted.SetBool("orders", _oafeed_is(message.Get("status"), "success"));
        }
      _feed_settle_replay(false);
     }
  }

void OAFeedAPI::_feed_on_subscribe_reply(OAJson &message)
  {
   OAJson *subs = message.Get("subscriptions");
   int n = subs.IsArray() ? subs.Size() : 0;
   for(int i = 0; i < n; i++)
     {
      OAJson *sub = subs.At(i);
      if(!sub.IsObject())
         continue;
      string sym = sub.Has("symbol") ? _oafeed_pystr(sub.Get("symbol")) : "?";
      string exch = sub.Has("exchange") ? _oafeed_pystr(sub.Get("exchange")) : "?";
      string status = sub.Has("status") ? _oafeed_pystr(sub.Get("status")) : "?";
      //--- the server names the mode ("LTP"); older ones number it
      OAJson *mode = sub.Get("mode");
      string mode_name = "Unknown";
      if(mode.IsNumber() && (mode.Dbl() == 1.0 || mode.Dbl() == 2.0 || mode.Dbl() == 3.0))
         mode_name = _feed_mode_label((int)mode.Dbl());
      else
         if(_oafeed_truthy(mode))
            mode_name = _oafeed_pystr(mode);
      _feed_log(1, "SUB", exch + ":" + sym + " | Mode: " + mode_name + " | Status: " + status);
     }
   _feed_log(2, "SUB", "Full response: " + message.ToString());
   if(m_feed_replay_active)
      _feed_replay_take_subscribe(message);
   _feed_settle_replay(false);
  }

//--- Account-level order updates: stored most recent first (capped), then
//--- the order callback gets its own copy.
void OAFeedAPI::_feed_on_order_update(OAJson &message)
  {
   m_feed_order_data.AppendJson(message);
   while(m_feed_order_data.Size() > OA_FEED_ORDER_HISTORY)
      m_feed_order_data.RemoveAt(0);
   if(m_verbose >= 2)
     {
      string sym = message.Has("symbol") ? _oafeed_pystr(message.Get("symbol")) : "?";
      string st = message.Has("order_status") ? _oafeed_pystr(message.Get("order_status")) : "?";
      string filled = message.Has("filled_quantity") ? _oafeed_pystr(message.Get("filled_quantity")) : "0";
      string qty = message.Has("quantity") ? _oafeed_pystr(message.Get("quantity")) : "0";
      string avg = message.Has("average_price") ? _oafeed_pystr(message.Get("average_price")) : "0";
      string oid = message.Has("orderid") ? _oafeed_pystr(message.Get("orderid")) : "?";
      _feed_log(2, "ORDER", _oafeed_ljust(sym, 20) + " | " + _oafeed_ljust(st, 10) + " | Qty: " + filled + "/" +
                qty + " | Avg: " + avg + " | ID: " + oid);
     }
   OAFeedCallback cb = m_feed_order_callback;
   if(cb != NULL)
     {
      OAJson copy;
      copy.Copy(message);
      cb(copy);
     }
  }

//--- Python _on_market_data with _feed_ticks.ltp_update / quote_update /
//--- depth_update / callback_message.
void OAFeedAPI::_feed_on_market_data(OAJson &message)
  {
   OAJson *exchange = message.Get("exchange");
   OAJson *symbol = message.Get("symbol");
   if(!_oafeed_truthy(exchange) || !_oafeed_truthy(symbol))
      return;
   OAJson *mode_value = message.Get("mode");
   int mode = 0;
   if(mode_value.IsNumber())
     {
      double d = mode_value.Dbl();
      if(d == 1.0)
         mode = 1;
      else
         if(d == 2.0)
            mode = 2;
         else
            if(d == 3.0)
               mode = 3;
     }
   if(mode == 0)
      return;
   OAJson empty;
   empty.MakeObject();
   OAJson *md = message.Has("data") ? message.Get("data") : GetPointer(empty);
   if(!md.IsObject())
     {
      if(md.IsNull())
        {
         OAJson err;
         err.SetString("type", "TypeError");
         err.SetString("text", "argument of type 'NoneType' is not iterable");
         OAJson ctx;
         ctx.SetString("kind", "frame");
         ctx.SetNull("callback");
         ctx.SetString("message", message.ToString());
         _feed_report(err, "Error handling message: " + err.Str("text"), ctx);
        }
      return;
     }
   string key = _oafeed_pystr(exchange) + ":" + _oafeed_pystr(symbol);
   OAJson update;
   OAFeedCallback cb = NULL;
   if(mode == 1)
     {
      if(!md.Has("ltp"))
         return;
      update.SetJson("ltp", md.Get("ltp"));
      if(md.Has("timestamp"))
         update.SetJson("timestamp", md.Get("timestamp"));
      else
         update.SetInt("timestamp", _feed_now_ms());
      //--- the last trade time arrives at the top level, or nested one level down
      if(md.Has("ltt"))
         update.SetJson("ltt", md.Get("ltt"));
      else
        {
         OAJson *inner = md.Get("data");
         if(inner.IsObject() && inner.Has("ltt"))
            update.SetJson("ltt", inner.Get("ltt"));
        }
      OAJson entry;
      entry.SetJson("price", update.Get("ltp"));
      entry.SetJson("timestamp", update.Get("timestamp"));
      m_feed_ltp_data.SetJson(key, entry);
      _feed_log(2, "LTP", _oafeed_ljust(key, 20) + " | LTP: " + _oafeed_pystr(update.Get("ltp")));
      cb = m_feed_ltp_callback;
     }
   else
      if(mode == 2)
        {
         //--- the quote fields in order, each from the first name the server sent, else 0
         string fields[14] = {"open", "high", "low", "close", "ltp", "volume", "last_trade_quantity",
                              "avg_trade_price", "change", "change_percent", "ltt", "total_buy_quantity",
                              "total_sell_quantity", "oi"
                             };
         for(int i = 0; i < 14; i++)
           {
            string field = fields[i];
            string first = field;
            string second = "";
            if(field == "last_trade_quantity")
              {
               first = "last_quantity";
               second = "last_trade_quantity";
              }
            else
               if(field == "avg_trade_price")
                 {
                  first = "average_price";
                  second = "avg_trade_price";
                 }
            if(md.Has(first))
               update.SetJson(field, md.Get(first));
            else
               if(second != "" && md.Has(second))
                  update.SetJson(field, md.Get(second));
               else
                  update.SetInt(field, 0);
           }
         if(md.Has("timestamp"))
            update.SetJson("timestamp", md.Get("timestamp"));
         else
            update.SetInt("timestamp", _feed_now_ms());
         m_feed_quotes_data.SetJson(key, update);
         if(m_verbose >= 2)
            _feed_log(2, "QUOTE", _oafeed_ljust(key, 20) + " | O: " + _oafeed_ljust(_oafeed_pystr(update.Get("open")), 10) +
                      " H: " + _oafeed_ljust(_oafeed_pystr(update.Get("high")), 10) +
                      " L: " + _oafeed_ljust(_oafeed_pystr(update.Get("low")), 10) +
                      " C: " + _oafeed_ljust(_oafeed_pystr(update.Get("close")), 10) +
                      " LTP: " + _oafeed_pystr(update.Get("ltp")));
         cb = m_feed_quote_callback;
        }
      else
        {
         if(!md.Has("depth"))
            return;
         if(md.Has("ltp"))
            update.SetJson("ltp", md.Get("ltp"));
         else
            update.SetInt("ltp", 0);
         if(md.Has("timestamp"))
            update.SetJson("timestamp", md.Get("timestamp"));
         else
            update.SetInt("timestamp", _feed_now_ms());
         update.SetJson("depth", md.Get("depth"));
         m_feed_depth_data.SetJson(key, update);
         _feed_log(2, "DEPTH", _oafeed_ljust(key, 20) + " | LTP: " + _oafeed_pystr(update.Get("ltp")));
         if(m_verbose >= 2)
            _feed_print_depth_ladder(update);
         cb = m_feed_depth_callback;
        }
   if(cb != NULL)
     {
      //--- a clean copy: editing it does not change what get_* returns
      OAJson clean;
      clean.SetString("type", "market_data");
      clean.SetJson("symbol", symbol);
      clean.SetJson("exchange", exchange);
      clean.SetJson("mode", mode_value);
      clean.SetJson("data", update);
      cb(clean);
     }
  }

//--- Python _feed_ticks.depth_ladder: the buy and sell levels side by side.
void OAFeedAPI::_feed_print_depth_ladder(OAJson &update)
  {
   OAJson *depth = update.Get("depth");
   OAJson *buy = depth.IsObject() ? depth.Get("buy") : depth.Get("");
   OAJson *sell = depth.IsObject() ? depth.Get("sell") : depth.Get("");
   int nb = buy.IsArray() ? buy.Size() : 0;
   int ns = sell.IsArray() ? sell.Size() : 0;
   string indent = "         ";
   string heading = _oafeed_ljust("Price", 10) + " " + _oafeed_ljust("Qty", 10) + " " + _oafeed_ljust("Orders", 8);
   string dashes = "";
   StringInit(dashes, 62, '-');
   Print(indent + _oafeed_ljust("BUY", 30) + " | " + _oafeed_ljust("SELL", 30));
   Print(indent + heading + " | " + heading);
   Print(indent + dashes);
   int rows = MathMax(MathMax(nb, ns), 1);
   string names[3] = {"price", "quantity", "orders"};
   for(int i = 0; i < rows; i++)
     {
      string line = "";
      for(int side = 0; side < 2; side++)
        {
         OAJson *levels = (side == 0) ? buy : sell;
         int count = (side == 0) ? nb : ns;
         OAJson *level = (i < count) ? levels.At(i) : levels.Get("");
         string cells[3];
         for(int c = 0; c < 3; c++)
            cells[c] = (level.IsObject() && level.Has(names[c])) ? _oafeed_pystr(level.Get(names[c])) : "-";
         string text = _oafeed_ljust(cells[0], 10) + " " + _oafeed_ljust(cells[1], 10) + " " + _oafeed_ljust(cells[2], 8);
         line += (side == 0) ? text : " | " + text;
        }
      Print(indent + line);
     }
  }

//+------------------------------------------------------------------+
//| Requests                                                         |
//+------------------------------------------------------------------+
//--- Python _valid_instruments: a {"symbol","exchange"} entry for each
//--- instrument that has both (exchange_token stands in for a missing
//--- symbol). The others are logged and skipped.
void OAFeedAPI::_feed_valid_instruments(OAJson &instruments, OAJson &valid)
  {
   valid.MakeArray();
   int n = 0;
   bool single = false;
   if(instruments.IsArray())
      n = instruments.Size();
   else
      if(instruments.IsObject())
        {
         n = 1;
         single = true;
        }
   for(int i = 0; i < n; i++)
     {
      OAJson *item = single ? GetPointer(instruments) : instruments.At(i);
      if(!item.IsObject())
        {
         _feed_log(1, "ERROR", "Invalid instrument: " + item.ToString());
         continue;
        }
      OAJson *exchange = item.Get("exchange");
      OAJson *symbol = item.Get("symbol");
      OAJson *token = item.Get("exchange_token");
      //--- only exchange_token given: it stands in for the symbol
      if(!_oafeed_truthy(symbol) && _oafeed_truthy(token))
         symbol = token;
      if(!_oafeed_truthy(exchange) || !_oafeed_truthy(symbol))
        {
         _feed_log(1, "ERROR", "Invalid instrument: " + item.ToString());
         continue;
        }
      OAJson *entry = valid.Add();
      entry.SetJson("symbol", symbol);
      entry.SetJson("exchange", exchange);
     }
  }

void OAFeedAPI::_feed_log_not_ready(void)
  {
   if(m_feed_phase != OAFEED_OPEN && m_feed_phase != OAFEED_LIVE)
      _feed_log(1, "ERROR", "Not connected to WebSocket server");
   else
      _feed_log(1, "ERROR", "Not authenticated with WebSocket server");
  }

//--- Python _subscribe (mode 1 LTP, 2 Quote, 3 Depth): the request is
//--- recorded first, then the frame is sent if the feed is live.
bool OAFeedAPI::_feed_subscribe(const int mode, OAJson &instruments, OAFeedCallback on_data_received)
  {
   bool live = (m_feed_phase == OAFEED_LIVE);
   if(!live)
      _feed_log_not_ready();
   if(on_data_received != NULL)
     {
      if(mode == 1)
         m_feed_ltp_callback = on_data_received;
      else
         if(mode == 2)
            m_feed_quote_callback = on_data_received;
         else
            m_feed_depth_callback = on_data_received;
     }
   OAJson valid;
   _feed_valid_instruments(instruments, valid);
   OAJson *store = _feed_store(mode);
   int n = valid.Size();
   for(int i = 0; i < n; i++)
     {
      OAJson *entry = valid.At(i);
      OAJson *exchange = entry.Get("exchange");
      OAJson *symbol = entry.Get("symbol");
      int idx = _feed_find(store, exchange, symbol);
      if(idx >= 0)
         store.At(idx).Copy(entry);
      else
         store.AppendJson(entry);
      if(live)
         _feed_log(1, "SUB", "Subscribing " + _oafeed_pystr(exchange) + ":" + _oafeed_pystr(symbol) + " " +
                   _feed_mode_label(mode) + "...");
     }
   if(!live || n == 0)
      return false;
   return _feed_send_subscribe(mode, valid);
  }

//--- Python _unsubscribe: the instruments leave the requested set (so a
//--- reconnect does not replay them) and the cache; the frame is sent if
//--- the feed is live.
bool OAFeedAPI::_feed_unsubscribe(const int mode, OAJson &instruments)
  {
   OAJson valid;
   _feed_valid_instruments(instruments, valid);
   OAJson *store = _feed_store(mode);
   OAJson *cache = _feed_cache(mode);
   int n = valid.Size();
   for(int i = 0; i < n; i++)
     {
      OAJson *entry = valid.At(i);
      OAJson *exchange = entry.Get("exchange");
      OAJson *symbol = entry.Get("symbol");
      string ex = _oafeed_pystr(exchange);
      string sym = _oafeed_pystr(symbol);
      _feed_log(1, "UNSUB", "Unsubscribing " + ex + ":" + sym + " " + _feed_mode_label(mode));
      int idx = _feed_find(store, exchange, symbol);
      if(idx >= 0)
         store.RemoveAt(idx);
      cache.Remove(ex + ":" + sym);
     }
   if(n == 0 || m_feed_phase != OAFEED_LIVE)
      return false;
   return _feed_send_unsubscribe(mode, valid);
  }

//+------------------------------------------------------------------+
//| Public: connection                                               |
//+------------------------------------------------------------------+
bool OAFeedAPI::connect(void)
  {
   if(_feed_blocked())
      return false;
   //--- a user connect re-arms the automatic reconnect that disconnect() stopped
   if(m_feed_phase == OAFEED_STOPPED)
      _feed_set_link(OAFEED_IDLE);
   return _feed_do_connect(true);
  }

void OAFeedAPI::disconnect(void)
  {
   ENUM_OAWS_STATE socket_state = m_feed_ws.State();
   ulong socket_gen = m_feed_ws.Generation();
   ENUM_OAFEED_PHASE was_phase = m_feed_phase;
   long was_seq = m_feed_seq;
   //--- a graceful shutdown: no automatic reconnect
   m_feed_restoring = false;
   _feed_set_link(OAFEED_STOPPED);
   m_feed_replay_active = false;
   m_feed_replay_deadline = 0;
   m_feed_rc_active = false;
   m_feed_rc_awaiting_auth = false;
   _feed_clear_requests();
   if(was_phase == OAFEED_LIVE)
      _feed_post_disconnect(was_seq, false, 0, "disconnect() called", true, NULL, false);
   _feed_drain();
   //--- close the socket, unless a hook already opened a new one
   if(socket_state != OAWS_NONE && m_feed_ws.Generation() == socket_gen)
     {
      bool was_open = (was_phase == OAFEED_OPEN || was_phase == OAFEED_LIVE);
      m_feed_ws.Close(1000, "", was_open ? m_feed_t_disconnect : 0);
      _feed_log(1, "WS", "Disconnected from " + m_feed_ws_url);
     }
  }

int OAFeedAPI::poll(const int max_ms)
  {
#ifndef OPENALGO_ALLOW_IN_TESTER
   if(MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION))
      return 0;
#endif
   if(m_feed_polling)
      return 0;
   m_feed_polling = true;
   int handled = _feed_pump(max_ms);
   if(m_feed_replay_active && m_feed_replay_deadline > 0 && GetTickCount64() >= m_feed_replay_deadline)
      _feed_settle_replay(true);
   _feed_rc_service();
   _feed_drain();
   m_feed_polling = false;
   return handled;
  }

//+------------------------------------------------------------------+
//| Public: subscriptions                                            |
//+------------------------------------------------------------------+
bool OAFeedAPI::subscribe_ltp(OAJson &instruments, OAFeedCallback on_data_received)
  {
   return _feed_subscribe(1, instruments, on_data_received);
  }

bool OAFeedAPI::unsubscribe_ltp(OAJson &instruments)
  {
   return _feed_unsubscribe(1, instruments);
  }

bool OAFeedAPI::subscribe_quote(OAJson &instruments, OAFeedCallback on_data_received)
  {
   return _feed_subscribe(2, instruments, on_data_received);
  }

bool OAFeedAPI::unsubscribe_quote(OAJson &instruments)
  {
   return _feed_unsubscribe(2, instruments);
  }

bool OAFeedAPI::subscribe_depth(OAJson &instruments, OAFeedCallback on_data_received)
  {
   return _feed_subscribe(3, instruments, on_data_received);
  }

bool OAFeedAPI::unsubscribe_depth(OAJson &instruments)
  {
   return _feed_unsubscribe(3, instruments);
  }

bool OAFeedAPI::subscribe_orders(OAFeedCallback on_order_update)
  {
   bool live = (m_feed_phase == OAFEED_LIVE);
   if(!live)
      _feed_log_not_ready();
   if(on_order_update != NULL)
      m_feed_order_callback = on_order_update;
   m_feed_orders_subscribed = true;
   if(!live)
      return false;
   _feed_log(1, "SUB", "Subscribing to order updates...");
   OAJson msg;
   msg.SetString("action", "subscribe_orders");
   string err = "";
   if(!_feed_send(msg, err))
     {
      _feed_log(1, "ERROR", "Error sending order subscription: " + err);
      return false;
     }
   return true;
  }

bool OAFeedAPI::unsubscribe_orders(void)
  {
   m_feed_orders_subscribed = false;
   if(m_feed_phase != OAFEED_LIVE)
      return false;
   _feed_log(1, "UNSUB", "Unsubscribing from order updates");
   OAJson msg;
   msg.SetString("action", "unsubscribe_orders");
   string err = "";
   if(!_feed_send(msg, err))
     {
      _feed_log(1, "ERROR", "Error sending order unsubscription: " + err);
      return false;
     }
   return true;
  }

//+------------------------------------------------------------------+
//| Public: cached data                                              |
//+------------------------------------------------------------------+
OAJson *OAFeedAPI::get_subscriptions(void)
  {
   _feed_build_subscriptions(m_feed_view_subscriptions);
   return GetPointer(m_feed_view_subscriptions);
  }

OAJson *OAFeedAPI::get_orders(void)
  {
   m_feed_view_orders.Clear();
   m_feed_view_orders.SetArray("orders");
   OAJson *orders = m_feed_view_orders.Get("orders");
   for(int i = m_feed_order_data.Size() - 1; i >= 0; i--)
      orders.AppendJson(m_feed_order_data.At(i));
   return GetPointer(m_feed_view_orders);
  }

OAJson *OAFeedAPI::get_ltp(const string exchange, const string symbol)
  {
   m_feed_view_ltp.Clear();
   m_feed_view_ltp.SetObject("ltp");
   OAJson *root = m_feed_view_ltp.Get("ltp");
   int n = m_feed_ltp_data.Size();
   for(int i = 0; i < n; i++)
     {
      //--- key format "EXCHANGE:SYMBOL"
      string parts[];
      if(StringSplit(m_feed_ltp_data.KeyAt(i), ':', parts) < 2)
         continue;
      string ex = parts[0];
      string sym = parts[1];
      if(exchange != "" && ex != exchange)
         continue;
      if(symbol != "" && sym != symbol)
         continue;
      if(!root.Has(ex))
         root.SetObject(ex);
      OAJson *data = m_feed_ltp_data.At(i);
      OAJson *by_exchange = root.Get(ex);
      by_exchange.SetObject(sym);
      OAJson *item = by_exchange.Get(sym);
      item.SetJson("timestamp", data.Get("timestamp"));
      item.SetJson("ltp", data.Get("price"));
     }
   return GetPointer(m_feed_view_ltp);
  }

OAJson *OAFeedAPI::get_quotes(const string exchange, const string symbol)
  {
   m_feed_view_quotes.Clear();
   m_feed_view_quotes.SetObject("quote");
   OAJson *root = m_feed_view_quotes.Get("quote");
   string fields[15] = {"timestamp", "open", "high", "low", "close", "ltp", "volume", "last_trade_quantity",
                        "avg_trade_price", "change", "change_percent", "ltt", "total_buy_quantity",
                        "total_sell_quantity", "oi"
                       };
   int n = m_feed_quotes_data.Size();
   for(int i = 0; i < n; i++)
     {
      string parts[];
      if(StringSplit(m_feed_quotes_data.KeyAt(i), ':', parts) < 2)
         continue;
      string ex = parts[0];
      string sym = parts[1];
      if(exchange != "" && ex != exchange)
         continue;
      if(symbol != "" && sym != symbol)
         continue;
      if(!root.Has(ex))
         root.SetObject(ex);
      OAJson *data = m_feed_quotes_data.At(i);
      OAJson *by_exchange = root.Get(ex);
      by_exchange.SetObject(sym);
      OAJson *item = by_exchange.Get(sym);
      for(int f = 0; f < 15; f++)
        {
         if(data.Has(fields[f]))
            item.SetJson(fields[f], data.Get(fields[f]));
         else
            item.SetInt(fields[f], 0);
        }
     }
   return GetPointer(m_feed_view_quotes);
  }

OAJson *OAFeedAPI::get_depth(const string exchange, const string symbol)
  {
   m_feed_view_depth.Clear();
   m_feed_view_depth.SetObject("depth");
   OAJson *root = m_feed_view_depth.Get("depth");
   int n = m_feed_depth_data.Size();
   for(int i = 0; i < n; i++)
     {
      string parts[];
      if(StringSplit(m_feed_depth_data.KeyAt(i), ':', parts) < 2)
         continue;
      string ex = parts[0];
      string sym = parts[1];
      if(exchange != "" && ex != exchange)
         continue;
      if(symbol != "" && sym != symbol)
         continue;
      if(!root.Has(ex))
         root.SetObject(ex);
      OAJson *data = m_feed_depth_data.At(i);
      OAJson *by_exchange = root.Get(ex);
      by_exchange.SetObject(sym);
      OAJson *item = by_exchange.Get(sym);
      if(data.Has("timestamp"))
         item.SetJson("timestamp", data.Get("timestamp"));
      else
         item.SetInt("timestamp", _feed_now_ms());
      if(data.Has("ltp"))
         item.SetJson("ltp", data.Get("ltp"));
      else
         item.SetInt("ltp", 0);
      OAJson *depth = data.Get("depth");
      for(int side = 0; side < 2; side++)
        {
         string book_key = (side == 0) ? "buyBook" : "sellBook";
         item.SetObject(book_key);
         OAJson *book = item.Get(book_key);
         OAJson *levels = depth.IsObject() ? depth.Get((side == 0) ? "buy" : "sell") : depth.Get("");
         int count = levels.IsArray() ? levels.Size() : 0;
         for(int k = 0; k < count; k++)
           {
            OAJson *level = levels.At(k);
            string level_num = IntegerToString(k + 1);
            book.SetObject(level_num);
            OAJson *slot = book.Get(level_num);
            slot.SetDouble("price", level.Dbl("price", 0.0));
            slot.SetInt("qty", level.Int("quantity", 0));
            slot.SetInt("orders", level.Int("orders", 0));
           }
         //--- fewer than 5 levels: complete the structure with empty ones
         for(int k = count; k < 5; k++)
           {
            string level_num = IntegerToString(k + 1);
            book.SetObject(level_num);
            OAJson *slot = book.Get(level_num);
            slot.SetDouble("price", 0.0);
            slot.SetInt("qty", 0);
            slot.SetInt("orders", 0);
           }
        }
     }
   return GetPointer(m_feed_view_depth);
  }

//+------------------------------------------------------------------+
//| Public: hooks                                                    |
//+------------------------------------------------------------------+
OAFeedHook OAFeedAPI::on_connect(OAFeedHook callback)
  {
   if(callback == NULL)
     {
      _feed_log(1, "ERROR", "on_connect expects a callable, got NoneType");
      return NULL;
     }
   int n = ArraySize(m_feed_hooks_connect);
   ArrayResize(m_feed_hooks_connect, n + 1);
   m_feed_hooks_connect[n] = callback;
   return callback;
  }

OAFeedHook OAFeedAPI::on_disconnect(OAFeedHook callback)
  {
   if(callback == NULL)
     {
      _feed_log(1, "ERROR", "on_disconnect expects a callable, got NoneType");
      return NULL;
     }
   int n = ArraySize(m_feed_hooks_disconnect);
   ArrayResize(m_feed_hooks_disconnect, n + 1);
   m_feed_hooks_disconnect[n] = callback;
   return callback;
  }

OAFeedHook OAFeedAPI::on_reconnect(OAFeedHook callback)
  {
   if(callback == NULL)
     {
      _feed_log(1, "ERROR", "on_reconnect expects a callable, got NoneType");
      return NULL;
     }
   int n = ArraySize(m_feed_hooks_reconnect);
   ArrayResize(m_feed_hooks_reconnect, n + 1);
   m_feed_hooks_reconnect[n] = callback;
   return callback;
  }

OAFeedErrorHook OAFeedAPI::on_error(OAFeedErrorHook callback)
  {
   if(callback == NULL)
     {
      _feed_log(1, "ERROR", "on_error expects a callable, got NoneType");
      return NULL;
     }
   int n = ArraySize(m_feed_hooks_error);
   ArrayResize(m_feed_hooks_error, n + 1);
   m_feed_hooks_error[n] = callback;
   return callback;
  }

bool OAFeedAPI::remove_hook(OAFeedHook callback)
  {
   bool a = _oafeed_remove_hook(m_feed_hooks_connect, callback);
   bool b = _oafeed_remove_hook(m_feed_hooks_disconnect, callback);
   bool c = _oafeed_remove_hook(m_feed_hooks_reconnect, callback);
   return a || b || c;
  }

bool OAFeedAPI::remove_hook(OAFeedErrorHook callback)
  {
   return _oafeed_remove_error_hook(m_feed_hooks_error, callback);
  }

#endif // OPENALGO_FEED_MQH
//+------------------------------------------------------------------+
