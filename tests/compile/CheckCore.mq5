//+------------------------------------------------------------------+
//|                                                    CheckCore.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Compile-only check of the Core public surface: OAJson, the free  |
//| helpers, OAHttpRequest and OABase. Every call sits in a function |
//| that OnStart never calls, so running this script does nothing.   |
//| CheckCoreWinINet.mq5 compiles the same file with                 |
//| OPENALGO_USE_WININET defined.                                    |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024-2026, OpenAlgo"
#property link      "https://www.openalgo.in"
#property version   "1.00"

#include <OpenAlgo/Core/Base.mqh>

//--- a module-style class, as Orders.mqh and the others derive from OABase
class CheckModule : public OABase
  {
public:
   OAJson           *ping(void)
     {
      OAJson payload;
      payload.SetString("apikey", m_api_key);
      return _post("ping", payload);
     }
   OAJson           *instruments(const string exchange = "")
     {
      string query = "";
      if(exchange != "")
         OAQueryAppend(query, "exchange", exchange);
      return _get("instruments", query);
     }
   void              touch_members(void)
     {
      string s = m_api_key + m_host + m_version + m_base_url + m_last_raw;
      double t = m_timeout;
      int v = m_verbose + m_last_status;
      bool c = m_closed;
      OAJson *r = GetPointer(m_response);
      Print(s, t, v, c, r.ToString());
     }
   virtual void      close(void) { OABase::close(); }
  };

//+------------------------------------------------------------------+
//| OAJson                                                           |
//+------------------------------------------------------------------+
void CheckJson(void)
  {
   //--- lifecycle
   OAJson a;
   OAJson b("{\"a\":1}");
   OAJson c(b);
   OAJson d = b;
   a = b;
   OAJson *heap = new OAJson("[1,2]");
   delete heap;

   //--- type
   ENUM_OAJSON_TYPE t = a.Type();
   bool f = a.IsNull() || a.IsBool() || a.IsNumber() || a.IsString() || a.IsArray() || a.IsObject() ||
            a.IsReadOnly();
   Print(EnumToString(t), f);

   //--- whole value
   a.Clear();
   OAJson *r = b.Get("a");
   a.Copy(b);
   a.Copy(r);
   bool ok = a.Parse("{\"x\":[1,2.5,\"s\",true,null]}");
   string e = a.ParseError();
   string compact = a.ToString();
   string pretty = a.Pretty();
   string pretty4 = a.Pretty(4);
   a.MakeArray();
   a.MakeObject();
   Print(ok, e, compact, pretty, pretty4);

   //--- object building (typed and convenience overloads with literals)
   OAJson p;
   p.SetString("s", "x").SetDouble("d", 1.5).SetInt("i", 10).SetBool("b", true).SetNull("n")
   .SetJson("j", b).SetNumStr("q", 24500).SetArray("arr").SetObject("obj");
   p.Set("ks", "text").Set("kd", 52345.75).Set("ki", 7).Set("kb", false).Set("kj", b);
   int iv = 3;
   long lv = 4;
   double dv = 5.5;
   bool bv = true;
   string sv = "v";
   uint uv = 9;
   p.Set("vi", iv).Set("vl", lv).Set("vd", dv).Set("vb", bv).Set("vs", sv).Set("vu", (long)uv);
   p.SetJson("ptr", r);
   bool removed = p.Remove("n");

   //--- array building
   OAJson symbols;
   symbols.Add().SetString("symbol", "RELIANCE").SetString("exchange", "NSE");
   symbols.Add().Set("symbol", "TCS").Set("exchange", "NSE");
   OAJson arr;
   arr.Append("a").Append(1).Append(2.5).Append(true).Append(lv).Append(iv).Append(dv).Append(bv).Append(sv)
   .AppendNull().AppendNumStr(0.0025).AppendJson(b).AppendJson(r);
   bool removed_at = arr.RemoveAt(-1);

   //--- reading
   OAJson *g = p.Get("s");
   OAJson *at = arr.At(0);
   OAJson *path = a.Path("x[0]");
   OAJson *path2 = a.Path("x.1");
   int size = arr.Size();
   bool has = p.Has("s");
   string key = p.KeyAt(0);
   string str = p.Str("s");
   string str2 = p.Str("missing", "default");
   string str3 = g.Str();
   double dbl = p.Dbl("d");
   double dbl2 = p.Dbl("missing", -1.0);
   long in = p.Int("i");
   long in2 = p.Int("missing", -1);
   bool bo = p.Bool("b");
   bool bo2 = p.Bool("missing", true);
   Print(removed, removed_at, at.ToString(), path.ToString(), path2.ToString(), size, has, key, str, str2, str3,
         dbl, dbl2, in, in2, bo, bo2);

   //--- chained reads through the shared null
   string deep = p.Get("nope").Get("deeper").At(3).Path("a.b").Str();
   Print(deep);
  }

//+------------------------------------------------------------------+
//| Free helpers                                                     |
//+------------------------------------------------------------------+
void CheckHelpers(void)
  {
   string n = OANumStr(52345.75);
   double dv = 0.0;
   long lv = 0;
   bool ok = OAStrToDouble("1e-7", dv) && OAStrToLong("-42", lv);
   string q = OAJsonQuote("a\"b");
   uchar bytes[];
   int nb = OAStringToUtf8("abc", bytes);
   string back = OAUtf8ToString(bytes);
   string back2 = OAUtf8ToString(bytes, 1, 1);
   string enc = OAUrlEncode("a b");
   string query = "";
   OAQueryAppend(query, "exchange", "NSE");
   string scheme, host, path_query, err;
   int port = 0;
   bool split = OAUrlSplit("https://example.com:8443/api/v1/?x=1", scheme, host, port, path_query, err);
   string origin = OAUrlOrigin("https://example.com:8443/api/v1/");
   string ua = OAHttpUserAgent();
   string transport = OAHttpTransportName();
   Print(n, dv, lv, ok, q, nb, back, back2, enc, query, scheme, host, port, path_query, err, split, origin, ua,
         transport, OPENALGO_MQL5_VERSION);
  }

//+------------------------------------------------------------------+
//| Transport                                                        |
//+------------------------------------------------------------------+
void CheckHttp(void)
  {
   string body, headers, err, type;
   int status = OAHttpRequest("POST", "http://127.0.0.1:5000/api/v1/ping", "Content-Type: application/json\r\n",
                              "{\"apikey\":\"x\"}", 120000, body, headers, err, type);
   int status2 = OAHttpWebRequest("GET", "http://127.0.0.1:5000/api/v1/instruments?exchange=NSE", "", "", 1000,
                                  body, headers, err, type);
#ifdef OPENALGO_USE_WININET
   int status3 = OAHttpWinINet("GET", "https://example.com/", "", "", 1000, body, headers, err, type);
   string em, et;
   OAWinINetError(12002, "InternetReadFile", "https://example.com", em, et);
   Print(status3, em, et);
#endif
   Print(status, status2, body, headers, err, type);
  }

//+------------------------------------------------------------------+
//| OABase                                                           |
//+------------------------------------------------------------------+
void CheckBase(void)
  {
   OABase base;
   base._init("key", "http://127.0.0.1:5000/", "v1", 30.0, 1);
   base._init("key");
   OAJson payload;
   payload.SetString("symbol", "NHPC");
   OAJson *r1 = base._post("quotes", payload);
   OAJson *r2 = base._get("instruments", "exchange=NSE");
   OAJson *r3 = base._get("instruments");
   OAJson *r4 = base._get("sip/frequencies", "", false);
   OAJson *r5 = base._get_text("instruments", "exchange=NSE&format=csv");
   OAJson *r6 = base._request("POST", "ping", "", "{}", "application/json");
   OAJson *r7 = base._request("GET", "chart", "", "", "", true);
   OAJson *r8 = base._error("bad input");
   OAJson *r9 = base._error("bad input", "validation_error");
   OAJson *r10 = base.post("ping", payload);
   OAJson *r11 = base.response();
   string masked = base._mask("key");
   base._log(1, "text");
   int ms = base._timeout_ms();
   int st = base.last_status();
   string raw = base.last_raw();
   string url = base.base_url();
   base.close();
   OAJson keep;
   keep.Copy(r1);
   Print(r1.Str("status"), r2.Str("status"), r3.Str("status"), r4.Str("status"), r5.Str("data"), r6.ToString(),
         r7.ToString(), r8.ToString(), r9.ToString(), r10.ToString(), r11.ToString(), masked, ms, st, raw, url,
         keep.ToString());

   CheckModule m;
   OAJson *pr = m.ping();
   OAJson *ir = m.instruments("NSE");
   m.touch_members();
   m.close();
   Print(pr.ToString(), ir.ToString());
  }

//+------------------------------------------------------------------+
//| Script entry: does nothing (compile-only check)                  |
//+------------------------------------------------------------------+
void OnStart(void)
  {
   Print("CheckCore: compile-only check, nothing to run (transport: ", OAHttpTransportName(), ")");
  }
//+------------------------------------------------------------------+
