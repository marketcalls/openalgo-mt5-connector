# Changelog

All notable changes to the OpenAlgo MQL5 SDK are listed here. The project follows
[Semantic Versioning](https://semver.org).

## 1.0.0 (2026-11-28)

First release of the OpenAlgo MQL5 SDK, the MetaTrader 5 twin of the OpenAlgo Python
SDK. It replaces the earlier six-function MQL5 library.

Download: [OpenAlgo-MQL5-v1.0.0.zip](https://github.com/marketcalls/openalgo-mt5-connector/releases/download/v1.0.0/OpenAlgo-MQL5-v1.0.0.zip)

### Added

- `#include <OpenAlgo/OpenAlgo.mqh>` and `class api`, with the Python `api`
  constructor (`api_key`, `host`, `version`, `timeout`, `ws_port`, `ws_url`, `verbose`,
  `auto_reconnect`) and the Python method names, parameter names, parameter order and
  JSON payloads.
- Order API: `placeorder`, `placesmartorder`, `basketorder`, `splitorder`,
  `orderstatus`, `openposition`, `modifyorder`, `cancelorder`, `closeposition`,
  `cancelallorder`.
- GTT API: `placegttorder`, `modifygttorder`, `cancelgttorder`, `gttorderbook`.
- Data API: `quotes`, `multiquotes`, `depth`, `symbol`, `search`, `history`,
  `intervals`, `interval`, `expiry`, `instruments`, `syntheticfuture`, and the
  API-only `ticker`.
- Account API: `ping`, `funds`, `orderbook`, `tradebook`, `positionbook`, `holdings`,
  `analyzerstatus`, `analyzertoggle`, `margin`, `charges`, and the API-only
  `pnlsymbols` and `chart`.
- Options API: `optiongreeks`, `optionsorder`, `optionsymbol`, `optionsmultiorder`,
  `optionchain`, and the API-only `multioptiongreeks`.
- Strategy management API: `strategylist`, `strategystatus`, `strategystart`,
  `strategystop`, `strategycloseall`, `strategycloseleg`, `strategyruns`,
  `strategyorders`, `strategyevents`.
- Strategy webhook class `OAStrategy` (Python `Strategy`): `send`, `start`, `stop`,
  `signal`, `long_entry`, `long_exit`, `short_entry`, `short_exit`.
- Notifications: `telegram`, `whatsapp`, `discord`, `slack`, and the API-only Telegram
  bot management methods (`telegramconfig`, `telegramstart`, `telegramstop`,
  `telegramusers`, `telegrambroadcast`, `telegramstats`, `telegrampreferences`).
- Utilities: `holidays`, `timings`, and the API-only SIP backtester
  (`sipfrequencies`, `sipbacktest`), portfolio analytics (`portfoliobenchmarks`,
  `portfoliobacktest`, `portfoliotearsheet`, `portfolioholdings`) and sector rotation
  (`sectorrotationoptions`, `sectorrotation`).
- WebSocket feed on MQL5 sockets (RFC 6455 client, `ws://` and `wss://`): `connect`,
  `disconnect`, LTP, quote, depth and order-update subscriptions with callbacks, the
  `get_*` caches, connection hooks, automatic reconnect with subscription replay, and
  `poll()` to service the feed from `OnTimer`.
- `OAJson`: a JSON value tree with chainable builders, path readers
  (`r.Dbl("data.bids.0.price")`), RFC 8259 escaping, UTF-8 and lossless price
  formatting.
- Two HTTP transports: MQL5 `WebRequest` (default, no DLL) and `wininet.dll`
  (`#define OPENALGO_USE_WININET`, also works in indicators).
- Safety: requests and the feed are refused in the Strategy Tester and optimizer
  unless `OPENALGO_ALLOW_IN_TESTER` is defined; the API key is never printed.
- Examples: `OpenAlgoQuickstart` (read-only), `OpenAlgoSelfTest` (offline tests, optional
  read-only API checks), `OpenAlgoOrderExamples` (needs `ConfirmLiveOrders`),
  `OpenAlgoEMACrossover` (signals only until `EnableOrders`) and `OpenAlgoFeedLTP`.
- Compile checks in `tests/compile/` and the `tools/compile.sh` helper.
