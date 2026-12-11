import { formatInTimeZone, zonedTimeToUtc } from 'date-fns-tz';
import { useCamelCase } from 'dashboard/composables/useTransformKeys';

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
