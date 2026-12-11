import { describe, it, expect } from 'vitest';
import { createI18n } from 'vue-i18n';
import messages from 'dashboard/i18n/locale/en/meetings.json';
import {
  utcStart,
  safeMeet,
  statusKey,
  meetingDescriptionTemplate,
} from '../meeting';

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

describe('meeting invitation description', () => {
  const { t } = createI18n({
    legacy: false,
    locale: 'en',
    messages: { en: messages },
  }).global;
  const { text, forInvitation } = meetingDescriptionTemplate(t);

  it('produces a guest-ready invitation when all prompts are left as supplied', () => {
    expect(forInvitation(text)).toBe(
      'We’ll discuss your priorities and agree on next steps.\n\nAn AI notetaker is invited to prepare a transcript for follow-up.'
    );
  });

  it('keeps filled prompts and removes unused ones', () => {
    const filled = text
      .replace('[meeting topic]', 'coffee sourcing')
      .replace(
        '[Add agenda items or questions]',
        'Review sample quality.\nConfirm delivery dates.'
      );
    expect(forInvitation(filled)).toBe(
      'We’ll discuss coffee sourcing and agree on next steps.\n\nReview sample quality.\nConfirm delivery dates.\n\nAn AI notetaker is invited to prepare a transcript for follow-up.'
    );
  });

  it('preserves custom descriptions, unrelated brackets, and a blank field', () => {
    [
      '',
      'Please review [the brief](https://example.org).\n\n\nBring your notes.',
      'An AI notetaker is invited to transcribe this meeting.',
    ].forEach(value => {
      expect(forInvitation(value)).toBe(value);
    });
  });
});
