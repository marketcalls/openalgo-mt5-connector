//+------------------------------------------------------------------+
//|                                             OpenAlgoSelfTest.mq5 |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| Self-test of the OpenAlgo MQL5 SDK.                              |
//|                                                                  |
//| Runs JSON, number formatting, UTF-8, URL, OABase, WebSocket      |
//| frame, feed URL and class api unit tests without any network     |
//| access and prints one PASS/FAIL line per test plus a total. It   |
//| never places, modifies or cancels orders. Run it from the        |
//| Navigator (Scripts, OpenAlgo) on any chart and read the Experts  |
//| tab.                                                             |
//|                                                                  |
//| Optional: set RunApiChecks to true (with ApiKey and Host) to add |
//| read-only calls against your OpenAlgo server (ping, funds,       |
//| quotes, intervals, analyzerstatus, orderbook). Add the Host URL  |
//| in Tools, Options, Expert Advisors, "Allow WebRequest for listed |
//| URL" first.                                                      |
//+------------------------------------------------------------------+
#property copyright "Copyright 2024-2026, OpenAlgo"
#property link      "https://www.openalgo.in"
#property version   "1.00"
#property description "Self-test of the OpenAlgo MQL5 SDK: offline by default, optional read-only API checks (never orders)."
#property script_show_inputs

#include <OpenAlgo/OpenAlgo.mqh>

//--- Optional read-only API section; off by default so the script stays offline.
input bool   RunApiChecks = false;                    // Also run read-only API checks (network)
input string ApiKey       = "";                       // OpenAlgo API key (only for RunApiChecks)
input string Host         = "http://127.0.0.1:5000";  // OpenAlgo server URL (only for RunApiChecks)

//+------------------------------------------------------------------+
//| Test helpers                                                     |
//+------------------------------------------------------------------+
int g_pass = 0;
int g_fail = 0;

void Check(const string name, const bool ok, const string detail = "")
  {
   if(ok)
     {
      g_pass++;
      Print("PASS  ", name);
     }
   else
     {
      g_fail++;
      Print("FAIL  ", name, (detail != "") ? "  (" + detail + ")" : "");
     }
  }

void CheckStr(const string name, const string got, const string want)
  {
   Check(name, got == want, "got " + OAJsonQuote(got) + ", want " + OAJsonQuote(want));
  }

void CheckDbl(const string name, const double got, const double want)
  {
   Check(name, got == want, StringFormat("got %.17g, want %.17g", got, want));
  }

void CheckLong(const string name, const long got, const long want)
  {
   Check(name, got == want, "got " + IntegerToString(got) + ", want " + IntegerToString(want));
  }

string Hex(const uchar &bytes[], const int n)
  {
   string s = "";
   for(int i = 0; i < n; i++)
      s += StringFormat("%02X", (int)bytes[i]);
   return s;
  }

string Units(const string s)
  {
   string out = "";
   for(int i = 0; i < StringLen(s); i++)
      out += StringFormat("%s%04X", (i > 0) ? " " : "", (int)StringGetCharacter(s, i));
   return out;
  }

//--- parse text and serialize it again
string RoundTrip(const string text)
  {
   OAJson j;
   if(!j.Parse(text))
      return "<parse error: " + j.ParseError() + ">";
   return j.ToString();
  }

//+------------------------------------------------------------------+
//| Round trips                                                      |
//+------------------------------------------------------------------+
void TestRoundTrips(void)
  {
   string cases[] =
     {
      "{\"a\":1,\"b\":[true,false,null],\"c\":\"x\",\"d\":{\"e\":-2.5}}",
      "{\"orderid\":\"250408000989443\",\"status\":\"success\"}",
      "{\"nested\":{\"deep\":{\"deeper\":[1,{\"x\":null}]}}}",
      "{\"z\":1,\"a\":2,\"m\":3}",
      "[]",
      "{}",
      "[[],{}]",
      "[1,2,3]",
      "\"str\"",
      "123",
      "-1",
      "0",
      "-0.05",
      "true",
      "false",
      "null"
     };
   for(int i = 0; i < ArraySize(cases); i++)
      CheckStr("round trip " + cases[i], RoundTrip(cases[i]), cases[i]);

   CheckStr("round trip with whitespace", RoundTrip("  {\r\n \"a\" :\t[ 1 , 2 ] }  "), "{\"a\":[1,2]}");
   CheckStr("round trip with leading BOM", RoundTrip(ShortToString(0xFEFF) + "{\"a\":1}"), "{\"a\":1}");

   OAJson d;
   d.Parse("{\"price\":24500.0}");
   Check("integral double keeps OAJSON_DOUBLE type", d.Get("price").Type() == OAJSON_DOUBLE);
   CheckStr("integral double serializes without .0", d.ToString(), "{\"price\":24500}");

   OAJson dup;
   dup.Parse("{\"a\":1,\"b\":2,\"a\":3}");
   CheckStr("duplicate key: last value wins at first position", dup.ToString(), "{\"a\":3,\"b\":2}");

   OAJson p;
   p.Parse("{\"a\":1,\"b\":[1,2],\"c\":{},\"d\":[]}");
   CheckStr("Pretty() indents like Python json.dumps(indent=2)", p.Pretty(),
            "{\n  \"a\": 1,\n  \"b\": [\n    1,\n    2\n  ],\n  \"c\": {},\n  \"d\": []\n}");
   CheckStr("Pretty(0) puts one value per line", p.Get("b").Pretty(0), "[\n1,\n2\n]");

   OAJson ctor("{\"k\":\"v\"}");
   CheckStr("OAJson(json_text) parses", ctor.Str("k"), "v");
  }

//+------------------------------------------------------------------+
//| String escapes                                                   |
//+------------------------------------------------------------------+
void TestEscapes(void)
  {
   OAJson j;
   bool ok = j.Parse("\"a\\\"b\\\\c\\/d\\b\\f\\n\\r\\t\"");
   string want = "a\"b\\c/d" + ShortToString(8) + ShortToString(12) + "\n\r\t";
   Check("parse simple escapes", ok && j.IsString() && j.Str() == want, Units(j.Str()));
   CheckStr("serialize simple escapes (slash not escaped)", j.ToString(), "\"a\\\"b\\\\c/d\\b\\f\\n\\r\\t\"");

   OAJson o;
   o.SetString("q", "say \"hi\"").SetString("p", "C:\\path").SetString("c", ShortToString(1) + ShortToString(0x1F));
   CheckStr("serialize quotes, backslash and control chars",
            o.ToString(), "{\"q\":\"say \\\"hi\\\"\",\"p\":\"C:\\\\path\",\"c\":\"\\u0001\\u001f\"}");
   CheckStr("escaped key names", RoundTrip("{\"a\\\"b\":1}"), "{\"a\\\"b\":1}");
   CheckStr("OAJsonQuote", OAJsonQuote("x\"y\n"), "\"x\\\"y\\n\"");

   OAJson bad;
   Check("invalid escape \\x fails", !bad.Parse("\"\\x\""));
   Check("raw control character in a string fails", !bad.Parse("\"tab\there\""));
  }

//+------------------------------------------------------------------+
//| \u escapes and surrogate pairs                                    |
//+------------------------------------------------------------------+
void TestUnicodeEscapes(void)
  {
   OAJson j;
   j.Parse("\"\\u0041\\u00e9\\u20B9\"");
   string s = j.Str();
   Check("\\u escapes decode (lower and upper hex)",
         StringLen(s) == 3 && StringGetCharacter(s, 0) == 0x41 && StringGetCharacter(s, 1) == 0xE9 &&
         StringGetCharacter(s, 2) == 0x20B9, Units(s));
   CheckStr("non-ASCII text is written as is", j.ToString(), "\"A" + ShortToString(0xE9) + ShortToString(0x20B9) + "\"");

   OAJson sp;
   sp.Parse("\"\\ud840\\udc00\"");
   string p = sp.Str();
   Check("surrogate pair escape decodes to one code point (2 UTF-16 units)",
         StringLen(p) == 2 && StringGetCharacter(p, 0) == 0xD840 && StringGetCharacter(p, 1) == 0xDC00, Units(p));
   OAJson back;
   back.Parse(sp.ToString());
   Check("surrogate pair survives serialize and parse", back.Str() == p, Units(back.Str()));

   OAJson lone;
   lone.Parse("\"\\ud840x\"");
   Check("lone high surrogate is kept", StringLen(lone.Str()) == 2 && StringGetCharacter(lone.Str(), 0) == 0xD840);
   CheckStr("lone surrogate is escaped on output", lone.ToString(), "\"\\ud840x\"");

   OAJson bad;
   Check("short \\u escape fails", !bad.Parse("\"\\u12\""));
   Check("non-hex \\u escape fails", !bad.Parse("\"\\u12g4\""));
  }

//+------------------------------------------------------------------+
//| UTF-8                                                            |
//+------------------------------------------------------------------+
void TestUtf8(void)
  {
   string text = "A" + ShortToString(0xE9) + ShortToString(0x20B9);
   uchar bytes[];
   int n = OAStringToUtf8(text, bytes);
   CheckStr("UTF-8 encode A, e-acute, rupee sign", Hex(bytes, n), "41C3A9E282B9");
   CheckStr("UTF-8 decode", OAUtf8ToString(bytes), text);
   CheckStr("UTF-8 decode with start and count", OAUtf8ToString(bytes, 1, 2), ShortToString(0xE9));

   ushort u[2];
   u[0] = 0xD840;
   u[1] = 0xDC00;
   string pair = ShortArrayToString(u, 0, 2);
   uchar pb[];
   int pn = OAStringToUtf8(pair, pb);
   CheckStr("UTF-8 encode a supplementary code point (U+20000)", Hex(pb, pn), "F0A08080");
   CheckStr("UTF-8 decode a supplementary code point", Units(OAUtf8ToString(pb)), "D840 DC00");

   uchar empty[];
   Check("UTF-8 of an empty string", OAStringToUtf8("", empty) == 0 && ArraySize(empty) == 0);

   OAJson j;
   j.SetString("name", text);
   uchar jb[];
   int jn = OAStringToUtf8(j.ToString(), jb);
   OAJson k;
   k.Parse(OAUtf8ToString(jb, 0, jn));
   CheckStr("JSON through UTF-8 bytes and back", k.Str("name"), text);
  }

//+------------------------------------------------------------------+
//| Numbers                                                          |
//+------------------------------------------------------------------+
void TestNumbers(void)
  {
   //--- OANumStr
   CheckStr("OANumStr(52345.75)", OANumStr(52345.75), "52345.75");
   CheckStr("OANumStr(0.0025)", OANumStr(0.0025), "0.0025");
   CheckStr("OANumStr(24500)", OANumStr(24500), "24500");
   CheckStr("OANumStr(-0.05)", OANumStr(-0.05), "-0.05");
   CheckStr("OANumStr(1e-7) has no exponent", OANumStr(1e-7), "0.0000001");
   CheckStr("OANumStr(16.5)", OANumStr(16.5), "16.5");
   CheckStr("OANumStr(1)", OANumStr(1), "1");
   CheckStr("OANumStr(-3)", OANumStr(-3), "-3");
   CheckStr("OANumStr(0)", OANumStr(0), "0");
   CheckStr("OANumStr(-0.0)", OANumStr(-0.0), "0");
   CheckStr("OANumStr(100.1)", OANumStr(100.1), "100.1");
   CheckStr("OANumStr(2.675)", OANumStr(2.675), "2.675");
   CheckStr("OANumStr(123456789.123)", OANumStr(123456789.123), "123456789.123");
   CheckStr("OANumStr(0.1 + 0.2) drops binary noise", OANumStr(0.1 + 0.2), "0.3");
   CheckStr("OANumStr(1e20) prints all digits", OANumStr(1e20), "100000000000000000000");
   CheckStr("OANumStr(9007199254740992)", OANumStr(9007199254740992.0), "9007199254740992");
   CheckStr("OANumStr(0.000123456789) rounds at 10 places", OANumStr(0.000123456789), "0.0001234568");
   CheckStr("OANumStr(1e-12) rounds to 0 (10 place limit)", OANumStr(1e-12), "0");
   CheckStr("OANumStr(NaN)", OANumStr(MathSqrt(-1.0)), "nan");

   //--- parsing: int vs double
   OAJson j;
   j.Parse("[52345.75,0.0025,24500,-0.05,1e-7,2.5E+3,-0,0.1,123.456e-2]");
   CheckDbl("parse 52345.75", j.At(0).Dbl(), 52345.75);
   Check("52345.75 is OAJSON_DOUBLE", j.At(0).Type() == OAJSON_DOUBLE);
   CheckDbl("parse 0.0025", j.At(1).Dbl(), 0.0025);
   Check("24500 is OAJSON_INT", j.At(2).Type() == OAJSON_INT);
   CheckLong("parse 24500", j.At(2).Int(), 24500);
   CheckDbl("parse -0.05", j.At(3).Dbl(), -0.05);
   CheckDbl("parse 1e-7", j.At(4).Dbl(), 1e-7);
   Check("1e-7 is OAJSON_DOUBLE", j.At(4).Type() == OAJSON_DOUBLE);
   CheckDbl("parse 2.5E+3", j.At(5).Dbl(), 2500.0);
   Check("-0 is OAJSON_INT 0", j.At(6).Type() == OAJSON_INT && j.At(6).Int() == 0);
   CheckDbl("parse 0.1 exactly", j.At(7).Dbl(), 0.1);
   CheckDbl("parse 123.456e-2 exactly", j.At(8).Dbl(), 1.23456);
   CheckStr("serialize parsed numbers", j.ToString(), "[52345.75,0.0025,24500,-0.05,0.0000001,2500,0,0.1,1.23456]");

   //--- large integers
   CheckStr("large integer 9007199254740993 round trip", RoundTrip("9007199254740993"), "9007199254740993");
   CheckStr("order id size integer round trip", RoundTrip("250408000989443"), "250408000989443");
   OAJson big;
   big.Parse("[9223372036854775807,-9223372036854775808,9223372036854775808,12345678901234567890]");
   Check("LONG_MAX is OAJSON_INT", big.At(0).Type() == OAJSON_INT && big.At(0).Int() == LONG_MAX);
   Check("LONG_MIN is OAJSON_INT", big.At(1).Type() == OAJSON_INT && big.At(1).Int() == LONG_MIN);
   CheckStr("LONG_MAX and LONG_MIN serialize exactly", big.At(0).ToString() + "," + big.At(1).ToString(),
            "9223372036854775807,-9223372036854775808");
   Check("integer above LONG_MAX becomes OAJSON_DOUBLE", big.At(2).Type() == OAJSON_DOUBLE);
   Check("20-digit integer parses as a double",
         big.At(3).Type() == OAJSON_DOUBLE && MathAbs(big.At(3).Dbl() / 12345678901234567890.0 - 1.0) < 1e-15);

   //--- builder numbers
   OAJson b;
   b.SetDouble("price", 52345.75).SetDouble("tick", 0.05).SetInt("qty", 24500).SetDouble("tiny", 1e-7)
   .SetInt("big", 9007199254740993);
   CheckStr("builder number output", b.ToString(),
            "{\"price\":52345.75,\"tick\":0.05,\"qty\":24500,\"tiny\":0.0000001,\"big\":9007199254740993}");

   //--- non-finite values (accepted like Python's json module, written as null)
   OAJson nf;
   bool ok = nf.Parse("[NaN,Infinity,-Infinity]");
   Check("NaN, Infinity, -Infinity parse", ok && nf.Size() == 3 && nf.At(0).IsNumber() &&
         !MathIsValidNumber(nf.At(1).Dbl()) && nf.At(2).Dbl() < 0);
   CheckStr("non-finite numbers serialize as null", nf.ToString(), "[null,null,null]");
   OAJson huge;
   huge.Parse("[1e400,1e-400]");
   Check("1e400 overflows to infinity, 1e-400 underflows to 0",
         !MathIsValidNumber(huge.At(0).Dbl()) && huge.At(1).Dbl() == 0.0);

   //--- OAStrToDouble / OAStrToLong (lenient, like Python float() / int())
   double dv = 0.0;
   Check("OAStrToDouble(\"  16.5 \")", OAStrToDouble("  16.5 ", dv) && dv == 16.5);
   Check("OAStrToDouble(\"+.5\")", OAStrToDouble("+.5", dv) && dv == 0.5);
   Check("OAStrToDouble(\"5.\")", OAStrToDouble("5.", dv) && dv == 5.0);
   Check("OAStrToDouble(\"abc\") fails", !OAStrToDouble("abc", dv));
   Check("OAStrToDouble(\"1e\") fails", !OAStrToDouble("1e", dv));
   long lv = 0;
   Check("OAStrToLong(\"-42\")", OAStrToLong("-42", lv) && lv == -42);
   Check("OAStrToLong(\"9223372036854775808\") overflows", !OAStrToLong("9223372036854775808", lv));
   Check("OAStrToLong(\"1.5\") fails", !OAStrToLong("1.5", lv));
  }

//+------------------------------------------------------------------+
//| Builder chaining                                                 |
//+------------------------------------------------------------------+
void TestBuilder(void)
  {
   OAJson symbols;
   symbols.Add().SetString("symbol", "RELIANCE").SetString("exchange", "NSE");
   symbols.Add().Set("symbol", "TCS").Set("exchange", "NSE");
   CheckStr("Add() builds an array of objects", symbols.ToString(),
            "[{\"symbol\":\"RELIANCE\",\"exchange\":\"NSE\"},{\"symbol\":\"TCS\",\"exchange\":\"NSE\"}]");

   OAJson p;
   p.Set("q", 10).Set("price", 100.5).Set("flag", true).Set("s", "x").Set("big", 3000000000).Set("off", false);
   CheckStr("Set() overloads with int, double, bool and string literals", p.ToString(),
            "{\"q\":10,\"price\":100.5,\"flag\":true,\"s\":\"x\",\"big\":3000000000,\"off\":false}");
   Check("Set() literal types", p.Get("q").Type() == OAJSON_INT && p.Get("price").Type() == OAJSON_DOUBLE &&
         p.Get("flag").Type() == OAJSON_BOOL && p.Get("s").Type() == OAJSON_STRING &&
         p.Get("big").Type() == OAJSON_INT);

   int iv = 5;
   long lv = 6;
   double dv = 7.25;
   bool bv = false;
   string sv = "y";
   OAJson v;
   v.Set("i", iv).Set("l", lv).Set("d", dv).Set("b", bv).Set("s", sv);
   CheckStr("Set() overloads with typed variables", v.ToString(), "{\"i\":5,\"l\":6,\"d\":7.25,\"b\":false,\"s\":\"y\"}");

   OAJson t;
   t.SetString("strategy", "Python").SetDouble("price", 52345.75).SetInt("qty", 1).SetBool("amo", false)
   .SetNull("tag").SetNumStr("quantity", 10).SetNumStr("trigger_price", 0.0025);
   CheckStr("typed setters and SetNumStr", t.ToString(),
            "{\"strategy\":\"Python\",\"price\":52345.75,\"qty\":1,\"amo\":false,\"tag\":null,"
            "\"quantity\":\"10\",\"trigger_price\":\"0.0025\"}");

   OAJson arr;
   arr.Append("a").Append(1).Append(2.5).Append(true).AppendNull().AppendNumStr(24500).Append(lv);
   CheckStr("Append() chain", arr.ToString(), "[\"a\",1,2.5,true,null,\"24500\",6]");

   OAJson r;
   r.Parse("{\"a\":1,\"b\":2}");
   r.SetInt("a", 3);
   CheckStr("Set on an existing key replaces it in place", r.ToString(), "{\"a\":3,\"b\":2}");

   OAJson legs;
   legs.SetArray("legs").SetObject("meta");
   CheckStr("SetArray / SetObject create empty containers", legs.ToString(), "{\"legs\":[],\"meta\":{}}");
   legs.Get("legs").Add().Set("offset", "ATM").Set("option_type", "CE");
   legs.Get("meta").Set("n", 1);
   CheckStr("build through Get() of an existing child", legs.ToString(),
            "{\"legs\":[{\"offset\":\"ATM\",\"option_type\":\"CE\"}],\"meta\":{\"n\":1}}");

   OAJson nested;
   nested.Add().Append(1).Append(2);
   CheckStr("Add() child becomes an array on Append", nested.ToString(), "[[1,2]]");

   OAJson src;
   src.SetInt("x", 1);
   OAJson dst;
   dst.SetJson("k", src).Set("k2", src).AppendJson(src);
   src.SetInt("x", 2);
   CheckStr("SetJson / Set(key, OAJson) deep copy", dst.ToString(), "{\"k\":{\"x\":1},\"k2\":{\"x\":1}}");
   OAJson list;
   list.AppendJson(src).AppendJson(src);
   src.SetInt("x", 3);
   CheckStr("AppendJson deep copy", list.ToString(), "[{\"x\":2},{\"x\":2}]");

   OAJson self;
   self.Parse("{\"a\":{\"b\":1}}");
   self.SetJson("c", self.Get("a"));
   self.SetJson("a", self.Get("a"));
   CheckStr("SetJson from a part of the same tree", self.ToString(), "{\"a\":{\"b\":1},\"c\":{\"b\":1}}");

   OAJson mix;
   mix.Append(1);
   mix.SetString("k", "v");
   OAJson obj;
   obj.SetInt("a", 1);
   obj.Append(2);
   CheckStr("Set on an array and Append on an object are ignored", mix.ToString() + obj.ToString(), "[1]{\"a\":1}");

   OAJson rm;
   rm.Parse("{\"a\":1,\"b\":2,\"c\":3}");
   bool r1 = rm.Remove("b");
   bool r2 = rm.Remove("zz");
   Check("Remove", r1 && !r2 && rm.ToString() == "{\"a\":1,\"c\":3}", rm.ToString());
   OAJson ra;
   ra.Parse("[1,2,3]");
   bool ra1 = ra.RemoveAt(-1);
   bool ra2 = ra.RemoveAt(0);
   bool ra3 = ra.RemoveAt(5);
   Check("RemoveAt", ra1 && ra2 && !ra3 && ra.ToString() == "[2]", ra.ToString());

   OAJson mk;
   mk.Parse("[1]");
   CheckStr("MakeObject / MakeArray reset the value", mk.MakeObject().ToString() + mk.MakeArray().ToString(), "{}[]");
  }

//+------------------------------------------------------------------+
//| Path access and the shared null                                  |
//+------------------------------------------------------------------+
void TestPath(void)
  {
   OAJson doc;
   doc.Parse("{\"status\":\"success\",\"data\":[{\"ltp\":101.5,\"sym\":\"A\"},"
             "{\"ltp\":202,\"bids\":[{\"p\":1.25,\"q\":10}]}],\"a.b\":1,\"n\":null}");
   CheckDbl("Path(\"data.0.ltp\")", doc.Path("data.0.ltp").Dbl(), 101.5);
   CheckDbl("Dbl(\"data.0.ltp\")", doc.Dbl("data.0.ltp"), 101.5);
   CheckLong("Int(\"data[1].ltp\")", doc.Int("data[1].ltp"), 202);
   CheckDbl("Dbl(\"data[1].bids[0].p\")", doc.Dbl("data[1].bids[0].p"), 1.25);
   CheckDbl("Dbl(\"data.1.bids.0.p\")", doc.Dbl("data.1.bids.0.p"), 1.25);
   CheckLong("bracketed quoted key data[1].bids[0][\"q\"]", doc.Int("data[1].bids[0][\"q\"]"), 10);
   CheckStr("Str(\"data.0.sym\")", doc.Str("data.0.sym"), "A");
   CheckLong("negative index data.-1.ltp", doc.Int("data.-1.ltp"), 202);
   CheckStr("Str(\"status\")", doc.Str("status"), "success");
   CheckLong("Get() reads a key that contains a dot", doc.Get("a.b").Int(), 1);
   Check("Path(\"a.b\") treats the dot as a separator", doc.Path("a.b").IsNull() && doc.Int("a.b", -1) == -1);
   Check("Size / KeyAt / Has", doc.Size() == 4 && doc.Get("data").Size() == 2 && doc.KeyAt(0) == "status" &&
         doc.KeyAt(9) == "" && doc.Has("n") && !doc.Has("zz"));
   Check("explicit null member: Has() is true and the value IsNull", doc.Has("n") && doc.Get("n").IsNull() &&
         !doc.Get("n").IsReadOnly());
   Check("Path(\"\") is the value itself", doc.Path("") == GetPointer(doc));
   CheckStr("At() on an object returns the member value", doc.At(0).Str(), "success");

   //--- missing members
   OAJson *m1 = doc.Get("nope");
   OAJson *m2 = doc.At(99);
   OAJson *m3 = doc.Path("x.y.z");
   OAJson *m4 = doc.Get("data").Get("not-an-object");
   Check("missing members return the shared null", m1.IsNull() && m1 == m2 && m2 == m3 && m3 == m4);
   Check("the shared null is read-only", m1.IsReadOnly());
   Check("chained reads through the shared null", doc.Get("a").Get("b").At(0).Path("c.d").Str() == "");

   m1.SetString("k", "v");
   m1.Add().SetInt("x", 1);
   m1.Append(1);
   bool parsed = m1.Parse("{\"x\":1}");
   OAJson other("{\"y\":2}");
   m1.Copy(other);
   m1.MakeObject();
   Check("writes through the shared null are ignored",
         !parsed && doc.Get("nope").IsNull() && doc.Get("nope").Size() == 0 && !doc.Has("nope") &&
         doc.Get("other").ToString() == "null");

   CheckStr("Str default for missing", doc.Str("nope", "d"), "d");
   CheckDbl("Dbl default for missing", doc.Dbl("nope", 1.5), 1.5);
   CheckLong("Int default for missing", doc.Int("nope", 7), 7);
   Check("Bool default for missing", doc.Bool("nope", true));
   CheckStr("Str default for an explicit null", doc.Str("n", "d"), "d");
  }

//+------------------------------------------------------------------+
//| Typed reader conversions                                         |
//+------------------------------------------------------------------+
void TestReaders(void)
  {
   OAJson j;
   j.Parse("{\"n\":24500,\"d\":16.5,\"s\":\"52345.75\",\"b\":true,\"bs\":\"true\",\"i\":\"42\",\"neg\":\"-7\","
           "\"f\":\"3.99\",\"o\":{\"x\":1},\"a\":[1,\"2\"],\"txt\":\"abc\",\"zero\":0}");
   CheckStr("Str of an int", j.Str("n"), "24500");
   CheckStr("Str of a double", j.Str("d"), "16.5");
   CheckStr("Str of a bool", j.Str("b"), "true");
   CheckStr("Str of an object is compact JSON", j.Str("o"), "{\"x\":1}");
   CheckStr("Str of an array is compact JSON", j.Str("a"), "[1,\"2\"]");
   CheckDbl("Dbl of a numeric string", j.Dbl("s"), 52345.75);
   CheckDbl("Dbl of an int", j.Dbl("n"), 24500.0);
   CheckDbl("Dbl of a non-numeric string returns def", j.Dbl("txt", -1.0), -1.0);
   CheckLong("Int of a numeric string", j.Int("i"), 42);
   CheckLong("Int of a negative numeric string", j.Int("neg"), -7);
   CheckLong("Int of a fractional string truncates", j.Int("f"), 3);
   CheckLong("Int of a double truncates", j.Int("d"), 16);
   CheckLong("Int of an array element string", j.Int("a[1]"), 2);
   Check("Bool of true", j.Bool("b"));
   Check("Bool of \"true\"", j.Bool("bs"));
   Check("Bool of a non-zero number", j.Bool("n"));
   Check("Bool of 0", !j.Bool("zero", true));
   Check("Bool of a non-boolean string returns def", j.Bool("txt", true) && !j.Bool("txt", false));
  }

//+------------------------------------------------------------------+
//| Copy                                                             |
//+------------------------------------------------------------------+
void TestCopy(void)
  {
   string text = "{\"status\":\"success\",\"data\":[{\"ltp\":101.5},{\"ltp\":202}]}";
   OAJson doc(text);
   OAJson keep;
   keep.Copy(doc);
   doc.Get("data").At(0).SetDouble("ltp", 1.0);
   doc.SetString("status", "changed");
   CheckStr("Copy is deep", keep.ToString(), text);

   OAJson *r = GetPointer(doc);
   OAJson keep2;
   keep2.Copy(r);
   CheckDbl("Copy from a pointer", keep2.Dbl("data.0.ltp"), 1.0);

   OAJson part;
   part.Copy(doc.Get("data"));
   Check("Copy of a subtree", part.IsArray() && part.Size() == 2);

   OAJson self(text);
   self.Copy(self);
   CheckStr("Copy from itself is a no-op", self.ToString(), text);

   OAJson desc("{\"a\":{\"b\":[1,2]}}");
   desc.Copy(desc.Get("a"));
   CheckStr("Copy from a descendant", desc.ToString(), "{\"b\":[1,2]}");

   OAJson cc(keep);
   OAJson as;
   as = keep;
   keep.SetString("status", "x");
   Check("copy constructor and operator= are deep",
         cc.Str("status") == "success" && as.Str("status") == "success" && keep.Str("status") == "x");

   OAJson cl(text);
   cl.Clear();
   Check("Clear", cl.IsNull() && cl.ToString() == "null" && cl.Size() == 0);
  }

//+------------------------------------------------------------------+
//| Parse errors                                                     |
//+------------------------------------------------------------------+
void TestParseErrors(void)
  {
   string bad[] =
     {
      "", "   ", "{", "[1,]", "{\"a\":}", "{\"a\" 1}", "{a:1}", "\"unterminated", "01", "1 2", "nul",
      "tru", "[1 2]", "{\"a\":1,}", "1.", ".5", "-", "+1", "1e", "0x10", "[1]x", "{\"a\":1}}"
     };
   for(int i = 0; i < ArraySize(bad); i++)
     {
      OAJson j("{\"old\":1}");
      bool ok = j.Parse(bad[i]);
      Check("parse error for " + OAJsonQuote(bad[i]), !ok && j.IsNull() && j.ParseError() != "",
            "ParseError: " + j.ParseError());
     }
   string deep_bad = "";
   string deep_ok = "";
   for(int k = 0; k < 300; k++)
      deep_bad = "[" + deep_bad + "]";
   for(int k = 0; k < 200; k++)
      deep_ok = "[" + deep_ok + "]";
   OAJson d1, d2;
   Check("nesting deeper than OAJSON_MAX_DEPTH fails", !d1.Parse(deep_bad));
   Check("nesting of 200 levels parses", d2.Parse(deep_ok) && d2.ToString() == deep_ok);
   OAJson ok;
   Check("ParseError is empty after a successful parse", ok.Parse("[1]") && ok.ParseError() == "");
  }

//+------------------------------------------------------------------+
//| URL helpers                                                      |
//+------------------------------------------------------------------+
void TestUrl(void)
  {
   CheckStr("OAUrlEncode", OAUrlEncode("a b&c=d/" + ShortToString(0xE9) + "~-_."), "a%20b%26c%3Dd%2F%C3%A9~-_.");
   string q = "";
   OAQueryAppend(q, "exchange", "NSE");
   OAQueryAppend(q, "symbol", "M&M");
   CheckStr("OAQueryAppend", q, "exchange=NSE&symbol=M%26M");

   string scheme, host, path, err;
   int port = 0;
   bool ok = OAUrlSplit("https://demo.openalgo.in/api/v1/instruments?exchange=NSE#frag", scheme, host, port, path, err);
   Check("OAUrlSplit https default port", ok && scheme == "https" && host == "demo.openalgo.in" && port == 443 &&
         path == "/api/v1/instruments?exchange=NSE", scheme + " " + host + " " + IntegerToString(port) + " " + path);
   ok = OAUrlSplit("http://127.0.0.1:5000", scheme, host, port, path, err);
   Check("OAUrlSplit explicit port, empty path", ok && scheme == "http" && host == "127.0.0.1" && port == 5000 &&
         path == "/");
   ok = OAUrlSplit("HTTPS://example.com:8443?x=1", scheme, host, port, path, err);
   Check("OAUrlSplit TLS on a custom port", ok && scheme == "https" && port == 8443 && path == "/?x=1");
   ok = OAUrlSplit("http://[::1]:8080/x", scheme, host, port, path, err);
   Check("OAUrlSplit IPv6", ok && host == "::1" && port == 8080 && path == "/x");
   ok = OAUrlSplit("127.0.0.1:5000/api/v1/", scheme, host, port, path, err);
   Check("OAUrlSplit missing scheme (httpx message)",
         !ok && err == "Request URL is missing an 'http://' or 'https://' protocol.", err);
   ok = OAUrlSplit("ftp://x/y", scheme, host, port, path, err);
   Check("OAUrlSplit unsupported scheme (httpx message)",
         !ok && err == "Request URL has an unsupported protocol 'ftp://'.", err);
   ok = OAUrlSplit("http://host:99999/", scheme, host, port, path, err);
   Check("OAUrlSplit bad port", !ok);
   CheckStr("OAUrlOrigin drops path and query", OAUrlOrigin("http://127.0.0.1:5000/api/v1/ping?apikey=abc"),
            "http://127.0.0.1:5000");
  }

//+------------------------------------------------------------------+
//| OABase (offline parts only)                                      |
//+------------------------------------------------------------------+
void TestBase(void)
  {
   OABase def;
   CheckStr("default base_url", def.base_url(), "http://127.0.0.1:5000/api/v1/");
   CheckLong("default timeout in ms", def._timeout_ms(), 120000);

   OABase b;
   b._init("SECRETKEY123", "http://127.0.0.1:5000/", "v1");
   CheckStr("base_url trims a trailing slash", b.base_url(), "http://127.0.0.1:5000/api/v1/");
   b._init("SECRETKEY123", "https://demo.openalgo.in///", "v2", 0.5);
   CheckStr("base_url trims several trailing slashes", b.base_url(), "https://demo.openalgo.in/api/v2/");
   CheckLong("timeout 0.5 s is 500 ms", b._timeout_ms(), 500);
   CheckStr("_mask hides the API key", b._mask("apikey=SECRETKEY123&x=1"), "apikey=***&x=1");

   OAJson *e = b._error("bad input", "validation_error");
   CheckStr("_error shape", e.ToString(), "{\"status\":\"error\",\"message\":\"bad input\",\"error_type\":\"validation_error\"}");
   Check("_error returns response()", e == b.response());
   CheckStr("_error without error_type", b._error("x").ToString(), "{\"status\":\"error\",\"message\":\"x\"}");

   //--- close() mirrors httpx: later requests fail before any network access
   b.close();
   OAJson payload;
   payload.SetString("symbol", "NHPC");
   OAJson *r = b._post("quotes", payload);
   CheckStr("request after close() returns Python's closed-client error", r.ToString(),
            "{\"status\":\"error\",\"message\":\"An unexpected error occurred: Cannot send a request, as the "
            "client has been closed.\",\"error_type\":\"unknown_error\"}");
   Check("payload is not modified by _post", payload.ToString() == "{\"symbol\":\"NHPC\"}" && !payload.Has("apikey"));
   b._init("SECRETKEY123");
   Check("_init reopens the client", b.last_status() == 0 && b.last_raw() == "" && b.response().IsNull());
  }

//+------------------------------------------------------------------+
//| Larger documents                                                 |
//+------------------------------------------------------------------+
void TestLarge(void)
  {
   uint t0 = GetTickCount();
   OAJson rows;
   for(int i = 0; i < 5000; i++)
      rows.Add().SetString("symbol", "SYM" + IntegerToString(i)).SetDouble("ltp", i + 0.05).SetInt("i", i);
   string text = rows.ToString();
   OAJson back;
   bool ok = back.Parse(text);
   uint ms = GetTickCount() - t0;
   Check("5000-row array builds, serializes and parses", ok && back.Size() == 5000 &&
         back.Dbl("[4999].ltp") == 4999.05 && back.Str("4999.symbol") == "SYM4999" && back.ToString() == text);
   Print("INFO  5000-row build, serialize and parse took ", ms, " ms (", StringLen(text), " chars)");
  }

//+------------------------------------------------------------------+
//| class api and OAStrategy (offline parts only: no call below      |
//| reaches the network)                                             |
//+------------------------------------------------------------------+
void TestApiOffline(void)
  {
   api local("SECRETKEY123");
   CheckStr("api default base_url", local.base_url(), "http://127.0.0.1:5000/api/v1/");
   CheckStr("api default ws_url (http host, port 8765)", local.ws_url(), "ws://127.0.0.1:8765");
   CheckLong("api default ws_port", local.ws_port(), 8765);
   CheckLong("api default timeout in ms", local._timeout_ms(), 120000);
   Check("api starts disconnected", !local.connected() && !local.authenticated());

   api hosted("SECRETKEY123", "https://demo.openalgo.in/", "v1", 30.0);
   CheckStr("api https host base_url", hosted.base_url(), "https://demo.openalgo.in/api/v1/");
   CheckStr("api https host ws_url (wss, /ws)", hosted.ws_url(), "wss://demo.openalgo.in/ws");
   CheckLong("api timeout 30 s", hosted._timeout_ms(), 30000);

   api port("SECRETKEY123", "https://demo.openalgo.in", "v1", 120.0, 9000);
   CheckStr("api https host with ws_port", port.ws_url(), "ws://demo.openalgo.in:9000");
   api custom("SECRETKEY123", "http://127.0.0.1:5000", "v1", 120.0, 0, "ws://10.0.0.5:8765");
   CheckStr("api explicit ws_url wins", custom.ws_url(), "ws://10.0.0.5:8765");

   string ws_host = "";
   string ws_url = "";
   OAFeedDeriveWsUrl("192.168.1.10:5000", 0, ws_host, ws_url);
   Check("OAFeedDeriveWsUrl host without scheme", ws_host == "192.168.1.10" && ws_url == "ws://192.168.1.10:8765",
         ws_host + " " + ws_url);

   //--- client-side checks that return before any request
   OAJson *r = local.ticker("RELIANCE", "D", "2026-07-01", "2026-07-10");
   Check("ticker refuses a symbol without EXCHANGE:", r.Str("error_type") == "validation_error", r.ToString());
   Check("api returns its own response()", r == local.response());

   //--- close() then a read-only request: refused before the network
   local.close();
   r = local.funds();
   CheckStr("api request after close()", r.Str("message"),
            "An unexpected error occurred: Cannot send a request, as the client has been closed.");

   //--- OAStrategy: strategyorder was removed in Python and sends nothing
   OAStrategy webhook("http://127.0.0.1:5000/", "", "oaws_selftest_token");
   CheckStr("OAStrategy webhook_url", webhook.webhook_url(), "http://127.0.0.1:5000/strategy/webhook/oaws_selftest_token");
   r = webhook.strategyorder("RELIANCE", "BUY", 1);
   Check("OAStrategy strategyorder is not_implemented", r.Str("error_type") == "not_implemented" &&
         webhook.last_status() == 0, r.ToString());
   webhook.close();
   r = webhook.stop();
   Check("OAStrategy request after close()", r.Str("error_type") == "unknown_error", r.ToString());
  }

//+------------------------------------------------------------------+
//| Number edge cases: long mantissas, trailing zeros, exponents     |
//+------------------------------------------------------------------+
void TestNumberEdges(void)
  {
   OAJson j;
   bool ok = j.Parse("[1.5e+10,52345.7500000000000000000,0.30000000000000004,24500.000,9999999999999999999.5,"
                     "123456789012345678901234567890,0.000000000000000000001,-0.0500]");
   Check("long-mantissa numbers parse", ok && j.Size() == 8, j.ParseError());
   CheckDbl("parse 1.5e+10", j.At(0).Dbl(), 15000000000.0);
   Check("1.5e+10 is OAJSON_DOUBLE", j.At(0).Type() == OAJSON_DOUBLE);
   CheckStr("serialize 1.5e+10 without an exponent", j.At(0).ToString(), "15000000000");
   CheckStr("OANumStr(1.5e+10)", OANumStr(1.5e+10), "15000000000");
   CheckDbl("trailing zeros do not change 52345.75", j.At(1).Dbl(), 52345.75);
   CheckDbl("17 digits: 0.30000000000000004 is 0.1 + 0.2", j.At(2).Dbl(), 0.1 + 0.2);
   CheckDbl("24500.000 is 24500", j.At(3).Dbl(), 24500.0);
   Check("19 nines stay positive (the mantissa stays below LONG_MAX)",
         j.At(4).Dbl() > 0 && MathAbs(j.At(4).Dbl() / 1e19 - 1.0) < 1e-15, StringFormat("%.17g", j.At(4).Dbl()));
   Check("30-digit integer parses as a double",
         j.At(5).Type() == OAJSON_DOUBLE && MathAbs(j.At(5).Dbl() / 1.2345678901234568e29 - 1.0) < 1e-15,
         StringFormat("%.17g", j.At(5).Dbl()));
   CheckDbl("1e-21 written out in full", j.At(6).Dbl(), 1e-21);
   CheckDbl("-0.0500 is -0.05", j.At(7).Dbl(), -0.05);
   double dv = 0.0;
   Check("OAStrToDouble(\"18446744073709551615\") (above LONG_MAX) is positive",
         OAStrToDouble("18446744073709551615", dv) && MathAbs(dv / 18446744073709551615.0 - 1.0) < 1e-15,
         StringFormat("%.17g", dv));
   Check("OAStrToDouble(\"0.000\") is 0", OAStrToDouble("0.000", dv) && dv == 0.0);
  }

//+------------------------------------------------------------------+
//| More Path parsing and the shared null                            |
//+------------------------------------------------------------------+
void TestPathEdges(void)
  {
   OAJson arr("[[1,2],{\"k\":[3]}]");
   CheckLong("Path on a root array \"[1].k[0]\"", arr.Int("[1].k[0]"), 3);
   CheckLong("Path \"0.1\" on a root array", arr.Int("0.1"), 2);
   CheckLong("Path \"[0][1]\"", arr.Int("[0][1]"), 2);
   Check("an unterminated bracket returns the default", arr.Int("[1].k[0", -1) == -1);
   Check("empty brackets return the default", arr.Int("[]", -1) == -1);
   Check("an index out of range returns the default", arr.Int("[5]", -1) == -1 && arr.Int("[-3]", -1) == -1);
   Check("a key on an array returns the default", arr.Int("k", -1) == -1);

   OAJson *nul = arr.Get("missing");
   OAJson src("{\"a\":1}");
   nul.SetJson("x", src);
   nul.AppendJson(src);
   nul.SetNumStr("n", 1);
   nul.AppendNumStr(2);
   nul.SetArray("a");
   nul.SetObject("o");
   nul.AppendNull();
   nul.SetNull("z");
   nul.MakeArray();
   nul.Clear();
   bool removed = nul.Remove("x") || nul.RemoveAt(0);
   Check("no writer changes the shared null",
         !removed && nul.IsNull() && nul.Size() == 0 && nul.ToString() == "null" && arr.Get("other").IsNull() &&
         arr.At(9).ToString() == "null");

   //--- a supplementary code point through JSON escapes, UTF-8 bytes and back
   OAJson e("{\"s\":\"\\ud840\\udc00 \\u20b9\"}");
   uchar eb[];
   int en = OAStringToUtf8(e.ToString(), eb);
   CheckStr("U+20000 and the rupee sign as UTF-8 JSON", Hex(eb, en), "7B2273223A22F0A0808020E282B9227D");
   OAJson back;
   Check("UTF-8 JSON bytes parse back", back.Parse(OAUtf8ToString(eb, 0, en)) && back.Str("s") == e.Str("s"));
  }

//+------------------------------------------------------------------+
//| Masking and URL origins (nothing secret is ever printed)         |
//+------------------------------------------------------------------+
void TestSecrets(void)
  {
   string key = "AB\"C\\D";
   OABase q;
   q._init(key);
   CheckStr("_mask hides the JSON-escaped API key", q._mask("{\"apikey\":" + OAJsonQuote(key) + "}"),
            "{\"apikey\":\"***\"}");
   CheckStr("_mask hides the URL-encoded API key", q._mask("GET x?apikey=" + OAUrlEncode(key)), "GET x?apikey=***");
   CheckStr("_mask hides the raw API key", q._mask("key " + key), "key ***");
   CheckStr("OAUrlOrigin drops user info, path and query",
            OAUrlOrigin("https://user:secret@demo.openalgo.in:8443/api/v1/?apikey=k"), "https://demo.openalgo.in:8443");
  }

//+------------------------------------------------------------------+
//| WebSocket frames without a socket: a probe captures what the     |
//| client sends and feeds server bytes straight into the parser.    |
//+------------------------------------------------------------------+
class OAWsProbe : public OAWebSocket
  {
protected:
   virtual bool      _SendRaw(const uchar &data[], const int count)
     {
      int n = ArraySize(sent);
      ArrayResize(sent, n + count);
      ArrayCopy(sent, data, n, 0, count);
      return true;
     }
public:
   uchar             sent[];
   void              PretendOpen(void) { m_state = OAWS_OPEN; }
   void              Push(const uchar &bytes[]) { _Append(bytes, ArraySize(bytes)); }
   int               Next(uchar &message[], int &opcode) { return _ParseFrame(message, opcode); }
  };

//--- a server frame: b0 is the FIN/RSV/opcode byte; masked uses key 11 22 33 44
void WsFrame(uchar &out[], const int b0, const uchar &payload[], const bool masked = false)
  {
   int n = ArraySize(payload);
   int hdr = 2 + ((n > 65535) ? 8 : ((n > 125) ? 2 : 0)) + (masked ? 4 : 0);
   ArrayResize(out, hdr + n);
   out[0] = (uchar)b0;
   int mbit = masked ? 0x80 : 0;
   int pos = 2;
   if(n <= 125)
      out[1] = (uchar)(mbit | n);
   else
      if(n <= 65535)
        {
         out[1] = (uchar)(mbit | 126);
         out[2] = (uchar)((n >> 8) & 0xFF);
         out[3] = (uchar)(n & 0xFF);
         pos = 4;
        }
      else
        {
         out[1] = (uchar)(mbit | 127);
         for(int i = 0; i < 8; i++)
            out[2 + i] = (uchar)(((ulong)n >> (8 * (7 - i))) & 0xFF);
         pos = 10;
        }
   uchar key[4] = {0x11, 0x22, 0x33, 0x44};
   if(masked)
     {
      for(int k = 0; k < 4; k++)
         out[pos + k] = key[k];
      pos += 4;
     }
   for(int j = 0; j < n; j++)
      out[pos + j] = masked ? (uchar)(payload[j] ^ key[j & 3]) : payload[j];
  }

void WsCat(uchar &dst[], const uchar &src[])
  {
   int n = ArraySize(dst);
   int m = ArraySize(src);
   ArrayResize(dst, n + m);
   if(m > 0)
      ArrayCopy(dst, src, n, 0, m);
  }

void WsSlice(uchar &dst[], const uchar &src[], const int start, const int count)
  {
   ArrayResize(dst, count);
   if(count > 0)
      ArrayCopy(dst, src, 0, start, count);
  }

//--- decodes the client frame at sent[at]: false unless FIN and MASK are set
//--- and the length uses the shortest form; at moves past the frame
bool WsClientFrame(const uchar &sent[], int &at, int &opcode, uchar &payload[])
  {
   int total = ArraySize(sent);
   if(at + 2 > total)
      return false;
   int b0 = sent[at];
   int b1 = sent[at + 1];
   opcode = b0 & 0x0F;
   if((b0 & 0x80) == 0 || (b0 & 0x70) != 0 || (b1 & 0x80) == 0)
      return false;
   int form = b1 & 0x7F;
   long len = form;
   int pos = at + 2;
   if(form == 126)
     {
      if(pos + 2 > total)
         return false;
      len = ((long)sent[pos] << 8) | (long)sent[pos + 1];
      pos += 2;
     }
   else
      if(form == 127)
        {
         if(pos + 8 > total)
            return false;
         len = 0;
         for(int i = 0; i < 8; i++)
            len = (len << 8) | (long)sent[pos + i];
         pos += 8;
        }
   bool shortest = (len <= 125) ? (form == len) : ((len <= 65535) ? (form == 126) : (form == 127));
   if(!shortest || pos + 4 + len > total)
      return false;
   uchar key[4];
   for(int k = 0; k < 4; k++)
      key[k] = sent[pos + k];
   pos += 4;
   ArrayResize(payload, (int)len);
   for(int j = 0; j < (int)len; j++)
      payload[j] = (uchar)(sent[pos + j] ^ key[j & 3]);
   at = pos + (int)len;
   return true;
  }

void TestWebSocketFrames(void)
  {
   CheckStr("Sec-WebSocket-Accept of the RFC 6455 sample key", OAWsAcceptKey("dGhlIHNhbXBsZSBub25jZQ=="),
            "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");
   bool secure = false;
   string whost = "", wres = "", werr = "";
   int wport = 0;
   bool u1 = OAWsUrlSplit("wss://demo.openalgo.in/ws", secure, whost, wport, wres, werr);
   Check("OAWsUrlSplit wss: TLS, port 443, resource /ws",
         u1 && secure && whost == "demo.openalgo.in" && wport == 443 && wres == "/ws");
   bool u2 = OAWsUrlSplit("ws://127.0.0.1:8765", secure, whost, wport, wres, werr);
   Check("OAWsUrlSplit ws: no TLS, port 8765, resource /", u2 && !secure && wport == 8765 && wres == "/");
   bool u3 = OAWsUrlSplit("http://127.0.0.1:8765", secure, whost, wport, wres, werr);
   Check("OAWsUrlSplit refuses http:// (websocket-client text)", !u3 && werr == "scheme http is invalid", werr);

   uchar hello[], world[], f1[], f2[], buf[], msg[], spay[];
   int op = -1;
   int sop = -1;
   int at = 0;
   OAStringToUtf8("hello", hello);
   OAStringToUtf8("world", world);

   //--- several frames in one read
   OAWsProbe a;
   a.PretendOpen();
   WsFrame(f1, 0x81, hello);
   WsFrame(f2, 0x82, world);
   ArrayResize(buf, 0);
   WsCat(buf, f1);
   WsCat(buf, f2);
   a.Push(buf);
   int r1 = a.Next(msg, op);
   string s1 = OAUtf8ToString(msg);
   int op1 = op;
   int r2 = a.Next(msg, op);
   string s2 = OAUtf8ToString(msg);
   int op2 = op;
   int r3 = a.Next(msg, op);
   Check("two frames in one read: text, binary, then nothing",
         r1 == 1 && s1 == "hello" && op1 == OAWS_OP_TEXT && r2 == 1 && s2 == "world" && op2 == OAWS_OP_BINARY && r3 == 0);

   //--- one frame split across three reads, the header split too; 16-bit length
   uchar big[];
   ArrayResize(big, 300);
   for(int i = 0; i < 300; i++)
      big[i] = (uchar)(i & 0xFF);
   WsFrame(f1, 0x82, big);
   uchar part1[], part2[], part3[];
   WsSlice(part1, f1, 0, 1);
   WsSlice(part2, f1, 1, 50);
   WsSlice(part3, f1, 51, ArraySize(f1) - 51);
   OAWsProbe b;
   b.PretendOpen();
   b.Push(part1);
   int p1 = b.Next(msg, op);
   b.Push(part2);
   int p2 = b.Next(msg, op);
   b.Push(part3);
   int p3 = b.Next(msg, op);
   Check("a frame split across reads, 16-bit length",
         f1[1] == 126 && p1 == 0 && p2 == 0 && p3 == 1 && ArraySize(msg) == 300 && msg[299] == (uchar)(299 & 0xFF));

   //--- 64-bit length
   uchar huge[];
   ArrayResize(huge, 70000);
   ArrayInitialize(huge, 'x');
   huge[69999] = 'y';
   WsFrame(f1, 0x81, huge);
   OAWsProbe c;
   c.PretendOpen();
   c.Push(f1);
   int h1 = c.Next(msg, op);
   Check("64-bit payload length", f1[1] == 127 && h1 == 1 && ArraySize(msg) == 70000 && msg[69999] == 'y');

   //--- a fragmented message with a ping in between; the server masks the last part
   uchar hel[], lo2[], hb[];
   OAStringToUtf8("Hel", hel);
   OAStringToUtf8("lo", lo2);
   OAStringToUtf8("hb", hb);
   ArrayResize(buf, 0);
   WsFrame(f1, 0x01, hel);
   WsCat(buf, f1);
   WsFrame(f1, 0x89, hb);
   WsCat(buf, f1);
   WsFrame(f1, 0x80, lo2, true);
   WsCat(buf, f1);
   OAWsProbe d;
   d.PretendOpen();
   d.Push(buf);
   int g1 = d.Next(msg, op);
   string gtext = OAUtf8ToString(msg);
   at = 0;
   bool pong = WsClientFrame(d.sent, at, sop, spay);
   Check("fragmented text with a ping in between", g1 == 1 && gtext == "Hello" && op == OAWS_OP_TEXT);
   Check("the ping is answered by a masked pong with the same payload",
         pong && sop == OAWS_OP_PONG && OAUtf8ToString(spay) == "hb" && at == ArraySize(d.sent));

   //--- pong
   uchar none[];
   WsFrame(f1, 0x8A, none);
   OAWsProbe e;
   e.PretendOpen();
   e.Push(f1);
   int pr = e.Next(msg, op);
   Check("a pong is consumed and recorded", pr == 0 && e.LastPongTime() > 0 && e.IsOpen());

   //--- the server's close frame: code and reason read, the code echoed
   uchar cbody[];
   ArrayResize(cbody, 5);
   cbody[0] = 0x03;
   cbody[1] = 0xE9;
   cbody[2] = 'b';
   cbody[3] = 'y';
   cbody[4] = 'e';
   WsFrame(f1, 0x88, cbody);
   OAWsProbe f;
   f.PretendOpen();
   f.Push(f1);
   int cr = f.Next(msg, op);
   at = 0;
   bool echoed = WsClientFrame(f.sent, at, sop, spay);
   Check("close frame: code 1001 and reason read, state CLOSED", cr == -1 && f.State() == OAWS_CLOSED &&
         f.CloseReceived() && f.CloseCode() == 1001 && f.CloseReason() == "bye");
   Check("close frame: the code is echoed in a masked close frame",
         echoed && sop == OAWS_OP_CLOSE && ArraySize(spay) == 2 && spay[0] == 0x03 && spay[1] == 0xE9);

   //--- protocol errors fail the connection
   OAWsProbe g;
   g.PretendOpen();
   WsFrame(f1, 0xC1, hello);
   g.Push(f1);
   Check("an RSV bit fails the connection",
         g.Next(msg, op) == -1 && g.ErrorType() == "WebSocketProtocolException" && g.State() == OAWS_CLOSED);
   OAWsProbe h;
   h.PretendOpen();
   WsFrame(f1, 0x80, hello);
   h.Push(f1);
   Check("a continuation without a first frame fails", h.Next(msg, op) == -1 && h.ErrorType() == "WebSocketProtocolException");
   uchar long_ping[];
   ArrayResize(long_ping, 126);
   ArrayInitialize(long_ping, 1);
   WsFrame(f1, 0x89, long_ping);
   OAWsProbe k;
   k.PretendOpen();
   k.Push(f1);
   Check("a control frame above 125 bytes fails", k.Next(msg, op) == -1 && k.ErrorType() == "WebSocketProtocolException");
   WsFrame(f1, 0x82, big);
   OAWsProbe m;
   m.PretendOpen();
   m.SetMaxMessageSize(100);
   m.Push(f1);
   Check("a message above SetMaxMessageSize fails", m.Next(msg, op) == -1 && m.ErrorType() == "WebSocketPayloadException");
   ArrayResize(buf, 0);
   WsFrame(f1, 0x01, hel);
   WsCat(buf, f1);
   WsFrame(f1, 0x80, lo2);
   WsCat(buf, f1);
   OAWsProbe n;
   n.PretendOpen();
   n.SetMaxMessageSize(4);
   n.Push(buf);
   Check("fragments adding up to more than SetMaxMessageSize fail",
         n.Next(msg, op) == -1 && n.ErrorType() == "WebSocketPayloadException");

   //--- what the client sends: FIN, MASK, shortest length form, payload unmasked
   uchar t200[];
   ArrayResize(t200, 200);
   ArrayInitialize(t200, 'a');
   OAWsProbe s;
   Check("SendText is refused while not open", !s.SendText("x") && ArraySize(s.sent) == 0);
   s.PretendOpen();
   bool sent_ok = s.SendText("hello") && s.SendText(OAUtf8ToString(t200)) && s.SendBinary(huge) && s.Ping("p");
   at = 0;
   bool ok1 = WsClientFrame(s.sent, at, sop, spay) && sop == OAWS_OP_TEXT && OAUtf8ToString(spay) == "hello";
   bool ok2 = WsClientFrame(s.sent, at, sop, spay) && sop == OAWS_OP_TEXT && ArraySize(spay) == 200 && spay[199] == 'a';
   bool ok3 = WsClientFrame(s.sent, at, sop, spay) && sop == OAWS_OP_BINARY && ArraySize(spay) == 70000 &&
              spay[69999] == 'y';
   bool ok4 = WsClientFrame(s.sent, at, sop, spay) && sop == OAWS_OP_PING && OAUtf8ToString(spay) == "p";
   Check("client frames: masked, FIN set, 7, 16 and 64-bit lengths",
         sent_ok && ok1 && ok2 && ok3 && ok4 && at == ArraySize(s.sent),
         StringFormat("%d %d %d %d %d", sent_ok, ok1, ok2, ok3, ok4));
  }

//+------------------------------------------------------------------+
//| Feed URL derivation: expected values computed with the Python    |
//| SDK (openalgo/_feed_url.py derive_ws_url, ws_port None = 0)      |
//+------------------------------------------------------------------+
void CheckWsUrl(const string host, const int ws_port, const string want_host, const string want_url)
  {
   string ws_host = "";
   string ws_url = "";
   OAFeedDeriveWsUrl(host, ws_port, ws_host, ws_url);
   Check("OAFeedDeriveWsUrl(" + OAJsonQuote(host) + ", " + IntegerToString(ws_port) + ")",
         ws_host == want_host && ws_url == want_url, "got " + ws_host + " " + ws_url + ", want " + want_host + " " +
         want_url);
  }

void TestFeedUrl(void)
  {
   CheckWsUrl("http://127.0.0.1:5000", 0, "127.0.0.1", "ws://127.0.0.1:8765");
   CheckWsUrl("https://Demo.OpenAlgo.IN/", 0, "Demo.OpenAlgo.IN", "wss://Demo.OpenAlgo.IN/ws");
   CheckWsUrl("https://demo.openalgo.in", 9000, "demo.openalgo.in", "ws://demo.openalgo.in:9000");
   CheckWsUrl("localhost", 0, "localhost", "ws://localhost:8765");
   CheckWsUrl("192.168.1.10:5000", 0, "192.168.1.10", "ws://192.168.1.10:8765");
   CheckWsUrl("http://LocalHost:5000/api", 0, "LocalHost", "ws://LocalHost:8765");
   CheckWsUrl("http://[::1]:5000", 0, "[::1]", "ws://[::1]:8765");
   CheckWsUrl("https://[::1]", 0, "[::1]", "wss://[::1]/ws");
   CheckWsUrl("http://[fe80::1%eth0]:5000", 0, "[fe80::1%eth0]", "ws://[fe80::1%eth0]:8765");
   CheckWsUrl("http://[fe80::1%Eth0]:5000", 0, "", "ws://:8765");
   CheckWsUrl("http://[1:2]:5000", 0, "http://[1:2]:5000", "ws://http://[1:2]:5000:8765");
   CheckWsUrl("http://[127.0.0.1]:5000", 0, "http://[127.0.0.1]:5000", "ws://http://[127.0.0.1]:5000:8765");
   CheckWsUrl("http://x[::1]:5000", 0, "http://x[::1]:5000", "ws://http://x[::1]:5000:8765");
   CheckWsUrl("http://[::1]x:5000", 0, "http://[::1]x:5000", "ws://http://[::1]x:5000:8765");
   CheckWsUrl("http://[::1:5000", 0, "http://[::1:5000", "ws://http://[::1:5000:8765");
   CheckWsUrl("http://[::1]]:1", 0, "http://[::1]]:1", "ws://http://[::1]]:1:8765");
   CheckWsUrl("  http://127.0.0.1:5000", 0, "127.0.0.1", "ws://127.0.0.1:8765");
   CheckWsUrl("\thttps://demo.openalgo.in", 0, "demo.openalgo.in", "wss://demo.openalgo.in/ws");
   CheckWsUrl("http://de\tmo.openalgo.in", 0, "demo.openalgo.in", "ws://demo.openalgo.in:8765");
   CheckWsUrl("http://user:pw@host.example:5000", 0, "host.example", "ws://host.example:8765");
   CheckWsUrl("http://[vF.x]:1", 0, "vF.x", "ws://vF.x:8765");
   CheckWsUrl("http://[Vab.c]:1", 0, "Vab.c", "ws://Vab.c:8765");
   CheckWsUrl("http://[v1x]:1", 0, "http://[v1x]:1", "ws://http://[v1x]:1:8765");
   CheckWsUrl("http://[::ffff:1.2.3.4]:1", 0, "[::ffff:1.2.3.4]", "ws://[::ffff:1.2.3.4]:8765");
   CheckWsUrl("http://[::ffff:1.2.3.04]:1", 0, "http://[::ffff:1.2.3.04]:1", "ws://http://[::ffff:1.2.3.04]:1:8765");
   CheckWsUrl("http://[::ffff:1.2.3.256]:1", 0, "http://[::ffff:1.2.3.256]:1", "ws://http://[::ffff:1.2.3.256]:1:8765");
   CheckWsUrl("http://[1:2:3:4:5:6:7:8]:1", 0, "[1:2:3:4:5:6:7:8]", "ws://[1:2:3:4:5:6:7:8]:8765");
   CheckWsUrl("http://[1:2:3:4:5:6:7:8:9]:1", 0, "http://[1:2:3:4:5:6:7:8:9]:1", "ws://http://[1:2:3:4:5:6:7:8:9]:1:8765");
   CheckWsUrl("http://[1:2:3:4:5:6:7::8]:1", 0, "http://[1:2:3:4:5:6:7::8]:1", "ws://http://[1:2:3:4:5:6:7::8]:1:8765");
   CheckWsUrl("http://[1::2::3]:1", 0, "http://[1::2::3]:1", "ws://http://[1::2::3]:1:8765");
   CheckWsUrl("http://[:1::2]:1", 0, "http://[:1::2]:1", "ws://http://[:1::2]:1:8765");
   CheckWsUrl("http://[1::2:]:1", 0, "http://[1::2:]:1", "ws://http://[1::2:]:1:8765");
   CheckWsUrl("http://[1::]:1", 0, "[1::]", "ws://[1::]:8765");
   CheckWsUrl("http://[::]:1", 0, "[::]", "ws://[::]:8765");
   CheckWsUrl("http://[12345::1]:1", 0, "http://[12345::1]:1", "ws://http://[12345::1]:1:8765");
   CheckWsUrl("http://[fe80::1%]:1", 0, "http://[fe80::1%]:1", "ws://http://[fe80::1%]:1:8765");
   CheckWsUrl("http://[a@b]@[::1]:1", 0, "[::1]", "ws://[::1]:8765");
   CheckWsUrl("http://[::1]@host:1", 0, "http://[::1]@host:1", "ws://http://[::1]@host:1:8765");
   CheckWsUrl("ftp://host:21", 0, "host", "ws://host:8765");
   CheckWsUrl("HTTPS://host", 0, "host", "wss://host/ws");
   CheckWsUrl("", 0, "", "ws://:8765");
   CheckWsUrl("https://host", 443, "host", "ws://host:443");
   CheckWsUrl("https:host", 0, "https", "ws://https:8765");
  }

//+------------------------------------------------------------------+
//| Optional read-only API checks (RunApiChecks). They never place,  |
//| modify or cancel orders and never print the API key.             |
//+------------------------------------------------------------------+
void CheckApiCall(const string name, OAJson *r)
  {
   bool ok = (r.Str("status") == "success");
   string detail = r.Str("error_type");
   if(!ok)
      detail = "HTTP " + IntegerToString(r.Int("code")) + " " + detail + ": " + r.Str("message");
   Check("API " + name, ok, detail);
  }

void TestApiLive(void)
  {
   if(!RunApiChecks)
     {
      Print("SKIP  read-only API checks (set RunApiChecks to true, with ApiKey and Host, to run them)");
      return;
     }
   if(ApiKey == "")
     {
      Check("API checks need an ApiKey", false, "the ApiKey input is empty");
      return;
     }
   api client(ApiKey, Host);
   Print("INFO  read-only API checks against ", client.base_url());

   OAJson *r = client.ping();
   CheckApiCall("ping", r);
   if(r.Str("error_type") == "permission_error")
     {
      Print("INFO  add ", Host, " in Tools, Options, Expert Advisors, \"Allow WebRequest for listed URL\"");
      return;
     }
   if(r.Str("error_type") == "connection_error" || r.Str("error_type") == "timeout_error")
     {
      Print("INFO  the OpenAlgo server did not answer at ", Host, "; the other API checks are skipped");
      return;
     }
   CheckApiCall("funds", client.funds());
   r = client.quotes("RELIANCE", "NSE");
   CheckApiCall("quotes RELIANCE NSE", r);
   Check("API quotes has data.ltp", r.Path("data.ltp").IsNumber(), r.ToString());
   r = client.intervals();
   CheckApiCall("intervals", r);
   r = client.analyzerstatus();
   CheckApiCall("analyzerstatus", r);
   if(r.Str("status") == "success")
      Print("INFO  OpenAlgo mode: ", r.Str("data.mode"));
   CheckApiCall("orderbook", client.orderbook());
   client.close();
  }

//+------------------------------------------------------------------+
//| Script entry                                                     |
//+------------------------------------------------------------------+
void OnStart(void)
  {
   Print("OpenAlgo MQL5 SDK ", OPENALGO_MQL5_VERSION, " self-test (transport: ", OAHttpTransportName(), ", read-only API checks: ",
         RunApiChecks ? "on" : "off", ")");
   TestRoundTrips();
   TestEscapes();
   TestUnicodeEscapes();
   TestUtf8();
   TestNumbers();
   TestBuilder();
   TestPath();
   TestReaders();
   TestCopy();
   TestParseErrors();
   TestUrl();
   TestBase();
   TestLarge();
   TestApiOffline();
   TestNumberEdges();
   TestPathEdges();
   TestSecrets();
   TestWebSocketFrames();
   TestFeedUrl();

   //--- optional read-only API section (RunApiChecks, off by default)
   TestApiLive();

   Print("TOTAL ", g_pass + g_fail, " tests: ", g_pass, " passed, ", g_fail, " failed",
         (g_fail == 0) ? " (ALL PASS)" : "");
  }
//+------------------------------------------------------------------+
