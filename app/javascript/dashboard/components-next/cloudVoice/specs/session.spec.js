import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { call, checkPermission, dismiss, refresh } from '../session';

describe('WhatsApp Cloud call setup', () => {
  beforeEach(() => {
    vi.stubGlobal('axios', { get: vi.fn(), post: vi.fn() });
    vi.stubGlobal(
      'Audio',
      vi.fn(() => ({ play: vi.fn().mockResolvedValue(), pause: vi.fn() }))
    );
  });

  afterEach(() => {
    dismiss();
    vi.unstubAllGlobals();
  });

  it('uses a fresh consent choice for each configured outbound call', async () => {
    window.axios.post.mockResolvedValue({
      data: { purpose: 'support', allowed: true },
    });
    await checkPermission(1, 42, 'Sam');
    expect(call.value.state).toBe('ready');
    expect(call.value.capture).toBe(true);
    call.value.capture = false;
    dismiss();
    await checkPermission(1, 42, 'Sam');
    expect(call.value.capture).toBe(true);
    expect(window.axios.post).toHaveBeenCalledTimes(2);
  });

  it('does not capture without a configured purpose or dial before permission', async () => {
    window.axios.post.mockResolvedValue({
      data: { purpose: null, allowed: false },
    });
    await checkPermission(1, 42, 'Sam');
    expect(call.value.capture).toBe(false);
    expect(call.value.state).toBe('permission');
    expect(window.axios.post).toHaveBeenCalledTimes(1);
  });

  it('only rings eligible agents and dismisses the panel when another agent answers', async () => {
    await refresh(1, 12, false);
    expect(window.axios.get).not.toHaveBeenCalled();
    window.axios.get.mockResolvedValueOnce({
      data: { id: 12, offer: 'offer', purpose: 'support', state: 'ringing' },
    });
    await refresh(1, 12, true);
    expect(call.value.capture).toBe(true);
    window.axios.get.mockResolvedValueOnce({ data: { state: 'taken' } });
    await refresh(1, 12);
    expect(call.value).toBeNull();
  });
});
