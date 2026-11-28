//+------------------------------------------------------------------+
//|                                                    CheckFeed.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Compile-only check of the WebSocket feed: OAFeedAPI (Feed.mqh)   |
//| and OAWebSocket (Core/WebSocket.mqh). Feed.mqh is compiled with  |
//| OA_PARENT_FEEDAPI set to another class, as OpenAlgo.mqh chains   |
//| the modules, and through a class that is built like class api.  |
//| Every call sits in a function that OnStart never calls, so       |
//| running this script opens no connection and places no order.     |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024-2026, OpenAlgo"
#property link      "https://www.openalgo.in"
#property version   "1.00"

#include <OpenAlgo/Core/Base.mqh>

//--- a stand-in for the module before Feed.mqh in the chain
class CheckFeedParent : public OABase
  {
public:
   int               parent_marker(void) const { return 1; }
  };

#define OA_PARENT_FEEDAPI CheckFeedParent
#include <OpenAlgo/Feed.mqh>

//--- built like class api in OpenAlgo.mqh
class CheckFeedApi : public OAFeedAPI
  {
public:
                     CheckFeedApi(const string api_key, const string host = "http://127.0.0.1:5000",
                                  const string version = "v1", const double timeout = 120.0, const int ws_port = 0,
                                  const string ws_url = "", const int verbose = 0, const bool auto_reconnect = true)
     {
      _init(api_key, host, version, timeout, verbose);
      _init_feed(host, ws_port, ws_url, verbose, auto_reconnect);
     }
  };

//+------------------------------------------------------------------+
//| Callbacks                                                        |
//+------------------------------------------------------------------+
void CheckOnLtp(OAJson &data)
  {
   Print(data.Str("symbol"), " ", data.Dbl("data.ltp"));
  }

void CheckOnQuote(OAJson &data)
  {
   Print(data.Str("symbol"), " ", data.Dbl("data.volume"));
  }

void CheckOnDepth(OAJson &data)
  {
   Print(data.Str("symbol"), " ", data.Dbl("data.depth.buy.0.price"));
  }

void CheckOnOrder(OAJson &data)
  {
   Print(data.Str("orderid"), " ", data.Str("order_status"));
  }

void CheckOnConnect(OAJson &event)
  {
   Print(event.Str("event"), " ", event.Int("seq"), " ", event.Bool("reconnect"));
  }

void CheckOnDisconnect(OAJson &event)
  {
   Print(event.Str("event"), " ", event.Str("reason"), " ", event.Bool("will_reconnect"));
  }

void CheckOnReconnect(OAJson &event)
  {
   Print(event.Str("event"), " ", event.Get("subscriptions").ToString());
  }

void CheckOnError(OAJson &error, OAJson &context)
  {
   Print(error.Str("type"), " ", error.Str("text"), " ", context.Str("kind"));
  }

//+------------------------------------------------------------------+
//| OAFeedAPI: every public method                                   |
//+------------------------------------------------------------------+
void CheckFeedMethods(void)
  {
   OAFeedAPI plain;
   OAFeedAPI feed("api_key", "https://demo.openalgo.in", "v1", 0, "", 1, true);
   CheckFeedApi client("api_key");
   CheckFeedApi custom("api_key", "http://127.0.0.1:5000", "v1", 30.0, 8765, "ws://127.0.0.1:8765", 2, false);

   OAJson instruments;
   instruments.Add().SetString("exchange", "NSE").SetString("symbol", "RELIANCE");
   instruments.Add().SetString("exchange", "NSE").SetString("symbol", "INFY");

   //--- connection
   bool ok = feed.connect();
   ok = ok && plain.connect() && client.connect() && custom.connect();
   ok = client.subscribe_ltp(instruments, CheckOnLtp) && client.poll() >= 0 && ok;

   //--- subscriptions
   ok = feed.subscribe_ltp(instruments);
   ok = feed.subscribe_ltp(instruments, CheckOnLtp);
   ok = feed.unsubscribe_ltp(instruments);
   ok = feed.subscribe_quote(instruments);
   ok = feed.subscribe_quote(instruments, CheckOnQuote);
   ok = feed.unsubscribe_quote(instruments);
   ok = feed.subscribe_depth(instruments);
   ok = feed.subscribe_depth(instruments, CheckOnDepth);
   ok = feed.unsubscribe_depth(instruments);
   ok = feed.subscribe_orders();
   ok = feed.subscribe_orders(CheckOnOrder);
   ok = feed.unsubscribe_orders();

   //--- cached data
   OAJson *r = feed.get_subscriptions();
   Print(r.ToString());
   r = feed.get_orders();
   Print(r.ToString());
   r = feed.get_ltp();
   r = feed.get_ltp("NSE");
   r = feed.get_ltp("NSE", "RELIANCE");
   Print(r.Dbl("ltp.NSE.RELIANCE.ltp"));
   r = feed.get_quotes();
   r = feed.get_quotes("NSE", "RELIANCE");
   Print(r.Dbl("quote.NSE.RELIANCE.volume"));
   r = feed.get_depth();
   r = feed.get_depth("NSE", "RELIANCE");
   Print(r.Dbl("depth.NSE.RELIANCE.buyBook.1.price"));

   //--- hooks
   OAFeedHook h = feed.on_connect(CheckOnConnect);
   h = feed.on_disconnect(CheckOnDisconnect);
   h = feed.on_reconnect(CheckOnReconnect);
   OAFeedErrorHook eh = feed.on_error(CheckOnError);
   bool removed = feed.remove_hook(CheckOnConnect);
   removed = feed.remove_hook(CheckOnDisconnect) || removed;
   removed = feed.remove_hook(CheckOnReconnect) || removed;
   removed = feed.remove_hook(CheckOnError) || removed;
   removed = feed.remove_hook(h) || feed.remove_hook(eh) || removed;

   //--- MQL5-only
   int handled = feed.poll();
   handled += feed.poll(50);

   //--- Python attributes
   Print(feed.connected(), " ", feed.authenticated(), " ", feed.ws_url(), " ", feed.ws_port());

   feed.disconnect();
   client.disconnect();

   //--- the REST surface of OABase and the parent class are still there
   Print(ok, removed, handled, feed.base_url(), feed.last_status(), feed.parent_marker());
   feed.close();
   client.close();

   //--- URL derivation (Python _feed_url.derive_ws_url)
   string ws_host = "";
   string ws_url = "";
   OAFeedDeriveWsUrl("https://demo.openalgo.in", 0, ws_host, ws_url);
   Print(ws_host, " ", ws_url);
  }

//+------------------------------------------------------------------+
//| OAWebSocket: every public method                                 |
//+------------------------------------------------------------------+
void CheckWebSocket(void)
  {
   OAWebSocket ws;
   bool ok = ws.Connect("ws://127.0.0.1:8765");
   ok = ws.Connect("wss://demo.openalgo.in/ws", 5000, "X-Test: 1\r\n") && ok;
   ok = ws.SendText("{\"action\":\"ping\"}") && ok;
   uchar bytes[];
   ArrayResize(bytes, 4);
   ok = ws.SendBinary(bytes) && ws.SendBinary(bytes, 2) && ok;
   ok = ws.Ping() && ws.Ping("hello") && ok;
   string text = "";
   int r = ws.ReceiveText(text);
   int opcode = 0;
   r += ws.Receive(bytes, opcode);
   ok = ws.KeepAlive(20000, 10000) && ok;
   ws.SetMaxMessageSize(1048576);
   ENUM_OAWS_STATE state = ws.State();
   Print(EnumToString(state), ws.IsOpen(), ws.IsSecure(), ws.Url(), ws.Host(), ws.Port(), ws.Generation(),
         ws.LastError(), ws.ErrorType(), ws.CloseReceived(), ws.CloseCode(), ws.CloseReason(),
         ws.LastReceiveTime(), ws.LastPongTime(), r, text);
   ok = ws.Close() && ok;
   ok = ws.Close(1001, "going away", 0) && ok;
   ws.Abort();
   ws.Reset();

   //--- free helpers
   bool secure = false;
   string host = "";
   string resource = "";
   string error = "";
   int port = 0;
   ok = OAWsUrlSplit("wss://demo.openalgo.in/ws", secure, host, port, resource, error) && ok;
   Print(ok, OAWsAcceptKey("dGhlIHNhbXBsZSBub25jZQ=="), OAWsBase64(bytes), secure, host, port, resource, error);
  }

//+------------------------------------------------------------------+
//| Script entry: nothing runs                                       |
//+------------------------------------------------------------------+
void OnStart(void)
  {
   Print("CheckFeed: compile-only check, nothing to run");
  }
//+------------------------------------------------------------------+
