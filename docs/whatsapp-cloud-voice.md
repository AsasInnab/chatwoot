# WhatsApp calling for the custom Chatwoot image

This integration uses Meta Cloud API signaling and browser WebRTC. Meta provides the recording and transcription. It runs independently of Chatwoot's paid calling, Captain and Twilio. No new database table, speech server or media gateway is required.

## Before enabling a number

- Use a direct WhatsApp Cloud API inbox. Check the [Calling API settings and eligibility](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/call-settings), business verification, country restrictions, messaging limit and phone number access for the app. Use the Cloud API signaling path with SIP off. A 360dialog, Twilio or WhatsApp app-only number cannot use this integration.
- Use an HTTPS dashboard with WebSockets, working Redis and Sidekiq workers consuming the critical and high queues. Confirm persistent Active Storage works on both the web and worker containers.
- In the Meta app, subscribe to the WhatsApp Business Account `calls` and `messages` fields. Check the existing Chatwoot webhook URL and verification token. Configure the matching app secret in the inbox's server configuration or Chatwoot's `WHATSAPP_APP_SECRET`. Signature checks use the raw request body. A webhook verification token and an app secret serve different purposes.
- Keep the existing Chatwoot voice integration disabled for that inbox. If already enabled, it retains priority.
- Confirm recording consent, announcement wording, access and retention with your organization. Private notes are visible to people with conversation access. Review downstream exports, webhooks, integrations, attachment links and backups before recording sensitive conversations.

## Configure the deployment

Build the feature branch with the same Dockerfile as the custom image. Run web and worker processes from that same build. Use a staging image first. The repository's custom tag workflow publishes a shared image tag, so keep the test build isolated from production.

Set these variables on both services. Replace 42 with the numeric Chatwoot inbox ID. This is the ID in the inbox settings URL.

```dotenv
CLOUD_VOICE_AUTO_ENABLE=true
CLOUD_VOICE_INBOX_IDS=
CLOUD_VOICE_PURPOSE="customer support and follow-up"
CLOUD_VOICE_LANGUAGE=en_US
CLOUD_VOICE_GRAPH_VERSION=v25.0
CLOUD_VOICE_ICE_SERVERS=[]
```

- Automatic setup applies across active accounts. It can make the call button visible to customers. A low priority job checks new WhatsApp inboxes after one minute and retries during scheduled WhatsApp health checks. To check existing inboxes immediately, run `Inbox.where(channel_type: 'Channel::Whatsapp').find_each { |i| CloudVoice::ProvisionJob.perform_later(i.id) }` in the Rails console.
- The job verifies the Cloud API number, messaging tier, webhook destination, app subscription and call settings. It skips Business app coexistence, SIP, explicit opt-outs and restricted numbers. It only sends the calling status to Meta for unconfigured numbers. A stored phone ID prevents another number from inheriting activation. Use `CloudVoice::Provision.new(Inbox.find(42)).perform(dry_run: true)` to preview one WhatsApp inbox.
- For manual setup, set `CLOUD_VOICE_AUTO_ENABLE=false` and list the inbox IDs in `CLOUD_VOICE_INBOX_IDS` separated by commas. These IDs always bypass automatic provisioning. An empty list with automatic setup off disables the integration.
- Apply the inbox migration with `bundle exec rails db:migrate` before starting the new web and worker images.
- Administrators can edit the spoken purpose in **Settings > Inboxes > Calls** for each enabled inbox. Saving applies to future incoming and outgoing calls for every agent. Use **Restore default** and save to follow `CLOUD_VOICE_PURPOSE` again.
- Under **Call permission request**, enter the optional text sent with WhatsApp’s permission prompt and save. Clear it and save for the prompt alone. **Restore default message** restores the original question after saving. This setting applies to free-form requests during the customer service window. It does not change approved templates or send a request when saved.
- Omitting both the inbox purpose and the server default hides the recording option. Meta requires a purpose of 1 to 250 characters. Match its language to a [supported announcement locale](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/call-recording/). Meta detects the transcript language independently.
- The empty ICE list uses direct connectivity. If calls fail behind restrictive NAT or corporate firewalls, configure a JSON array of browser RTCIceServer objects for your STUN or TURN service. The browser receives this configuration. Use credentials intended for clients.
- Set Chatwoot's existing `FRONTEND_URL` to the correct public HTTPS origin. The setup task re-registers the callback URL for this phone number and its WABA subscriptions. Review any other webhook integrations on the same WABA first.

Restart the web and Sidekiq processes. For manually listed IDs only, run once per participating inbox from the new application container.

```sh
RAILS_ENV=production bundle exec rake 'cloud_voice:enable[42]'
```

This task changes live Meta settings. It subscribes the app, updates the phone number's callback and enables calling. Verify the subscriptions in Meta after it completes. Refresh the agent dashboard.

## Agent workflow

1. Set your availability to Online with calls enabled, open the dashboard and allow microphone access. The dashboard must stay open. A browser may silence the ringtone until the first interaction.
2. Answer or decline an incoming call in the floating panel. The first successful answer claims the call. A second agent cannot join it. Each tab handles one call at a time.
3. To call out, open an existing WhatsApp conversation and select **WhatsApp call**. The server checks [Meta's available actions](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/user-call-permissions). If needed, choose **Ask permission** within the customer service window. Outside the window use an approved permission template through the existing messaging flow. After approval click **WhatsApp call** again. Approval never starts a call automatically.
4. **Record and transcribe** starts checked for both incoming and outgoing calls when a purpose is configured. Confirm consent or clear the checkbox before answering or dialing. Meta announces the purpose to both parties. Check the private call log after hangup. Separate signed events deliver the recording and transcript, so they may appear at different times.
5. Play or download the Ogg audio in the private note. The transcript note includes readable text and the original JSON with speaker and timing data. The text preview is capped at 140,000 characters. Each download is limited to 100 MiB. Data remains in Chatwoot until removed under your retention process.

## Verify with a test number

- Confirm a normal text message still arrives. Test inbound call pickup, two agents answering at once, microphone refusal, decline, remote hangup and a missed call.
- Test outbound with and without permission. Check sound in both directions, mute, navigation and hangup. Try a second network before relying on direct connectivity.
- Test one call with capture off and another with consent and capture on. Listen for the announcement, verify the audio and transcript, and confirm neither private note reaches the WhatsApp participant. Check the worker queues for download errors. Replay a signed delivery in staging and verify only one attachment of each type is created.
- A Graph error code in the panel refers to [Meta's calling errors](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/troubleshooting). If there is no incoming alert, check the app secret, webhook response, queue latency, agent availability and inbox membership. A delayed or missing media event needs investigation on Meta's side. [Recordings](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/call-recording/) expire on Meta's side after seven days. Download retries request fresh media URLs. The provider can truncate media during network changes.
- To roll back, finish active calls and wait for pending downloads. Turn off automatic setup and remove any manual IDs on both services, then restart them. Disable calling separately at Meta if customers should stop seeing the call option. Existing notes and files remain.

## Cost and design references

[Meta pricing](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/pricing) currently lists free inbound calling and separate usage charges for business-initiated calls. Recording and transcription currently have no additional fee. Meta plans separate pricing. Permission messages, storage, bandwidth and TURN can incur costs.

The implementation follows Meta's [inbound](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/user-initiated-calls), [outbound](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/business-initiated-calls) and [transcription](https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/call-transcription) contracts. [Chatwoot's public calling guide](https://www.chatwoot.com/hc/user-guide/articles/1779871708-connecting-whats_app-voice-channel) was used to compare agent workflows.
