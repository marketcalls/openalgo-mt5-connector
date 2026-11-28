//+------------------------------------------------------------------+
//|                                                    WebSocket.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAWebSocket: an RFC 6455 WebSocket client on MQL5 native sockets |
//| (SocketCreate, SocketConnect, SocketTlsHandshake, SocketSend,    |
//| SocketRead, SocketTlsSend, SocketTlsReadAvailable). No DLL.      |
//|                                                                  |
//| Requirements of the terminal:                                    |
//|  - MQL5 sockets work only in Expert Advisors and scripts, never  |
//|    in indicators.                                                |
//|  - The server host must be in Tools, Options, Expert Advisors,   |
//|    "Allow WebRequest for listed URL" (sockets use the same list).|
//|  - In the Strategy Tester and the optimizer Connect() is refused |
//|    unless OPENALGO_ALLOW_IN_TESTER is defined before the first   |
//|    include (the same guard as the REST requests).                |
//|                                                                  |
//| Protocol support: ws:// and wss:// URLs, opening handshake with  |
//| a random Sec-WebSocket-Key and a checked Sec-WebSocket-Accept    |
//| (SHA-1 and base64 through CryptEncode), masked client frames,    |
//| 7, 16 and 64 bit payload lengths, fragmented messages, ping and  |
//| pong, the closing handshake, several frames in one read and a    |
//| frame split across reads. No extensions or subprotocols.         |
//|                                                                  |
//| MQL5 is single threaded: nothing happens in the background.      |
//| Call Receive() (or ReceiveText()) and KeepAlive() regularly, for |
//| example from OnTimer. Connect() and Close() block for at most    |
//| their timeouts.                                                  |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_CORE_WEBSOCKET_MQH
#define OPENALGO_CORE_WEBSOCKET_MQH

#include "Json.mqh"
#include "Http.mqh"

#define OAWS_GUID                "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
#define OAWS_OP_CONTINUATION     0x0
#define OAWS_OP_TEXT             0x1
#define OAWS_OP_BINARY           0x2
#define OAWS_OP_CLOSE            0x8
#define OAWS_OP_PING             0x9
#define OAWS_OP_PONG             0xA
#define OAWS_READ_CHUNK          65536
#define OAWS_READ_ROUNDS         16      // socket reads per _ReadAvailable (at most 1 MB)
#define OAWS_RECEIVE_READS       8       // _ReadAvailable calls per Receive (at most 8 MB)
#define OAWS_MAX_HEADER          65536
#define OAWS_DEFAULT_MAX_MESSAGE 33554432

//--- Connection state of an OAWebSocket.
enum ENUM_OAWS_STATE
  {
   OAWS_NONE = 0,   // no connection
   OAWS_OPEN,       // the opening handshake succeeded: frames flow
   OAWS_CLOSING,    // Close() sent a close frame and waits for the reply
   OAWS_CLOSED      // the connection ended by itself (close frame or failure); call Reset()
  };

//+------------------------------------------------------------------+
//| Free helpers                                                     |
//+------------------------------------------------------------------+

//--- Base64 of data (CryptEncode CRYPT_BASE64), "" on failure.
string OAWsBase64(const uchar &data[])
  {
   uchar nokey[];
   uchar out[];
   ArrayResize(nokey, 0);
   if(ArraySize(data) == 0)
      return "";
   int n = CryptEncode(CRYPT_BASE64, data, nokey, out);
   if(n <= 0)
      return "";
   return CharArrayToString(out, 0, n);
  }

//--- Sec-WebSocket-Accept for a Sec-WebSocket-Key: base64(SHA-1(key + GUID)).
string OAWsAcceptKey(const string key)
  {
   uchar data[];
   uchar nokey[];
   uchar hash[];
   ArrayResize(nokey, 0);
   if(OAStringToUtf8(key + OAWS_GUID, data) <= 0)
      return "";
   if(CryptEncode(CRYPT_HASH_SHA1, data, nokey, hash) != 20)
      return "";
   return OAWsBase64(hash);
  }

//--- Splits a ws:// or wss:// URL. resource is the path plus "?query" ("/"
//--- when empty). On failure returns false with the error message that
//--- websocket-client raises for the same URL.
bool OAWsUrlSplit(const string url, bool &secure, string &host, int &port,
                  string &resource, string &error_message)
  {
   secure = false;
   host = "";
   port = 0;
   resource = "/";
   error_message = "";
   string u = url;
   StringTrimLeft(u);
   StringTrimRight(u);
   int sep = StringFind(u, "://");
   if(sep <= 0)
     {
      error_message = "url is invalid";
      return false;
     }
   string scheme = StringSubstr(u, 0, sep);
   StringToLower(scheme);
   string http_url = "";
   if(scheme == "ws")
      http_url = "http" + StringSubstr(u, sep);
   else
      if(scheme == "wss")
        {
         secure = true;
         http_url = "https" + StringSubstr(u, sep);
        }
      else
        {
         error_message = "scheme " + scheme + " is invalid";
         return false;
        }
   string http_scheme = "";
   return OAUrlSplit(http_url, http_scheme, host, port, resource, error_message);
  }

//+------------------------------------------------------------------+
//| OAWebSocket                                                      |
//+------------------------------------------------------------------+
//| Typical use:                                                     |
//|    OAWebSocket ws;                                               |
//|    if(!ws.Connect("ws://127.0.0.1:8765", 5000))                  |
//|       Print(ws.ErrorType(), ": ", ws.LastError());               |
//|    ws.SendText("{\"action\":\"ping\"}");                         |
//|    //--- later, from OnTimer:                                    |
//|    string text;                                                  |
//|    int r;                                                        |
//|    while((r = ws.ReceiveText(text)) > 0)                         |
//|       Print(text);                                               |
//|    if(r < 0 || !ws.KeepAlive(20000, 10000))                      |
//|       Print("closed: ", ws.CloseCode(), " ", ws.LastError());    |
//|    ws.Close();                                                   |
//+------------------------------------------------------------------+
class OAWebSocket
  {
protected:
   int               m_socket;          // MQL5 socket handle or INVALID_HANDLE
   bool              m_tls;             // wss:// (TLS functions are used)
   ENUM_OAWS_STATE   m_state;
   ulong             m_generation;      // grows when the held connection changes
   string            m_url;
   string            m_host;
   int               m_port;
   //--- outcome
   string            m_error;           // last failure text
   string            m_error_type;      // websocket-client style exception name
   bool              m_close_received;  // the server sent a close frame
   bool              m_close_sent;      // a close frame was sent
   int               m_close_code;      // code of the received close frame, -1 when none
   string            m_close_reason;
   //--- receive buffer: unread bytes are m_rx[m_rx_start .. m_rx_end)
   uchar             m_rx[];
   int               m_rx_start;
   int               m_rx_end;
   //--- fragmented message in progress
   uchar             m_frag[];
   int               m_frag_len;
   int               m_frag_opcode;     // -1 when none
   int               m_max_message;
   //--- keepalive (GetTickCount64 values)
   ulong             m_opened_at;
   ulong             m_last_ping_at;    // when KeepAlive last sent a ping (or the open time)
   ulong             m_ping_sent_at;    // 0 when no ping was sent
   ulong             m_pong_at;         // 0 when no pong arrived
   ulong             m_last_recv_at;
   //--- masking keys and Sec-WebSocket-Key
   uchar             m_rng_pool[];
   ulong             m_rng_counter;

   void              _RandomBytes(uchar &out[], const int count);
   //--- every byte that leaves goes through here (virtual: the self-test
   //--- captures the frames without a socket)
   virtual bool      _SendRaw(const uchar &data[], const int count);
   bool              _SendFrame(const int opcode, const uchar &payload[], const int start, const int count);
   bool              _SendClose(const int code, const string reason);
   int               _ReadAvailable(void);
   void              _Append(const uchar &chunk[], const int count);
   int               _FindHeaderEnd(const int from) const;
   int               _ParseFrame(uchar &message[], int &opcode);
   int               _Fail(const string error_type, const string message, const int close_code = 0);
   bool              _ConnectFailed(const string error_type, const string message);
   void              _Release(void);
   void              _ResetBuffers(void);
   string            _SocketError(const int err) const;

public:
                     OAWebSocket(void);
                    ~OAWebSocket(void);

   //--- Opens url (ws://host[:port]/path or wss://...) and performs the
   //--- opening handshake. Blocks for at most timeout_ms (TCP connect, TLS
   //--- and handshake). extra_headers: more request headers, each ending in
   //--- "\r\n". Any previous connection is dropped first. False on failure:
   //--- see ErrorType() and LastError(); the state is then OAWS_NONE.
   bool              Connect(const string url, const int timeout_ms = 5000, const string extra_headers = "");
   //--- Sends a close frame, waits up to wait_ms for the server's close frame
   //--- (data that arrives meanwhile is dropped) and releases the socket. True
   //--- when the closing handshake completed. The state is then OAWS_NONE.
   bool              Close(const int code = 1000, const string reason = "", const int wait_ms = 1000);
   //--- Releases the socket at once, without a close frame.
   void              Abort(void);
   //--- After the connection ended by itself (OAWS_CLOSED): forget it.
   void              Reset(void);

   //--- state
   ENUM_OAWS_STATE   State(void) const { return m_state; }
   bool              IsOpen(void) const { return m_state == OAWS_OPEN; }
   bool              IsSecure(void) const { return m_tls; }
   string            Url(void) const { return m_url; }
   string            Host(void) const { return m_host; }
   int               Port(void) const { return m_port; }
   ulong             Generation(void) const { return m_generation; }
   //--- outcome of a failure or of the server's close frame
   string            LastError(void) const { return m_error; }
   string            ErrorType(void) const { return m_error_type; }
   bool              CloseReceived(void) const { return m_close_received; }
   int               CloseCode(void) const { return m_close_code; }
   string            CloseReason(void) const { return m_close_reason; }
   //--- GetTickCount64() of the last received frame and pong (0: none)
   ulong             LastReceiveTime(void) const { return m_last_recv_at; }
   ulong             LastPongTime(void) const { return m_pong_at; }
   //--- Largest accepted message in bytes (default 32 MB); a larger one
   //--- fails the connection with close code 1009.
   void              SetMaxMessageSize(const int bytes) { m_max_message = (bytes > 0) ? bytes : OAWS_DEFAULT_MAX_MESSAGE; }

   //--- traffic
   //--- Sends one text message (UTF-8). False when not open or on failure.
   bool              SendText(const string text);
   //--- Sends one binary message: count bytes of data (-1: all).
   bool              SendBinary(const uchar &data[], const int count = -1);
   //--- Sends a ping frame (payload up to 125 bytes).
   bool              Ping(const string payload = "");
   //--- Reads what the socket has without waiting, answers pings and the
   //--- server's close frame, and returns the next complete data message.
   //--- Returns 1 with message and opcode (OAWS_OP_TEXT or OAWS_OP_BINARY)
   //--- set, 0 when no complete message is available yet, -1 when the
   //--- connection has ended (state OAWS_CLOSED: see CloseReceived(),
   //--- CloseCode(), LastError()) or there is none.
   int               Receive(uchar &message[], int &opcode);
   //--- Receive() with the message decoded as UTF-8 text (binary too).
   int               ReceiveText(string &text);
   //--- Sends a ping every ping_interval_ms and fails the connection with
   //--- "ping/pong timed out" when no pong follows within ping_timeout_ms
   //--- (0 disables either). Returns false when the connection has ended.
   bool              KeepAlive(const int ping_interval_ms, const int ping_timeout_ms);
  };

//+------------------------------------------------------------------+
//| Construction                                                     |
//+------------------------------------------------------------------+
OAWebSocket::OAWebSocket(void)
  {
   m_socket = INVALID_HANDLE;
   m_tls = false;
   m_state = OAWS_NONE;
   m_generation = 0;
   m_url = "";
   m_host = "";
   m_port = 0;
   m_error = "";
   m_error_type = "";
   m_close_received = false;
   m_close_sent = false;
   m_close_code = -1;
   m_close_reason = "";
   m_rx_start = 0;
   m_rx_end = 0;
   m_frag_len = 0;
   m_frag_opcode = -1;
   m_max_message = OAWS_DEFAULT_MAX_MESSAGE;
   m_opened_at = 0;
   m_last_ping_at = 0;
   m_ping_sent_at = 0;
   m_pong_at = 0;
   m_last_recv_at = 0;
   m_rng_counter = 0;
  }

OAWebSocket::~OAWebSocket(void)
  {
   _Release();
  }

//+------------------------------------------------------------------+
//| Internals                                                        |
//+------------------------------------------------------------------+
//--- Unpredictable bytes: SHA-256 over a running pool, the microsecond
//--- clock and a counter. MathRand() is not used, so the program's own
//--- random sequence is not disturbed.
void OAWebSocket::_RandomBytes(uchar &out[], const int count)
  {
   ArrayResize(out, count);
   uchar nokey[];
   ArrayResize(nokey, 0);
   int got = 0;
   while(got < count)
     {
      m_rng_counter++;
      string seed = StringFormat("%I64u|%I64u|%I64u|%I64d|%d", GetMicrosecondCount(), GetTickCount64(),
                                 m_rng_counter, (long)TimeLocal(), m_socket);
      uchar src[];
      int n = OAStringToUtf8(seed, src);
      int p = ArraySize(m_rng_pool);
      if(p > 0)
        {
         ArrayResize(src, n + p);
         ArrayCopy(src, m_rng_pool, n, 0, p);
        }
      uchar hash[];
      if(CryptEncode(CRYPT_HASH_SHA256, src, nokey, hash) != 32)
        {
         //--- not expected; still never a constant key
         ArrayResize(hash, 32);
         ulong t = GetMicrosecondCount() ^ (m_rng_counter * 0x9E3779B97F4A7C15);
         for(int i = 0; i < 32; i++)
           {
            t ^= (t << 13);
            t ^= (t >> 7);
            t ^= (t << 17);
            hash[i] = (uchar)(t & 0xFF);
           }
        }
      ArrayResize(m_rng_pool, 32);
      ArrayCopy(m_rng_pool, hash, 0, 0, 32);
      int take = MathMin(32, count - got);
      ArrayCopy(out, hash, got, 0, take);
      got += take;
     }
  }

string OAWebSocket::_SocketError(const int err) const
  {
   switch(err)
     {
      case 5270:
         return "invalid socket handle (MQL5 error 5270)";
      case 5271:
         return "too many open sockets (MQL5 error 5271, the limit is 128)";
      case 5272:
         return "cannot connect to the remote host (MQL5 error 5272)";
      case 5273:
         return "socket send/receive error (MQL5 error 5273)";
      case 5274:
         return "TLS handshake failed (MQL5 error 5274)";
      case 5275:
         return "no TLS certificate (MQL5 error 5275)";
      default:
         break;
     }
   return "MQL5 error " + IntegerToString(err);
  }

void OAWebSocket::_Release(void)
  {
   if(m_socket != INVALID_HANDLE)
     {
      SocketClose(m_socket);
      m_socket = INVALID_HANDLE;
     }
  }

void OAWebSocket::_ResetBuffers(void)
  {
   m_rx_start = 0;
   m_rx_end = 0;
   if(ArraySize(m_rx) > 4 * OAWS_READ_CHUNK)
      ArrayFree(m_rx);
   m_frag_len = 0;
   m_frag_opcode = -1;
   ArrayFree(m_frag);
  }

//--- Fails the connection: optional close frame, socket released, state
//--- OAWS_CLOSED. Returns -1 (the Receive result).
int OAWebSocket::_Fail(const string error_type, const string message, const int close_code)
  {
   if(close_code > 0 && m_socket != INVALID_HANDLE && m_state == OAWS_OPEN && !m_close_sent)
     {
      if(_SendClose(close_code, ""))
         m_close_sent = true;
     }
   m_error_type = error_type;
   m_error = message;
   _Release();
   m_frag_len = 0;
   m_frag_opcode = -1;
   m_state = OAWS_CLOSED;
   return -1;
  }

bool OAWebSocket::_ConnectFailed(const string error_type, const string message)
  {
   m_error_type = error_type;
   m_error = message;
   _Release();
   _ResetBuffers();
   m_state = OAWS_NONE;
   return false;
  }

//--- Writes count bytes of data, looping over partial writes. Sets m_error
//--- on failure (the caller decides what the failure means).
bool OAWebSocket::_SendRaw(const uchar &data[], const int count)
  {
   if(m_socket == INVALID_HANDLE)
     {
      m_error = "socket is already closed.";
      return false;
     }
   if(count <= 0)
      return true;
   int sent = 0;
   uchar part[];
   while(sent < count)
     {
      int n = 0;
      ResetLastError();
      if(sent == 0)
         n = m_tls ? SocketTlsSend(m_socket, data, (uint)count) : SocketSend(m_socket, data, (uint)count);
      else
        {
         int rest = count - sent;
         ArrayResize(part, rest);
         ArrayCopy(part, data, 0, sent, rest);
         n = m_tls ? SocketTlsSend(m_socket, part, (uint)rest) : SocketSend(m_socket, part, (uint)rest);
        }
      if(n <= 0)
        {
         m_error = "send failed: " + _SocketError(GetLastError());
         return false;
        }
      sent += n;
     }
   return true;
  }

//--- One masked frame with FIN set.
bool OAWebSocket::_SendFrame(const int opcode, const uchar &payload[], const int start, const int count)
  {
   int len = (count > 0) ? count : 0;
   int hdr = 2 + ((len > 65535) ? 8 : ((len > 125) ? 2 : 0)) + 4;
   uchar frame[];
   ArrayResize(frame, hdr + len);
   frame[0] = (uchar)(0x80 | (opcode & 0x0F));
   int pos = 2;
   if(len <= 125)
      frame[1] = (uchar)(0x80 | len);
   else
      if(len <= 65535)
        {
         frame[1] = (uchar)(0x80 | 126);
         frame[2] = (uchar)((len >> 8) & 0xFF);
         frame[3] = (uchar)(len & 0xFF);
         pos = 4;
        }
      else
        {
         frame[1] = (uchar)(0x80 | 127);
         ulong big = (ulong)len;
         for(int i = 0; i < 8; i++)
            frame[2 + i] = (uchar)((big >> (8 * (7 - i))) & 0xFF);
         pos = 10;
        }
   uchar mask[];
   _RandomBytes(mask, 4);
   for(int k = 0; k < 4; k++)
      frame[pos + k] = mask[k];
   pos += 4;
   for(int j = 0; j < len; j++)
      frame[pos + j] = (uchar)(payload[start + j] ^ mask[j & 3]);
   return _SendRaw(frame, hdr + len);
  }

bool OAWebSocket::_SendClose(const int code, const string reason)
  {
   uchar body[];
   uchar text[];
   int tn = OAStringToUtf8(reason, text);
   if(tn > 123)
      tn = 123;
   int n = 0;
   if(code > 0)
     {
      n = 2 + tn;
      ArrayResize(body, n);
      body[0] = (uchar)((code >> 8) & 0xFF);
      body[1] = (uchar)(code & 0xFF);
      if(tn > 0)
         ArrayCopy(body, text, 2, 0, tn);
     }
   else
      ArrayResize(body, 0);
   return _SendFrame(OAWS_OP_CLOSE, body, 0, n);
  }

void OAWebSocket::_Append(const uchar &chunk[], const int count)
  {
   if(count <= 0)
      return;
   int used = m_rx_end - m_rx_start;
   if(used == 0)
     {
      m_rx_start = 0;
      m_rx_end = 0;
     }
   else
      if(m_rx_start > 0 && (m_rx_start >= OAWS_READ_CHUNK || m_rx_end + count > ArraySize(m_rx)))
        {
         //--- move the unread bytes to the front (through a copy: the
         //--- ranges may overlap)
         uchar tmp[];
         ArrayResize(tmp, used);
         ArrayCopy(tmp, m_rx, 0, m_rx_start, used);
         ArrayCopy(m_rx, tmp, 0, 0, used);
         m_rx_start = 0;
         m_rx_end = used;
        }
   if(m_rx_end + count > ArraySize(m_rx))
      ArrayResize(m_rx, m_rx_end + count, OAWS_READ_CHUNK);
   ArrayCopy(m_rx, chunk, m_rx_end, 0, count);
   m_rx_end += count;
  }

//--- Reads whatever the socket has, without waiting. Returns the byte
//--- count (0: nothing), or -1 after failing the connection.
int OAWebSocket::_ReadAvailable(void)
  {
   if(m_socket == INVALID_HANDLE)
      return -1;
   uchar chunk[];
   int total = 0;
   for(int round = 0; round < OAWS_READ_ROUNDS; round++)
     {
      int n = 0;
      int wanted = OAWS_READ_CHUNK;
      //--- the read functions size a dynamic array themselves ("increased
      //--- by the number of read bytes"): start each read from an empty one,
      //--- so the bytes are at index 0 whichever way that is meant
      ArrayFree(chunk);
      ResetLastError();
      if(m_tls)
         //--- decrypted bytes; SocketIsReadable would count raw TLS bytes
         n = SocketTlsReadAvailable(m_socket, chunk, OAWS_READ_CHUNK);
      else
        {
         uint ready = SocketIsReadable(m_socket);
         if(ready == 0)
            break;
         wanted = (int)MathMin(ready, (uint)OAWS_READ_CHUNK);
         n = SocketRead(m_socket, chunk, (uint)wanted, 10);
        }
      if(n < 0)
        {
         int err = GetLastError();
         return _Fail("WebSocketConnectionClosedException",
                      "Connection to remote host was lost. (" + _SocketError(err) + ")");
        }
      if(n > ArraySize(chunk))
         n = ArraySize(chunk);
      if(n == 0)
         break;
      _Append(chunk, n);
      total += n;
      if(n < wanted)
         break;
     }
   if(total == 0 && !SocketIsConnected(m_socket))
      return _Fail("WebSocketConnectionClosedException", "Connection to remote host was lost.");
   return total;
  }

//--- Index just past "\r\n\r\n" in the unread bytes (searching from from),
//--- or -1.
int OAWebSocket::_FindHeaderEnd(const int from) const
  {
   int start = MathMax(from, m_rx_start);
   for(int i = start; i + 3 < m_rx_end; i++)
      if(m_rx[i] == '\r' && m_rx[i + 1] == '\n' && m_rx[i + 2] == '\r' && m_rx[i + 3] == '\n')
         return i + 4;
   return -1;
  }

//--- Consumes frames from the receive buffer. Control frames are handled
//--- here. Returns 1 with a complete data message, 0 when more bytes are
//--- needed, -1 when the connection ended.
int OAWebSocket::_ParseFrame(uchar &message[], int &opcode)
  {
   while(true)
     {
      int avail = m_rx_end - m_rx_start;
      if(avail < 2)
         return 0;
      int s = m_rx_start;
      int b0 = m_rx[s];
      int b1 = m_rx[s + 1];
      bool fin = ((b0 & 0x80) != 0);
      int rsv = (b0 & 0x70);
      int op = (b0 & 0x0F);
      bool masked = ((b1 & 0x80) != 0);
      long len = (long)(b1 & 0x7F);
      int hdr = 2;
      if(len == 126)
        {
         if(avail < 4)
            return 0;
         len = ((long)m_rx[s + 2] << 8) | (long)m_rx[s + 3];
         hdr = 4;
        }
      else
         if(len == 127)
           {
            if(avail < 10)
               return 0;
            ulong v = 0;
            for(int i = 0; i < 8; i++)
               v = (v << 8) | (ulong)m_rx[s + 2 + i];
            if(v > (ulong)m_max_message)
               return _Fail("WebSocketPayloadException", "message too big", 1009);
            len = (long)v;
            hdr = 10;
           }
      if(rsv != 0)
         return _Fail("WebSocketProtocolException", "rsv is not implemented, yet", 1002);
      bool control = ((op & 0x08) != 0);
      if(control)
        {
         if(op != OAWS_OP_CLOSE && op != OAWS_OP_PING && op != OAWS_OP_PONG)
            return _Fail("WebSocketProtocolException", "Invalid opcode " + IntegerToString(op), 1002);
         if(!fin)
            return _Fail("WebSocketProtocolException", "Fragmented control frame", 1002);
         if(len > 125)
            return _Fail("WebSocketProtocolException", "Invalid control frame length", 1002);
        }
      else
        {
         if(op != OAWS_OP_CONTINUATION && op != OAWS_OP_TEXT && op != OAWS_OP_BINARY)
            return _Fail("WebSocketProtocolException", "Invalid opcode " + IntegerToString(op), 1002);
         if(len > (long)m_max_message)
            return _Fail("WebSocketPayloadException", "message too big", 1009);
        }
      if(masked)
         hdr += 4;
      if((long)avail < (long)hdr + len)
         return 0;
      int plen = (int)len;
      int pstart = s + hdr;
      if(masked)
        {
         //--- servers must not mask; accepted anyway, like websocket-client
         int mk = pstart - 4;
         for(int j = 0; j < plen; j++)
            m_rx[pstart + j] = (uchar)(m_rx[pstart + j] ^ m_rx[mk + (j & 3)]);
        }
      m_rx_start = pstart + plen;
      m_last_recv_at = GetTickCount64();

      if(control)
        {
         if(op == OAWS_OP_PING)
           {
            if(m_state == OAWS_OPEN && !_SendFrame(OAWS_OP_PONG, m_rx, pstart, plen))
               return _Fail("WebSocketConnectionClosedException", "Connection to remote host was lost. (" + m_error + ")");
            continue;
           }
         if(op == OAWS_OP_PONG)
           {
            m_pong_at = m_last_recv_at;
            continue;
           }
         //--- close frame
         m_close_received = true;
         m_close_code = -1;
         m_close_reason = "";
         if(plen >= 2)
           {
            m_close_code = ((int)m_rx[pstart] << 8) | (int)m_rx[pstart + 1];
            if(plen > 2)
               m_close_reason = OAUtf8ToString(m_rx, pstart + 2, plen - 2);
           }
         if(m_state == OAWS_OPEN && !m_close_sent)
           {
            //--- echo the status code, as RFC 6455 section 5.5.1 suggests
            if(_SendClose((m_close_code >= 1000 && m_close_code != 1005 && m_close_code != 1006 &&
                           m_close_code != 1015) ? m_close_code : 0, ""))
               m_close_sent = true;
           }
         _Release();
         m_frag_len = 0;
         m_frag_opcode = -1;
         m_state = OAWS_CLOSED;
         return -1;
        }

      if(op == OAWS_OP_CONTINUATION)
        {
         if(m_frag_opcode < 0)
            return _Fail("WebSocketProtocolException", "Illegal frame", 1002);
         if((long)m_frag_len + (long)plen > (long)m_max_message)
            return _Fail("WebSocketPayloadException", "message too big", 1009);
         if(plen > 0)
           {
            if(m_frag_len + plen > ArraySize(m_frag))
               ArrayResize(m_frag, m_frag_len + plen, OAWS_READ_CHUNK);
            ArrayCopy(m_frag, m_rx, m_frag_len, pstart, plen);
            m_frag_len += plen;
           }
         if(!fin)
            continue;
         ArrayResize(message, m_frag_len);
         if(m_frag_len > 0)
            ArrayCopy(message, m_frag, 0, 0, m_frag_len);
         opcode = m_frag_opcode;
         m_frag_len = 0;
         m_frag_opcode = -1;
         if(ArraySize(m_frag) > 4 * OAWS_READ_CHUNK)
            ArrayFree(m_frag);
         return 1;
        }

      //--- text or binary
      if(m_frag_opcode >= 0)
         return _Fail("WebSocketProtocolException", "Illegal frame", 1002);
      if(!fin)
        {
         m_frag_opcode = op;
         m_frag_len = 0;
         if(plen > 0)
           {
            ArrayResize(m_frag, plen, OAWS_READ_CHUNK);
            ArrayCopy(m_frag, m_rx, 0, pstart, plen);
            m_frag_len = plen;
           }
         continue;
        }
      ArrayResize(message, plen);
      if(plen > 0)
         ArrayCopy(message, m_rx, 0, pstart, plen);
      opcode = op;
      return 1;
     }
   return 0;
  }

//+------------------------------------------------------------------+
//| Connect                                                          |
//+------------------------------------------------------------------+
bool OAWebSocket::Connect(const string url, const int timeout_ms, const string extra_headers)
  {
   Abort();
   m_error = "";
   m_error_type = "";
   m_close_received = false;
   m_close_sent = false;
   m_close_code = -1;
   m_close_reason = "";
   _ResetBuffers();
   m_url = url;
   m_host = "";
   m_port = 0;
   m_tls = false;
   int timeout = (timeout_ms > 0) ? timeout_ms : 5000;

#ifndef OPENALGO_ALLOW_IN_TESTER
   if(MQLInfoInteger(MQL_TESTER) || MQLInfoInteger(MQL_OPTIMIZATION))
      return _ConnectFailed("PermissionError",
                            "OpenAlgo WebSocket connections are disabled in the Strategy Tester and optimizer, so a "
                            "backtest never reaches a live account. #define OPENALGO_ALLOW_IN_TESTER before including "
                            "OpenAlgo to allow them.");
#endif
   if((ENUM_PROGRAM_TYPE)MQLInfoInteger(MQL_PROGRAM_TYPE) == PROGRAM_INDICATOR)
      return _ConnectFailed("PermissionError",
                            "MQL5 sockets cannot be used from an indicator. Run the OpenAlgo WebSocket feed from an "
                            "Expert Advisor or a script.");

   //--- URL
   bool secure = false;
   string host = "";
   string resource = "/";
   string url_error = "";
   int port = 0;
   if(!OAWsUrlSplit(url, secure, host, port, resource, url_error))
      return _ConnectFailed("ValueError", url_error);
   m_tls = secure;
   m_host = host;
   m_port = port;
   //--- one deadline for the whole opening (TCP, TLS and handshake), like
   //--- Python's connect() wait
   ulong deadline = GetTickCount64() + (ulong)timeout;

   //--- TCP
   ResetLastError();
   int handle = SocketCreate();
   if(handle == INVALID_HANDLE)
      return _ConnectFailed("ConnectionError", "Could not create a socket: " + _SocketError(GetLastError()));
   m_socket = handle;
   ResetLastError();
   if(!SocketConnect(handle, host, (uint)port, (uint)timeout))
     {
      int err = GetLastError();
      if(err == ERR_FUNCTION_NOT_ALLOWED)
         return _ConnectFailed("PermissionError",
                               "Socket connections to " + host + " are not allowed. In MetaTrader 5 open Tools, "
                               "Options, Expert Advisors, tick \"Allow WebRequest for listed URL\" and add " + host +
                               " to the list (MQL5 sockets use the same list).");
      return _ConnectFailed("ConnectionError", StringFormat("Could not connect to %s:%d: %s", host, port,
                                                            _SocketError(err)));
     }
   SocketTimeouts(handle, (uint)timeout, (uint)timeout);

   //--- TLS (MetaTrader may already have negotiated it for port 443)
   if(m_tls)
     {
      string subject = "";
      string issuer = "";
      string serial = "";
      string thumbprint = "";
      datetime expiration = 0;
      if(!SocketTlsCertificate(handle, subject, issuer, serial, thumbprint, expiration))
        {
         ResetLastError();
         if(!SocketTlsHandshake(handle, host))
            return _ConnectFailed("SSLError", StringFormat("TLS handshake with %s:%d failed: %s", host, port,
                                                           _SocketError(GetLastError())));
        }
     }

   //--- opening handshake
   uchar raw_key[];
   _RandomBytes(raw_key, 16);
   string key = OAWsBase64(raw_key);
   string packed = (StringFind(host, ":") >= 0) ? "[" + host + "]" : host;
   string hostport = (port == 80 || port == 443) ? packed : packed + ":" + IntegerToString(port);
   string request = "GET " + resource + " HTTP/1.1\r\n" +
                    "Upgrade: websocket\r\n" +
                    "Connection: Upgrade\r\n" +
                    "Host: " + hostport + "\r\n" +
                    "Origin: " + (m_tls ? "https://" : "http://") + hostport + "\r\n" +
                    "Sec-WebSocket-Key: " + key + "\r\n" +
                    "Sec-WebSocket-Version: 13\r\n" +
                    "User-Agent: " + OAHttpUserAgent() + "\r\n";
   string extra = extra_headers;
   int el = StringLen(extra);
   if(el > 0 && (el < 2 || StringSubstr(extra, el - 2) != "\r\n"))
      extra += "\r\n";
   request += extra + "\r\n";
   uchar req_bytes[];
   int req_len = OAStringToUtf8(request, req_bytes);
   if(!_SendRaw(req_bytes, req_len))
      return _ConnectFailed("WebSocketConnectionClosedException", "Connection to remote host was lost. (" + m_error + ")");

   int header_end = -1;
   int scan_from = 0;
   while(true)
     {
      int n = _ReadAvailable();
      if(n < 0)
         return _ConnectFailed(m_error_type, m_error);
      header_end = _FindHeaderEnd(scan_from);
      if(header_end >= 0)
         break;
      if(m_rx_end - m_rx_start > OAWS_MAX_HEADER)
         return _ConnectFailed("WebSocketException", "The handshake response header is too large");
      scan_from = MathMax(m_rx_start, m_rx_end - 3);
      if(GetTickCount64() >= deadline)
         return _ConnectFailed("WebSocketTimeoutException", "Handshake timed out");
      if(IsStopped())
         return _ConnectFailed("WebSocketException", "The program is stopping");
      if(n == 0)
         Sleep(5);
     }

   string head = OAUtf8ToString(m_rx, m_rx_start, header_end - m_rx_start);
   m_rx_start = header_end;
   string lines[];
   int count = StringSplit(head, '\n', lines);
   if(count < 1)
      return _ConnectFailed("WebSocketException", "Invalid WebSocket Header");
   string status_line = lines[0];
   StringTrimRight(status_line);
   //--- "HTTP/1.1 101 Switching Protocols"
   int sp1 = StringFind(status_line, " ");
   int status = 0;
   string status_text = "";
   if(sp1 > 0)
     {
      string rest = StringSubstr(status_line, sp1 + 1);
      int sp2 = StringFind(rest, " ");
      string code_text = (sp2 >= 0) ? StringSubstr(rest, 0, sp2) : rest;
      status_text = (sp2 >= 0) ? StringSubstr(rest, sp2 + 1) : "";
      status = (int)StringToInteger(code_text);
     }
   if(status != 101)
      return _ConnectFailed("WebSocketBadStatusException",
                            "Handshake status " + IntegerToString(status) + " " + status_text);
   string upgrade = "";
   string connection = "";
   string accept = "";
   for(int i = 1; i < count; i++)
     {
      string line = lines[i];
      StringTrimRight(line);
      int colon = StringFind(line, ":");
      if(colon <= 0)
         continue;
      string name = StringSubstr(line, 0, colon);
      string value = StringSubstr(line, colon + 1);
      StringTrimLeft(name);
      StringTrimRight(name);
      StringTrimLeft(value);
      StringTrimRight(value);
      StringToLower(name);
      if(name == "upgrade")
         upgrade = (upgrade == "") ? value : upgrade + "," + value;
      else
         if(name == "connection")
            connection = (connection == "") ? value : connection + "," + value;
         else
            if(name == "sec-websocket-accept")
               accept = value;
     }
   //--- the token lists must name "websocket" and "upgrade" (as websocket-client checks)
   bool upgrade_ok = false;
   bool connection_ok = false;
   string tokens[];
   int tn = StringSplit(upgrade, ',', tokens);
   for(int t = 0; t < tn; t++)
     {
      string tok = tokens[t];
      StringTrimLeft(tok);
      StringTrimRight(tok);
      StringToLower(tok);
      if(tok == "websocket")
         upgrade_ok = true;
     }
   tn = StringSplit(connection, ',', tokens);
   for(int c = 0; c < tn; c++)
     {
      string tok = tokens[c];
      StringTrimLeft(tok);
      StringTrimRight(tok);
      StringToLower(tok);
      if(tok == "upgrade")
         connection_ok = true;
     }
   string expected = OAWsAcceptKey(key);
   string got = accept;
   StringToLower(expected);
   StringToLower(got);
   if(!upgrade_ok || !connection_ok || expected == "" || got != expected)
      return _ConnectFailed("WebSocketException", "Invalid WebSocket Header");

   //--- open; bytes after the header (if any) are already frames
   ulong now = GetTickCount64();
   m_state = OAWS_OPEN;
   m_generation++;
   m_opened_at = now;
   m_last_ping_at = now;
   m_ping_sent_at = 0;
   m_pong_at = 0;
   m_last_recv_at = now;
   return true;
  }

//+------------------------------------------------------------------+
//| Close / Abort / Reset                                            |
//+------------------------------------------------------------------+
bool OAWebSocket::Close(const int code, const string reason, const int wait_ms)
  {
   if(m_state == OAWS_NONE && m_socket == INVALID_HANDLE)
      return true;
   bool clean = false;
   if(m_state == OAWS_OPEN)
     {
      if(_SendClose(code, reason))
        {
         m_close_sent = true;
         m_state = OAWS_CLOSING;
         if(wait_ms > 0)
           {
            ulong deadline = GetTickCount64() + (ulong)wait_ms;
            uchar msg[];
            int op = 0;
            while(m_state == OAWS_CLOSING)
              {
               int r = Receive(msg, op);
               if(r > 0)
                  continue;
               if(r < 0)
                  break;
               if(GetTickCount64() >= deadline || IsStopped())
                  break;
               Sleep(5);
              }
           }
         clean = m_close_received;
        }
     }
   _Release();
   _ResetBuffers();
   m_state = OAWS_NONE;
   m_generation++;
   return clean;
  }

void OAWebSocket::Abort(void)
  {
   if(m_socket == INVALID_HANDLE && m_state == OAWS_NONE)
      return;
   _Release();
   _ResetBuffers();
   m_state = OAWS_NONE;
   m_generation++;
  }

void OAWebSocket::Reset(void)
  {
   if(m_state != OAWS_CLOSED)
      return;
   _Release();
   _ResetBuffers();
   m_state = OAWS_NONE;
   m_generation++;
  }

//+------------------------------------------------------------------+
//| Traffic                                                          |
//+------------------------------------------------------------------+
bool OAWebSocket::SendText(const string text)
  {
   if(m_state != OAWS_OPEN)
     {
      m_error = "socket is already closed.";
      return false;
     }
   uchar bytes[];
   int n = OAStringToUtf8(text, bytes);
   if(!_SendFrame(OAWS_OP_TEXT, bytes, 0, n))
     {
      _Fail("WebSocketConnectionClosedException", "Connection to remote host was lost. (" + m_error + ")");
      return false;
     }
   return true;
  }

bool OAWebSocket::SendBinary(const uchar &data[], const int count)
  {
   if(m_state != OAWS_OPEN)
     {
      m_error = "socket is already closed.";
      return false;
     }
   int n = (count < 0 || count > ArraySize(data)) ? ArraySize(data) : count;
   if(!_SendFrame(OAWS_OP_BINARY, data, 0, n))
     {
      _Fail("WebSocketConnectionClosedException", "Connection to remote host was lost. (" + m_error + ")");
      return false;
     }
   return true;
  }

bool OAWebSocket::Ping(const string payload)
  {
   if(m_state != OAWS_OPEN)
     {
      m_error = "socket is already closed.";
      return false;
     }
   uchar bytes[];
   int n = OAStringToUtf8(payload, bytes);
   if(n > 125)
      n = 125;
   if(!_SendFrame(OAWS_OP_PING, bytes, 0, n))
     {
      _Fail("WebSocketConnectionClosedException", "Connection to remote host was lost. (" + m_error + ")");
      return false;
     }
   m_ping_sent_at = GetTickCount64();
   return true;
  }

int OAWebSocket::Receive(uchar &message[], int &opcode)
  {
   opcode = -1;
   if(m_state != OAWS_OPEN && m_state != OAWS_CLOSING)
      return -1;
   //--- bounded: a stream of control frames (or a very large message) cannot
   //--- keep one call busy; what is left stays buffered for the next call
   for(int reads = 0; reads <= OAWS_RECEIVE_READS; reads++)
     {
      int r = _ParseFrame(message, opcode);
      if(r != 0)
         return r;
      if(m_state != OAWS_OPEN && m_state != OAWS_CLOSING)
         return -1;
      if(reads == OAWS_RECEIVE_READS)
         break;
      int n = _ReadAvailable();
      if(n < 0)
         return -1;
      if(n == 0)
         return 0;
     }
   return 0;
  }

int OAWebSocket::ReceiveText(string &text)
  {
   text = "";
   uchar message[];
   int opcode = -1;
   int r = Receive(message, opcode);
   if(r > 0)
      text = OAUtf8ToString(message, 0, ArraySize(message));
   return r;
  }

bool OAWebSocket::KeepAlive(const int ping_interval_ms, const int ping_timeout_ms)
  {
   if(m_state == OAWS_CLOSED)
      return false;
   if(m_state != OAWS_OPEN)
      return true;
   ulong now = GetTickCount64();
   //--- the same test as websocket-client: a pong must follow the last ping
   //--- within ping_timeout
   if(ping_timeout_ms > 0 && m_ping_sent_at > 0 && now - m_ping_sent_at > (ulong)ping_timeout_ms &&
      (m_pong_at < m_ping_sent_at || m_pong_at - m_ping_sent_at > (ulong)ping_timeout_ms))
     {
      _Fail("WebSocketTimeoutException", "ping/pong timed out", 0);
      return false;
     }
   if(ping_interval_ms > 0 && now - m_last_ping_at >= (ulong)ping_interval_ms)
     {
      m_last_ping_at = now;
      if(!Ping(""))
         return false;
     }
   return true;
  }

#endif // OPENALGO_CORE_WEBSOCKET_MQH
//+------------------------------------------------------------------+
