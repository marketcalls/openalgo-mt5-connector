# OpenAlgo MQL5 SDK for MetaTrader 5

The OpenAlgo MQL5 SDK is the MetaTrader 5 twin of the
[OpenAlgo Python SDK](https://github.com/marketcalls/openalgo-python-library). Expert
Advisors, scripts and (with the WinINet transport) indicators can place and manage
orders, read market data, run option analytics, send alerts and stream the WebSocket
feed of a self-hosted [OpenAlgo](https://www.openalgo.in) server.

It mirrors the Python `api` class:

- the same method names (`placeorder`, `quotes`, `optionchain`, `subscribe_ltp`, ...),
- the same parameter names in the same order,
- the same JSON payloads on the wire,
- every REST endpoint of the OpenAlgo API docs, plus the WebSocket feed and the
  public strategy webhook (`OAStrategy`, the Python `Strategy` class).

```mql5
#include <OpenAlgo/OpenAlgo.mqh>

api client("your_api_key", "http://127.0.0.1:5000");

OAJson *r = client.placeorder("Python", "NHPC", "BUY", "NSE", "MARKET", "MIS", 1);
Print(r.ToString());                 // {"orderid":"250408000989443","status":"success"}
string id = r.Str("orderid");
```

Version 1.0.0. MIT licensed.

## Contents

- [Requirements](#requirements)
- [Installation](#installation)
- [Allow the OpenAlgo URL](#allow-the-openalgo-url)
- [Transports: WebRequest and WinINet](#transports-webrequest-and-wininet)
- [Quickstart](#quickstart)
- [How Python calls map to MQL5](#how-python-calls-map-to-mql5)
- [Responses: OAJson](#responses-oajson)
- [Function reference](#function-reference)
- [WebSocket feed](#websocket-feed)
- [Strategy webhook](#strategy-webhook)
- [Examples](#examples)
- [Safety](#safety)
- [Building and testing](#building-and-testing)
- [Links](#links)
- [License](#license)

## Requirements

- MetaTrader 5 (build with MQL5 sockets and `WebRequest`; any current build).
- A running OpenAlgo server and its API key (OpenAlgo web UI, API Key page).
- No DLL and no standard library include: the SDK only uses built-in MQL5 functions,
  unless you choose the WinINet transport.

## Installation

1. Download the release zip:
   [OpenAlgo-MQL5-v1.0.0.zip](https://github.com/marketcalls/openalgo-mt5-connector/releases/download/v1.0.0/OpenAlgo-MQL5-v1.0.0.zip)
2. In MetaTrader 5 choose **File > Open Data Folder**.
3. Extract the zip and copy its `MQL5` folder into the data folder. Merge it with the
   existing `MQL5` folder (do not replace the folder: only files are added).
4. In the Navigator, right-click **Expert Advisors** (or **Scripts**) and choose
   **Refresh**, or open the files in MetaEditor and compile them (F7).

The release adds these files:

```
MQL5/Include/OpenAlgo/OpenAlgo.mqh          the include you use: class api + OAStrategy
MQL5/Include/OpenAlgo/Core/*.mqh            OAJson, HTTP transport, OABase, WebSocket client
MQL5/Include/OpenAlgo/*.mqh                 one module per Python mixin (Orders.mqh, Data.mqh, ...)
MQL5/Scripts/OpenAlgo/OpenAlgoQuickstart.mq5
MQL5/Scripts/OpenAlgo/OpenAlgoSelfTest.mq5
MQL5/Scripts/OpenAlgo/OpenAlgoOrderExamples.mq5
MQL5/Experts/OpenAlgo/OpenAlgoEMACrossover.mq5
MQL5/Experts/OpenAlgo/OpenAlgoFeedLTP.mq5
```

## Allow the OpenAlgo URL

With the default transport, MetaTrader 5 only lets a program reach URLs that you allow:

1. **Tools > Options > Expert Advisors**.
2. Tick **Allow WebRequest for listed URL**.
3. Add your OpenAlgo URL, for example `http://127.0.0.1:5000` or
   `https://yourdomain.com`.
4. For the WebSocket feed also add the WebSocket host, for example
   `ws://127.0.0.1:8765` (or the domain of your `wss://` URL). Sockets use the same
   list.

If the URL is missing, every call returns `error_type` `permission_error` with a
message that names the URL to add.

## Transports: WebRequest and WinINet

| | WebRequest (default) | WinINet (`#define OPENALGO_USE_WININET`) |
|---|---|---|
| How | MQL5 `WebRequest()` | `wininet.dll` |
| Setup | Add the URL to the WebRequest list | Allow DLL imports (Tools > Options > Expert Advisors, and in the program's properties) |
| Expert Advisors and scripts | Yes | Yes |
| Indicators | No (MetaTrader forbids `WebRequest` in indicators) | Yes |
| TLS | By URL scheme | By URL scheme on any port; certificates verified |

Select WinINet before the include:

```mql5
#define OPENALGO_USE_WININET            // wininet.dll transport (indicators, no URL list)
//#define OPENALGO_WININET_IGNORE_CERT  // only for a self-signed test server
#include <OpenAlgo/OpenAlgo.mqh>
```

When DLL imports are not allowed the call returns a `permission_error` that says so.
The WebSocket feed always uses MQL5 sockets (Expert Advisors and scripts only).

## Quickstart

Python:

```python
from openalgo import api
client = api(api_key='your_api_key_here', host='http://127.0.0.1:5000')
print(client.quotes(symbol="RELIANCE", exchange="NSE"))
```

MQL5 (a script; the same calls work in an Expert Advisor):

```mql5
#include <OpenAlgo/OpenAlgo.mqh>

input string ApiKey = "";
input string Host   = "http://127.0.0.1:5000";

void OnStart()
  {
   api client(ApiKey, Host);

   OAJson *r = client.quotes("RELIANCE", "NSE");
   Print(r.ToString());
   // {"status":"success","data":{"open":1172.0,"high":1196.6,"low":1163.3,"ltp":1187.75,...}}
   if(r.Str("status") == "success")
      Print("RELIANCE ltp ", r.Dbl("data.ltp"));

   r = client.funds();
   Print("available cash ", r.Str("data.availablecash"));

   // a real order unless OpenAlgo is in analyzer mode (see Safety)
   r = client.placeorder("Python", "NHPC", "BUY", "NSE", "MARKET", "MIS", 1);
   Print(r.ToString());          // {"orderid":"250408000989443","status":"success"}
  }
```

The `api` constructor mirrors Python `api(api_key, host="http://127.0.0.1:5000",
version="v1", timeout=120.0, ws_port=None, ws_url=None, verbose=False,
auto_reconnect=True)`:

```mql5
api(const string api_key, const string host = "http://127.0.0.1:5000",
    const string version = "v1", const double timeout = 120.0, const int ws_port = 0,
    const string ws_url = "", const int verbose = 0, const bool auto_reconnect = true);
```

`ws_port = 0` and `ws_url = ""` mean "not passed" (Python `None`). In an Expert Advisor,
create the client in `OnInit` with `new api(ApiKey, Host)` and `delete` it in
`OnDeinit`, so a change of inputs builds a fresh client (see the examples).

## How Python calls map to MQL5

MQL5 has no keyword arguments, so Python keyword arguments become positional
parameters **in the Python signature order**:

1. Method names and parameter names are the Python ones (`price_type`, `position_size`,
   `strike_int`, ...).
2. MQL5 only allows defaults at the end. A Python-optional parameter that comes before
   a required one is required in MQL5. Example: Python
   `placeorder(*, strategy="Python", symbol, action, exchange, price_type="MARKET",
   product="MIS", quantity=1, **kwargs)` becomes
   `placeorder(strategy, symbol, action, exchange, price_type="MARKET", product="MIS",
   quantity=1, price=0, trigger_price=0, disclosed_quantity=0)`, so `strategy` is always
   passed.
3. Fields Python takes through `**kwargs` and the server accepts (`price`,
   `trigger_price`, `disclosed_quantity`, `splitsize`, ...) are explicit trailing
   parameters.
4. Python `None` is `""` for text, `EMPTY_VALUE` for numbers and `0` for ids, limits and
   ports. Those values are left out of the payload, exactly as Python leaves out `None`.
5. Python lists and dicts (`orders`, `legs`, `symbols`, `positions`, `instruments`) are
   `OAJson` arrays or objects that you build:

```mql5
// Python: client.splitorder(symbol="YESBANK", exchange="NSE", action="SELL",
//                           quantity=105, splitsize=20, price_type="MARKET", product="MIS")
client.splitorder("Python", "YESBANK", "SELL", "NSE", 105, 20, "MARKET", "MIS");

// Python: client.basketorder(orders=[{"symbol": "BHEL", ...}, {"symbol": "ZOMATO", ...}])
OAJson orders;
orders.Add().SetString("symbol", "BHEL").SetString("exchange", "NSE").SetString("action", "BUY")
      .SetInt("quantity", 1).SetString("pricetype", "MARKET").SetString("product", "MIS");
orders.Add().SetString("symbol", "ZOMATO").SetString("exchange", "NSE").SetString("action", "SELL")
      .SetInt("quantity", 1).SetString("pricetype", "MARKET").SetString("product", "MIS");
client.basketorder("Python", orders);
```

The wire format follows Python too: `placeorder` sends `"quantity": "1"` as a JSON
string, as Python's `str(quantity)` does, and prices never lose precision (`OANumStr`).

Naming tip: the library uses lowercase Python names (`symbol`, `exchange`, `quantity`,
`instruments`, ...) for its parameters. Give your own global variables and inputs other
names (`TradingSymbol`, `Exchange`, `watch_list`), otherwise MetaEditor warns that a
declaration hides a global variable. Do not name an input `Symbol` (it is a built-in
function).

## Responses: OAJson

Every request method returns `OAJson *`, a pointer to the response the client owns:

- It is never `NULL`. Do not `delete` it.
- The next call on the same client **overwrites** it. Keep a copy when you need it
  later: `OAJson keep; keep.Copy(r);`
- `client.response()` returns the same object; `client.last_status()` is the HTTP status
  (`-1` for a transport failure) and `client.last_raw()` the raw body.

Reading values (paths accept dots and `[i]`; a missing value gives the default):

```mql5
OAJson *r = client.depth("SBIN", "NSE");
double best_bid = r.Dbl("data.bids.0.price");
double best_ask = r.Dbl("data.asks[0].price");
string status   = r.Str("status");
long   volume   = r.Int("data.volume");
bool   ok       = r.Bool("some.flag", false);

OAJson *bids = r.Path("data.bids");          // or r.Get("data").Get("bids")
for(int i = 0; i < bids.Size(); i++)
   Print(bids.At(i).Dbl("price"), " x ", bids.At(i).Int("quantity"));

Print(r.Pretty());                            // indented JSON
```

`Str` of a number returns its text and `Dbl` of a numeric string parses it, so values
that the broker sends as strings (`"availablecash": "320.66"`) read the same way.

`OAJson` at a glance:

| Purpose | Methods |
|---|---|
| Read | `Str(path, def)`, `Dbl(path, def)`, `Int(path, def)`, `Bool(path, def)`, `Get(key)`, `At(index)`, `Path(path)`, `Size()`, `Has(key)`, `KeyAt(i)` |
| Type | `Type()`, `IsNull()`, `IsBool()`, `IsNumber()`, `IsString()`, `IsArray()`, `IsObject()` |
| Build objects (chainable) | `SetString`, `SetDouble`, `SetInt`, `SetBool`, `SetNull`, `SetJson`, `SetNumStr` (number sent as a JSON string), `SetArray`, `SetObject`, `Remove` |
| Build arrays | `Add()` (new element, returns it), `Append(value)`, `AppendJson(json)` |
| Whole value | `Parse(text)`, `ToString()`, `Pretty()`, `Copy(src)`, `Clear()` |

Pointers returned by `Get`, `At`, `Path` and `Add` point into the tree: never `delete`
them. A missing member returns a shared read-only null value, never `NULL`.

Where Python returns a pandas DataFrame (`history`, `instruments`), MQL5 returns the
API JSON with the rows as an array (`history` rows sorted by timestamp, duplicates
dropped; `timestamp` is Unix epoch seconds).

Errors never raise. They come back as a JSON object:

```json
{"status": "error", "message": "...", "error_type": "connection_error"}
```

| `error_type` | Meaning |
|---|---|
| `permission_error` | URL not in the WebRequest list, DLLs not allowed, or `WebRequest` used in an indicator |
| `connection_error`, `timeout_error`, `http_error` | Transport failures (same messages as Python) |
| `json_error` | The server did not answer with a JSON object |
| `validation_error` | A client-side check failed (same checks and messages as Python); nothing was sent |
| `tester_blocked` | Requests are disabled in the Strategy Tester (see [Safety](#safety)) |
| `unknown_error` | Anything else, including a request after `close()` |

A non-200 JSON reply from the server is returned as the server sent it, with `status`
defaulting to `"error"` and `code` set to the HTTP status.

## Function reference

All methods below are members of `api` (except `OAStrategy`). Every endpoint is under
`<host>/api/v1/` unless noted. "API-only" marks endpoints of the OpenAlgo API that have
no Python SDK method; they are named after the endpoint path.

### Client (OABase, Python BaseAPI)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `api` (constructor) | none | `api(const string api_key, const string host = "http://127.0.0.1:5000", const string version = "v1", const double timeout = 120.0, const int ws_port = 0, const string ws_url = "", const int verbose = 0, const bool auto_reconnect = true)` |
| `post` (raw escape hatch) | POST any endpoint | `OAJson *post(const string endpoint, const OAJson &payload)` |
| `response` | none | `OAJson *response(void)` |
| `last_status` | none | `int last_status(void) const` |
| `last_raw` | none | `string last_raw(void) const` |
| `base_url` | none | `string base_url(void) const` |
| `close` | none | `void close(void)` |

`post` adds `apikey` to the payload when it is missing, like every method. The
underscore methods (`_init`, `_post`, `_get`, `_request`, ...) are the internal helpers
the modules are built on.

### Order API (orders.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `placeorder` | POST `placeorder` | `OAJson *placeorder(const string strategy, const string symbol, const string action, const string exchange, const string price_type = "MARKET", const string product = "MIS", const double quantity = 1, const double price = 0, const double trigger_price = 0, const double disclosed_quantity = 0)` |
| `placesmartorder` | POST `placesmartorder` | `OAJson *placesmartorder(const string strategy, const string symbol, const string action, const string exchange, const string price_type, const string product, const double quantity, const double position_size, const double price = 0, const double trigger_price = 0, const double disclosed_quantity = 0)` |
| `basketorder` | POST `basketorder` | `OAJson *basketorder(const string strategy, OAJson &orders)` |
| `splitorder` | POST `splitorder` | `OAJson *splitorder(const string strategy, const string symbol, const string action, const string exchange, const double quantity, const int splitsize, const string price_type = "MARKET", const string product = "MIS", const double price = 0, const double trigger_price = 0, const double disclosed_quantity = 0)` |
| `orderstatus` | POST `orderstatus` | `OAJson *orderstatus(const string order_id, const string strategy = "Python")` |
| `openposition` | POST `openposition` | `OAJson *openposition(const string strategy, const string symbol, const string exchange, const string product)` |
| `modifyorder` | POST `modifyorder` | `OAJson *modifyorder(const string order_id, const string strategy, const string symbol, const string action, const string exchange, const string price_type, const string product, const double quantity, const double price, const double disclosed_quantity = 0, const double trigger_price = 0)` |
| `cancelorder` | POST `cancelorder` | `OAJson *cancelorder(const string order_id, const string strategy = "Python")` |
| `closeposition` | POST `closeposition` | `OAJson *closeposition(const string strategy = "Python")` |
| `cancelallorder` | POST `cancelallorder` | `OAJson *cancelallorder(const string strategy = "Python")` |

### GTT API (gtt.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `placegttorder` | POST `placegttorder` | `OAJson *placegttorder(const string strategy, const string symbol, const string action, const string exchange, const string trigger_type = "SINGLE", const string product = "CNC", const double quantity = 1, const string price_type = "LIMIT", const double price = 0, const double triggerprice_sl = 0, const double triggerprice_tg = 0, const double stoploss = EMPTY_VALUE, const double target = EMPTY_VALUE, const string expires_at = "")` |
| `modifygttorder` | POST `modifygttorder` | `OAJson *modifygttorder(const string trigger_id, const string strategy, const string symbol, const string action, const string exchange, const string trigger_type = "SINGLE", const string product = "CNC", const double quantity = 1, const string price_type = "LIMIT", const double price = 0, const double triggerprice_sl = 0, const double triggerprice_tg = 0, const double stoploss = EMPTY_VALUE, const double target = EMPTY_VALUE)` |
| `cancelgttorder` | POST `cancelgttorder` | `OAJson *cancelgttorder(const string trigger_id, const string strategy = "Python")` |
| `gttorderbook` | POST `gttorderbook` | `OAJson *gttorderbook(const string status = "")` |

### Data API (data.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `quotes` | POST `quotes` | `OAJson *quotes(const string symbol, const string exchange)` |
| `multiquotes` | POST `multiquotes` | `OAJson *multiquotes(OAJson &symbols)` |
| `depth` | POST `depth` | `OAJson *depth(const string symbol, const string exchange)` |
| `symbol` | POST `symbol` | `OAJson *symbol(const string symbol, const string exchange)` |
| `search` | POST `search` | `OAJson *search(const string query, const string exchange = "")` |
| `history` | POST `history` | `OAJson *history(const string symbol, const string exchange, const string interval, const string start_date, const string end_date, const string source = "api")` |
| `intervals` | POST `intervals` | `OAJson *intervals(void)` |
| `interval` (legacy alias of `intervals`) | POST `intervals` | `OAJson *interval(void)` |
| `expiry` | POST `expiry` | `OAJson *expiry(const string symbol, const string exchange, const string instrumenttype)` |
| `instruments` | GET `instruments` | `OAJson *instruments(const string exchange = "")` |
| `syntheticfuture` | POST `syntheticfuture` | `OAJson *syntheticfuture(const string underlying, const string exchange, const string expiry_date)` |
| `ticker` (API-only) | GET `ticker/<EXCHANGE:SYMBOL>` | `OAJson *ticker(const string symbol, const string interval, const string from, const string to, const string format = "json")` |

`instruments("")` fetches the exchanges one by one, as Python does; pass an exchange
for a faster, smaller answer. `ticker` with `format = "txt"` returns
`{"status":"success","data":"<text>"}`.

### Account API (account.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `ping` | POST `ping` | `OAJson *ping(void)` |
| `funds` | POST `funds` | `OAJson *funds(void)` |
| `orderbook` | POST `orderbook` | `OAJson *orderbook(void)` |
| `tradebook` | POST `tradebook` | `OAJson *tradebook(void)` |
| `positionbook` | POST `positionbook` | `OAJson *positionbook(void)` |
| `holdings` | POST `holdings` | `OAJson *holdings(void)` |
| `analyzerstatus` | POST `analyzer` | `OAJson *analyzerstatus(void)` |
| `analyzertoggle` | POST `analyzer/toggle` | `OAJson *analyzertoggle(const bool mode)` |
| `margin` | POST `margin` | `OAJson *margin(OAJson &positions)` |
| `charges` | POST `charges` | `OAJson *charges(const string symbol, const string exchange, const string action, const string product, const double quantity, const double price)` |
| `pnlsymbols` (API-only) | POST `pnl/symbols` | `OAJson *pnlsymbols(void)` |
| `chart` (API-only, read) | GET `chart` | `OAJson *chart(void)` |
| `chart` (API-only, write) | POST `chart` | `OAJson *chart(OAJson &preferences)` |

### Options API (options.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `optiongreeks` | POST `optiongreeks` | `OAJson *optiongreeks(const string symbol, const string exchange, const double interest_rate = EMPTY_VALUE, const double forward_price = EMPTY_VALUE, const string underlying_symbol = "", const string underlying_exchange = "", const string expiry_time = "")` |
| `optionsorder` | POST `optionsorder` | `OAJson *optionsorder(const string strategy, const string underlying, const string exchange, const int strike_int, const string offset, const string option_type, const string action, const double quantity, const string expiry_date = "", const string price_type = "MARKET", const string product = "MIS", const int splitsize = 0, const double price = 0, const double trigger_price = 0, const double disclosed_quantity = 0)` |
| `optionsymbol` | POST `optionsymbol` | `OAJson *optionsymbol(const string strategy, const string underlying, const string exchange, const int strike_int, const string offset, const string option_type, const string expiry_date = "")` |
| `optionsmultiorder` | POST `optionsmultiorder` | `OAJson *optionsmultiorder(const string strategy, const string underlying, const string exchange, OAJson &legs, const string expiry_date = "", const int strike_int = 0)` |
| `optionchain` | POST `optionchain` | `OAJson *optionchain(const string underlying, const string exchange, const string expiry_date = "", const int strike_count = 0, const bool with_greeks = false, const double interest_rate = EMPTY_VALUE)` |
| `multioptiongreeks` (API-only) | POST `multioptiongreeks` | `OAJson *multioptiongreeks(OAJson &symbols, const double interest_rate = EMPTY_VALUE, const string expiry_time = "")` |

In Python `strike_int` (and `optionsymbol`'s `strategy`) are optional and deprecated
but come before required parameters, so MQL5 callers pass `0` (and `""`), which leaves
them out of the payload. Expiry dates use the compact `DDMMMYY` form (`28OCT25`); the
`expiry` endpoint answers `DD-MMM-YY`, so strip the hyphens first.

### Strategy management API (strategy_api.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `strategylist` | POST `strategy/list` | `OAJson *strategylist(const string status = "", const string q = "")` |
| `strategystatus` | POST `strategy/status` | `OAJson *strategystatus(const long strategy_id)` |
| `strategystart` | POST `strategy/start` | `OAJson *strategystart(const long strategy_id, const string mode)` |
| `strategystop` | POST `strategy/stop` | `OAJson *strategystop(const long strategy_id)` |
| `strategycloseall` | POST `strategy/close_all` | `OAJson *strategycloseall(const long strategy_id)` |
| `strategycloseleg` | POST `strategy/close_leg` | `OAJson *strategycloseleg(const long strategy_id, const long leg_id)` |
| `strategyruns` | POST `strategy/runs` | `OAJson *strategyruns(const long strategy_id, const int limit = 0)` |
| `strategyorders` | POST `strategy/orders` | `OAJson *strategyorders(const long strategy_id, const long run_id = 0)` |
| `strategyevents` | POST `strategy/events` | `OAJson *strategyevents(const long strategy_id, const long run_id = 0, const string kind = "", const string severity = "", const int limit = 0)` |

### Strategy webhook (strategy.py, class OAStrategy)

Python `Strategy` is `OAStrategy` in MQL5 (Expert Advisors often declare
`input string Strategy`). It posts to `<host>/strategy/webhook/<token>` (not under
`/api/v1`, no API key).

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `OAStrategy` (constructor) | none | `OAStrategy(const string host_url, const string webhook_id = "", const string webhook_token = "", const double timeout = 30.0)` |
| `OAStrategy` (default constructor, MQL5-only) | none | `OAStrategy(void)` |
| `_init` (MQL5-only, after the default constructor) | none | `void _init(const string host_url, const string webhook_id = "", const string webhook_token = "", const double timeout = 30.0)` |
| `webhook_url` | none | `string webhook_url(void) const` |
| `send` | POST `/strategy/webhook/<token>` | `OAJson *send(OAJson &payload)` |
| `start` | POST `/strategy/webhook/<token>` | `OAJson *start(const string mode)` |
| `stop` | POST `/strategy/webhook/<token>` | `OAJson *stop(void)` |
| `signal` | POST `/strategy/webhook/<token>` | `OAJson *signal(const string action, const long leg_id = 0, const string symbol = "", const string exchange = "")` |
| `long_entry` | POST `/strategy/webhook/<token>` | `OAJson *long_entry(const long leg_id = 0, const string symbol = "", const string exchange = "")` |
| `long_exit` | POST `/strategy/webhook/<token>` | `OAJson *long_exit(const long leg_id = 0, const string symbol = "", const string exchange = "")` |
| `short_entry` | POST `/strategy/webhook/<token>` | `OAJson *short_entry(const long leg_id = 0, const string symbol = "", const string exchange = "")` |
| `short_exit` | POST `/strategy/webhook/<token>` | `OAJson *short_exit(const long leg_id = 0, const string symbol = "", const string exchange = "")` |
| `strategyorder` (removed in Python) | none, returns `not_implemented` | `OAJson *strategyorder(const string symbol, const string action, const double position_size = EMPTY_VALUE)` |
| `response` (MQL5-only) | none | `OAJson *response(void)` |
| `last_status` (MQL5-only) | none | `int last_status(void) const` |
| `last_raw` (MQL5-only) | none | `string last_raw(void) const` |
| `close` | none | `void close(void)` |

### Telegram API (telegram.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `telegram` | POST `telegram/notify` | `OAJson *telegram(const string username, const string message, const int priority = 5, const bool wait_for_delivery = false)` |
| `telegramconfig` (API-only, read) | GET `telegram/config` | `OAJson *telegramconfig(void)` |
| `telegramconfig` (API-only, write) | POST `telegram/config` | `OAJson *telegramconfig(OAJson &config)` |
| `telegramstart` (API-only) | POST `telegram/start` | `OAJson *telegramstart(void)` |
| `telegramstop` (API-only) | POST `telegram/stop` | `OAJson *telegramstop(void)` |
| `telegramusers` (API-only) | GET `telegram/users` | `OAJson *telegramusers(const string broker = "", const string notifications_enabled = "")` |
| `telegrambroadcast` (API-only) | POST `telegram/broadcast` | `OAJson *telegrambroadcast(const string message)` |
| `telegramstats` (API-only) | GET `telegram/stats` | `OAJson *telegramstats(const int days = 7)` |
| `telegrampreferences` (API-only, read) | GET `telegram/preferences` | `OAJson *telegrampreferences(const long telegram_id)` |
| `telegrampreferences` (API-only, write) | POST `telegram/preferences` | `OAJson *telegrampreferences(const long telegram_id, OAJson &preferences)` |

The `telegramconfig()` reply contains the bot token: do not log it.

### WhatsApp, Discord and Slack APIs (whatsapp.py, discord.py, slack.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `whatsapp` (`to` as text) | POST `whatsapp/notify` | `OAJson *whatsapp(const string message = "", const string to = "", const string username = "", const string image = "", const string document = "", const string caption = "", const string filename = "", const bool wait_for_delivery = true)` |
| `whatsapp` (`to` as a JSON array) | POST `whatsapp/notify` | `OAJson *whatsapp(const string message, OAJson &to, const string username = "", const string image = "", const string document = "", const string caption = "", const string filename = "", const bool wait_for_delivery = true)` |
| `discord` | POST `discord/notify` | `OAJson *discord(const string message, const bool wait_for_delivery = false)` |
| `slack` | POST `slack/notify` | `OAJson *slack(const string message, const bool wait_for_delivery = false)` |

### Utilities API (utilities.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `holidays` | POST `market/holidays` | `OAJson *holidays(const int year = 0)` |
| `timings` | POST `market/timings` | `OAJson *timings(const string date = "")` |
| `sipfrequencies` (API-only) | GET `sip/frequencies` | `OAJson *sipfrequencies(void)` |
| `sipbacktest` (API-only) | POST `sip/backtest` | `OAJson *sipbacktest(const string symbol, const string exchange, const string start_date, const string end_date, const double amount, const string frequency = "monthly", const int day_of_month = 1, const double step_up_percent = 0, const string cost_model = "indian_equity", const string cost_exchange = "NSE", const double brokerage_percent = 0, const double brokerage_flat = 0, const OAJson *charges = NULL, const double gst_rate = EMPTY_VALUE, const double cost_bps = 0, const double slippage = 0, const string benchmark = "", const string benchmark_exchange = "NSE_INDEX", const string source = "db", const bool include_grids = true)` |
| `portfoliobenchmarks` (API-only) | GET `portfolio/benchmarks` | `OAJson *portfoliobenchmarks(void)` |
| `portfoliobacktest` (API-only) | POST `portfolio/backtest` | `OAJson *portfoliobacktest(OAJson &holdings, const string start_date, const string end_date, const string benchmark = "", const string benchmark_exchange = "NSE_INDEX", const string rebalance = "never", const double drift_band = 0, const string cost_model = "indian_equity", const double brokerage_pct = 0, const string cost_exchange = "NSE", const OAJson *charges = NULL, const double gst_rate = EMPTY_VALUE, const double cost_bps = 0, const double slippage = 0, const double initial_capital = 100000, const double risk_free_rate = 0, const string source = "db")` |
| `portfoliotearsheet` (API-only) | POST `portfolio/tearsheet` | `OAJson *portfoliotearsheet(OAJson &holdings, const string start_date, const string end_date, const string benchmark = "", const string benchmark_exchange = "NSE_INDEX", const string rebalance = "never", const double drift_band = 0, const string cost_model = "indian_equity", const double brokerage_pct = 0, const string cost_exchange = "NSE", const OAJson *charges = NULL, const double gst_rate = EMPTY_VALUE, const double cost_bps = 0, const double slippage = 0, const double initial_capital = 100000, const double risk_free_rate = 0, const string source = "db")` |
| `portfolioholdings` (API-only) | POST `portfolio/holdings` | `OAJson *portfolioholdings(const int lookback_days = 365, const string benchmark = "NIFTY", const string benchmark_exchange = "NSE_INDEX", const double risk_free_rate = 0, const string source = "db")` |
| `sectorrotationoptions` (API-only) | GET `sectorrotation/options` | `OAJson *sectorrotationoptions(void)` |
| `sectorrotation` (API-only) | POST `sectorrotation` | `OAJson *sectorrotation(const string benchmark = "NIFTY", const string timeframe = "daily", const string source = "db")` |
| `sectorrotation` (API-only, custom list) | POST `sectorrotation` | `OAJson *sectorrotation(const string benchmark, const string timeframe, const string source, OAJson &instruments)` |

The optional `charges` argument is a pointer: pass `&my_charges` or
`GetPointer(my_charges)`, or leave the default `NULL`. `portfoliotearsheet` answers
with HTML, returned as `{"status":"success","data":"<html>"}`.

### WebSocket feed API (feed.py)

| Method | Endpoint | MQL5 signature |
|---|---|---|
| `connect` | WS open + `{"action":"authenticate"}` | `bool connect(void)` |
| `disconnect` | WS close | `void disconnect(void)` |
| `subscribe_ltp` | WS `subscribe`, mode 1 | `bool subscribe_ltp(OAJson &instruments, OAFeedCallback on_data_received = NULL)` |
| `unsubscribe_ltp` | WS `unsubscribe`, mode 1 | `bool unsubscribe_ltp(OAJson &instruments)` |
| `subscribe_quote` | WS `subscribe`, mode 2 | `bool subscribe_quote(OAJson &instruments, OAFeedCallback on_data_received = NULL)` |
| `unsubscribe_quote` | WS `unsubscribe`, mode 2 | `bool unsubscribe_quote(OAJson &instruments)` |
| `subscribe_depth` | WS `subscribe`, mode 3 | `bool subscribe_depth(OAJson &instruments, OAFeedCallback on_data_received = NULL)` |
| `unsubscribe_depth` | WS `unsubscribe`, mode 3 | `bool unsubscribe_depth(OAJson &instruments)` |
| `subscribe_orders` | WS `subscribe_orders` | `bool subscribe_orders(OAFeedCallback on_order_update = NULL)` |
| `unsubscribe_orders` | WS `unsubscribe_orders` | `bool unsubscribe_orders(void)` |
| `get_subscriptions` | none (local) | `OAJson *get_subscriptions(void)` |
| `get_orders` | none (local) | `OAJson *get_orders(void)` |
| `get_ltp` | none (local cache) | `OAJson *get_ltp(const string exchange = "", const string symbol = "")` |
| `get_quotes` | none (local cache) | `OAJson *get_quotes(const string exchange = "", const string symbol = "")` |
| `get_depth` | none (local cache) | `OAJson *get_depth(const string exchange = "", const string symbol = "")` |
| `on_connect` | none | `OAFeedHook on_connect(OAFeedHook callback)` |
| `on_disconnect` | none | `OAFeedHook on_disconnect(OAFeedHook callback)` |
| `on_reconnect` | none | `OAFeedHook on_reconnect(OAFeedHook callback)` |
| `on_error` | none | `OAFeedErrorHook on_error(OAFeedErrorHook callback)` |
| `remove_hook` | none | `bool remove_hook(OAFeedHook callback)` |
| `remove_hook` (error hooks) | none | `bool remove_hook(OAFeedErrorHook callback)` |
| `poll` (MQL5-only) | WS read, ping, reconnect | `int poll(const int max_ms = 100)` |
| `connected` (Python attribute) | none | `bool connected(void) const` |
| `authenticated` (Python attribute) | none | `bool authenticated(void) const` |
| `ws_url` (Python attribute) | none | `string ws_url(void) const` |
| `ws_port` (Python attribute) | none | `int ws_port(void) const` |

Callback types:

```mql5
typedef void (*OAFeedCallback)(OAJson &data);                     // data callbacks
typedef void (*OAFeedHook)(OAJson &event);                        // on_connect / on_disconnect / on_reconnect
typedef void (*OAFeedErrorHook)(OAJson &error, OAJson &context);  // on_error
```

## WebSocket feed

MQL5 runs your program on one thread, so nothing happens in the background as it does
in Python. Call `client.poll()` regularly (from `OnTimer`): it reads the socket, answers
the server's pings, runs your callbacks and hooks, updates the `get_*` caches and
reconnects (replaying your subscriptions) after a drop. Without `poll()` no data
arrives and the server drops the connection.

```mql5
#include <OpenAlgo/OpenAlgo.mqh>

input string ApiKey = "";
input string Host   = "http://127.0.0.1:5000";

api   *client = NULL;
OAJson watch_list;

void OnLtp(OAJson &data)
  {
   // {"type":"market_data","symbol":"RELIANCE","exchange":"NSE","mode":1,
   //  "data":{"ltp":1424.0,"timestamp":1712345678901}}
   Print(data.Str("symbol"), " ", data.Dbl("data.ltp"));
  }

int OnInit()
  {
   client = new api(ApiKey, Host);          // feed: ws://127.0.0.1:8765
   client.connect();
   watch_list.Add().SetString("exchange", "NSE").SetString("symbol", "RELIANCE");
   watch_list.Add().SetString("exchange", "NSE").SetString("symbol", "INFY");
   client.subscribe_ltp(watch_list, OnLtp);
   EventSetMillisecondTimer(100);
   return INIT_SUCCEEDED;
  }

void OnTimer() { client.poll(); }

void OnDeinit(const int reason)
  {
   EventKillTimer();
   client.unsubscribe_ltp(watch_list);
   client.disconnect();
   delete client;
  }
```

- The feed URL comes from `host` as in Python: `http://host` gives
  `ws://host:8765`; `https://host` gives `wss://host/ws`; `ws_port` or `ws_url` override
  it.
- Sockets work in Expert Advisors and scripts, not in indicators. Add the WebSocket host
  to the WebRequest list.
- `connect()` blocks for at most about 10 seconds (open plus authentication).
- `get_ltp()`, `get_quotes()`, `get_depth()` return the latest cached values, for
  example `client.get_ltp("NSE", "RELIANCE").Dbl("ltp.NSE.RELIANCE.ltp")`.
- `verbose` 1 prints connection and subscription lines, 2 every update.

## Strategy webhook

```mql5
#include <OpenAlgo/OpenAlgo.mqh>

void OnStart()
  {
   OAStrategy strategy("http://127.0.0.1:5000", "", "oaws_your_webhook_token_here");

   // batch strategy: mode is required on start
   Print(strategy.start("sandbox").ToString());
   // {"status":"success","result":"ok","message":"Strategy start accepted","strategy_id":7,"run_id":42}
   Print(strategy.stop().ToString());

   // signal strategy: name the leg by id, or by symbol and exchange
   strategy.long_entry(1);
   strategy.long_exit(1);
   strategy.short_entry(0, "RELIANCE", "NSE");
   strategy.short_exit(0, "RELIANCE", "NSE");
  }
```

The `oaws_` token is the whole credential: treat it (and `webhook_url()`) as a password.
Every documented outcome is returned, not raised; read `result` (`ok`,
`rejected_dedupe`, `rejected_cooling_off`, `rejected_live_disabled`, ...).

## Examples

| File | What it does |
|---|---|
| `Scripts/OpenAlgo/OpenAlgoQuickstart.mq5` | Read-only: `ping`, `funds`, `quotes`, `depth`, `history`, `positionbook`, each response printed |
| `Scripts/OpenAlgo/OpenAlgoSelfTest.mq5` | Offline unit tests of the SDK (JSON, numbers, URLs, client set-up); optional read-only API checks with `RunApiChecks = true` |
| `Scripts/OpenAlgo/OpenAlgoOrderExamples.mq5` | The Python README order examples: `placeorder`, `placesmartorder`, `modifyorder`, `cancelorder`, `basketorder`, `splitorder`, `optionsorder`, `closeposition`, `cancelallorder`. Sends nothing unless `ConfirmLiveOrders = true` |
| `Experts/OpenAlgo/OpenAlgoEMACrossover.mq5` | EMA crossover EA using `placesmartorder` with `position_size` (long on a bullish cross, short or flat on a bearish cross), new-bar detection. Prints signals only until `EnableOrders = true` |
| `Experts/OpenAlgo/OpenAlgoFeedLTP.mq5` | WebSocket LTP stream for one instrument with a callback, `poll()` from `OnTimer`, unsubscribe and disconnect in `OnDeinit` |

Run a script from the Navigator (Scripts, OpenAlgo) and read the Experts tab. Attach an
Expert Advisor to a chart and allow Algo Trading.

## Safety

- **Strategy Tester:** every request and the WebSocket feed are refused in the Strategy
  Tester and the optimizer (`error_type` `tester_blocked`), so a backtest never reaches
  a live account. `#define OPENALGO_ALLOW_IN_TESTER` before the include lifts this.
  A direct `OAHttpRequest` call is refused there too (`error_type` `permission_error`).
- **Analyzer mode:** test with OpenAlgo in analyzer (sandbox) mode first, so orders are
  simulated: `client.analyzertoggle(true)` or the Analyzer toggle in the OpenAlgo web
  UI. `client.analyzerstatus()` tells you which mode is active.
- **Examples need explicit opt-in:** `OpenAlgoOrderExamples` sends nothing unless
  `ConfirmLiveOrders = true` (and `RunCloseAndCancelAll = true` for the account-wide
  `closeposition` and `cancelallorder`); `OpenAlgoEMACrossover` only prints signals
  until `EnableOrders = true`. The other examples are read-only.
- **Secrets:** the API key is never printed; verbose logging masks it. Do not print
  `OAStrategy.webhook_url()` or the `telegramconfig()` reply.
- The compile checks in `tests/compile/` never place orders when run.

## Building and testing

MetaEditor compiles the files from the command line through the repo helper (Git Bash):

```bash
bash tools/compile.sh MQL5/Scripts/OpenAlgo/OpenAlgoSelfTest.mq5
bash tools/compile.sh tests/compile/CheckAll.mq5 tests/compile/CheckAllWinINet.mq5
```

It prints every error and warning and `Result: N errors, M warnings`, and exits 0 only
when every file has 0 errors. Pass paths relative to the repository root, or absolute
paths. Set `METAEDITOR` to the path of `MetaEditor64.exe` if it is not found.

- `tests/compile/CheckAll.mq5` calls every public method of `api` and `OAStrategy`;
  `CheckAllWinINet.mq5` does the same with the WinINet transport. The other `Check*`
  files check single modules.
- `OpenAlgoSelfTest.mq5` runs the offline unit tests in the terminal.

## Links

- Documentation: https://docs.openalgo.in/trading-platform/metatrader-5
- Source and releases: https://github.com/marketcalls/openalgo-mt5-connector
- OpenAlgo API documentation: https://docs.openalgo.in/api-documentation/v1
- OpenAlgo Python SDK: https://github.com/marketcalls/openalgo-python-library

## Openflare Technologies Ecosystem

This project is part of the **Openflare Technologies Ecosystem**, created by **Rajandran R** and developed and maintained by **Openflare Technologies**.

Website: [openflare.in](https://openflare.in)

## License

MIT. See [LICENSE](LICENSE).
