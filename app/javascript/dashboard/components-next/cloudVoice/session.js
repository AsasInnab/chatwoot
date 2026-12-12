/* global axios */
import { ref } from 'vue';
import Cookies from 'js-cookie';
import { AudioPeer } from './peer';

export const call = ref(null);
let peer;
let poll;
let ringtone;
let activeRequest = false;

const path = (account, suffix) =>
  `/api/v1/accounts/${account}/cloud_voice${suffix}`;
const post = (session, action, data = {}) =>
  axios
    .post(path(session.account, action), data, { timeout: 25000 })
    .then(r => r.data);

function stopRinging() {
  ringtone?.pause();
  ringtone = null;
}

function release() {
  stopRinging();
  clearInterval(poll);
  peer?.close();
  peer = null;
}

export function dismiss() {
  release();
  call.value = null;
}

function fail(session, error) {
  if (session !== call.value) return;
  release();
  session.state = 'error';
  session.code = error?.response?.data?.code;
  if (error?.response?.status === 409) session.state = 'changed';
  if (
    ['NotAllowedError', 'NotFoundError', 'NotReadableError'].includes(
      error?.name
    )
  )
    session.state = 'microphone';
}

export async function checkPermission(
  account,
  conversation,
  name,
  callingInboxId
) {
  if (call.value) return;
  call.value = {
    account,
    conversation,
    callingInboxId,
    name,
    state: 'checking',
  };
  const session = call.value;
  try {
    const result = await post(session, '/permission', {
      conversation_id: conversation,
      calling_inbox_id: callingInboxId,
    });
    Object.assign(session, result, {
      capture: Boolean(result.purpose),
      state: result.allowed ? 'ready' : 'permission',
    });
  } catch (error) {
    fail(session, error);
  }
}

export async function requestPermission() {
  const session = call.value;
  session.state = 'checking';
  try {
    await post(session, '/request_permission', {
      conversation_id: session.conversation,
      calling_inbox_id: session.callingInboxId,
      template_id: session.template_id,
    });
    session.state = 'requested';
  } catch (error) {
    fail(session, error);
  }
}

async function terminate(session) {
  await post(session, `/${session.id}/terminate`);
}

export async function hangup() {
  const session = call.value;
  if (!session || session.state === 'ending') return;
  release();
  session.state = 'ending';
  try {
    if (session.owned) await terminate(session);
    if (call.value === session) dismiss();
  } catch {
    session.state = 'retry';
  }
}

export async function decline() {
  const session = call.value;
  release();
  session.state = 'ending';
  try {
    await post(session, `/${session.id}/reject`);
    if (session === call.value) dismiss();
  } catch (error) {
    fail(session, error);
  }
}

function watchSession(session, reload) {
  clearInterval(poll);
  poll = setInterval(() => reload(session.account, session.id), 3000);
}

function markLive(session) {
  if (session.started) return;
  session.state = 'live';
  session.started = Date.now();
}

async function sync(session, data) {
  if (!['ringing', 'dialing', 'live', 'connecting'].includes(data.state)) {
    dismiss();
    return;
  }
  if (!session.owned) {
    if (data.state !== 'ringing') dismiss();
    return;
  }
  if (data.answer && !session.negotiated) {
    session.negotiated = true;
    await peer.connect(data.answer);
    session.connected = true;
  }
  if (session.connected && data.state === 'live') markLive(session);
}

function canRefresh(session) {
  return (
    ['ringing', 'dialing', 'live'].includes(session.state) ||
    (session.state === 'connecting' && session.waitingToAnswer)
  );
}

export async function refresh(account, id, available = false) {
  const current = call.value;
  if (
    activeRequest ||
    (current && (id !== current.id || account !== current.account))
  )
    return;
  if (!current && !available) return;
  if (current && !canRefresh(current)) return;
  activeRequest = true;
  try {
    const { data } = await axios.get(path(account, `/${id}`), {
      timeout: 8000,
    });
    if (current !== call.value) return;
    if (current) {
      if (canRefresh(current)) await sync(current, data);
    } else if (data.state === 'ringing' && data.offer) {
      call.value = { ...data, account, capture: Boolean(data.purpose) };
      ringtone = new Audio('/audio/dashboard/ringtone.mp3');
      ringtone.loop = true;
      ringtone.play().catch(() => {});
      watchSession(call.value, refresh);
    }
  } catch (error) {
    if (
      current &&
      current === call.value &&
      (!error.isAxiosError || [401, 403, 404].includes(error.response?.status))
    ) {
      await hangup();
    }
  } finally {
    activeRequest = false;
  }
}

export async function start() {
  const session = call.value;
  if (!session || !['ready', 'ringing'].includes(session.state)) return;
  const incoming = session.state === 'ringing';
  const local = () => session === call.value && session.state === 'connecting';
  session.state = 'connecting';
  // Keep watching the ringing call while the browser waits for permission.
  session.waitingToAnswer = incoming;
  stopRinging();
  try {
    peer = new AudioPeer(
      session.ice_servers,
      () => {
        if (session === call.value) hangup();
      },
      blocked => {
        session.blocked = blocked;
      }
    );
    const sdp = await peer.start(session.offer);
    if (!local()) return;
    // Once prepare starts, its own connecting event must not dismiss this tab.
    session.waitingToAnswer = false;
    const result = incoming
      ? await post(session, `/${session.id}/prepare`, { sdp })
      : await post(session, '', {
          conversation_id: session.conversation,
          calling_inbox_id: session.callingInboxId,
          sdp,
          capture: session.capture,
        });
    session.id = result.id;
    session.owned = true;
    if (!local()) {
      await terminate(session);
      return;
    }
    if (incoming) {
      await peer.connect();
      if (!local()) return;
      await post(session, `/${session.id}/accept`, {
        capture: session.capture,
      });
      if (!local()) return;
      session.connected = true;
      markLive(session);
    } else {
      session.state = 'dialing';
    }
    watchSession(session, refresh);
    refresh(session.account, session.id);
  } catch (error) {
    if (!local()) return;
    if (session.owned) await terminate(session).catch(() => {});
    fail(session, error);
  }
}

export function mute() {
  peer.mic.enabled = !peer.mic.enabled;
  call.value.muted = !peer.mic.enabled;
}

export function play() {
  peer?.speaker.play().catch(() => {});
}

export function leave() {
  const session = call.value;
  dismiss();
  if (!session?.owned) return;
  const auth = JSON.parse(Cookies.get('cw_d_session_info') || '{}');
  const headers = {};
  ['access-token', 'client', 'uid', 'token-type', 'expiry'].forEach(key => {
    if (auth[key]) headers[key] = auth[key];
  });
  fetch(path(session.account, `/${session.id}/terminate`), {
    method: 'POST',
    keepalive: true,
    headers,
  }).catch(() => {});
}
