import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import {
  call,
  checkPermission,
  checkDelivery,
  dismiss,
  hangup,
  refresh,
  requestPermission,
  start,
} from '../session';

describe('Microphone access during WhatsApp call setup', () => {
  let allow;
  let deny;
  let track;
  let connection;
  let axios;
  const incoming = {
    id: 12,
    state: 'ringing',
    offer: 'remote offer',
    purpose: 'support',
  };

  beforeEach(() => {
    vi.useFakeTimers();
    track = { stop: vi.fn() };
    const stream = { getAudioTracks: () => [track] };
    const pending = new Promise((resolve, reject) => {
      allow = () => resolve(stream);
      deny = () => reject(new DOMException('Denied', 'NotAllowedError'));
    });
    vi.stubGlobal('navigator', {
      mediaDevices: { getUserMedia: vi.fn(() => pending) },
    });
    vi.stubGlobal(
      'Audio',
      vi.fn(() => ({ play: vi.fn().mockResolvedValue(), pause: vi.fn() }))
    );
    connection = Object.assign(new EventTarget(), {
      iceGatheringState: 'complete',
      connectionState: 'connected',
      addTrack: vi.fn(),
      setRemoteDescription: vi.fn(),
      createAnswer: vi.fn(),
      createOffer: vi.fn(),
      setLocalDescription: vi.fn(),
      localDescription: { sdp: 'local description' },
      close: vi.fn(),
    });
    vi.stubGlobal(
      'RTCPeerConnection',
      vi.fn(() => connection)
    );
    axios = {
      post: vi.fn(async url => ({
        data: url.endsWith('/permission')
          ? { allowed: true, purpose: 'support' }
          : { id: 12 },
      })),
      get: vi.fn().mockResolvedValue({ data: incoming }),
    };
    vi.stubGlobal('axios', axios);
  });

  afterEach(() => {
    dismiss();
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  const open = async inbound => {
    if (inbound) await refresh(1, 12, true);
    else await checkPermission(1, 42, 'Sam');
    axios.post.mockClear();
  };

  it('requests permission on the linked line using the previewed template', async () => {
    axios.post.mockResolvedValueOnce({
      data: { allowed: false, can_request: true, template_id: '993' },
    });
    const route = { conversation_id: 17, calling_inbox_id: 42 };
    await checkPermission(2, 17, 'Maya', 42);
    expect(axios.post.mock.calls[0][1]).toEqual(route);
    expect(call.value.state).toBe('permission');
    axios.post.mockResolvedValueOnce({
      data: { message_id: 66, delivery: 'pending' },
    });
    await requestPermission();
    expect(axios.post.mock.calls[1][1]).toEqual({
      ...route,
      template_id: '993',
    });
    expect(call.value.state).toBe('pending');
    axios.get.mockResolvedValueOnce({
      data: { delivery: 'failed', code: 131042 },
    });
    await vi.advanceTimersByTimeAsync(1500);
    expect(call.value).toMatchObject({
      state: 'undelivered',
      deliveryError: 131042,
    });
    expect(axios.get.mock.calls[0][1].params).toEqual({
      ...route,
      message_id: 66,
    });
    expect(axios.post).toHaveBeenCalledTimes(2);
  });

  it('rechecks a pending request after network loss without resending', async () => {
    axios.post.mockResolvedValueOnce({
      data: { last_request: { message_id: 66, delivery: 'pending' } },
    });
    await checkPermission(2, 17, 'Maya', 42);
    axios.get.mockRejectedValueOnce(new Error('offline'));
    await vi.advanceTimersByTimeAsync(1500);
    expect(call.value.state).toBe('unconfirmed');
    axios.get.mockResolvedValueOnce({ data: { delivery: 'delivered' } });
    checkDelivery();
    await vi.advanceTimersByTimeAsync(0);
    expect(call.value.state).toBe('delivered');
    expect(axios.post).toHaveBeenCalledTimes(1);
  });

  it('stops checking delivery when the panel is closed', async () => {
    axios.post.mockResolvedValueOnce({
      data: { last_request: { message_id: 66, delivery: 'pending' } },
    });
    await checkPermission(2, 17, 'Maya', 42);
    dismiss();
    await vi.advanceTimersByTimeAsync(60000);
    expect(axios.get).not.toHaveBeenCalled();
  });

  describe.each([
    ['outgoing', false],
    ['incoming', true],
  ])('%s', (_, inbound) => {
    it('waits for a delayed microphone grant before creating exactly one connection', async () => {
      await open(inbound);
      call.value.capture = false;
      const pending = start();
      await vi.advanceTimersByTimeAsync(12500);
      expect(RTCPeerConnection).not.toHaveBeenCalled();
      expect(axios.post).not.toHaveBeenCalled();
      await start();
      expect(navigator.mediaDevices.getUserMedia).toHaveBeenCalledTimes(1);
      axios.get.mockResolvedValue({
        data: { state: 'live', answer: inbound ? undefined : 'remote answer' },
      });
      allow();
      await pending;
      await vi.advanceTimersByTimeAsync(0);
      expect(RTCPeerConnection).toHaveBeenCalledTimes(1);
      expect(connection.addTrack).toHaveBeenCalledWith(
        track,
        expect.anything()
      );
      expect(connection.setRemoteDescription).toHaveBeenCalledWith({
        type: inbound ? 'offer' : 'answer',
        sdp: inbound ? 'remote offer' : 'remote answer',
      });
      expect(
        axios.post.mock.calls.map(([url]) => url.split('cloud_voice')[1])
      ).toEqual(inbound ? ['/12/prepare', '/12/accept'] : ['']);
      expect(axios.post.mock.calls.at(-1)[1].capture).toBe(false);
      expect(call.value.state).toBe('live');
      await hangup();
      expect(track.stop).toHaveBeenCalledTimes(1);
      expect(connection.close).toHaveBeenCalledTimes(1);
    });

    it('stops a late microphone stream after cancellation without starting a call', async () => {
      await open(inbound);
      const pending = start();
      await hangup();
      allow();
      await pending;
      expect(call.value).toBeNull();
      expect(track.stop).toHaveBeenCalledTimes(1);
      expect(RTCPeerConnection).not.toHaveBeenCalled();
      expect(axios.post).not.toHaveBeenCalled();
    });

    it('handles denied access without opening a connection or requesting access again', async () => {
      await open(inbound);
      const pending = start();
      deny();
      await pending;
      expect(call.value.state).toBe('microphone');
      expect(navigator.mediaDevices.getUserMedia).toHaveBeenCalledTimes(1);
      expect(RTCPeerConnection).not.toHaveBeenCalled();
      expect(axios.post).not.toHaveBeenCalled();
    });
  });

  it.each(['taken', 'ended', 'missed'])(
    'drops an incoming call that is %s during the prompt',
    async state => {
      await open(true);
      const pending = start();
      axios.get.mockResolvedValue({ data: { state } });
      await vi.advanceTimersByTimeAsync(3100);
      expect(call.value).toBeNull();
      allow();
      await pending;
      expect(track.stop).toHaveBeenCalledTimes(1);
      expect(axios.post).not.toHaveBeenCalled();
    }
  );
});
