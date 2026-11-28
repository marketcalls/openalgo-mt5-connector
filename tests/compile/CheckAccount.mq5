//+------------------------------------------------------------------+
//|                                                 CheckAccount.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Compile-only check of Account.mqh, Telegram.mqh, WhatsApp.mqh,   |
//| Discord.mqh, Slack.mqh and Utilities.mqh. Each class is used on  |
//| its own (it derives from OABase by default) and every public     |
//| method is called with realistic arguments inside functions that  |
//| OnStart never calls, so running this script sends nothing and    |
//| never places an order.                                           |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024-2026, OpenAlgo"
#property link      "https://www.openalgo.in"
#property version   "1.00"

#include <OpenAlgo/Account.mqh>
#include <OpenAlgo/Telegram.mqh>
#include <OpenAlgo/WhatsApp.mqh>
#include <OpenAlgo/Discord.mqh>
#include <OpenAlgo/Slack.mqh>
#include <OpenAlgo/Utilities.mqh>

//+------------------------------------------------------------------+
//| OAAccountAPI                                                     |
//+------------------------------------------------------------------+
void CheckAccountAPI(void)
  {
   OAAccountAPI client;
   client._init("your_api_key", "http://127.0.0.1:5000");
   OAJson *r = client.ping();
   Print(r.Str("data.broker"));
   r = client.funds();
   Print(r.Dbl("data.availablecash"));
   r = client.orderbook();
   Print(r.Int("data.statistics.total_buy_orders"));
   r = client.tradebook();
   Print(r.Path("data").Size());
   r = client.positionbook();
   Print(r.Str("data[0].average_price_basis"));
   r = client.holdings();
   Print(r.Dbl("data.statistics.totalprofitandloss"));
   r = client.analyzerstatus();
   Print(r.Bool("data.analyze_mode"));
   r = client.analyzertoggle(true);
   Print(r.Str("data.mode"));

   //--- margin: a basket with a number and a string quantity
   OAJson positions;
   positions.Add().SetString("symbol", "NIFTY25NOV2525000CE").SetString("exchange", "NFO")
      .SetString("action", "BUY").SetString("product", "NRML").SetString("pricetype", "MARKET")
      .SetInt("quantity", 65);
   positions.Add().SetString("symbol", "NIFTY25NOV2525500CE").SetString("exchange", "NFO")
      .SetString("action", "SELL").SetString("product", "NRML").SetString("pricetype", "LIMIT")
      .SetString("quantity", "65").SetDouble("price", 150.75);
   r = client.margin(positions);
   Print(r.Dbl("data.total_margin_required"));
   OAJson *heap_positions = new OAJson();
   heap_positions.Copy(positions);
   r = client.margin(heap_positions);
   delete heap_positions;

   r = client.charges("RELIANCE", "NSE", "BUY", "CNC", 50, 1350);
   Print(r.Dbl("data.charges.total"));

   //--- API-only
   r = client.pnlsymbols();
   Print(r.Dbl("total_pnl"));
   r = client.chart();
   Print(r.Str("data.tv_theme"));
   OAJson prefs;
   prefs.SetString("tv_theme", "dark");
   prefs.SetObject("tv_chart_layout");
   prefs.Get("tv_chart_layout").SetString("interval", "15m");
   r = client.chart(prefs);
   Print(r.Str("message"));

   //--- the inherited OABase surface
   Print(client.last_status(), client.last_raw(), client.base_url(), client.response().ToString());
   client.close();
  }

//+------------------------------------------------------------------+
//| OATelegramAPI                                                    |
//+------------------------------------------------------------------+
void CheckTelegramAPI(void)
  {
   OATelegramAPI client;
   client._init("your_api_key", "http://127.0.0.1:5000");
   OAJson *r = client.telegram("john_trader", "NIFTY crossed 24000!");
   Print(r.Str("message"));
   r = client.telegram("john_trader", "URGENT: Stop loss hit on BANKNIFTY position!", 10);
   r = client.telegram("john_trader", "Order executed\nSymbol: RELIANCE", 7, true);

   //--- API-only
   r = client.telegramconfig();
   Print(r.Bool("data.is_active"));
   OAJson config;
   config.SetBool("polling_mode", true).SetInt("rate_limit_per_minute", 30);
   r = client.telegramconfig(config);
   r = client.telegramstart();
   r = client.telegramstop();
   r = client.telegramusers();
   r = client.telegramusers("zerodha", "true");
   Print(r.Int("count"));
   r = client.telegrambroadcast("Market opens in 15 minutes");
   r = client.telegramstats();
   r = client.telegramstats(30);
   Print(r.Int("data.total_commands"));
   long telegram_id = 123456789;
   r = client.telegrampreferences(telegram_id);
   OAJson prefs;
   prefs.SetBool("daily_summary", true).SetString("summary_time", "18:00");
   r = client.telegrampreferences(telegram_id, prefs);
   Print(r.Str("message"));
  }

//+------------------------------------------------------------------+
//| OAWhatsAppAPI                                                    |
//+------------------------------------------------------------------+
void CheckWhatsAppAPI(void)
  {
   OAWhatsAppAPI client;
   client._init("your_api_key", "http://127.0.0.1:5000");
   OAJson *r = client.whatsapp("Build #482 deployed. P&L: +1.2%");
   Print(r.Str("message"));
   r = client.whatsapp();
   r = client.whatsapp("Are you free for a quick call?", "919876543210");
   r = client.whatsapp("NIFTY end-of-day chart", "919876543210", "", "/srv/charts/nifty_eod.png");
   r = client.whatsapp("Daily P&L report attached", "", "alice", "", "/srv/reports/2026-05-17.pdf",
                       "", "summary.pdf");
   r = client.whatsapp("Stop-loss hit on BANKNIFTY!", "", "", "", "", "", "", false);
   Print(r.Int("queued"));

   //--- small broadcast: "to" as a JSON array
   OAJson to;
   to.Append("919876543210").Append("919812345678").Append("919900112233");
   r = client.whatsapp("Server maintenance in 10 minutes", to);
   r = client.whatsapp("", to, "", "/srv/charts/nifty.png", "", "NIFTY EOD chart");
   r = client.whatsapp("Fire and forget", to, "", "", "", "", "", false);
   Print(r.Path("data.sent").Size());
  }

//+------------------------------------------------------------------+
//| OADiscordAPI and OASlackAPI                                      |
//+------------------------------------------------------------------+
void CheckDiscordSlackAPI(void)
  {
   OADiscordAPI discord_client;
   discord_client._init("your_api_key", "http://127.0.0.1:5000");
   OAJson *r = discord_client.discord("**NIFTY breakout** above 24,200");
   Print(r.Str("message"));
   r = discord_client.discord("Stop-loss hit on BANKNIFTY", true);

   OASlackAPI slack_client;
   slack_client._init("your_api_key", "http://127.0.0.1:5000");
   r = slack_client.slack("*NIFTY breakout* above 24,200");
   Print(r.Str("message"));
   r = slack_client.slack("Stop-loss hit on BANKNIFTY", true);
  }

//+------------------------------------------------------------------+
//| OAUtilitiesAPI                                                   |
//+------------------------------------------------------------------+
void CheckUtilitiesAPI(void)
  {
   OAUtilitiesAPI client;
   client._init("your_api_key", "http://127.0.0.1:5000");
   OAJson *r = client.holidays();
   r = client.holidays(2026);
   Print(r.Str("data[0].description"));
   r = client.timings();
   r = client.timings("2025-12-19");
   Print(r.Int("data[0].start_time"));

   //--- API-only: SIP backtester
   r = client.sipfrequencies();
   Print(r.Str("data[0].value"));
   r = client.sipbacktest("RELIANCE", "NSE", "2020-01-01", "2025-01-01", 10000);
   r = client.sipbacktest("RELIANCE", "NSE", "2020-01-01", "2025-01-01", 10000, "monthly", 1, 10,
                          "indian_equity", "NSE", 0, 0, NULL, EMPTY_VALUE, 0, 0, "NIFTY", "NSE_INDEX",
                          "db", false);
   OAJson sip_charges;
   sip_charges.SetObject("stt");
   sip_charges.Get("stt").SetDouble("rate", 0.001);
   r = client.sipbacktest("TCS", "BSE", "2018-01-01", "2024-12-31", 5000, "weekly", 1, 0, "flat_bps",
                          "BSE", 0.1, 20, &sip_charges, 0.18, 5, 0.001);
   Print(r.Dbl("headline.xirr"));

   //--- API-only: portfolio analytics
   r = client.portfoliobenchmarks();
   Print(r.Str("data[0].symbol"));
   OAJson holdings;
   holdings.Add().SetString("symbol", "INFY").SetString("exchange", "NSE").SetDouble("weight", 40);
   holdings.Add().SetString("symbol", "HDFCBANK").SetString("exchange", "NSE").SetDouble("weight", 60);
   r = client.portfoliobacktest(holdings, "2021-01-01", "2026-01-01");
   r = client.portfoliobacktest(holdings, "2021-01-01", "2026-01-01", "NIFTY", "NSE_INDEX", "quarterly",
                                0.05, "indian_equity", 0, "NSE", NULL, EMPTY_VALUE, 0, 0.0005, 100000,
                                0.06, "db");
   Print(r.Str("meta.total_return_basis"));
   OAJson portfolio_charges;
   portfolio_charges.SetObject("brokerage");
   portfolio_charges.Get("brokerage").SetDouble("flat", 10).SetDouble("cap", 20);
   r = client.portfoliotearsheet(holdings, "2021-01-01", "2026-01-01", "NIFTY", "NSE_INDEX", "monthly",
                                 0, "indian_equity", 0.0003, "NSE", GetPointer(portfolio_charges));
   string html = r.Str("data");
   Print(StringLen(html));
   r = client.portfolioholdings();
   r = client.portfolioholdings(730, "", "NSE_INDEX", 0.06, "api");

   //--- API-only: sector rotation
   r = client.sectorrotationoptions();
   Print(r.Int("data.max_instruments"));
   r = client.sectorrotation();
   r = client.sectorrotation("BANKNIFTY", "weekly");
   OAJson instruments;
   instruments.Add().SetString("symbol", "NIFTYIT").SetString("exchange", "NSE_INDEX")
      .SetString("label", "IT");
   instruments.Add().SetString("symbol", "RELIANCE").SetString("exchange", "NSE");
   r = client.sectorrotation("NIFTY", "daily", "db", instruments);
   Print(r.Path("data.unavailable").Size());
  }

//+------------------------------------------------------------------+
//| Script entry: does nothing                                       |
//+------------------------------------------------------------------+
void OnStart(void)
  {
   //--- the Check* functions are never called: they would send requests
   Print("CheckAccount: compile-only check, nothing to run");
  }
//+------------------------------------------------------------------+
