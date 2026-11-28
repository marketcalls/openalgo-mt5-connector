//+------------------------------------------------------------------+
//|                                                         Json.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAJson: a JSON value tree for the OpenAlgo MQL5 SDK.             |
//|                                                                  |
//| Parsing follows RFC 8259 (plus NaN, Infinity and -Infinity,      |
//| which Python's json module also accepts). Integers without a     |
//| fraction or exponent become OAJSON_INT (long); every other       |
//| number becomes OAJSON_DOUBLE. Strings decode \uXXXX escapes and  |
//| surrogate pairs. Output escapes per RFC 8259 and keeps non-ASCII |
//| text as is; the HTTP layer sends it as UTF-8.                    |
//|                                                                  |
//| Ownership: an OAJson owns its children. Pointers returned by     |
//| Get, At, Path and Add point into the tree (or to the shared      |
//| read-only null value) and must never be deleted by the caller.   |
//| They stay valid until that part of the tree is replaced,         |
//| removed, cleared or destroyed.                                   |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_CORE_JSON_MQH
#define OPENALGO_CORE_JSON_MQH

// NOTE: differences from Python's json module, all deliberate:
// - an integral double is written without ".0" (24500, Python: 24500.0), so it
//   is accepted by integer and float fields alike and reads back as OAJSON_INT;
// - NaN and +/-Infinity are accepted on input but written as null (strict JSON);
// - \u0000 is dropped on input because an MQL5 string cannot hold U+0000;
// - numbers with up to 15 significant digits (every price) parse exactly;
//   longer mantissas may differ from Python by a unit or two in the last
//   place. Output is not affected: a number OANumStr writes (up to 10
//   decimal places) reads back in Python as the same double.

//--- maximum nesting depth accepted by the parser
#define OAJSON_MAX_DEPTH 256

//+------------------------------------------------------------------+
//| JSON value types                                                 |
//+------------------------------------------------------------------+
enum ENUM_OAJSON_TYPE
  {
   OAJSON_NULL = 0,
   OAJSON_BOOL,
   OAJSON_INT,
   OAJSON_DOUBLE,
   OAJSON_STRING,
   OAJSON_ARRAY,
   OAJSON_OBJECT
  };

//+------------------------------------------------------------------+
//| Internal helpers (not part of the public API)                    |
//+------------------------------------------------------------------+
double _oa_pow10(const int k)
  {
   if(k <= 22)
     {
      //--- every intermediate product is exactly representable
      double p = 1.0;
      for(int i = 0; i < k; i++)
         p *= 10.0;
      return p;
     }
   return MathPow(10.0, (double)k);
  }

double _oa_nan(void)
  {
   double minus_one = -1.0;
   return MathSqrt(minus_one);
  }

double _oa_inf(void)
  {
   //--- log(0) is an infinity; MathAbs makes it +inf whatever its sign
   double zero = 0.0;
   return MathAbs(MathLog(zero));
  }

//--- builds mant * 10^exp10 (sig: the digit count of mant). Exact (correctly
//--- rounded) when mant is at most 2^53 (every mantissa of up to 15 digits,
//--- so every price) and |exp10| <= 22: both factors are then exact doubles
//--- and one IEEE operation rounds once. mant has at most 18 digits, so it
//--- always fits in a long (the cast never sees a value above LONG_MAX).
double _oa_make_double(const ulong mant, const int sig, const int exp10)
  {
   if(mant == 0)
      return 0.0;
   double m = (double)(long)mant;
   if((sig <= 15 || mant <= 9007199254740992) && exp10 >= -22 && exp10 <= 22)
      return (exp10 >= 0) ? m * _oa_pow10(exp10) : m / _oa_pow10(-exp10);
   if(exp10 >= 0)
      return m * _oa_pow10(exp10 > 400 ? 400 : exp10);
   int e = -exp10;
   if(e <= 308)
      return m / _oa_pow10(e);
   if(e > 420)
      e = 420;
   return (m / _oa_pow10(308)) / _oa_pow10(e - 308);
  }

string _oa_trim_zeros(const string s)
  {
   if(StringFind(s, ".") < 0)
      return s;
   int n = StringLen(s);
   while(n > 0 && StringGetCharacter(s, n - 1) == '0')
      n--;
   if(n > 0 && StringGetCharacter(s, n - 1) == '.')
      n--;
   return StringSubstr(s, 0, n);
  }

string _oa_hex4(const int code)
  {
   return StringFormat("\\u%04x", code);
  }

//--- appends s to out as a quoted, escaped JSON string
void _oa_append_quoted(string &out, const string s)
  {
   StringAdd(out, "\"");
   int n = StringLen(s);
   int seg = 0;
   for(int i = 0; i < n; i++)
     {
      ushort c = StringGetCharacter(s, i);
      string esc = "";
      if(c == '"')
         esc = "\\\"";
      else
         if(c == '\\')
            esc = "\\\\";
         else
            if(c < 0x20)
              {
               switch(c)
                 {
                  case 8:
                     esc = "\\b";
                     break;
                  case 9:
                     esc = "\\t";
                     break;
                  case 10:
                     esc = "\\n";
                     break;
                  case 12:
                     esc = "\\f";
                     break;
                  case 13:
                     esc = "\\r";
                     break;
                  default:
                     esc = _oa_hex4((int)c);
                     break;
                 }
              }
            else
               if(c >= 0xD800 && c <= 0xDFFF)
                 {
                  //--- a valid surrogate pair is kept as is; a lone surrogate is escaped
                  if(c <= 0xDBFF && i + 1 < n)
                    {
                     ushort lo = StringGetCharacter(s, i + 1);
                     if(lo >= 0xDC00 && lo <= 0xDFFF)
                       {
                        i++;
                        continue;
                       }
                    }
                  esc = _oa_hex4((int)c);
                 }
               else
                  continue;
      if(i > seg)
         StringAdd(out, StringSubstr(s, seg, i - seg));
      StringAdd(out, esc);
      seg = i + 1;
     }
   if(n > seg)
      StringAdd(out, StringSubstr(s, seg, n - seg));
   StringAdd(out, "\"");
  }

//+------------------------------------------------------------------+
//| Public free functions                                            |
//+------------------------------------------------------------------+

//--- Parses a decimal number like Python float(): optional surrounding
//--- spaces, optional sign, digits with an optional point, optional
//--- exponent, or nan / inf / infinity. Returns false on anything else.
bool OAStrToDouble(const string text, double &value)
  {
   string t = text;
   StringTrimLeft(t);
   StringTrimRight(t);
   int n = StringLen(t);
   if(n == 0)
      return false;
   int i = 0;
   bool neg = false;
   ushort c = StringGetCharacter(t, 0);
   if(c == '+' || c == '-')
     {
      neg = (c == '-');
      i = 1;
     }
   string word = StringSubstr(t, i);
   StringToLower(word);
   if(word == "nan")
     {
      value = _oa_nan();
      return true;
     }
   if(word == "inf" || word == "infinity")
     {
      value = neg ? -_oa_inf() : _oa_inf();
      return true;
     }
   //--- at most 18 significant digits are kept (more than a double holds),
   //--- so mant stays below 10^18 < LONG_MAX
   ulong mant = 0;
   int sig = 0;
   int exp10 = 0;
   bool digits = false;
   while(i < n)
     {
      c = StringGetCharacter(t, i);
      if(c < '0' || c > '9')
         break;
      digits = true;
      int d = c - '0';
      if(mant == 0 && d == 0)
        {
         //--- leading zero
        }
      else
         if(sig < 18)
           {
            mant = mant * 10 + d;
            sig++;
           }
         else
            exp10++;
      i++;
     }
   if(i < n && StringGetCharacter(t, i) == '.')
     {
      i++;
      while(i < n)
        {
         c = StringGetCharacter(t, i);
         if(c < '0' || c > '9')
            break;
         digits = true;
         int d = c - '0';
         if(mant == 0 && d == 0)
            exp10--;
         else
            if(sig < 18)
              {
               mant = mant * 10 + d;
               sig++;
               exp10--;
              }
         i++;
        }
     }
   //--- trailing zeros do not count: "52345.7500000000000000" takes the
   //--- exact path like "52345.75"
   while(mant != 0 && mant % 10 == 0)
     {
      mant /= 10;
      sig--;
      exp10++;
     }
   if(!digits)
      return false;
   if(i < n)
     {
      c = StringGetCharacter(t, i);
      if(c != 'e' && c != 'E')
         return false;
      i++;
      bool eneg = false;
      if(i < n)
        {
         c = StringGetCharacter(t, i);
         if(c == '+' || c == '-')
           {
            eneg = (c == '-');
            i++;
           }
        }
      bool edigits = false;
      int e = 0;
      while(i < n)
        {
         c = StringGetCharacter(t, i);
         if(c < '0' || c > '9')
            break;
         edigits = true;
         if(e < 100000)
            e = e * 10 + (c - '0');
         i++;
        }
      if(!edigits)
         return false;
      exp10 += eneg ? -e : e;
     }
   if(i != n)
      return false;
   double v = _oa_make_double(mant, sig, exp10);
   value = neg ? -v : v;
   return true;
  }

//--- Parses a whole decimal integer (optional surrounding spaces and sign)
//--- into a long. Returns false on a non-integer or on overflow.
bool OAStrToLong(const string text, long &value)
  {
   string t = text;
   StringTrimLeft(t);
   StringTrimRight(t);
   int n = StringLen(t);
   if(n == 0)
      return false;
   int i = 0;
   bool neg = false;
   ushort c = StringGetCharacter(t, 0);
   if(c == '+' || c == '-')
     {
      neg = (c == '-');
      i = 1;
     }
   if(i >= n)
      return false;
   //--- accumulate in negative space so LONG_MIN fits
   long r = 0;
   long lim = LONG_MIN / 10;
   for(; i < n; i++)
     {
      c = StringGetCharacter(t, i);
      if(c < '0' || c > '9')
         return false;
      int d = c - '0';
      if(r < lim || (r == lim && d > 8))
         return false;
      r = r * 10 - d;
     }
   if(!neg)
     {
      if(r == LONG_MIN)
         return false;
      r = -r;
     }
   value = r;
   return true;
  }

//--- Formats a number for the wire with no precision loss for prices.
//--- Integral values print without a decimal point (1, 24500); others
//--- print the shortest form (up to 10 decimal places) that reads back
//--- as the same double, like Python str(): 16.5, 52345.75, 0.0025.
//--- Never uses exponent notation (1e-7 prints 0.0000001). Values that
//--- need more than 10 decimal places are rounded to 10 places. A value
//--- whose shortest form has 16 or 17 significant digits (never a price)
//--- may get one digit more than Python prints; it still reads back as
//--- the same double.
string OANumStr(const double v)
  {
   if(!MathIsValidNumber(v))
     {
      if(v > DBL_MAX)
         return "inf";
      if(v < -DBL_MAX)
         return "-inf";
      return "nan";
     }
   if(v == 0.0)
      return "0";
   if(MathFloor(v) == v)
      return DoubleToString(v, 0);
   for(int p = 1; p <= 10; p++)
     {
      string s = DoubleToString(v, p);
      double back = 0.0;
      if(OAStrToDouble(s, back) && back == v)
         return _oa_trim_zeros(s);
     }
   string r = _oa_trim_zeros(DoubleToString(v, 10));
   if(r == "-0" || r == "")
      r = "0";
   return r;
  }

//--- Returns s as a quoted, escaped JSON string literal.
string OAJsonQuote(const string s)
  {
   string out = "";
   _oa_append_quoted(out, s);
   return out;
  }

//--- Encodes text as UTF-8 bytes (no terminating zero). Returns the byte count.
int OAStringToUtf8(const string text, uchar &out[])
  {
   ArrayResize(out, 0);
   if(StringLen(text) == 0)
      return 0;
   int n = StringToCharArray(text, out, 0, WHOLE_ARRAY, CP_UTF8);
   if(n > 0 && out[n - 1] == 0)
      n--;
   if(n < 0)
      n = 0;
   ArrayResize(out, n);
   return n;
  }

//--- Decodes count UTF-8 bytes from data, starting at start (count < 0: to the end).
string OAUtf8ToString(const uchar &data[], const int start = 0, const int count = -1)
  {
   int total = ArraySize(data);
   if(start < 0 || start >= total)
      return "";
   int c = (count < 0) ? total - start : MathMin(count, total - start);
   if(c <= 0)
      return "";
   return CharArrayToString(data, start, c, CP_UTF8);
  }

//+------------------------------------------------------------------+
//| OAJson                                                           |
//+------------------------------------------------------------------+
class OAJson
  {
protected:
   ENUM_OAJSON_TYPE  m_type;
   bool              m_bool;
   long              m_int;
   double            m_dbl;
   string            m_str;
   string            m_keys[];    // object member names (objects only)
   OAJson           *m_items[];   // array elements or object member values
   bool              m_readonly;  // true only for the shared null value
   string            m_error;     // last Parse() error

   //--- internals
   void              _Init(void)
     {
      m_type = OAJSON_NULL;
      m_bool = false;
      m_int = 0;
      m_dbl = 0.0;
      m_str = "";
      m_readonly = false;
      m_error = "";
     }
   void              _FreeChildren(void)
     {
      int n = ArraySize(m_items);
      for(int i = 0; i < n; i++)
         if(CheckPointer(m_items[i]) == POINTER_DYNAMIC)
            delete m_items[i];
      ArrayResize(m_items, 0);
      ArrayResize(m_keys, 0);
     }
   void              _Reset(void)
     {
      _FreeChildren();
      m_type = OAJSON_NULL;
      m_bool = false;
      m_int = 0;
      m_dbl = 0.0;
      m_str = "";
     }
   //--- last occurrence wins, like Python dict(pairs) for duplicate keys
   int               _IndexOf(const string key) const
     {
      if(m_type != OAJSON_OBJECT)
         return -1;
      for(int i = ArraySize(m_keys) - 1; i >= 0; i--)
         if(m_keys[i] == key)
            return i;
      return -1;
     }
   bool              _EnsureObject(void)
     {
      if(m_readonly)
         return false;
      if(m_type == OAJSON_NULL)
         m_type = OAJSON_OBJECT;
      return (m_type == OAJSON_OBJECT);
     }
   bool              _EnsureArray(void)
     {
      if(m_readonly)
         return false;
      if(m_type == OAJSON_NULL)
         m_type = OAJSON_ARRAY;
      return (m_type == OAJSON_ARRAY);
     }
   void              _Push(OAJson *child)
     {
      int n = ArraySize(m_items);
      ArrayResize(m_items, n + 1, (n < 16) ? 16 : n);
      m_items[n] = child;
     }
   //--- stores child under key: replaces (and frees) the old value in place,
   //--- or appends a new member; with dedupe=false it always appends
   void              _PutChild(const string key, OAJson *child, const bool dedupe = true)
     {
      int idx = dedupe ? _IndexOf(key) : -1;
      if(idx >= 0)
        {
         if(CheckPointer(m_items[idx]) == POINTER_DYNAMIC)
            delete m_items[idx];
         m_items[idx] = child;
         return;
        }
      int n = ArraySize(m_items);
      int reserve = (n < 16) ? 16 : n;
      ArrayResize(m_items, n + 1, reserve);
      ArrayResize(m_keys, n + 1, reserve);
      m_items[n] = child;
      m_keys[n] = key;
     }
   OAJson           *_Clone(void) const
     {
      OAJson *c = new OAJson();
      c.m_type = m_type;
      c.m_bool = m_bool;
      c.m_int = m_int;
      c.m_dbl = m_dbl;
      c.m_str = m_str;
      int n = ArraySize(m_items);
      if(n > 0)
        {
         ArrayResize(c.m_items, n);
         for(int i = 0; i < n; i++)
            c.m_items[i] = m_items[i]._Clone();
         if(m_type == OAJSON_OBJECT)
            ArrayCopy(c.m_keys, m_keys);
        }
      return c;
     }
   void              _AssignFrom(const OAJson &src)
     {
      //--- clone first: src may be this value or one of its descendants
      ENUM_OAJSON_TYPE t = src.m_type;
      bool b = src.m_bool;
      long iv = src.m_int;
      double d = src.m_dbl;
      string s = src.m_str;
      int n = ArraySize(src.m_items);
      bool obj = (t == OAJSON_OBJECT);
      OAJson *items[];
      string keys[];
      ArrayResize(items, n);
      if(obj)
         ArrayResize(keys, n);
      for(int i = 0; i < n; i++)
        {
         items[i] = src.m_items[i]._Clone();
         if(obj)
            keys[i] = src.m_keys[i];
        }
      _FreeChildren();
      m_type = t;
      m_bool = b;
      m_int = iv;
      m_dbl = d;
      m_str = s;
      ArrayResize(m_items, n);
      for(int k = 0; k < n; k++)
         m_items[k] = items[k];
      if(obj)
         ArrayCopy(m_keys, keys);
     }
   static OAJson    *_NewStr(const string v)
     {
      OAJson *c = new OAJson();
      c.m_type = OAJSON_STRING;
      c.m_str = v;
      return c;
     }
   static OAJson    *_NewDbl(const double v)
     {
      OAJson *c = new OAJson();
      c.m_type = OAJSON_DOUBLE;
      c.m_dbl = v;
      return c;
     }
   static OAJson    *_NewInt(const long v)
     {
      OAJson *c = new OAJson();
      c.m_type = OAJSON_INT;
      c.m_int = v;
      return c;
     }
   static OAJson    *_NewBool(const bool v)
     {
      OAJson *c = new OAJson();
      c.m_type = OAJSON_BOOL;
      c.m_bool = v;
      return c;
     }
   static OAJson    *_NewEmpty(const ENUM_OAJSON_TYPE t)
     {
      OAJson *c = new OAJson();
      c.m_type = t;
      return c;
     }
   //--- path lookup (NULL when missing)
   OAJson           *_Child(const string seg, const bool bracket) const;
   OAJson           *_Find(const string path) const;
   //--- typed conversions of this value
   string            _AsStr(const string def) const;
   double            _AsDbl(const double def) const;
   long              _AsInt(const long def) const;
   bool              _AsBool(const bool def) const;
   //--- serializer
   void              _Write(string &out, const bool pretty, const int indent, const int level) const;
   //--- parser
   static void       _SkipWs(const ushort &s[], int &pos, const int len);
   static int        _Hex4(const ushort &s[], const int at, const int len);
   static bool       _Match(const ushort &s[], const int pos, const int len, const string word);
   static bool       _ParseString(const ushort &s[], int &pos, const int len, string &out, string &err);
   bool              _ParseValue(const ushort &s[], int &pos, const int len, const int depth, string &err);
   bool              _ParseNumber(const ushort &s[], int &pos, const int len, string &err);

public:
   //--- lifecycle
                     OAJson(void) { _Init(); }
                     OAJson(const string json_text) { _Init(); Parse(json_text); }
                     OAJson(const OAJson &src) { _Init(); _AssignFrom(src); }
                    ~OAJson(void) { _FreeChildren(); }
   void              operator=(const OAJson &src) { Copy(src); }

   //--- type
   ENUM_OAJSON_TYPE  Type(void) const { return m_type; }
   bool              IsNull(void) const { return m_type == OAJSON_NULL; }
   bool              IsBool(void) const { return m_type == OAJSON_BOOL; }
   bool              IsNumber(void) const { return m_type == OAJSON_INT || m_type == OAJSON_DOUBLE; }
   bool              IsString(void) const { return m_type == OAJSON_STRING; }
   bool              IsArray(void) const { return m_type == OAJSON_ARRAY; }
   bool              IsObject(void) const { return m_type == OAJSON_OBJECT; }
   //--- true only for the shared null returned for missing members
   bool              IsReadOnly(void) const { return m_readonly; }

   //--- whole-value operations
   OAJson           *Clear(void)
     {
      if(!m_readonly)
         _Reset();
      return GetPointer(this);
     }
   //--- deep copy of src (safe when src is this value or one of its descendants)
   OAJson           *Copy(const OAJson &src)
     {
      if(!m_readonly)
         _AssignFrom(src);
      return GetPointer(this);
     }
   bool              Parse(const string json_text);
   string            ParseError(void) const { return m_error; }
   string            ToString(void) const
     {
      string out = "";
      _Write(out, false, 0, 0);
      return out;
     }
   string            Pretty(const int indent = 2) const
     {
      string out = "";
      _Write(out, true, (indent < 0) ? 0 : indent, 0);
      return out;
     }
   //--- turn this value into an empty array / object (discards the old value)
   OAJson           *MakeArray(void)
     {
      if(!m_readonly)
        {
         _Reset();
         m_type = OAJSON_ARRAY;
        }
      return GetPointer(this);
     }
   OAJson           *MakeObject(void)
     {
      if(!m_readonly)
        {
         _Reset();
         m_type = OAJSON_OBJECT;
        }
      return GetPointer(this);
     }

   //--- object building: chainable, a null value becomes an object; a key that
   //--- exists is replaced in place (its old value is freed). Ignored when this
   //--- value is an array or a scalar.
   OAJson           *SetString(const string key, const string value)
     {
      if(_EnsureObject())
         _PutChild(key, _NewStr(value));
      return GetPointer(this);
     }
   OAJson           *SetDouble(const string key, const double value)
     {
      if(_EnsureObject())
         _PutChild(key, _NewDbl(value));
      return GetPointer(this);
     }
   OAJson           *SetInt(const string key, const long value)
     {
      if(_EnsureObject())
         _PutChild(key, _NewInt(value));
      return GetPointer(this);
     }
   OAJson           *SetBool(const string key, const bool value)
     {
      if(_EnsureObject())
         _PutChild(key, _NewBool(value));
      return GetPointer(this);
     }
   OAJson           *SetNull(const string key)
     {
      if(_EnsureObject())
         _PutChild(key, _NewEmpty(OAJSON_NULL));
      return GetPointer(this);
     }
   //--- deep copy of value (safe when value is this tree or part of it)
   OAJson           *SetJson(const string key, const OAJson &value)
     {
      if(!m_readonly && m_type != OAJSON_NULL && m_type != OAJSON_OBJECT)
         return GetPointer(this);
      OAJson *c = value._Clone();
      if(_EnsureObject())
         _PutChild(key, c);
      else
         delete c;
      return GetPointer(this);
     }
   //--- number sent as a JSON string, formatted with OANumStr ("24500", "52345.75")
   OAJson           *SetNumStr(const string key, const double value)
     {
      if(_EnsureObject())
         _PutChild(key, _NewStr(OANumStr(value)));
      return GetPointer(this);
     }
   OAJson           *SetArray(const string key)
     {
      if(_EnsureObject())
         _PutChild(key, _NewEmpty(OAJSON_ARRAY));
      return GetPointer(this);
     }
   OAJson           *SetObject(const string key)
     {
      if(_EnsureObject())
         _PutChild(key, _NewEmpty(OAJSON_OBJECT));
      return GetPointer(this);
     }
   //--- convenience overloads
   OAJson           *Set(const string key, const string value) { return SetString(key, value); }
   OAJson           *Set(const string key, const double value) { return SetDouble(key, value); }
   OAJson           *Set(const string key, const long value)   { return SetInt(key, value); }
   OAJson           *Set(const string key, const int value)    { return SetInt(key, (long)value); }
   OAJson           *Set(const string key, const bool value)   { return SetBool(key, value); }
   OAJson           *Set(const string key, const OAJson &value) { return SetJson(key, value); }
   //--- removes a member; true when it existed
   bool              Remove(const string key)
     {
      if(m_readonly)
         return false;
      int idx = _IndexOf(key);
      if(idx < 0)
         return false;
      if(CheckPointer(m_items[idx]) == POINTER_DYNAMIC)
         delete m_items[idx];
      int n = ArraySize(m_items);
      for(int i = idx; i < n - 1; i++)
        {
         m_items[i] = m_items[i + 1];
         m_keys[i] = m_keys[i + 1];
        }
      ArrayResize(m_items, n - 1);
      ArrayResize(m_keys, n - 1);
      return true;
     }

   //--- array building: a null value becomes an array. Ignored when this value
   //--- is an object or a scalar.
   //--- Add() appends a new null element and returns it; the element becomes an
   //--- object on its first Set... call:
   //---   symbols.Add().SetString("symbol","RELIANCE").SetString("exchange","NSE");
   OAJson           *Add(void);
   OAJson           *Append(const string value)
     {
      if(_EnsureArray())
         _Push(_NewStr(value));
      return GetPointer(this);
     }
   OAJson           *Append(const double value)
     {
      if(_EnsureArray())
         _Push(_NewDbl(value));
      return GetPointer(this);
     }
   OAJson           *Append(const long value)
     {
      if(_EnsureArray())
         _Push(_NewInt(value));
      return GetPointer(this);
     }
   OAJson           *Append(const int value)
     {
      if(_EnsureArray())
         _Push(_NewInt((long)value));
      return GetPointer(this);
     }
   OAJson           *Append(const bool value)
     {
      if(_EnsureArray())
         _Push(_NewBool(value));
      return GetPointer(this);
     }
   OAJson           *AppendNull(void)
     {
      if(_EnsureArray())
         _Push(_NewEmpty(OAJSON_NULL));
      return GetPointer(this);
     }
   OAJson           *AppendNumStr(const double value)
     {
      if(_EnsureArray())
         _Push(_NewStr(OANumStr(value)));
      return GetPointer(this);
     }
   //--- deep copy of value (safe when value is this tree or part of it)
   OAJson           *AppendJson(const OAJson &value)
     {
      if(!m_readonly && m_type != OAJSON_NULL && m_type != OAJSON_ARRAY)
         return GetPointer(this);
      OAJson *c = value._Clone();
      if(_EnsureArray())
         _Push(c);
      else
         delete c;
      return GetPointer(this);
     }
   //--- removes an array element (or object member) by position; negative
   //--- counts from the end. True when it existed.
   bool              RemoveAt(const int index)
     {
      if(m_readonly || (m_type != OAJSON_ARRAY && m_type != OAJSON_OBJECT))
         return false;
      int n = ArraySize(m_items);
      int idx = (index < 0) ? index + n : index;
      if(idx < 0 || idx >= n)
         return false;
      if(CheckPointer(m_items[idx]) == POINTER_DYNAMIC)
         delete m_items[idx];
      bool obj = (m_type == OAJSON_OBJECT);
      for(int i = idx; i < n - 1; i++)
        {
         m_items[i] = m_items[i + 1];
         if(obj)
            m_keys[i] = m_keys[i + 1];
        }
      ArrayResize(m_items, n - 1);
      if(obj)
         ArrayResize(m_keys, n - 1);
      return true;
     }

   //--- reading: never NULL; a missing member returns the shared read-only null
   OAJson           *Get(const string key);
   OAJson           *At(const int index);
   OAJson           *Path(const string path);
   int               Size(void) const
     {
      if(m_type == OAJSON_ARRAY || m_type == OAJSON_OBJECT)
         return ArraySize(m_items);
      return 0;
     }
   bool              Has(const string key) const { return _IndexOf(key) >= 0; }
   string            KeyAt(const int index) const
     {
      if(m_type != OAJSON_OBJECT || index < 0 || index >= ArraySize(m_keys))
         return "";
      return m_keys[index];
     }
   //--- typed readers: path "" reads this value; a missing or null value
   //--- returns def. Str of a number returns its text, of an array/object its
   //--- compact JSON. Dbl/Int of a numeric string parse it. Int truncates a
   //--- fractional number like Python int(). Bool accepts true/false, 1/0,
   //--- yes/no strings and non-zero numbers.
   string            Str(const string path = "", const string def = "") const;
   double            Dbl(const string path = "", const double def = 0) const;
   long              Int(const string path = "", const long def = 0) const;
   bool              Bool(const string path = "", const bool def = false) const;
  };

//+------------------------------------------------------------------+
//| The shared read-only null value                                  |
//+------------------------------------------------------------------+
class OAJsonNullValue : public OAJson
  {
public:
                     OAJsonNullValue(void) { m_readonly = true; }
  };

OAJsonNullValue g_oajson_null;

//+------------------------------------------------------------------+
//| Reading                                                          |
//+------------------------------------------------------------------+
OAJson *OAJson::Get(const string key)
  {
   int idx = _IndexOf(key);
   if(idx >= 0)
      return m_items[idx];
   return GetPointer(g_oajson_null);
  }

OAJson *OAJson::At(const int index)
  {
   if(m_type == OAJSON_ARRAY || m_type == OAJSON_OBJECT)
     {
      int n = ArraySize(m_items);
      int idx = (index < 0) ? index + n : index;
      if(idx >= 0 && idx < n)
         return m_items[idx];
     }
   return GetPointer(g_oajson_null);
  }

//--- "data.0.ltp", "data[0].ltp" and "data[0][1]" are all accepted; on an
//--- array a segment is an index (negative counts from the end), on an object
//--- a key. Use Get() for keys that contain '.' or '['.
OAJson *OAJson::Path(const string path)
  {
   if(path == "")
      return GetPointer(this);
   OAJson *p = _Find(path);
   if(p == NULL)
      return GetPointer(g_oajson_null);
   return p;
  }

OAJson *OAJson::Add(void)
  {
   if(!_EnsureArray())
      return GetPointer(g_oajson_null);
   OAJson *c = new OAJson();
   _Push(c);
   return c;
  }

OAJson *OAJson::_Child(const string seg, const bool bracket) const
  {
   if(m_type == OAJSON_ARRAY)
     {
      long idx = 0;
      if(!OAStrToLong(seg, idx))
         return NULL;
      long n = ArraySize(m_items);
      if(idx < 0)
         idx += n;
      if(idx < 0 || idx >= n)
         return NULL;
      return m_items[(int)idx];
     }
   if(m_type == OAJSON_OBJECT)
     {
      string key = seg;
      if(bracket)
        {
         int kl = StringLen(key);
         if(kl >= 2)
           {
            ushort q0 = StringGetCharacter(key, 0);
            ushort q1 = StringGetCharacter(key, kl - 1);
            if((q0 == '"' || q0 == '\'') && q1 == q0)
               key = StringSubstr(key, 1, kl - 2);
           }
        }
      int k = _IndexOf(key);
      if(k >= 0)
         return m_items[k];
     }
   return NULL;
  }

OAJson *OAJson::_Find(const string path) const
  {
   int n = StringLen(path);
   OAJson *cur = NULL;
   bool first = true;
   int i = 0;
   while(i < n)
     {
      ushort c = StringGetCharacter(path, i);
      if(c == '.')
        {
         i++;
         continue;
        }
      string seg = "";
      bool bracket = false;
      if(c == '[')
        {
         int close = StringFind(path, "]", i + 1);
         if(close < 0)
            return NULL;
         seg = StringSubstr(path, i + 1, close - i - 1);
         bracket = true;
         i = close + 1;
        }
      else
        {
         int j = i;
         while(j < n)
           {
            ushort d = StringGetCharacter(path, j);
            if(d == '.' || d == '[')
               break;
            j++;
           }
         seg = StringSubstr(path, i, j - i);
         i = j;
        }
      OAJson *next = first ? _Child(seg, bracket) : cur._Child(seg, bracket);
      if(next == NULL)
         return NULL;
      cur = next;
      first = false;
     }
   return cur;
  }

//+------------------------------------------------------------------+
//| Typed readers                                                    |
//+------------------------------------------------------------------+
string OAJson::_AsStr(const string def) const
  {
   switch(m_type)
     {
      case OAJSON_STRING:
         return m_str;
      case OAJSON_INT:
         return IntegerToString(m_int);
      case OAJSON_DOUBLE:
         return OANumStr(m_dbl);
      case OAJSON_BOOL:
         return m_bool ? "true" : "false";
      case OAJSON_ARRAY:
      case OAJSON_OBJECT:
         return ToString();
      default:
         break;
     }
   return def;
  }

double OAJson::_AsDbl(const double def) const
  {
   switch(m_type)
     {
      case OAJSON_DOUBLE:
         return m_dbl;
      case OAJSON_INT:
         return (double)m_int;
      case OAJSON_BOOL:
         return m_bool ? 1.0 : 0.0;
      case OAJSON_STRING:
        {
         double v = 0.0;
         if(OAStrToDouble(m_str, v))
            return v;
         break;
        }
      default:
         break;
     }
   return def;
  }

long OAJson::_AsInt(const long def) const
  {
   switch(m_type)
     {
      case OAJSON_INT:
         return m_int;
      case OAJSON_DOUBLE:
         if(MathIsValidNumber(m_dbl) && m_dbl < 9.2e18 && m_dbl > -9.2e18)
            return (long)m_dbl;
         break;
      case OAJSON_BOOL:
         return m_bool ? 1 : 0;
      case OAJSON_STRING:
        {
         long iv = 0;
         if(OAStrToLong(m_str, iv))
            return iv;
         double dv = 0.0;
         if(OAStrToDouble(m_str, dv) && MathIsValidNumber(dv) && dv < 9.2e18 && dv > -9.2e18)
            return (long)dv;
         break;
        }
      default:
         break;
     }
   return def;
  }

bool OAJson::_AsBool(const bool def) const
  {
   switch(m_type)
     {
      case OAJSON_BOOL:
         return m_bool;
      case OAJSON_INT:
         return m_int != 0;
      case OAJSON_DOUBLE:
         return m_dbl != 0.0;
      case OAJSON_STRING:
        {
         string s = m_str;
         StringTrimLeft(s);
         StringTrimRight(s);
         StringToLower(s);
         if(s == "true" || s == "1" || s == "yes")
            return true;
         if(s == "false" || s == "0" || s == "no" || s == "")
            return false;
         break;
        }
      default:
         break;
     }
   return def;
  }

string OAJson::Str(const string path, const string def) const
  {
   if(path == "")
      return _AsStr(def);
   OAJson *p = _Find(path);
   if(p == NULL)
      return def;
   return p._AsStr(def);
  }

double OAJson::Dbl(const string path, const double def) const
  {
   if(path == "")
      return _AsDbl(def);
   OAJson *p = _Find(path);
   if(p == NULL)
      return def;
   return p._AsDbl(def);
  }

long OAJson::Int(const string path, const long def) const
  {
   if(path == "")
      return _AsInt(def);
   OAJson *p = _Find(path);
   if(p == NULL)
      return def;
   return p._AsInt(def);
  }

bool OAJson::Bool(const string path, const bool def) const
  {
   if(path == "")
      return _AsBool(def);
   OAJson *p = _Find(path);
   if(p == NULL)
      return def;
   return p._AsBool(def);
  }

//+------------------------------------------------------------------+
//| Serializer                                                       |
//+------------------------------------------------------------------+
void OAJson::_Write(string &out, const bool pretty, const int indent, const int level) const
  {
   switch(m_type)
     {
      case OAJSON_NULL:
         StringAdd(out, "null");
         return;
      case OAJSON_BOOL:
         StringAdd(out, m_bool ? "true" : "false");
         return;
      case OAJSON_INT:
         StringAdd(out, IntegerToString(m_int));
         return;
      case OAJSON_DOUBLE:
         //--- JSON has no NaN or Infinity: they are written as null
         StringAdd(out, MathIsValidNumber(m_dbl) ? OANumStr(m_dbl) : "null");
         return;
      case OAJSON_STRING:
         _oa_append_quoted(out, m_str);
         return;
      default:
         break;
     }
   bool obj = (m_type == OAJSON_OBJECT);
   int n = ArraySize(m_items);
   if(n == 0)
     {
      StringAdd(out, obj ? "{}" : "[]");
      return;
     }
   StringAdd(out, obj ? "{" : "[");
   string pad_out = "";
   string pad_in = "";
   if(pretty)
     {
      string sp = "";
      if(indent * level > 0)
         StringInit(sp, indent * level, ' ');
      pad_out = "\n" + sp;
      sp = "";
      if(indent * (level + 1) > 0)
         StringInit(sp, indent * (level + 1), ' ');
      pad_in = "\n" + sp;
     }
   for(int i = 0; i < n; i++)
     {
      if(i > 0)
         StringAdd(out, ",");
      if(pretty)
         StringAdd(out, pad_in);
      if(obj)
        {
         _oa_append_quoted(out, m_keys[i]);
         StringAdd(out, pretty ? ": " : ":");
        }
      m_items[i]._Write(out, pretty, indent, level + 1);
     }
   if(pretty)
      StringAdd(out, pad_out);
   StringAdd(out, obj ? "}" : "]");
  }

//+------------------------------------------------------------------+
//| Parser                                                           |
//+------------------------------------------------------------------+
void OAJson::_SkipWs(const ushort &s[], int &pos, const int len)
  {
   while(pos < len)
     {
      ushort c = s[pos];
      if(c != ' ' && c != '\t' && c != '\n' && c != '\r')
         return;
      pos++;
     }
  }

int OAJson::_Hex4(const ushort &s[], const int at, const int len)
  {
   if(at + 4 > len)
      return -1;
   int v = 0;
   for(int i = at; i < at + 4; i++)
     {
      ushort c = s[i];
      int d = -1;
      if(c >= '0' && c <= '9')
         d = c - '0';
      else
         if(c >= 'a' && c <= 'f')
            d = c - 'a' + 10;
         else
            if(c >= 'A' && c <= 'F')
               d = c - 'A' + 10;
      if(d < 0)
         return -1;
      v = v * 16 + d;
     }
   return v;
  }

bool OAJson::_Match(const ushort &s[], const int pos, const int len, const string word)
  {
   int n = StringLen(word);
   if(pos + n > len)
      return false;
   for(int i = 0; i < n; i++)
      if(s[pos + i] != StringGetCharacter(word, i))
         return false;
   return true;
  }

bool OAJson::_ParseString(const ushort &s[], int &pos, const int len, string &out, string &err)
  {
   //--- s[pos] is the opening quote
   int start = pos;
   pos++;
   int seg = pos;
   out = "";
   while(pos < len)
     {
      ushort c = s[pos];
      if(c == '"')
        {
         if(pos > seg)
            StringAdd(out, ShortArrayToString(s, seg, pos - seg));
         pos++;
         return true;
        }
      if(c == '\\')
        {
         if(pos > seg)
            StringAdd(out, ShortArrayToString(s, seg, pos - seg));
         pos++;
         if(pos >= len)
            break;
         ushort e = s[pos];
         switch(e)
           {
            case '"':
               StringAdd(out, "\"");
               pos++;
               break;
            case '\\':
               StringAdd(out, "\\");
               pos++;
               break;
            case '/':
               StringAdd(out, "/");
               pos++;
               break;
            case 'b':
               StringAdd(out, ShortToString(8));
               pos++;
               break;
            case 'f':
               StringAdd(out, ShortToString(12));
               pos++;
               break;
            case 'n':
               StringAdd(out, "\n");
               pos++;
               break;
            case 'r':
               StringAdd(out, "\r");
               pos++;
               break;
            case 't':
               StringAdd(out, "\t");
               pos++;
               break;
            case 'u':
              {
               int cp = _Hex4(s, pos + 1, len);
               if(cp < 0)
                 {
                  err = "Invalid \\uXXXX escape";
                  pos--;
                  return false;
                 }
               pos += 5;
               ushort units[2];
               units[0] = (ushort)cp;
               units[1] = 0;
               int nu = 1;
               //--- a high surrogate followed by a low surrogate escape is one code point
               if(cp >= 0xD800 && cp <= 0xDBFF && pos + 1 < len && s[pos] == '\\' && s[pos + 1] == 'u')
                 {
                  int lo = _Hex4(s, pos + 2, len);
                  if(lo >= 0xDC00 && lo <= 0xDFFF)
                    {
                     units[1] = (ushort)lo;
                     nu = 2;
                     pos += 6;
                    }
                 }
               //--- an MQL5 string cannot hold U+0000, so \u0000 is dropped
               if(cp != 0)
                  StringAdd(out, ShortArrayToString(units, 0, nu));
               break;
              }
            default:
               err = "Invalid \\escape";
               pos--;
               return false;
           }
         seg = pos;
         continue;
        }
      if(c < 0x20)
        {
         err = "Invalid control character";
         return false;
        }
      pos++;
     }
   pos = start;
   err = "Unterminated string";
   return false;
  }

bool OAJson::_ParseNumber(const ushort &s[], int &pos, const int len, string &err)
  {
   int start = pos;
   bool is_int = true;
   if(s[pos] == '-')
      pos++;
   if(pos >= len)
     {
      err = "Expecting value";
      return false;
     }
   if(s[pos] == '0')
      pos++;
   else
      if(s[pos] >= '1' && s[pos] <= '9')
        {
         while(pos < len && s[pos] >= '0' && s[pos] <= '9')
            pos++;
        }
      else
        {
         err = "Expecting value";
         return false;
        }
   if(pos < len && s[pos] == '.')
     {
      is_int = false;
      pos++;
      if(pos >= len || s[pos] < '0' || s[pos] > '9')
        {
         err = "Invalid number";
         return false;
        }
      while(pos < len && s[pos] >= '0' && s[pos] <= '9')
         pos++;
     }
   if(pos < len && (s[pos] == 'e' || s[pos] == 'E'))
     {
      is_int = false;
      pos++;
      if(pos < len && (s[pos] == '+' || s[pos] == '-'))
         pos++;
      if(pos >= len || s[pos] < '0' || s[pos] > '9')
        {
         err = "Invalid number";
         return false;
        }
      while(pos < len && s[pos] >= '0' && s[pos] <= '9')
         pos++;
     }
   string tok = ShortArrayToString(s, start, pos - start);
   if(is_int)
     {
      long iv = 0;
      if(OAStrToLong(tok, iv))
        {
         m_type = OAJSON_INT;
         m_int = iv;
         return true;
        }
      //--- beyond the long range: keep it as a double
     }
   double dv = 0.0;
   if(!OAStrToDouble(tok, dv))
     {
      err = "Invalid number";
      return false;
     }
   m_type = OAJSON_DOUBLE;
   m_dbl = dv;
   return true;
  }

bool OAJson::_ParseValue(const ushort &s[], int &pos, const int len, const int depth, string &err)
  {
   _SkipWs(s, pos, len);
   if(pos >= len)
     {
      err = "Expecting value";
      return false;
     }
   ushort c = s[pos];
   if(c == '{' || c == '[')
     {
      if(depth >= OAJSON_MAX_DEPTH)
        {
         err = "Maximum nesting depth exceeded";
         return false;
        }
      bool obj = (c == '{');
      ushort close = obj ? '}' : ']';
      m_type = obj ? OAJSON_OBJECT : OAJSON_ARRAY;
      pos++;
      _SkipWs(s, pos, len);
      if(pos < len && s[pos] == close)
        {
         pos++;
         return true;
        }
      while(true)
        {
         _SkipWs(s, pos, len);
         string key = "";
         if(obj)
           {
            if(pos >= len || s[pos] != '"')
              {
               err = "Expecting property name enclosed in double quotes";
               return false;
              }
            if(!_ParseString(s, pos, len, key, err))
               return false;
            _SkipWs(s, pos, len);
            if(pos >= len || s[pos] != ':')
              {
               err = "Expecting ':' delimiter";
               return false;
              }
            pos++;
           }
         OAJson *child = new OAJson();
         if(!child._ParseValue(s, pos, len, depth + 1, err))
           {
            delete child;
            return false;
           }
         if(obj)
            _PutChild(key, child, ArraySize(m_items) <= 256);
         else
            _Push(child);
         _SkipWs(s, pos, len);
         if(pos >= len)
           {
            err = "Expecting ',' delimiter";
            return false;
           }
         if(s[pos] == ',')
           {
            pos++;
            continue;
           }
         if(s[pos] == close)
           {
            pos++;
            return true;
           }
         err = "Expecting ',' delimiter";
         return false;
        }
     }
   if(c == '"')
     {
      string v = "";
      if(!_ParseString(s, pos, len, v, err))
         return false;
      m_type = OAJSON_STRING;
      m_str = v;
      return true;
     }
   if(c == 't' && _Match(s, pos, len, "true"))
     {
      m_type = OAJSON_BOOL;
      m_bool = true;
      pos += 4;
      return true;
     }
   if(c == 'f' && _Match(s, pos, len, "false"))
     {
      m_type = OAJSON_BOOL;
      m_bool = false;
      pos += 5;
      return true;
     }
   if(c == 'n' && _Match(s, pos, len, "null"))
     {
      m_type = OAJSON_NULL;
      pos += 4;
      return true;
     }
   //--- NaN, Infinity and -Infinity: accepted like Python's json module
   if(c == 'N' && _Match(s, pos, len, "NaN"))
     {
      m_type = OAJSON_DOUBLE;
      m_dbl = _oa_nan();
      pos += 3;
      return true;
     }
   if(c == 'I' && _Match(s, pos, len, "Infinity"))
     {
      m_type = OAJSON_DOUBLE;
      m_dbl = _oa_inf();
      pos += 8;
      return true;
     }
   if(c == '-' && _Match(s, pos, len, "-Infinity"))
     {
      m_type = OAJSON_DOUBLE;
      m_dbl = -_oa_inf();
      pos += 9;
      return true;
     }
   if(c == '-' || (c >= '0' && c <= '9'))
      return _ParseNumber(s, pos, len, err);
   err = "Expecting value";
   return false;
  }

//--- Parses json_text into this value. On failure the value becomes null,
//--- ParseError() describes the problem and false is returned. A leading
//--- UTF-8 byte order mark is skipped; trailing non-space text is an error.
bool OAJson::Parse(const string json_text)
  {
   if(m_readonly)
      return false;
   _Reset();
   m_error = "";
   int len = StringLen(json_text);
   ushort s[];
   ArrayResize(s, len + 1);
   if(len > 0)
      StringToShortArray(json_text, s, 0, len);
   int pos = 0;
   if(len > 0 && s[0] == 0xFEFF)
      pos = 1;
   string err = "";
   bool ok = _ParseValue(s, pos, len, 0, err);
   if(ok)
     {
      _SkipWs(s, pos, len);
      if(pos < len)
        {
         ok = false;
         err = "Extra data";
        }
     }
   if(!ok)
     {
      _Reset();
      m_error = StringFormat("%s at char %d", err, pos);
     }
   return ok;
  }

#endif // OPENALGO_CORE_JSON_MQH
//+------------------------------------------------------------------+
