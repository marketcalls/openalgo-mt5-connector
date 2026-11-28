//+------------------------------------------------------------------+
//|                                                    CheckData.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Compile-only check of Data.mqh (OADataAPI) and Options.mqh       |
//| (OAOptionsAPI). Each class is used on its own, deriving from     |
//| OABase by default. Every call sits in a function that OnStart    |
//| never calls, so running this script sends no request and never   |
//| places an order.                                                 |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024-2026, OpenAlgo"
#property link      "https://www.openalgo.in"
#property version   "1.00"

#include <OpenAlgo/Data.mqh>
#include <OpenAlgo/Options.mqh>

//--- a client built the way class api initialises OABase
class CheckDataClient : public OADataAPI
  {
public:
                     CheckDataClient(const string api_key, const string host) { _init(api_key, host); }
  };

class CheckOptionsClient : public OAOptionsAPI
  {
public:
                     CheckOptionsClient(const string api_key, const string host) { _init(api_key, host); }
  };

//+------------------------------------------------------------------+
//| OADataAPI: every public method                                   |
//+------------------------------------------------------------------+
void CheckDataAPI(void)
  {
   OADataAPI d;
   d._init("your_api_key", "http://127.0.0.1:5000");

   OAJson *r = d.quotes("RELIANCE", "NSE");
   Print(r.ToString(), r.Dbl("data.ltp"));

   OAJson symbols;
   symbols.Add().SetString("symbol", "RELIANCE").SetString("exchange", "NSE");
   symbols.Add().SetString("symbol", "TCS").SetString("exchange", "NSE");
   symbols.Add().SetString("symbol", "NIFTY").SetString("exchange", "NSE_INDEX");
   r = d.multiquotes(symbols);
   for(int i = 0; i < r.Get("results").Size(); i++)
      Print(r.Str("results." + IntegerToString(i) + ".symbol"), " ", r.Dbl("results[" + IntegerToString(i) + "].data.ltp"));

   r = d.depth("SBIN", "NSE");
   Print(r.Dbl("data.bids.0.price"), " ", r.Dbl("data.asks[0].price"));

   r = d.symbol("NIFTY30DEC25FUT", "NFO");
   Print(r.Int("data.lotsize"), " ", r.Dbl("data.tick_size"));

   r = d.search("NIFTY 26000 DEC CE", "NFO");
   r = d.search("RELIANCE");
   Print(r.Str("message"));

   r = d.history("SBIN", "NSE", "5m", "2025-04-01", "2025-04-08");
   r = d.history("SBIN", "NSE", "D", "2024-01-01", "2025-01-01", "db");
   OAJson *candles = r.Get("data");
   for(int i = 0; i < candles.Size(); i++)
     {
      OAJson *bar = candles.At(i);
      datetime t = (datetime)bar.Int("timestamp");
      Print(TimeToString(t), " ", bar.Dbl("close"));
     }

   r = d.intervals();
   r = d.interval();
   Print(r.Str("data.minutes"));

   r = d.expiry("NIFTY", "NFO", "options");
   r = d.expiry("NIFTY", "NFO", "futures");
   Print(r.Str("data.0"));

   r = d.instruments("NSE");
   r = d.instruments();
   Print(r.Get("data").Size());

   r = d.syntheticfuture("NIFTY", "NSE_INDEX", "25NOV25");
   Print(r.Dbl("synthetic_future_price"));

   r = d.ticker("NSE:RELIANCE", "D", "2026-07-01", "2026-07-10");
   r = d.ticker("NSE:RELIANCE", "5m", "2026-07-01", "2026-07-10", "txt");
   r = d.ticker("NSE:RELIANCE", "", "2026-07-01", "2026-07-10", "json");
   Print(r.Str("data"));

   //--- Core surface inherited through the module class
   Print(d.last_status(), " ", d.last_raw(), " ", d.base_url(), " ", d.response().ToString());
   d.close();

   CheckDataClient client("your_api_key", "http://127.0.0.1:5000");
   OAJson keep;
   keep.Copy(client.quotes("NHPC", "NSE"));
   Print(keep.ToString());
  }

//+------------------------------------------------------------------+
//| OAOptionsAPI: every public method. Never called: optionsorder    |
//| and optionsmultiorder would place orders.                        |
//+------------------------------------------------------------------+
void CheckOptionsAPI(void)
  {
   OAOptionsAPI o;
   o._init("your_api_key", "http://127.0.0.1:5000", "v1", 30.0, 1);

   OAJson *r = o.optiongreeks("NIFTY25NOV2526000CE", "NFO");
   r = o.optiongreeks("BANKNIFTY30DEC2550000CE", "NFO", 6.5);
   r = o.optiongreeks("NIFTY02DEC2526000CE", "NFO", 6.5, 26350);
   r = o.optiongreeks("NIFTY30DEC2526000CE", "NFO", EMPTY_VALUE, EMPTY_VALUE, "NIFTY30DEC25FUT", "NFO");
   r = o.optiongreeks("CRUDEOIL17DEC255400CE", "MCX", EMPTY_VALUE, EMPTY_VALUE, "", "", "19:00");
   Print(r.Dbl("greeks.delta"), " ", r.Dbl("implied_volatility"));

   r = o.optionsorder("python", "NIFTY", "NSE_INDEX", 0, "ATM", "CE", "BUY", 65, "28OCT25", "MARKET", "NRML");
   r = o.optionsorder("test_strategy", "NIFTY28OCT25FUT", "NFO", 50, "ITM2", "CE", "BUY", 75);
   r = o.optionsorder("nifty_scalping", "NIFTY", "NSE_INDEX", 0, "OTM1", "CE", "BUY", 75, "28NOV24",
                      "LIMIT", "MIS", 0, 50.0);
   r = o.optionsorder("python", "NIFTY", "NSE_INDEX", 0, "ATM", "CE", "BUY", 195, "28OCT25", "SL", "NRML",
                      65, 52.5, 52.0, 0);
   Print(r.Str("orderid"), " ", r.Str("symbol"));

   r = o.optionsymbol("", "NIFTY", "NSE_INDEX", 0, "ATM", "CE", "30DEC25");
   r = o.optionsymbol("test_strategy", "NIFTY", "NSE_INDEX", 50, "ATM", "CE", "28OCT25");
   r = o.optionsymbol("", "NIFTY28OCT25FUT", "NFO", 0, "ITM2", "CE");
   Print(r.Str("symbol"), " ", r.Int("lotsize"));

   OAJson legs;
   legs.Add().SetString("offset", "OTM6").SetString("option_type", "CE").SetString("action", "BUY").SetInt("quantity", 65);
   legs.Add().SetString("offset", "OTM6").SetString("option_type", "PE").SetString("action", "BUY").SetInt("quantity", 65);
   legs.Add().SetString("offset", "OTM4").SetString("option_type", "CE").SetString("action", "SELL").SetInt("quantity", 65);
   legs.Add().SetString("offset", "OTM4").SetString("option_type", "PE").SetString("action", "SELL").SetInt("quantity", 65);
   r = o.optionsmultiorder("Iron Condor Test", "NIFTY", "NSE_INDEX", legs, "25NOV25");
   OAJson spread;
   spread.Add().SetString("offset", "ITM2").SetString("option_type", "CE").SetString("action", "BUY")
   .SetInt("quantity", 65).SetString("expiry_date", "30DEC25").SetString("pricetype", "LIMIT").SetDouble("price", 250.0);
   spread.Add().SetString("offset", "OTM2").SetString("option_type", "CE").SetString("action", "SELL")
   .SetInt("quantity", 65).SetString("expiry_date", "25NOV25");
   r = o.optionsmultiorder("Diagonal Spread Test", "NIFTY", "NSE_INDEX", spread);
   r = o.optionsmultiorder("Calendar Spread", "NIFTY", "NSE_INDEX", spread, "", 50);
   Print(r.Str("results.0.orderid"));

   r = o.optionchain("NIFTY", "NSE_INDEX", "30DEC25");
   r = o.optionchain("NIFTY", "NSE_INDEX", "30DEC25", 10);
   r = o.optionchain("NIFTY", "NSE_INDEX", "30DEC25", 10, true, 6.5);
   r = o.optionchain("NIFTY30DEC25FUT", "NFO");
   OAJson *chain = r.Get("chain");
   for(int i = 0; i < chain.Size(); i++)
      Print(chain.Path(IntegerToString(i) + ".strike").Str(), " ", chain.Str(IntegerToString(i) + ".ce.ltp", "-"),
            " ", chain.Str(IntegerToString(i) + ".pe.label", "-"));

   OAJson greeks_symbols;
   greeks_symbols.Add().SetString("symbol", "NIFTY30JUL2625000CE").SetString("exchange", "NFO");
   greeks_symbols.Add().SetString("symbol", "NIFTY30JUL2625000PE").SetString("exchange", "NFO")
   .SetString("underlying_symbol", "NIFTY30JUL26FUT").SetString("underlying_exchange", "NFO");
   r = o.multioptiongreeks(greeks_symbols);
   r = o.multioptiongreeks(greeks_symbols, 7.0);
   r = o.multioptiongreeks(greeks_symbols, 7.0, "15:30");
   Print(r.Str("status"), " ", r.Int("summary.success"));

   CheckOptionsClient client("your_api_key", "http://127.0.0.1:5000");
   Print(client.optionsymbol("", "BANKNIFTY", "NSE_INDEX", 0, "OTM2", "PE", "28NOV24").ToString());
  }

//+------------------------------------------------------------------+
//| Script entry point: does nothing on purpose                      |
//+------------------------------------------------------------------+
void OnStart()
  {
   Print("CheckData: compile-only check, nothing to run.");
  }
//+------------------------------------------------------------------+
