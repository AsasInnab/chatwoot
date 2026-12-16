import { formatInTimeZone, zonedTimeToUtc } from 'date-fns-tz';
import { useCamelCase } from 'dashboard/composables/useTransformKeys';

export const meetingTypes = [
  {
    value: 'google_meet',
    label: 'MEETINGS.SERVICE',
    icon: 'i-lucide-video',
    fileName: 'Google-Meet.ics',
  },
  {
    value: 'whatsapp',
    label: 'MEETINGS.WHATSAPP',
    icon: 'i-lucide-phone',
    fileName: 'WhatsApp-call.ics',
  },
  {
    value: 'in_person',
    label: 'MEETINGS.IN_PERSON',
    icon: 'i-lucide-map-pin',
    fileName: 'In-person-meeting.ics',
  },
];

export const meetingService = type =>
  meetingTypes.find(item => item.value === type) || meetingTypes[0];

export const calendarPath = account =>
  `/api/v1/accounts/${account}/meeting_calendar`;
export const meetingsPath = (account, conversation) =>
  `/api/v1/accounts/${account}/conversations/${conversation}/meetings`;
export const localZone = () =>
  Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
export const asMeeting = raw => useCamelCase(raw, { deep: true });
export const zoneOptions = () => [
  ...new Set([
    localZone(),
    'UTC',
    ...(Intl.supportedValuesOf?.('timeZone') || []),
  ]),
];
export const displayTime = (value, zone = localZone()) =>
  new Intl.DateTimeFormat(undefined, {
    dateStyle: 'medium',
    timeStyle: 'short',
    timeZone: zone,
  }).format(new Date(value));
export const localFields = (value, zone) => ({
  date: formatInTimeZone(value, zone, 'yyyy-MM-dd'),
  time: formatInTimeZone(value, zone, 'HH:mm'),
});
export function utcStart(date, time, zone) {
  const local = date + 'T' + time;
  const result = zonedTimeToUtc(local, zone);
  if (
    !Number.isFinite(+result) ||
    formatInTimeZone(result, zone, "yyyy-MM-dd'T'HH:mm") !== local
  )
    return null;
  return result.toISOString();
}
export const safeMeet = url =>
  /^https:\/\/meet\.google\.com\/[a-z]{3}-[a-z]{4}-[a-z]{3}$/.test(url || '');
export const statusKey = m => {
  if (
    m.status === 'scheduled' &&
    Date.parse(m.startsAt) + m.duration * 60000 <= Date.now()
  )
    return 'PAST';
  return (
    {
      scheduled: 'SCHEDULED',
      preparing: 'PREPARING',
      pending: 'PENDING',
      link_failed: 'FAILED',
      cancelled: 'CANCELLED',
    }[m.status] || 'PENDING'
  );
};

export function defaultMeetingTitle(t, contact, calendar) {
  const guest =
    contact.name?.trim() ||
    contact.additional_attributes?.company_name?.trim() ||
    contact.email?.trim() ||
    t('MEETINGS.GUEST_NAME');
  const org = calendar.account_name?.trim();
  const name = calendar.host_name?.trim();
  const host =
    name && org && name !== org
      ? t('MEETINGS.HOST_WITH_COMPANY', { name, company: org })
      : name || org || calendar.host_email || calendar.calendar_email;
  const title = (guestLabel, hostLabel) =>
    t('MEETINGS.DEFAULT_TITLE', { guest: guestLabel, host: hostLabel });
  if (title(guest, host).length <= 160) return title(guest, host);
  // Reserve space for each party when contact or account names are unusually long.
  const shorten = label =>
    label.length > 78
      ? label
          .slice(0, 77)
          .replace(/[\uD800-\uDBFF]$/, '')
          .trimEnd() + '…'
      : label;
  return title(shorten(guest), shorten(host));
}

export function meetingDescriptionTemplate(t) {
  const topic = t('MEETINGS.TOPIC_PROMPT');
  const agenda = t('MEETINGS.AGENDA_PROMPT');
  const preparation = t('MEETINGS.PREPARATION_PROMPT');
  const fallback = t('MEETINGS.TOPIC_FALLBACK');
  return {
    text: t('MEETINGS.DESCRIPTION_TEMPLATE', { topic, agenda, preparation }),
    callText: t('MEETINGS.CALL_DESCRIPTION', { topic }),
    inPersonText: t('MEETINGS.IN_PERSON_DESCRIPTION', { topic }),
    forInvitation(text) {
      const withTopic = text.replaceAll(topic, fallback);
      if (!withTopic.includes(agenda) && !withTopic.includes(preparation))
        return withTopic;

      return withTopic
        .replaceAll(agenda, '')
        .replaceAll(preparation, '')
        .replace(/\n(?:[ \t]*\n){2,}/g, '\n\n')
        .trim();
    },
  };
}
