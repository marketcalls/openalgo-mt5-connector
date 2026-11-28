//+------------------------------------------------------------------+
//|                                                     CheckAll.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Compile-only check of the umbrella include OpenAlgo.mqh: class   |
//| api (the whole module chain) and OAStrategy. Every public method |
//| is called with realistic arguments inside functions that OnStart |
//| never calls, so running this script sends no request, opens no   |
//| connection and never places an order.                            |
//| CheckAllWinINet.mq5 compiles the same file with                  |
//| OPENALGO_USE_WININET defined.                                    |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024-2026, OpenAlgo"
#property link      "https://www.openalgo.in"
#property version   "1.00"

#include <OpenAlgo/OpenAlgo.mqh>

//+------------------------------------------------------------------+
//| Construction and the OABase surface                              |
//+------------------------------------------------------------------+
void CheckConstruction(void)
  {
   api client("your_api_key");
   api local("your_api_key", "http://127.0.0.1:5000");
   api hosted("your_api_key", "https://demo.openalgo.in", "v1", 60.0);
   api custom("your_api_key", "http://127.0.0.1:5000", "v1", 120.0, 8765, "ws://127.0.0.1:8765", 1, false);
   api *heap = new api("your_api_key", "http://127.0.0.1:5000", "v1", 30.0, 0, "", 2, true);

   OAJson payload;
   payload.SetString("symbol", "NHPC").SetString("exchange", "NSE");
   OAJson *r = client.post("quotes", payload);
   OAJson keep;
   keep.Copy(r);
   r = client.response();
   int status = client.last_status();
   string raw = client.last_raw();
   string url = client.base_url();

   //--- the underscore helpers of OABase are public too
   r = client._post("quotes", payload);
   r = client._get("instruments", "exchange=NSE");
   r = client._get("sip/frequencies", "", false);
   r = client._get_text("instruments", "exchange=NSE&format=csv");
   r = client._request("GET", "intervals", "", "", "", false);
   r = client._error("bad input", "validation_error");
   string masked = client._mask("apikey=your_api_key");
   client._log(1, "message");
   int ms = client._timeout_ms();
   client._init("your_api_key", "http://127.0.0.1:5000", "v1", 120.0, 0);

   Print(keep.ToString(), r.ToString(), status, raw, url, masked, ms, local.base_url(), hosted.ws_url(),
         custom.ws_port(), heap.base_url(), OPENALGO_MQL5_VERSION, OAHttpTransportName());
   heap.close();
   delete heap;
   client.close();
  }

//+------------------------------------------------------------------+
//| Orders (OAOrderAPI)                                              |
//+------------------------------------------------------------------+
void CheckOrders(void)
  {
   api client("your_api_key", "http://127.0.0.1:5000");

   OAJson *r = client.placeorder("Python", "NHPC", "BUY", "NSE", "MARKET", "MIS", 1);
   r = client.placeorder("Python", "NHPC", "BUY", "NSE");
   r = client.placeorder("Python", "YESBANK", "BUY", "NSE", "LIMIT", "MIS", 1, 16, 0, 0);
   r = client.placeorder("Python", "RELIANCE", "SELL", "NSE", "SL", "MIS", 1, 1180.0, 1185.0);
   string order_id = r.Str("orderid");

   r = client.placesmartorder("Python", "TATAMOTORS", "SELL", "NSE", "MARKET", "MIS", 1, 5);
   r = client.placesmartorder("Python", "IDEA", "BUY", "NSE", "LIMIT", "MIS", 1, 5, 7.25, 0, 0);

   OAJson orders;
   orders.Add().SetString("symbol", "BHEL").SetString("exchange", "NSE").SetString("action", "BUY")
   .SetInt("quantity", 1).SetString("pricetype", "MARKET").SetString("product", "MIS");
   orders.Add().SetString("symbol", "ZOMATO").SetString("exchange", "NSE").SetString("action", "SELL")
   .SetInt("quantity", 1).SetString("pricetype", "MARKET").SetString("product", "MIS");
   r = client.basketorder("Python", orders);
   Print(r.Str("results.0.orderid"));

   r = client.splitorder("Python", "YESBANK", "SELL", "NSE", 105, 20, "MARKET", "MIS");
   r = client.splitorder("Python", "YESBANK", "SELL", "NSE", 105, 20, "LIMIT", "MIS", 16.5, 0, 0);

   r = client.orderstatus("250828000185002");
   r = client.orderstatus(order_id, "Test Strategy");
   Print(r.Str("data.order_status"));

   r = client.openposition("Test Strategy", "YESBANK", "NSE", "MIS");
   Print(r.Dbl("quantity"));

   r = client.modifyorder("250408001002736", "Python", "YESBANK", "BUY", "NSE", "LIMIT", "CNC", 1, 16.5);
   r = client.modifyorder(order_id, "Python", "YESBANK", "BUY", "NSE", "SL", "CNC", 1, 16.5, 0, 16.6);

   r = client.cancelorder("250408001002736");
   r = client.cancelorder(order_id, "Python");

   r = client.closeposition();
   r = client.closeposition("Python");

   r = client.cancelallorder();
   r = client.cancelallorder("Python");
   Print(r.Get("canceled_orders").Size());
  }

//+------------------------------------------------------------------+
//| GTT (OAGTTAPI)                                                   |
//+------------------------------------------------------------------+
void CheckGtt(void)
  {
   api client("your_api_key", "http://127.0.0.1:5000");

   OAJson *r = client.placegttorder("My GTT Strategy", "IDEA", "BUY", "NSE", "SINGLE", "CNC", 1, "LIMIT", 9.50,
                                    9.55, 0);
   r = client.placegttorder("My GTT Strategy", "RELIANCE", "BUY", "NSE", "SINGLE", "CNC", 1, "MARKET", 0, 0, 1450,
                            EMPTY_VALUE, EMPTY_VALUE, "2026-12-31");
   r = client.placegttorder("Bracket OCO", "INFY", "SELL", "NSE", "OCO", "CNC", 5, "LIMIT", 0, 1480, 1620, 1478,
                            1622);
   r = client.placegttorder("Python", "IDEA", "BUY", "NSE");
   string trigger_id = r.Str("trigger_id");

   r = client.modifygttorder(trigger_id, "My GTT Strategy", "IDEA", "BUY", "NSE", "SINGLE", "CNC", 1, "LIMIT",
                             9.60, 9.65, 0);
   r = client.modifygttorder("23132604291213", "Bracket OCO", "INFY", "SELL", "NSE", "OCO", "CNC", 5, "LIMIT", 0,
                             1485, 1625, 1483, 1627);

   r = client.cancelgttorder(trigger_id);
   r = client.cancelgttorder("23132604291205", "My GTT Strategy");

   r = client.gttorderbook();
   r = client.gttorderbook("all");
   Print(r.ToString());
  }

//+------------------------------------------------------------------+
//| Data (OADataAPI)                                                 |
//+------------------------------------------------------------------+
void CheckData(void)
  {
   api client("your_api_key", "http://127.0.0.1:5000");

   OAJson *r = client.quotes("RELIANCE", "NSE");
   Print(r.Dbl("data.ltp"));

   OAJson symbols;
   symbols.Add().SetString("symbol", "RELIANCE").SetString("exchange", "NSE");
   symbols.Add().SetString("symbol", "TCS").SetString("exchange", "NSE");
   symbols.Add().SetString("symbol", "NIFTY").SetString("exchange", "NSE_INDEX");
   r = client.multiquotes(symbols);
   for(int i = 0; i < r.Get("results").Size(); i++)
      Print(r.Str("results[" + IntegerToString(i) + "].symbol"), " ",
            r.Dbl("results[" + IntegerToString(i) + "].data.ltp"));

   r = client.depth("SBIN", "NSE");
   Print(r.Dbl("data.bids.0.price"), " ", r.Dbl("data.asks.0.price"));

   r = client.symbol("NIFTY30DEC25FUT", "NFO");
   Print(r.Int("data.lotsize"));

   r = client.search("NIFTY 26000 DEC CE", "NFO");
   r = client.search("RELIANCE");

   r = client.history("SBIN", "NSE", "5m", "2025-04-01", "2025-04-08");
   r = client.history("SBIN", "NSE", "D", "2024-01-01", "2025-01-01", "db");
   OAJson *candles = r.Get("data");
   for(int i = 0; i < candles.Size(); i++)
      Print(TimeToString((datetime)candles.At(i).Int("timestamp")), " ", candles.At(i).Dbl("close"));

   r = client.intervals();
   r = client.interval();
   r = client.expiry("NIFTY", "NFO", "options");
   r = client.instruments("NSE");
   r = client.instruments();
   r = client.syntheticfuture("NIFTY", "NSE_INDEX", "25NOV25");
   r = client.ticker("NSE:RELIANCE", "D", "2026-07-01", "2026-07-10");
   r = client.ticker("NSE:RELIANCE", "5m", "2026-07-01", "2026-07-10", "txt");
   Print(r.Str("data"));
  }

//+------------------------------------------------------------------+
//| Account (OAAccountAPI)                                           |
//+------------------------------------------------------------------+
void CheckAccount(void)
  {
   api client("your_api_key", "http://127.0.0.1:5000");

   OAJson *r = client.ping();
   r = client.funds();
   Print(r.Dbl("data.availablecash"));
   r = client.orderbook();
   r = client.tradebook();
   r = client.positionbook();
   r = client.holdings();
   r = client.analyzerstatus();
   Print(r.Bool("data.analyze_mode"));
   r = client.analyzertoggle(true);

   OAJson positions;
   positions.Add().SetString("symbol", "NIFTY25NOV2525000CE").SetString("exchange", "NFO")
   .SetString("action", "BUY").SetString("product", "NRML").SetString("pricetype", "MARKET")
   .SetInt("quantity", 75);
   r = client.margin(positions);
   Print(r.Dbl("data.total_margin_required"));

   r = client.charges("RELIANCE", "NSE", "BUY", "CNC", 50, 1350);
   r = client.pnlsymbols();
   r = client.chart();
   OAJson prefs;
   prefs.SetString("tv_theme", "dark");
   r = client.chart(prefs);
   Print(r.Str("message"));
  }

//+------------------------------------------------------------------+
//| Options (OAOptionsAPI). Never called: it would place orders.     |
//+------------------------------------------------------------------+
void CheckOptions(void)
  {
   api client("your_api_key", "http://127.0.0.1:5000");

   OAJson *r = client.optiongreeks("NIFTY25NOV2526000CE", "NFO");
   r = client.optiongreeks("NIFTY02DEC2526000CE", "NFO", 6.5, 26350);
   r = client.optiongreeks("CRUDEOIL17DEC255400CE", "MCX", EMPTY_VALUE, EMPTY_VALUE, "", "", "19:00");
   Print(r.Dbl("greeks.delta"));

   r = client.optionsorder("python", "NIFTY", "NSE_INDEX", 0, "ATM", "CE", "BUY", 75, "28OCT25", "MARKET", "NRML",
                           0);
   r = client.optionsorder("python", "NIFTY", "NSE_INDEX", 0, "ITM4", "PE", "BUY", 75, "28OCT25", "LIMIT", "MIS",
                           0, 50.0);
   r = client.optionsymbol("", "NIFTY", "NSE_INDEX", 0, "ATM", "CE", "30DEC25");
   r = client.optionsymbol("python", "NIFTY28OCT25FUT", "NFO", 0, "ITM2", "CE");
   Print(r.Str("symbol"), " ", r.Int("lotsize"));

   OAJson legs;
   legs.Add().SetString("offset", "OTM6").SetString("option_type", "CE").SetString("action", "BUY")
   .SetInt("quantity", 75);
   legs.Add().SetString("offset", "OTM4").SetString("option_type", "CE").SetString("action", "SELL")
   .SetInt("quantity", 75);
   r = client.optionsmultiorder("Iron Condor Test", "NIFTY", "NSE_INDEX", legs, "25NOV25");
   r = client.optionsmultiorder("Calendar Spread", "NIFTY", "NSE_INDEX", legs, "", 50);

   r = client.optionchain("NIFTY", "NSE_INDEX", "30DEC25");
   r = client.optionchain("NIFTY", "NSE_INDEX", "30DEC25", 10, true, 6.5);

   OAJson greeks_symbols;
   greeks_symbols.Add().SetString("symbol", "NIFTY30JUL2625000CE").SetString("exchange", "NFO");
   r = client.multioptiongreeks(greeks_symbols);
   r = client.multioptiongreeks(greeks_symbols, 7.0, "15:30");
   Print(r.ToString());
  }

//+------------------------------------------------------------------+
//| Strategy management (OAStrategyAPI)                              |
//+------------------------------------------------------------------+
void CheckStrategyAPI(void)
  {
   api client("your_api_key", "http://127.0.0.1:5000");

   OAJson *r = client.strategylist();
   r = client.strategylist("running", "NIFTY");
   long strategy_id = r.Int("data.0.id");
   r = client.strategystatus(strategy_id);
   long leg_id = r.Int("data.legs.0.id");
   r = client.strategystart(7, "sandbox");
   r = client.strategystop(7);
   r = client.strategycloseall(7);
   r = client.strategycloseleg(strategy_id, leg_id);
   r = client.strategyruns(7);
   r = client.strategyruns(7, 10);
   long run_id = r.Int("data.0.id");
   r = client.strategyorders(7);
   r = client.strategyorders(strategy_id, run_id);
   r = client.strategyevents(7);
   r = client.strategyevents(7, 42, "run_stop_failed", "critical", 100);
   Print(r.ToString());
  }

//+------------------------------------------------------------------+
//| Notifications (OATelegramAPI, OAWhatsAppAPI, OADiscordAPI,       |
//| OASlackAPI)                                                      |
//+------------------------------------------------------------------+
void CheckNotifications(void)
  {
   api client("your_api_key", "http://127.0.0.1:5000");

   OAJson *r = client.telegram("john_trader", "NIFTY crossed 24000!");
   r = client.telegram("john_trader", "Stop loss hit on BANKNIFTY", 10, true);
   r = client.telegramconfig();
   OAJson config;
   config.SetBool("polling_mode", true).SetInt("rate_limit_per_minute", 30);
   r = client.telegramconfig(config);
   r = client.telegramstart();
   r = client.telegramstop();
   r = client.telegramusers();
   r = client.telegramusers("zerodha", "true");
   r = client.telegrambroadcast("Market opens in 15 minutes");
   r = client.telegramstats();
   r = client.telegramstats(30);
   r = client.telegrampreferences(123456789);
   OAJson prefs;
   prefs.SetBool("daily_summary", true).SetString("summary_time", "18:00");
   r = client.telegrampreferences(123456789, prefs);

   r = client.whatsapp("Build #482 deployed");
   r = client.whatsapp();
   r = client.whatsapp("Are you free for a quick call?", "919876543210");
   r = client.whatsapp("Daily P&L report attached", "", "alice", "", "/srv/reports/2026-05-17.pdf", "",
                       "summary.pdf", false);
   OAJson to;
   to.Append("919876543210").Append("919812345678");
   r = client.whatsapp("Server maintenance in 10 minutes", to);
   r = client.whatsapp("", to, "", "/srv/charts/nifty.png", "", "NIFTY EOD chart", "", true);

   r = client.discord("**NIFTY breakout** above 24,200");
   r = client.discord("Stop-loss hit on BANKNIFTY", true);
   r = client.slack("*NIFTY breakout* above 24,200");
   r = client.slack("Stop-loss hit on BANKNIFTY", true);
   Print(r.Str("message"));
  }

//+------------------------------------------------------------------+
//| Utilities (OAUtilitiesAPI)                                       |
//+------------------------------------------------------------------+
void CheckUtilities(void)
  {
   api client("your_api_key", "http://127.0.0.1:5000");

   OAJson *r = client.holidays();
   r = client.holidays(2026);
   r = client.timings();
   r = client.timings("2025-12-19");

   r = client.sipfrequencies();
   r = client.sipbacktest("RELIANCE", "NSE", "2020-01-01", "2025-01-01", 10000);
   OAJson sip_charges;
   sip_charges.SetObject("stt");
   sip_charges.Get("stt").SetDouble("rate", 0.001);
   r = client.sipbacktest("TCS", "BSE", "2018-01-01", "2024-12-31", 5000, "weekly", 1, 0, "flat_bps", "BSE", 0.1,
                          20, &sip_charges, 0.18, 5, 0.001, "NIFTY", "NSE_INDEX", "db", false);

   r = client.portfoliobenchmarks();
   OAJson holdings;
   holdings.Add().SetString("symbol", "INFY").SetString("exchange", "NSE").SetDouble("weight", 40);
   holdings.Add().SetString("symbol", "HDFCBANK").SetString("exchange", "NSE").SetDouble("weight", 60);
   r = client.portfoliobacktest(holdings, "2021-01-01", "2026-01-01");
   r = client.portfoliobacktest(holdings, "2021-01-01", "2026-01-01", "NIFTY", "NSE_INDEX", "quarterly", 0.05,
                                "indian_equity", 0, "NSE", NULL, EMPTY_VALUE, 0, 0.0005, 100000, 0.06, "db");
   r = client.portfoliotearsheet(holdings, "2021-01-01", "2026-01-01", "NIFTY", "NSE_INDEX", "monthly", 0,
                                 "indian_equity", 0.0003, "NSE", GetPointer(sip_charges));
   r = client.portfolioholdings();
   r = client.portfolioholdings(730, "", "NSE_INDEX", 0.06, "api");

   r = client.sectorrotationoptions();
   r = client.sectorrotation();
   r = client.sectorrotation("BANKNIFTY", "weekly");
   OAJson instruments;
   instruments.Add().SetString("symbol", "NIFTYIT").SetString("exchange", "NSE_INDEX").SetString("label", "IT");
   r = client.sectorrotation("NIFTY", "daily", "db", instruments);
   Print(r.ToString());
  }

//+------------------------------------------------------------------+
//| WebSocket feed (OAFeedAPI)                                       |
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
   Print(event.Str("event"), " ", event.Int("seq"));
  }

void CheckOnDisconnect(OAJson &event)
  {
   Print(event.Str("event"), " ", event.Bool("will_reconnect"));
  }

void CheckOnReconnect(OAJson &event)
  {
   Print(event.Get("subscriptions").ToString());
  }

void CheckOnError(OAJson &error, OAJson &context)
  {
   Print(error.Str("type"), " ", error.Str("text"), " ", context.Str("kind"));
  }

void CheckFeed(void)
  {
   api client("your_api_key", "http://127.0.0.1:5000", "v1", 120.0, 0, "ws://127.0.0.1:8765", 1);

   OAJson instruments;
   instruments.Add().SetString("exchange", "NSE").SetString("symbol", "RELIANCE");
   instruments.Add().SetString("exchange", "NSE").SetString("symbol", "INFY");

   OAFeedHook h = client.on_connect(CheckOnConnect);
   h = client.on_disconnect(CheckOnDisconnect);
   h = client.on_reconnect(CheckOnReconnect);
   OAFeedErrorHook eh = client.on_error(CheckOnError);

   bool ok = client.connect();
   ok = client.subscribe_ltp(instruments, CheckOnLtp) && ok;
   ok = client.subscribe_ltp(instruments) && ok;
   ok = client.subscribe_quote(instruments, CheckOnQuote) && ok;
   ok = client.subscribe_depth(instruments, CheckOnDepth) && ok;
   ok = client.subscribe_orders(CheckOnOrder) && ok;
   ok = client.subscribe_orders() && ok;

   int handled = client.poll();
   handled += client.poll(50);

   OAJson *r = client.get_subscriptions();
   r = client.get_orders();
   r = client.get_ltp();
   r = client.get_ltp("NSE", "RELIANCE");
   Print(r.Dbl("ltp.NSE.RELIANCE.ltp"));
   r = client.get_quotes();
   r = client.get_quotes("NSE");
   r = client.get_depth();
   r = client.get_depth("NSE", "RELIANCE");
   Print(r.Dbl("depth.NSE.RELIANCE.buyBook.1.price"));

   Print(client.connected(), " ", client.authenticated(), " ", client.ws_url(), " ", client.ws_port());

   ok = client.unsubscribe_ltp(instruments) && ok;
   ok = client.unsubscribe_quote(instruments) && ok;
   ok = client.unsubscribe_depth(instruments) && ok;
   ok = client.unsubscribe_orders() && ok;

   bool removed = client.remove_hook(CheckOnConnect);
   removed = client.remove_hook(CheckOnDisconnect) || removed;
   removed = client.remove_hook(CheckOnReconnect) || removed;
   removed = client.remove_hook(CheckOnError) || removed;
   removed = client.remove_hook(h) || client.remove_hook(eh) || removed;
   client.disconnect();

   string ws_host = "";
   string ws_url = "";
   OAFeedDeriveWsUrl("https://demo.openalgo.in", 0, ws_host, ws_url);
   Print(ok, removed, handled, ws_host, ws_url);
  }

//+------------------------------------------------------------------+
//| Strategy webhook (OAStrategy)                                    |
//+------------------------------------------------------------------+
void CheckStrategyWebhook(void)
  {
   OAStrategy s("http://127.0.0.1:5000", "", "oaws_example_token");
   OAStrategy legacy("http://127.0.0.1:5000/", "oaws_example_token");
   OAStrategy slow("http://127.0.0.1:5000", "", "oaws_example_token", 60.0);
   OAStrategy member;
   member._init("http://127.0.0.1:5000", "", "oaws_example_token", 30.0);

   string url = s.webhook_url();
   OAJson raw;
   raw.SetString("action", "start").SetString("mode", "sandbox");
   OAJson *r = s.send(raw);
   r = s.start("sandbox");
   r = s.stop();
   r = s.signal("long_entry", 1);
   r = s.signal("short_entry", 0, "RELIANCE", "NSE");
   r = s.long_entry(1);
   r = s.long_exit(1);
   r = s.short_entry(0, "NIFTY30DEC25FUT", "NFO");
   r = s.short_exit();
   r = s.strategyorder("RELIANCE", "BUY", 1);
   r = s.response();
   int status = s.last_status();
   string body = s.last_raw();
   Print(url == "", r.ToString(), status, body);
   s.close();
   legacy.close();
   slow.close();
   member.close();
  }

//+------------------------------------------------------------------+
//| Script entry: does nothing (compile-only check)                  |
//+------------------------------------------------------------------+
void OnStart(void)
  {
   //--- the Check* functions are never called: they would send requests
   Print("CheckAll: compile-only check, nothing to run");
  }
//+------------------------------------------------------------------+
