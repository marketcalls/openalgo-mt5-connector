//+------------------------------------------------------------------+
//|                                                        Slack.mqh |
//|                                    Copyright 2024-2026, OpenAlgo |
//|                                          https://www.openalgo.in |
//+------------------------------------------------------------------+
//| OASlackAPI: mirrors the Python SDK SlackAPI (slack.py): slack()  |
//| posts a message to the Slack incoming webhook saved on           |
//| OpenAlgo's /slack page.                                          |
//|                                                                  |
//| Every method returns OAJson *: a pointer to the client-owned     |
//| last response. It is never NULL, must not be deleted, and is     |
//| overwritten by the next request. Keep a copy with                |
//|    OAJson keep; keep.Copy(r);                                    |
//|                                                                  |
//| MIT licensed.                                                    |
//+------------------------------------------------------------------+
#ifndef OPENALGO_SLACK_MQH
#define OPENALGO_SLACK_MQH

#include "Core/Base.mqh"

#ifndef OA_PARENT_SLACKAPI
#define OA_PARENT_SLACKAPI OABase
#endif

//+------------------------------------------------------------------+
//| OASlackAPI                                                       |
//+------------------------------------------------------------------+
class OASlackAPI : public OA_PARENT_SLACKAPI
  {
public:
   //--- slack(): post a message to your Slack channel through OpenAlgo.
   //--- Messages post only while Slack is switched on at OpenAlgo's /alerts
   //--- page. The SDK leaves the checks to the server, as Python does.
   //--- message: the text, at most 4000 characters. Slack bold (*text*)
   //---          works; the server escapes '&', '<' and '>', so send the
   //---          message as written, not escaped.
   //--- wait_for_delivery: false (default) queues the message and returns at
   //---          once; true posts it first and reports whether Slack
   //---          accepted it.
   //--- POST /api/v1/slack/notify  {"apikey":"...",
   //---   "message":"*NIFTY breakout* above 24,200","wait_for_delivery":false}
   //--- Errors (server JSON body with "code"): 400 missing, empty or too long
   //--- message; 401 "Invalid or missing API key"; 409 Slack switched off or
   //--- no webhook saved; 429 more than 30 requests a minute; 502 Slack
   //--- refused the message (wait_for_delivery); 503 too many messages waiting.
   //--- Response (queued, the default):
   //---   {"status":"success","message":"Notification queued."}
   //--- Response (wait_for_delivery true):
   //---   {"status":"success","message":"Message sent to Slack."}
   OAJson           *slack(const string message, const bool wait_for_delivery = false);
  };

//+------------------------------------------------------------------+
//| slack                                                            |
//+------------------------------------------------------------------+
OAJson *OASlackAPI::slack(const string message, const bool wait_for_delivery)
  {
   OAJson payload;
   payload.SetString("message", message);
   payload.SetBool("wait_for_delivery", wait_for_delivery);
   return _post("slack/notify", payload);
  }

#endif // OPENALGO_SLACK_MQH
//+------------------------------------------------------------------+
