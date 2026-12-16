import { describe, it, expect } from 'vitest';
import { createI18n } from 'vue-i18n';
import messages from 'dashboard/i18n/locale/en/meetings.json';
import {
  utcStart,
  safeMeet,
  statusKey,
  meetingDescriptionTemplate,
  defaultMeetingTitle,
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
  const { text, callText, inPersonText, forInvitation } =
    meetingDescriptionTemplate(t);

  it('describes the visit without a video call or notetaker', () => {
    expect(forInvitation(inPersonText)).toBe(
      'We look forward to meeting you in person to discuss your priorities.'
    );
  });

  it('personalizes WhatsApp calls and keeps unfilled topic prompts out of invitations', () => {
    const closing =
      'We’ll call you directly on WhatsApp at the scheduled time.';
    expect(callText).toBe(
      'We look forward to our conversation regarding [meeting topic].\n\n' +
        closing
    );
    expect(forInvitation(callText)).toBe(
      'We look forward to our conversation regarding your priorities.\n\n' +
        closing
    );
    const edited = callText.replace('[meeting topic]', 'coffee samples');
    expect(forInvitation(edited)).toBe(edited);
  });

  it('produces a guest-ready invitation when all prompts are left as supplied', () => {
    expect(forInvitation(text)).toBe(
      'We’ll discuss your priorities and agree on next steps.\n\nA notetaker is invited to prepare a transcript for follow-up.'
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
      'We’ll discuss coffee sourcing and agree on next steps.\n\nReview sample quality.\nConfirm delivery dates.\n\nA notetaker is invited to prepare a transcript for follow-up.'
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

describe('default booking title', () => {
  const { t } = createI18n({
    legacy: false,
    locale: 'en',
    messages: { en: messages },
  }).global;
  const calendar = {
    host_name: 'Nick',
    account_name: 'Indonesia Coffee',
    calendar_email: 'calendar@example.org',
  };
  it('names the guest and the configured host with their company', () => {
    expect(defaultMeetingTitle(t, { name: ' Maya Chen ' }, calendar)).toBe(
      'Maya Chen & Nick (Indonesia Coffee)'
    );
  });
  it('uses available identities when profile names are missing', () => {
    expect(
      defaultMeetingTitle(
        t,
        { additional_attributes: { company_name: 'Acme Coffee' } },
        { ...calendar, host_name: null }
      )
    ).toBe('Acme Coffee & Indonesia Coffee');
    expect(
      defaultMeetingTitle(
        t,
        { email: 'maya@example.org' },
        { calendar_email: 'nick@example.org' }
      )
    ).toBe('maya@example.org & nick@example.org');
    expect(
      defaultMeetingTitle(t, {}, { ...calendar, host_name: 'Indonesia Coffee' })
    ).toBe('Guest & Indonesia Coffee');
  });
  it('keeps both parties within the booking title limit', () => {
    const title = defaultMeetingTitle(
      t,
      { name: 'A'.repeat(200) },
      { ...calendar, host_name: 'B'.repeat(200) }
    );
    expect(title.length).toBeLessThanOrEqual(160);
    expect(title).toContain(' & B');
  });
});
