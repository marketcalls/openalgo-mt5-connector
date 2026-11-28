//+------------------------------------------------------------------+
//|                                                     WhatsApp.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OAWhatsAppAPI: mirrors the Python SDK WhatsAppAPI (whatsapp.py): |
//| whatsapp() sends a message through the paired WhatsApp device,   |
//| to yourself, one number, up to 5 numbers or a linked user.       |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_WHATSAPP_MQH
#define OPENALGO_WHATSAPP_MQH

// NOTE: Python's "to" is a string (one number) or a list (up to 5 numbers).
// MQL5 has no union type, so whatsapp() has two overloads: "to" as a string,
// and "to" as an OAJson (a JSON array of numbers; a JSON string acts like the
// string overload). The recipient is chosen exactly as Python chooses it:
// username, else a list in "to" ("phones"), else a non-blank string in "to"
// ("phone"), else "self": true.
// NOTE: Python whatsapp() forwards unknown **kwargs, but every field the
// server reads (self, username, phone, phones, message, image_path,
// document_path, caption, filename, wait_for_delivery) is already covered by
// the named parameters, so no extra parameters are offered.
// NOTE: Python sends a message, image, document, caption or filename that is
// not None (an empty string included); here "" means not passed and the field
// is omitted, per the design contract.
// NOTE: the Python docstring says multi-recipient sends are limited to 5 per
// minute server-side; the server applies only WHATSAPP_RATE_LIMIT (default
// 30 per minute) to /whatsapp/notify, as the docs say.
// NOTE: with wait_for_delivery a send that reached nobody comes back with
// HTTP 200 and "status":"error" (server). Python's _make_request turns that
// into error_type "api_error"; here the server body is returned as is, per
// the BaseAPI._post semantics of Core/Base.mqh.

#include "Core/Base.mqh"

#ifndef OA_PARENT_WHATSAPPAPI
#define OA_PARENT_WHATSAPPAPI OABase
#endif

//+------------------------------------------------------------------+
//| OAWhatsAppAPI                                                    |
//+------------------------------------------------------------------+
class OAWhatsAppAPI : public OA_PARENT_WHATSAPPAPI
  {
protected:
   //--- adds the fields after the recipient, in Python's key order, and posts
   OAJson           *_whatsapp_post(OAJson &payload, const string message, const string image,
                                    const string document, const string caption,
                                    const string filename, const bool wait_for_delivery);

public:
   //--- whatsapp(): send a WhatsApp message (text, image, document or any
   //--- combination) through the device paired on OpenAlgo's /whatsapp page.
   //--- message:  text body, at most 4096 characters ("" sends no text; then
   //---           image or document is needed).
   //--- to:       one E.164 digit string, e.g. "919876543210" ("" or blank
   //---           sends to yourself, the paired device's own number).
   //--- username: OpenAlgo username linked to WhatsApp; wins over "to".
   //--- image:    server-local path of an image (inside
   //---           WHATSAPP_ATTACHMENT_ROOTS); caption falls back to message.
   //--- document: server-local path of a document (PDF, CSV, ...).
   //--- caption:  image caption, or follow-up text for a document.
   //--- filename: display name of the document on the recipient's device.
   //--- wait_for_delivery: true (default) waits for WhatsApp and returns a
   //---           per-recipient report; false queues and returns at once.
   //--- POST /api/v1/whatsapp/notify  {"apikey":"...","self":true,
   //---   "message":"Build #482 finished in 1m 23s","wait_for_delivery":true}
   //--- Errors: 400 bad recipient, no message/image/document, message over
   //--- 4096 characters, or an attachment path outside the allowlist; 401
   //--- invalid API key; 404 username not linked; 409 WhatsApp not paired or
   //--- not connected; 429 rate limit.
   //--- Response (wait_for_delivery true):
   //---   {"status":"success","message":"Delivered to 2, failed 0",
   //---    "data":{"sent":["919876543210@s.whatsapp.net",
   //---    "919812345678@s.whatsapp.net"],"failed":[],"skipped":0}}
   //--- Response (wait_for_delivery false):
   //---   {"status":"success","message":"Queued for 1 recipient(s)","queued":1}
   //--- Examples:
   //---   client.whatsapp("Build #482 deployed");                // to yourself
   //---   client.whatsapp("Call me", "919876543210");            // one number
   //---   client.whatsapp("Report", "", "alice", "", "/srv/reports/day.pdf", "",
   //---                   "summary.pdf");                         // linked user
   OAJson           *whatsapp(const string message = "", const string to = "",
                               const string username = "", const string image = "",
                               const string document = "", const string caption = "",
                               const string filename = "", const bool wait_for_delivery = true);

   //--- whatsapp(message, to, ...): the same call with "to" as an OAJson: a
   //--- JSON array of up to 5 E.164 digit strings is sent as "phones" (a small
   //--- broadcast; numbers beyond 5 are dropped by the server). A JSON string
   //--- behaves like the string overload. The other parameters are as above.
   //--- POST /api/v1/whatsapp/notify  {"apikey":"...","phones":["919876543210",
   //---   "919812345678"],"image_path":"/srv/charts/nifty.png",
   //---   "caption":"NIFTY EOD chart","wait_for_delivery":true}
   //--- Example:
   //---   OAJson to; to.Append("919876543210").Append("919812345678");
   //---   client.whatsapp("Server maintenance in 10 minutes", to);
   OAJson           *whatsapp(const string message, OAJson &to, const string username = "",
                               const string image = "", const string document = "",
                               const string caption = "", const string filename = "",
                               const bool wait_for_delivery = true);
  };

//+------------------------------------------------------------------+
//| _whatsapp_post                                                   |
//+------------------------------------------------------------------+
OAJson *OAWhatsAppAPI::_whatsapp_post(OAJson &payload, const string message, const string image,
                                      const string document, const string caption,
                                      const string filename, const bool wait_for_delivery)
  {
   if(message != "")
      payload.SetString("message", message);
   if(image != "")
      payload.SetString("image_path", image);
   if(document != "")
      payload.SetString("document_path", document);
   if(caption != "")
      payload.SetString("caption", caption);
   if(filename != "")
      payload.SetString("filename", filename);
   payload.SetBool("wait_for_delivery", wait_for_delivery);
   return _post("whatsapp/notify", payload);
  }

//+------------------------------------------------------------------+
//| whatsapp: "to" as a string                                       |
//+------------------------------------------------------------------+
OAJson *OAWhatsAppAPI::whatsapp(const string message, const string to, const string username,
                                const string image, const string document, const string caption,
                                const string filename, const bool wait_for_delivery)
  {
   string blank = to;
   StringTrimLeft(blank);
   StringTrimRight(blank);
   OAJson payload;
   if(username != "")
      payload.SetString("username", username);
   else
      if(blank != "")
         payload.SetString("phone", to);
      else
         payload.SetBool("self", true);
   return _whatsapp_post(payload, message, image, document, caption, filename, wait_for_delivery);
  }

//+------------------------------------------------------------------+
//| whatsapp: "to" as an OAJson (array of numbers, or a string)      |
//+------------------------------------------------------------------+
OAJson *OAWhatsAppAPI::whatsapp(const string message, OAJson &to, const string username,
                                const string image, const string document, const string caption,
                                const string filename, const bool wait_for_delivery)
  {
   string blank = to.IsString() ? to.Str() : "";
   StringTrimLeft(blank);
   StringTrimRight(blank);
   OAJson payload;
   if(username != "")
      payload.SetString("username", username);
   else
      if(to.IsArray())
         payload.SetJson("phones", to);
      else
         if(blank != "")
            payload.SetString("phone", to.Str());
         else
            payload.SetBool("self", true);
   return _whatsapp_post(payload, message, image, document, caption, filename, wait_for_delivery);
  }

#endif // OPENALGO_WHATSAPP_MQH
//+------------------------------------------------------------------+
