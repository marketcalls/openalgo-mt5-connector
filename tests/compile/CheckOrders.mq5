//+------------------------------------------------------------------+
//|                                                  CheckOrders.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Compile-only check of Orders.mqh (OAOrderAPI), Gtt.mqh           |
//| (OAGTTAPI), StrategyAPI.mqh (OAStrategyAPI) and Strategy.mqh     |
//| (OAStrategy). Every call sits in a function that OnStart never   |
//| calls, so running this script places no order and sends no       |
//| request.                                                         |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024-2026, OpenAlgo"
#property link      "https://www.openalgo.in"
#property version   "1.00"

#include <OpenAlgo/Orders.mqh>
#include <OpenAlgo/Gtt.mqh>
#include <OpenAlgo/StrategyAPI.mqh>
#include <OpenAlgo/Strategy.mqh>

//+------------------------------------------------------------------+
//| OAOrderAPI                                                       |
//+------------------------------------------------------------------+
void CheckOrderAPI(void)
  {
   OAOrderAPI c;
   c._init("your_api_key", "http://127.0.0.1:5000");

   OAJson *r1 = c.placeorder("Python", "NHPC", "BUY", "NSE");
   OAJson *r2 = c.placeorder("Python", "NHPC", "BUY", "NSE", "MARKET", "MIS", 1);
   OAJson *r3 = c.placeorder("Python", "YESBANK", "BUY", "NSE", "LIMIT", "MIS", 1, 16.0, 0, 0);
   OAJson *r4 = c.placeorder("Python", "RELIANCE", "SELL", "NSE", "SL", "MIS", 1, 1180.0, 1185.0);

   OAJson *r5 = c.placesmartorder("Test Strategy", "IDEA", "BUY", "NSE", "MARKET", "MIS", 1, 5);
   OAJson *r6 = c.placesmartorder("Test Strategy", "IDEA", "BUY", "NSE", "LIMIT", "MIS", 1, 5, 7.25, 0, 0);

   OAJson orders;
   orders.Add().SetString("symbol", "BHEL").SetString("exchange", "NSE").SetString("action", "BUY")
         .SetInt("quantity", 1).SetString("pricetype", "MARKET").SetString("product", "MIS");
   orders.Add().SetString("symbol", "RELIANCE").SetString("exchange", "NSE").SetString("action", "BUY")
         .SetString("quantity", "1").SetString("pricetype", "LIMIT").SetString("product", "MIS")
         .SetDouble("price", 1180.0);
   OAJson *r7 = c.basketorder("Python", orders);

   OAJson *r8 = c.splitorder("Python", "YESBANK", "SELL", "NSE", 105, 20);
   OAJson *r9 = c.splitorder("Python", "YESBANK", "SELL", "NSE", 105, 20, "LIMIT", "MIS", 16.5, 0, 0);

   OAJson *r10 = c.orderstatus("250828000185002");
   OAJson *r11 = c.orderstatus("250828000185002", "Test Strategy");

   OAJson *r12 = c.openposition("Test Strategy", "YESBANK", "NSE", "MIS");

   OAJson *r13 = c.modifyorder("250408001002736", "Python", "YESBANK", "BUY", "NSE", "LIMIT", "CNC", 1, 16.5);
   OAJson *r14 = c.modifyorder("250408001002736", "Python", "YESBANK", "BUY", "NSE", "SL", "CNC", 1, 16.5, 0, 16.6);

   OAJson *r15 = c.cancelorder("250408001002736");
   OAJson *r16 = c.cancelorder("250408001002736", "Python");

   OAJson *r17 = c.closeposition();
   OAJson *r18 = c.closeposition("Python");

   OAJson *r19 = c.cancelallorder();
   OAJson *r20 = c.cancelallorder("Python");

   OAJson keep;
   keep.Copy(r1);
   string id = r1.Str("orderid");
   double qty = r12.Dbl("quantity");
   Print(r1.ToString(), r2.ToString(), r3.ToString(), r4.ToString(), r5.ToString(), r6.ToString(),
         r7.ToString(), r8.ToString(), r9.ToString(), r10.ToString(), r11.ToString(), r12.ToString(),
         r13.ToString(), r14.ToString(), r15.ToString(), r16.ToString(), r17.ToString(), r18.ToString(),
         r19.ToString(), r20.ToString(), keep.ToString(), id, qty);
   c.close();
  }

//+------------------------------------------------------------------+
//| OAGTTAPI                                                         |
//+------------------------------------------------------------------+
void CheckGTTAPI(void)
  {
   OAGTTAPI c;
   c._init("your_api_key", "http://127.0.0.1:5000");

   //--- SINGLE: buy IDEA on a dip to 9.55 with a LIMIT at 9.50
   OAJson *r1 = c.placegttorder("My GTT Strategy", "IDEA", "BUY", "NSE", "SINGLE", "CNC", 1, "LIMIT", 9.50,
                                9.55, 0);
   //--- SINGLE: buy RELIANCE at MARKET above 1450, with an expiry
   OAJson *r2 = c.placegttorder("My GTT Strategy", "RELIANCE", "BUY", "NSE", "SINGLE", "CNC", 1, "MARKET", 0,
                                0, 1450, EMPTY_VALUE, EMPTY_VALUE, "2026-12-31");
   //--- OCO: protect INFY, stop 1480 (limit 1478), target 1620 (limit 1622)
   OAJson *r3 = c.placegttorder("Bracket OCO", "INFY", "SELL", "NSE", "OCO", "CNC", 5, "LIMIT", 0,
                                1480, 1620, 1478, 1622);
   OAJson *r4 = c.placegttorder("Python", "IDEA", "BUY", "NSE");

   OAJson *r5 = c.modifygttorder("23132604291205", "My GTT Strategy", "IDEA", "BUY", "NSE", "SINGLE", "CNC", 1,
                                 "LIMIT", 9.60, 9.65, 0);
   OAJson *r6 = c.modifygttorder("23132604291213", "Bracket OCO", "INFY", "SELL", "NSE", "OCO", "CNC", 5,
                                 "LIMIT", 0, 1485, 1625, 1483, 1627);

   OAJson *r7 = c.cancelgttorder("23132604291205");
   OAJson *r8 = c.cancelgttorder("23132604291205", "My GTT Strategy");

   OAJson *r9 = c.gttorderbook();
   OAJson *r10 = c.gttorderbook("all");

   string trigger_id = r1.Str("trigger_id");
   Print(r1.ToString(), r2.ToString(), r3.ToString(), r4.ToString(), r5.ToString(), r6.ToString(),
         r7.ToString(), r8.ToString(), r9.ToString(), r10.ToString(), trigger_id);
   c.close();
  }

//+------------------------------------------------------------------+
//| OAStrategyAPI                                                    |
//+------------------------------------------------------------------+
void CheckStrategyAPI(void)
  {
   OAStrategyAPI c;
   c._init("your_api_key", "http://127.0.0.1:5000");

   OAJson *r1 = c.strategylist();
   OAJson *r2 = c.strategylist("running", "NIFTY");
   long strategy_id = r1.Int("data.0.id");
   OAJson *r3 = c.strategystatus(strategy_id);
   OAJson *r4 = c.strategystatus(7);
   long leg_id = r3.Int("data.legs.0.id");
   OAJson *r5 = c.strategystart(7, "sandbox");
   OAJson *r6 = c.strategystop(7);
   OAJson *r7 = c.strategycloseall(7);
   OAJson *r8 = c.strategycloseleg(7, 2);
   OAJson *r9 = c.strategycloseleg(strategy_id, leg_id);
   OAJson *r10 = c.strategyruns(7);
   OAJson *r11 = c.strategyruns(7, 10);
   long run_id = r11.Int("data.0.id");
   OAJson *r12 = c.strategyorders(7);
   OAJson *r13 = c.strategyorders(7, 42);
   OAJson *r14 = c.strategyorders(strategy_id, run_id);
   OAJson *r15 = c.strategyevents(7);
   OAJson *r16 = c.strategyevents(7, 42, "run_stop_failed", "critical", 100);
   OAJson *r17 = c.strategyevents(strategy_id, run_id, "", "warn");

   Print(r1.ToString(), r2.ToString(), r3.ToString(), r4.ToString(), r5.ToString(), r6.ToString(),
         r7.ToString(), r8.ToString(), r9.ToString(), r10.ToString(), r11.ToString(), r12.ToString(),
         r13.ToString(), r14.ToString(), r15.ToString(), r16.ToString(), r17.ToString());
   c.close();
  }

//+------------------------------------------------------------------+
//| OAStrategy (public webhook)                                      |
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
   OAJson *r1 = s.send(raw);
   OAJson *r2 = s.start("sandbox");
   OAJson *r3 = s.stop();
   OAJson *r4 = s.signal("long_entry", 1);
   OAJson *r5 = s.signal("short_entry", 0, "RELIANCE", "NSE");
   OAJson *r6 = s.long_entry(1);
   OAJson *r7 = s.long_exit(1);
   OAJson *r8 = s.short_entry(0, "NIFTY30DEC25FUT", "NFO");
   OAJson *r9 = s.short_exit();
   OAJson *r10 = s.strategyorder("RELIANCE", "BUY", 1);
   OAJson *r11 = s.response();
   int st = s.last_status();
   string body = s.last_raw();
   s.close();
   legacy.close();
   slow.close();
   member.close();

   Print(url == "", r1.ToString(), r2.ToString(), r3.ToString(), r4.ToString(), r5.ToString(), r6.ToString(),
         r7.ToString(), r8.ToString(), r9.ToString(), r10.ToString(), r11.ToString(), st, body);
  }

//+------------------------------------------------------------------+
//| Script entry: does nothing (compile-only check)                  |
//+------------------------------------------------------------------+
void OnStart(void)
  {
   Print("CheckOrders: compile-only check, nothing to run");
  }
//+------------------------------------------------------------------+
