import { describe, it, expect } from 'vitest';
import { utcStart, safeMeet, statusKey } from '../meeting';

describe('meeting times and links', () => {
  it('converts a Bali booking into an absolute instant', () => {
    expect(utcStart('2026-12-16', '15:00', 'Asia/Makassar')).toBe(
      '2026-12-16T07:00:00.000Z'
    );
  });

  it('rejects a skipped daylight-saving time', () => {
    expect(utcStart('2026-03-08', '02:30', 'America/New_York')).toBeNull();
  });

  it('recognizes only Google Meet conference links', () => {
    expect(safeMeet('https://meet.google.com/abc-defg-hij')).toBe(true);
    expect(safeMeet('https://meet.google.com.evil.com/abc-defg-hij')).toBe(
      false
    );
  });

  it('does not show a cancelled meeting as upcoming', () => {
    expect(statusKey({ status: 'cancelled' })).toBe('CANCELLED');
  });
});
