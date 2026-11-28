//+------------------------------------------------------------------+
//|                                                         Http.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| HTTP transport for the OpenAlgo MQL5 SDK.                        |
//|                                                                  |
//| Default: MQL5 WebRequest(). No DLL is needed, but the OpenAlgo   |
//| URL must be allowed in MetaTrader 5: Tools, Options, Expert      |
//| Advisors, "Allow WebRequest for listed URL". WebRequest cannot   |
//| be called from indicators.                                       |
//|                                                                  |
//| #define OPENALGO_USE_WININET before the first include selects    |
//| a wininet.dll transport instead. It works in indicators and      |
//| needs no URL list, but the program must be allowed to import     |
//| DLLs. TLS follows the URL scheme on any port and certificates    |
//| are verified unless OPENALGO_WININET_IGNORE_CERT is defined.     |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_CORE_HTTP_MQH
#define OPENALGO_CORE_HTTP_MQH

#include "Json.mqh"

//+------------------------------------------------------------------+
//| URL helpers                                                      |
//+------------------------------------------------------------------+

//--- Percent-encodes text (UTF-8) for a query string component.
//--- Unreserved characters A-Z a-z 0-9 - _ . ~ are kept.
string OAUrlEncode(const string text)
  {
   uchar bytes[];
   int n = OAStringToUtf8(text, bytes);
   string out = "";
   for(int i = 0; i < n; i++)
     {
      uchar b = bytes[i];
      if((b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') ||
         b == '-' || b == '_' || b == '.' || b == '~')
         StringAdd(out, CharToString(b));
      else
         StringAdd(out, StringFormat("%%%02X", (int)b));
     }
   return out;
  }

//--- Appends key=value (both percent-encoded) to a query string.
void OAQueryAppend(string &query, const string key, const string value)
  {
   if(query != "")
      StringAdd(query, "&");
   StringAdd(query, OAUrlEncode(key));
   StringAdd(query, "=");
   StringAdd(query, OAUrlEncode(value));
  }

//--- Splits an http(s) URL. path_query is the path plus "?query" ("/" when
//--- empty); the fragment is dropped. On failure returns false and sets
//--- error_message to the text httpx would raise for the same URL.
bool OAUrlSplit(const string url, string &scheme, string &host, int &port,
                string &path_query, string &error_message)
  {
   scheme = "";
   host = "";
   port = 0;
   path_query = "/";
   error_message = "";
   string u = url;
   StringTrimLeft(u);
   StringTrimRight(u);
   int sep = StringFind(u, "://");
   if(sep <= 0)
     {
      error_message = "Request URL is missing an 'http://' or 'https://' protocol.";
      return false;
     }
   scheme = StringSubstr(u, 0, sep);
   StringToLower(scheme);
   if(scheme != "http" && scheme != "https")
     {
      error_message = "Request URL has an unsupported protocol '" + scheme + "://'.";
      return false;
     }
   string rest = StringSubstr(u, sep + 3);
   int hash = StringFind(rest, "#");
   if(hash >= 0)
      rest = StringSubstr(rest, 0, hash);
   //--- authority ends at the first '/' or '?'
   int n = StringLen(rest);
   int end = n;
   for(int i = 0; i < n; i++)
     {
      ushort c = StringGetCharacter(rest, i);
      if(c == '/' || c == '?')
        {
         end = i;
         break;
        }
     }
   string authority = StringSubstr(rest, 0, end);
   string tail = (end < n) ? StringSubstr(rest, end) : "";
   if(tail == "")
      path_query = "/";
   else
      if(StringGetCharacter(tail, 0) == '?')
         path_query = "/" + tail;
      else
         path_query = tail;
   //--- drop user info
   int at = StringFind(authority, "@");
   while(at >= 0)
     {
      authority = StringSubstr(authority, at + 1);
      at = StringFind(authority, "@");
     }
   string port_text = "";
   if(StringLen(authority) > 0 && StringGetCharacter(authority, 0) == '[')
     {
      //--- IPv6 literal
      int close = StringFind(authority, "]");
      if(close < 0)
        {
         error_message = "Invalid URL: unterminated IPv6 address.";
         return false;
        }
      host = StringSubstr(authority, 1, close - 1);
      string after = StringSubstr(authority, close + 1);
      if(StringLen(after) > 0)
        {
         if(StringGetCharacter(after, 0) != ':')
           {
            error_message = "Invalid URL: bad characters after the IPv6 address.";
            return false;
           }
         port_text = StringSubstr(after, 1);
        }
     }
   else
     {
      int colon = StringFind(authority, ":");
      if(colon >= 0)
        {
         host = StringSubstr(authority, 0, colon);
         port_text = StringSubstr(authority, colon + 1);
        }
      else
         host = authority;
     }
   if(host == "")
     {
      error_message = "Invalid URL: the request URL has no host.";
      return false;
     }
   if(port_text == "")
      port = (scheme == "https") ? 443 : 80;
   else
     {
      long p = 0;
      if(!OAStrToLong(port_text, p) || p < 1 || p > 65535)
        {
         error_message = "Invalid URL: invalid port '" + port_text + "'.";
         return false;
        }
      port = (int)p;
     }
   return true;
  }

//--- Returns scheme://host[:port] of url: no user info, path or query, so
//--- never the API key or a password. Used in error messages.
string OAUrlOrigin(const string url)
  {
   int sep = StringFind(url, "://");
   if(sep < 0)
      return url;
   int n = StringLen(url);
   int end = n;
   for(int i = sep + 3; i < n; i++)
     {
      ushort c = StringGetCharacter(url, i);
      if(c == '/' || c == '?' || c == '#')
        {
         end = i;
         break;
        }
     }
   string authority = StringSubstr(url, sep + 3, end - sep - 3);
   int at = StringFind(authority, "@");
   while(at >= 0)
     {
      authority = StringSubstr(authority, at + 1);
      at = StringFind(authority, "@");
     }
   return StringSubstr(url, 0, sep + 3) + authority;
  }

//--- User-Agent used by the WinINet transport
string OAHttpUserAgent(void)
  {
#ifdef OPENALGO_MQL5_VERSION
   return "OpenAlgo-MQL5/" + OPENALGO_MQL5_VERSION;
#else
   return "OpenAlgo-MQL5";
#endif
  }

//+------------------------------------------------------------------+
//| WebRequest transport                                             |
//+------------------------------------------------------------------+
//--- See OAHttpRequest for the contract.
int OAHttpWebRequest(const string method, const string url, const string headers,
                     const string body, const int timeout_ms, string &response_body,
                     string &response_headers, string &error_message, string &error_type)
  {
   response_body = "";
   response_headers = "";
   error_message = "";
   error_type = "";
   string scheme, host, path_query;
   int port = 0;
   if(!OAUrlSplit(url, scheme, host, port, path_query, error_message))
     {
      error_type = "http_error";
      return -1;
     }
   string origin = OAUrlOrigin(url);
   if((ENUM_PROGRAM_TYPE)MQLInfoInteger(MQL_PROGRAM_TYPE) == PROGRAM_INDICATOR)
     {
      error_type = "permission_error";
      error_message = "WebRequest cannot be used from an indicator. Call OpenAlgo from an Expert Advisor "
                      "or a script, or #define OPENALGO_USE_WININET before including OpenAlgo to use the "
                      "wininet.dll transport (needs \"Allow DLL imports\").";
      return -1;
     }
   char data[];
   ArrayResize(data, 0);
   if(StringLen(body) > 0)
     {
      int n = StringToCharArray(body, data, 0, WHOLE_ARRAY, CP_UTF8);
      if(n > 0 && data[n - 1] == 0)
         n--;
      if(n < 0)
         n = 0;
      ArrayResize(data, n);
     }
   char result[];
   string result_headers = "";
   ResetLastError();
   int status = WebRequest(method, url, headers, (timeout_ms > 0) ? timeout_ms : 2147483647,
                           data, result, result_headers);
   if(status == -1)
     {
      int err = GetLastError();
      switch(err)
        {
         case ERR_FUNCTION_NOT_ALLOWED:
            error_type = "permission_error";
            if(MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION))
               //--- only reachable with OPENALGO_ALLOW_IN_TESTER defined
               error_message = "WebRequest cannot be used in the Strategy Tester or the optimizer. "
                               "#define OPENALGO_USE_WININET to use the wininet.dll transport there.";
            else
               error_message = "WebRequest is not allowed for " + origin + ". In MetaTrader 5 open Tools, Options, "
                               "Expert Advisors, tick \"Allow WebRequest for listed URL\" and add " + origin +
                               " to the list (or #define OPENALGO_USE_WININET to use the wininet.dll transport).";
            break;
         case ERR_WEBREQUEST_INVALID_ADDRESS:
            error_type = "http_error";
            error_message = "Invalid URL: " + origin;
            break;
         case ERR_WEBREQUEST_CONNECT_FAILED:
            error_type = "connection_error";
            error_message = "WebRequest could not connect to " + origin + " (error 5201)";
            break;
         case ERR_WEBREQUEST_TIMEOUT:
            error_type = "timeout_error";
            error_message = "WebRequest timed out after " + IntegerToString(timeout_ms) + " ms (error 5202)";
            break;
         case ERR_WEBREQUEST_REQUEST_FAILED:
            error_type = "http_error";
            error_message = "WebRequest request to " + origin + " failed (error 5203)";
            break;
         default:
            error_type = "unknown_error";
            error_message = "WebRequest failed with error " + IntegerToString(err);
            break;
        }
      return -1;
     }
   if(status < 100 || status > 599)
     {
      //--- the terminal reports some transport failures as codes above 1000
      error_type = "connection_error";
      error_message = "WebRequest to " + origin + " returned code " + IntegerToString(status);
      return -1;
     }
   response_headers = result_headers;
   int rn = ArraySize(result);
   response_body = (rn > 0) ? CharArrayToString(result, 0, rn, CP_UTF8) : "";
   return status;
  }

//+------------------------------------------------------------------+
//| WinINet transport (#define OPENALGO_USE_WININET)                 |
//+------------------------------------------------------------------+
#ifdef OPENALGO_USE_WININET

#define OA_INET_OPEN_TYPE_PRECONFIG           0
#define OA_INET_SERVICE_HTTP                  3
#define OA_INET_OPTION_CONNECT_TIMEOUT        2
#define OA_INET_OPTION_SEND_TIMEOUT           5
#define OA_INET_OPTION_RECEIVE_TIMEOUT        6
#define OA_INET_OPTION_SECURITY_FLAGS         31
#define OA_INET_OPTION_HTTP_DECODING          65
#define OA_INET_FLAG_RELOAD                   0x80000000
#define OA_INET_FLAG_NO_CACHE_WRITE           0x04000000
#define OA_INET_FLAG_SECURE                   0x00800000
#define OA_INET_FLAG_KEEP_CONNECTION          0x00400000
#define OA_INET_FLAG_NO_AUTO_REDIRECT         0x00200000
#define OA_INET_FLAG_NO_COOKIES               0x00080000
#define OA_INET_FLAG_IGNORE_CERT_DATE_INVALID 0x00002000
#define OA_INET_FLAG_IGNORE_CERT_CN_INVALID   0x00001000
#define OA_INET_FLAG_NO_UI                    0x00000200
#define OA_INET_FLAG_PRAGMA_NOCACHE           0x00000100
#define OA_SECURITY_FLAG_IGNORE_REVOCATION    0x00000080
#define OA_SECURITY_FLAG_IGNORE_UNKNOWN_CA    0x00000100
#define OA_SECURITY_FLAG_IGNORE_WRONG_USAGE   0x00000200
#define OA_HTTP_QUERY_STATUS_CODE             19
#define OA_HTTP_QUERY_RAW_HEADERS_CRLF        22
#define OA_ERROR_INSUFFICIENT_BUFFER          122
#define OA_WININET_CHUNK                      16384

#import "wininet.dll"
long InternetOpenW(const string agent, uint access_type, long proxy, long proxy_bypass, uint flags);
long InternetConnectW(long internet, const string server_name, int server_port, long user_name,
                      long password, uint service, uint flags, long context);
long HttpOpenRequestW(long connect, const string verb, const string object_name, long version,
                      long referrer, long accept_types, uint flags, long context);
int  HttpSendRequestW(long request, const string headers, uint headers_length, uchar &optional[],
                      uint optional_length);
int  HttpQueryInfoW(long request, uint info_level, ushort &buffer[], uint &buffer_length, uint &index);
int  InternetReadFile(long file, uchar &buffer[], uint bytes_to_read, uint &bytes_read);
int  InternetSetOptionW(long internet, uint option, uint &buffer, uint buffer_length);
int  InternetQueryOptionW(long internet, uint option, uint &buffer, uint &buffer_length);
int  InternetCloseHandle(long internet);
#import
#import "kernel32.dll"
uint GetLastError(void);
#import

//--- Maps a Windows / WinINet error code to error_type and a detail message.
void OAWinINetError(const uint code, const string stage, const string origin,
                    string &error_message, string &error_type)
  {
   string where = " (WinINet error " + IntegerToString((long)code) + " in " + stage + ")";
   switch(code)
     {
      case 12002: // ERROR_INTERNET_TIMEOUT
         error_type = "timeout_error";
         error_message = "The request to " + origin + " timed out" + where;
         return;
      case 12007: // ERROR_INTERNET_NAME_NOT_RESOLVED
      case 12029: // ERROR_INTERNET_CANNOT_CONNECT
      case 12030: // ERROR_INTERNET_CONNECTION_ABORTED
      case 12031: // ERROR_INTERNET_CONNECTION_RESET
      case 12163: // ERROR_INTERNET_DISCONNECTED
         error_type = "connection_error";
         error_message = "Could not connect to " + origin + where;
         return;
      case 12037: // ERROR_INTERNET_SEC_CERT_DATE_INVALID
      case 12038: // ERROR_INTERNET_SEC_CERT_CN_INVALID
      case 12044: // ERROR_INTERNET_CLIENT_AUTH_CERT_NEEDED
      case 12045: // ERROR_INTERNET_INVALID_CA
      case 12055: // ERROR_INTERNET_SEC_CERT_ERRORS
      case 12057: // ERROR_INTERNET_SEC_CERT_REV_FAILED
      case 12157: // ERROR_INTERNET_SECURITY_CHANNEL_ERROR
      case 12169: // ERROR_INTERNET_SEC_INVALID_CERT
      case 12170: // ERROR_INTERNET_SEC_CERT_REVOKED
         //--- httpx reports TLS verification failures as a connect error
         error_type = "connection_error";
         error_message = "TLS certificate check failed for " + origin + where +
                         ". Fix the server certificate, or #define OPENALGO_WININET_IGNORE_CERT to skip the check.";
         return;
      case 12005: // ERROR_INTERNET_INVALID_URL
      case 12006: // ERROR_INTERNET_UNRECOGNIZED_SCHEME
         error_type = "http_error";
         error_message = "Invalid URL: " + origin + where;
         return;
      case 12152: // ERROR_HTTP_INVALID_SERVER_RESPONSE
         error_type = "http_error";
         error_message = "The server returned an invalid or unrecognized response" + where;
         return;
      default:
         break;
     }
   if(code >= 12000 && code < 13000)
     {
      error_type = "http_error";
      error_message = "WinINet request to " + origin + " failed" + where;
      return;
     }
   error_type = "unknown_error";
   error_message = stage + " failed with Windows error " + IntegerToString((long)code);
  }

//--- See OAHttpRequest for the contract. Every handle is closed on every path.
int OAHttpWinINet(const string method, const string url, const string headers,
                  const string body, const int timeout_ms, string &response_body,
                  string &response_headers, string &error_message, string &error_type)
  {
   response_body = "";
   response_headers = "";
   error_message = "";
   error_type = "";
   if(!MQLInfoInteger(MQL_DLLS_ALLOWED))
     {
      error_type = "permission_error";
      error_message = "DLL imports are not allowed, so the wininet.dll transport cannot run. Tick \"Allow DLL "
                      "imports\" in the program's Common tab (or in Tools, Options, Expert Advisors), or remove "
                      "#define OPENALGO_USE_WININET to use WebRequest.";
      return -1;
     }
   string scheme, host, path_query;
   int port = 0;
   if(!OAUrlSplit(url, scheme, host, port, path_query, error_message))
     {
      error_type = "http_error";
      return -1;
     }
   string origin = OAUrlOrigin(url);
   bool secure = (scheme == "https");
   uint timeout = (timeout_ms > 0) ? (uint)timeout_ms : 0xFFFFFFFF;

   long session = 0;
   long connection = 0;
   long request = 0;
   int status = -1;
   uint werr = 0;
   string stage = "";
   uchar body_bytes[];
   uchar all[];
   int total = 0;

   do
     {
      session = InternetOpenW(OAHttpUserAgent(), OA_INET_OPEN_TYPE_PRECONFIG, 0, 0, 0);
      if(session == 0)
        {
         werr = kernel32::GetLastError();
         stage = "InternetOpen";
         break;
        }
      uint opt = timeout;
      InternetSetOptionW(session, OA_INET_OPTION_CONNECT_TIMEOUT, opt, 4);
      opt = timeout;
      InternetSetOptionW(session, OA_INET_OPTION_SEND_TIMEOUT, opt, 4);
      opt = timeout;
      InternetSetOptionW(session, OA_INET_OPTION_RECEIVE_TIMEOUT, opt, 4);

      connection = InternetConnectW(session, host, port, 0, 0, OA_INET_SERVICE_HTTP, 0, 0);
      if(connection == 0)
        {
         werr = kernel32::GetLastError();
         stage = "InternetConnect";
         break;
        }

      uint flags = OA_INET_FLAG_RELOAD | OA_INET_FLAG_NO_CACHE_WRITE | OA_INET_FLAG_PRAGMA_NOCACHE |
                   OA_INET_FLAG_NO_COOKIES | OA_INET_FLAG_NO_UI | OA_INET_FLAG_KEEP_CONNECTION |
                   OA_INET_FLAG_NO_AUTO_REDIRECT;
      if(secure)
         flags |= OA_INET_FLAG_SECURE;
#ifdef OPENALGO_WININET_IGNORE_CERT
      if(secure)
         flags |= OA_INET_FLAG_IGNORE_CERT_CN_INVALID | OA_INET_FLAG_IGNORE_CERT_DATE_INVALID;
#endif
      request = HttpOpenRequestW(connection, method, path_query, 0, 0, 0, flags, 0);
      if(request == 0)
        {
         werr = kernel32::GetLastError();
         stage = "HttpOpenRequest";
         break;
        }
#ifdef OPENALGO_WININET_IGNORE_CERT
      if(secure)
        {
         uint sec = 0;
         uint sec_len = 4;
         InternetQueryOptionW(request, OA_INET_OPTION_SECURITY_FLAGS, sec, sec_len);
         sec |= OA_SECURITY_FLAG_IGNORE_UNKNOWN_CA | OA_SECURITY_FLAG_IGNORE_REVOCATION |
                OA_SECURITY_FLAG_IGNORE_WRONG_USAGE | OA_INET_FLAG_IGNORE_CERT_CN_INVALID |
                OA_INET_FLAG_IGNORE_CERT_DATE_INVALID;
         InternetSetOptionW(request, OA_INET_OPTION_SECURITY_FLAGS, sec, 4);
        }
#endif
      //--- gzip/deflate decoding, set on the request handle itself; compressed
      //--- bodies are asked for only when WinINet will decode them
      uint decode = 1;
      bool decoding = (InternetSetOptionW(request, OA_INET_OPTION_HTTP_DECODING, decode, 4) != 0);

      string req_headers = headers;
      int hl = StringLen(req_headers);
      if(hl > 0 && (hl < 2 || StringSubstr(req_headers, hl - 2) != "\r\n"))
         req_headers += "\r\n";
      if(decoding)
         req_headers += "Accept-Encoding: gzip, deflate\r\n";

      int body_len = OAStringToUtf8(body, body_bytes);
      if(body_len == 0)
         ArrayResize(body_bytes, 1);
      if(HttpSendRequestW(request, req_headers, (uint)StringLen(req_headers), body_bytes, (uint)body_len) == 0)
        {
         werr = kernel32::GetLastError();
         stage = "HttpSendRequest";
         break;
        }

      //--- status code
      ushort sbuf[];
      ArrayResize(sbuf, 32);
      ArrayInitialize(sbuf, 0);
      uint slen = 64;
      uint sidx = 0;
      if(HttpQueryInfoW(request, OA_HTTP_QUERY_STATUS_CODE, sbuf, slen, sidx) == 0)
        {
         werr = kernel32::GetLastError();
         stage = "HttpQueryInfo(status)";
         break;
        }
      int code = (int)StringToInteger(ShortArrayToString(sbuf, 0, (int)(slen / 2)));

      //--- raw response headers (optional: a failure here is not fatal)
      ushort hbuf[];
      ArrayResize(hbuf, 4096);
      ArrayInitialize(hbuf, 0);
      uint hlen = 8192;
      uint hidx = 0;
      if(HttpQueryInfoW(request, OA_HTTP_QUERY_RAW_HEADERS_CRLF, hbuf, hlen, hidx) == 0)
        {
         if(kernel32::GetLastError() == OA_ERROR_INSUFFICIENT_BUFFER && hlen > 0)
           {
            ArrayResize(hbuf, (int)(hlen / 2) + 1);
            ArrayInitialize(hbuf, 0);
            hidx = 0;
            if(HttpQueryInfoW(request, OA_HTTP_QUERY_RAW_HEADERS_CRLF, hbuf, hlen, hidx) == 0)
               hlen = 0;
           }
         else
            hlen = 0;
        }
      if(hlen > 0)
         response_headers = ShortArrayToString(hbuf, 0, (int)(hlen / 2));

      //--- body
      uchar chunk[];
      ArrayResize(chunk, OA_WININET_CHUNK);
      bool read_ok = true;
      while(true)
        {
         uint got = 0;
         if(InternetReadFile(request, chunk, OA_WININET_CHUNK, got) == 0)
           {
            werr = kernel32::GetLastError();
            stage = "InternetReadFile";
            read_ok = false;
            break;
           }
         if(got == 0)
            break;
         ArrayResize(all, total + (int)got, 65536);
         ArrayCopy(all, chunk, total, 0, (int)got);
         total += (int)got;
        }
      if(!read_ok)
         break;
      status = code;
     }
   while(false);

   if(request != 0)
      InternetCloseHandle(request);
   if(connection != 0)
      InternetCloseHandle(connection);
   if(session != 0)
      InternetCloseHandle(session);

   if(status < 0)
     {
      OAWinINetError(werr, stage, origin, error_message, error_type);
      response_headers = "";
      return -1;
     }
   response_body = OAUtf8ToString(all, 0, total);
   return status;
  }

#endif // OPENALGO_USE_WININET

//+------------------------------------------------------------------+
//| Transport entry point                                            |
//+------------------------------------------------------------------+

//--- Name of the compiled-in transport: "WebRequest" or "WinINet".
string OAHttpTransportName(void)
  {
#ifdef OPENALGO_USE_WININET
   return "WinINet";
#else
   return "WebRequest";
#endif
  }

//--- Sends one HTTP request.
//---   method          "GET", "POST", ...
//---   url             full URL; a GET carries its query string in the URL
//---   headers         extra request headers, each ending in "\r\n" (may be "")
//---   body            request body text, sent as UTF-8 (JSON, CSV, ...; may be "")
//---   timeout_ms      timeout in milliseconds (<= 0: no limit)
//---   response_body   decoded (UTF-8) response body
//---   response_headers raw response headers
//---   error_message   on failure, a detail message (never contains the URL path
//---                   or query, so never the API key). For permission_error it
//---                   is the complete message to show to the user.
//---   error_type      on failure: timeout_error, connection_error, http_error,
//---                   unknown_error or permission_error
//--- Returns the HTTP status code, or -1 on a transport failure. Redirects are
//--- not followed by the WinINet transport (httpx does not follow them either).
//--- In the Strategy Tester and the optimizer nothing is sent (permission_error)
//--- unless OPENALGO_ALLOW_IN_TESTER is defined, so a direct call is as safe
//--- as the OABase requests.
// NOTE: WebRequest's redirect handling is decided by the terminal and cannot be
// switched off, so a 3xx reply may be followed there while httpx returns it.
int OAHttpRequest(const string method, const string url, const string headers,
                  const string body, const int timeout_ms, string &response_body,
                  string &response_headers, string &error_message, string &error_type)
  {
#ifndef OPENALGO_ALLOW_IN_TESTER
   if(MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION))
     {
      response_body = "";
      response_headers = "";
      error_type = "permission_error";
      error_message = "OpenAlgo requests are disabled in the Strategy Tester and optimizer, so a backtest never "
                      "reaches a live account. #define OPENALGO_ALLOW_IN_TESTER before including OpenAlgo to "
                      "allow them.";
      return -1;
     }
#endif
#ifdef OPENALGO_USE_WININET
   return OAHttpWinINet(method, url, headers, body, timeout_ms, response_body,
                        response_headers, error_message, error_type);
#else
   return OAHttpWebRequest(method, url, headers, body, timeout_ms, response_body,
                           response_headers, error_message, error_type);
#endif
  }

#endif // OPENALGO_CORE_HTTP_MQH
//+------------------------------------------------------------------+
