<script setup>
import {
  computed,
  useId,
  nextTick,
  onBeforeUnmount,
  onMounted,
  watch,
  reactive,
  ref,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'next/button/Button.vue';
import MeetingJoinLink from './MeetingJoinLink.vue';
import MeetingTranscriptActions from './MeetingTranscriptActions.vue';
import MeetingTranscriptReader from './MeetingTranscriptReader.vue';
import {
  asMeeting,
  calendarPath,
  displayTime,
  localFields,
  localZone,
  meetingDescriptionTemplate,
  meetingService,
  meetingTypes,
  defaultMeetingTitle,
  meetingsPath,
  safeMeet,
  statusKey,
  utcStart,
  zoneOptions,
} from './meeting';
const props = defineProps({
  account: { type: Number, required: true },
  conversation: { type: Number, required: true },
  contact: { type: Object, default: () => ({}) },
  canCall: Boolean,
  meetingId: { type: Number, default: null },
  initialView: {
    type: String,
    default: 'details',
    validator: view => ['details', 'reader', 'reschedule'].includes(view),
  },
});
const emit = defineEmits(['close']);
const { t } = useI18n();
const dialog = ref(null);
const headingElement = ref(null);
const headingId = useId();
const closing = ref(false);
const saving = ref(false);
const leaveTarget = ref('');
let outsideStart = false;
let originalValues = '';
let lastControl = null;
const calendarLinkInput = ref(null);
const calendarCopied = ref(false);
const showCalendarInput = ref(false);
const meetingLinkId = useId();
const editorFormId = useId();
const meetingLinkInput = ref(null);
const linkCopied = ref(false);
const meeting = ref(null);
const calendar = ref(null);
const mode = ref('loading');
const busy = ref(false);
const error = ref('');
const notice = ref('');
const zones = zoneOptions();
const zone = ref(localZone());
const transcript = ref('');
const defaults = new Date(
  Math.ceil((Date.now() + 30 * 60000) / (15 * 60000)) * 15 * 60000
);
const descriptionTemplate = meetingDescriptionTemplate(t);
const form = reactive({
  meetingType: 'google_meet',
  title: '',
  location: '',
  ...localFields(defaults, zone.value),
  duration: 30,
  email: props.contact.email || '',
  description: descriptionTemplate.text,
});
const meetingType = computed(
  () => meeting.value?.meetingType ?? form.meetingType
);
const service = computed(() => meetingService(meetingType.value));
const inPerson = computed(() => meetingType.value === 'in_person');
const types = computed(() =>
  meetingTypes.filter(type => type.value !== 'whatsapp' || props.canCall)
);
const descriptions = {
  google_meet: descriptionTemplate.text,
  whatsapp: descriptionTemplate.callText,
  in_person: descriptionTemplate.inPersonText,
};
watch(
  () => form.meetingType,
  (value, previous) => {
    if (form.description === descriptions[previous]) {
      form.description = descriptions[value];
    }
  }
);
const base = meetingsPath(props.account, props.conversation);
const requestStorage = 'cw.meeting.' + props.account + '.' + props.conversation;
let requestKey = crypto.randomUUID();
let refreshTimer = null;
let alive = true;
let refreshCount = 0;
const detailsUrl = () => base + '/' + (meeting.value?.id || props.meetingId);
const when = computed(
  () => meeting.value && displayTime(meeting.value.startsAt, zone.value)
);
const initialFrame = props.meetingId ? props.initialView : 'book';
const editorBack = computed(() =>
  meeting.value?.hasTranscript ? 'reader' : 'details'
);
const frame = computed(() => {
  if (leaveTarget.value) return 'compact';
  if (mode.value === 'loading') return initialFrame;
  return mode.value;
});
const heading = computed(() =>
  t(
    'MEETINGS.' +
      (leaveTarget.value
        ? 'DISCARD_TITLE'
        : {
            reader: 'TRANSCRIPT',
            book: 'NEW',
            reschedule: 'RESCHEDULE',
            transcript: 'TRANSCRIPT',
            cancel: 'CANCEL',
            setup: 'SETUP',
          }[frame.value] || 'DETAILS')
  )
);
function editorValues(view) {
  if (view === 'transcript') return transcript.value;
  if (view === 'book' || view === 'reschedule')
    return JSON.stringify([form, zone.value]);
  return '';
}
function focusHeading() {
  nextTick(() => headingElement.value?.focus({ preventScroll: true }));
}
function enter(view) {
  if (mode.value !== view) focusHeading();
  mode.value = view;
  originalValues = editorValues(view);
  showCalendarInput.value = false;
  calendarCopied.value = false;
  linkCopied.value = false;
  error.value = '';
  notice.value = '';
}
function editTime() {
  Object.assign(
    form,
    localFields(new Date(meeting.value.startsAt), zone.value),
    {
      duration: meeting.value.duration,
      location: meeting.value.location || '',
      description: meeting.value.description || '',
    }
  );
  enter('reschedule');
}
function accept(raw, view = 'details') {
  if (!alive || closing.value) return;
  meeting.value = asMeeting(raw);
  transcript.value = meeting.value.transcript || '';
  if (view === 'reschedule' && meeting.value.status !== 'cancelled') {
    editTime();
    return;
  }
  enter(
    view === 'reader' && meeting.value.hasTranscript ? 'reader' : 'details'
  );
}
async function run(fn, writes = false) {
  if (busy.value || closing.value || !alive) return;
  saving.value = writes;
  busy.value = true;
  notice.value = '';
  error.value = '';
  try {
    await fn();
  } catch (e) {
    const code = e.response?.data?.error;
    error.value = t(
      'MEETINGS.' +
        ({
          invalid: 'INVALID',
          calendar_required: 'UNCONNECTED',
          calendar_error: 'PROVIDER_ERROR',
        }[code] || 'ERROR')
    );
  } finally {
    busy.value = false;
    saving.value = false;
  }
}
async function load() {
  await run(async () => {
    if (props.meetingId) {
      accept((await window.axios.get(detailsUrl())).data, initialFrame);
      return;
    }
    const response = await window.axios.get(calendarPath(props.account));
    if (!alive || closing.value) return;
    calendar.value = response.data;
    if (calendar.value.connected && !form.title) {
      form.title = defaultMeetingTitle(t, props.contact, calendar.value);
    }
    enter(calendar.value.connected ? 'book' : 'setup');
  });
}
onMounted(async () => {
  await nextTick();
  dialog.value?.showModal();
  headingElement.value?.focus({ preventScroll: true });
  await load();
});
onBeforeUnmount(() => {
  alive = false;
  clearTimeout(refreshTimer);
});
async function dismiss() {
  if (saving.value || closing.value) return;
  closing.value = true;
  clearTimeout(refreshTimer);
  await nextTick();
  const panel = dialog.value;
  if (!panel) return;
  await Promise.allSettled(
    panel.getAnimations().map(animation => animation.finished)
  );
  if (!alive) return;
  panel.close();
  emit('close');
}
function keepEditing() {
  leaveTarget.value = '';
  nextTick(() =>
    (lastControl?.isConnected && dialog.value?.contains(lastControl)
      ? lastControl
      : headingElement.value
    )?.focus({ preventScroll: true })
  );
}
function leave(target = 'close') {
  if (saving.value || closing.value) return;
  if (leaveTarget.value) {
    keepEditing();
  } else if (originalValues !== editorValues(mode.value)) {
    lastControl = document.activeElement;
    leaveTarget.value = target;
    focusHeading();
  } else if (target !== 'close') {
    enter(target);
  } else {
    dismiss();
  }
}
function discard() {
  const target = leaveTarget.value;
  if (target === 'close') {
    dismiss();
  } else {
    leaveTarget.value = '';
    transcript.value = meeting.value?.transcript || '';
    enter(target);
  }
}
function onBackdrop(event) {
  if (event.target !== dialog.value) return false;
  const { left, right, top, bottom } = dialog.value.getBoundingClientRect();
  return (
    event.clientX < left ||
    event.clientX >= right ||
    event.clientY < top ||
    event.clientY >= bottom
  );
}
function startPointer(event) {
  outsideStart = event.button === 0 && event.isPrimary && onBackdrop(event);
}
function clickBackdrop(event) {
  if (outsideStart && onBackdrop(event)) leave();
  outsideStart = false;
}
async function saveTime() {
  const start = utcStart(form.date, form.time, zone.value);
  if (!start || Date.parse(start) <= Date.now()) {
    error.value = t(start ? 'MEETINGS.INVALID' : 'MEETINGS.TZ_INVALID');
    return;
  }
  await run(async () => {
    const params = {
      starts_at: start,
      duration: form.duration,
      description: descriptionTemplate.forInvitation(form.description),
    };
    if (inPerson.value) params.location = form.location.trim();
    if (mode.value === 'reschedule') {
      accept((await window.axios.patch(detailsUrl(), params)).data);
      if (!meeting.value.guestEmail) notice.value = t('MEETINGS.RESHARE');
      return;
    }
    Object.assign(params, {
      meeting_type: form.meetingType,
      title: form.title.trim(),
      guest_email: form.email.trim(),
    });
    const signature = JSON.stringify(params);
    try {
      const prior = JSON.parse(
        sessionStorage.getItem(requestStorage) || 'null'
      );
      if (prior)
        requestKey =
          prior.signature === signature ? prior.key : crypto.randomUUID();
      sessionStorage.setItem(
        requestStorage,
        JSON.stringify({ key: requestKey, signature })
      );
    } catch {
      /* Storage can be disabled by browser policy. */
    }
    const { data } = await window.axios.post(base, {
      ...params,
      request_key: requestKey,
    });
    try {
      sessionStorage.removeItem(requestStorage);
    } catch {
      /* Private browsing. */
    }
    accept(data);
    notice.value = t('MEETINGS.READY');
  }, true);
}
async function refresh(manual = true) {
  if (!manual && mode.value !== 'details') return;
  await run(async () => {
    const { data } = await window.axios.post(detailsUrl() + '/refresh');
    if (mode.value === 'details') accept(data);
    else if (alive && !closing.value) meeting.value = asMeeting(data);
  });
}
async function saveTranscript() {
  await run(async () => {
    accept(
      (
        await window.axios.post(detailsUrl() + '/transcript', {
          transcript: transcript.value,
        })
      ).data,
      'reader'
    );
    notice.value = t('MEETINGS.SAVED');
  }, true);
}
async function cancelMeeting() {
  await run(
    async () => accept((await window.axios.delete(detailsUrl())).data),
    true
  );
}
// An older API response may still contain a private dashboard link.
const googleCalendarUrl = computed(() => {
  const url = meeting.value?.calendarUrl;
  return url?.startsWith('https://calendar.google.com/calendar/r/eventedit?')
    ? url
    : '';
});
function downloadCalendar() {
  const file = meeting.value?.calendarFile;
  if (!file) return;
  const url = URL.createObjectURL(
    new Blob([file], { type: 'text/calendar;charset=utf-8' })
  );
  const anchor = document.createElement('a');
  anchor.href = url;
  anchor.download = service.value.fileName;
  anchor.click();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
async function copyCalendarLink() {
  if (!googleCalendarUrl.value) return;
  calendarCopied.value = false;
  showCalendarInput.value = false;
  linkCopied.value = false;
  error.value = '';
  try {
    await copyTextToClipboard(googleCalendarUrl.value);
    calendarCopied.value = true;
  } catch {
    error.value = t('MEETINGS.COPY_LINK_HELP');
    showCalendarInput.value = true;
    await nextTick();
    calendarLinkInput.value?.focus();
    calendarLinkInput.value?.select();
  }
}
async function copyMeetingLink() {
  showCalendarInput.value = false;
  calendarCopied.value = false;
  error.value = '';
  linkCopied.value = false;
  try {
    await copyTextToClipboard(meeting.value.meetUrl);
    linkCopied.value = true;
  } catch {
    meetingLinkInput.value?.focus();
    meetingLinkInput.value?.select();
    error.value = t('MEETINGS.COPY_LINK_HELP');
  }
}
function scheduleRefresh() {
  clearTimeout(refreshTimer);
  if (
    alive &&
    !closing.value &&
    meeting.value?.status === 'preparing' &&
    refreshCount < 5
  ) {
    refreshCount += 1;
    refreshTimer = setTimeout(() => refresh(false), 3000);
  }
}
watch(meeting, scheduleRefresh);
</script>

<template>
  <Teleport to="body">
    <dialog
      ref="dialog"
      class="meeting-dialog rounded-2xl border border-n-weak bg-n-solid-1 p-0 text-n-slate-12 shadow-2xl"
      :aria-labelledby="headingId"
      :data-frame="frame"
      :data-closing="closing"
      @cancel.prevent="leave()"
      @pointerdown="startPointer"
      @click="clickBackdrop"
      @pointercancel="outsideStart = false"
      @wheel="onBackdrop($event) && $event.preventDefault()"
    >
      <header
        class="shrink-0 flex items-center gap-3 border-b border-n-weak px-5 py-4"
      >
        <span
          class="flex size-10 items-center justify-center rounded-xl bg-n-teal-9/10 text-n-teal-11"
          ><span
            :class="
              frame === 'reader'
                ? 'i-lucide-file-text'
                : frame === 'book'
                  ? 'i-lucide-calendar-plus'
                  : service.icon
            "
            class="size-5"
        /></span>
        <div class="flex-1">
          <p class="m-0 text-xs text-n-slate-11">
            {{
              t(
                frame === 'reader'
                  ? 'MEETINGS.PRIVATE'
                  : frame === 'book'
                    ? 'MEETINGS.GOOGLE_CALENDAR'
                    : service.label
              )
            }}
          </p>
          <h2
            :id="headingId"
            ref="headingElement"
            tabindex="-1"
            class="m-0 text-lg font-semibold outline-none"
          >
            {{ heading }}
          </h2>
        </div>
        <Button
          sm
          ghost
          slate
          icon="i-lucide-x"
          :aria-label="t('MEETINGS.CLOSE')"
          :disabled="saving"
          @click="leave()"
        />
      </header>
      <div v-if="leaveTarget" class="meeting-body min-h-0 overflow-y-auto p-5">
        <p class="m-0 text-sm text-n-slate-11">
          {{ t('MEETINGS.DISCARD_HELP') }}
        </p>
      </div>
      <div
        v-show="!leaveTarget"
        :key="mode"
        class="meeting-body min-h-0 overflow-y-auto p-5"
      >
        <p
          v-if="error"
          role="alert"
          class="mb-3 rounded-lg bg-n-alpha-ruby2 p-2 text-sm text-n-ruby-11"
        >
          {{ error }}
        </p>
        <p v-if="notice" role="status" class="mb-3 text-sm text-n-teal-11">
          {{ notice }}
        </p>
        <div v-if="mode === 'loading'">
          <div v-if="!error" role="status">
            <span class="sr-only">{{ t('MEETINGS.LOADING') }}</span>
            <div class="meeting-skeleton" aria-hidden="true">
              <div class="skeleton-field" />
              <div class="grid grid-cols-2 gap-3">
                <div class="skeleton-field" />
                <div class="skeleton-field" />
              </div>
              <div v-if="!meetingId" class="grid grid-cols-2 gap-3">
                <div class="skeleton-field" />
                <div class="skeleton-field" />
              </div>
              <div class="skeleton-field" />
              <div class="skeleton-field skeleton-long" />
            </div>
          </div>
        </div>
        <div v-else-if="mode === 'setup'" class="grid gap-3 text-sm">
          <p class="m-0">{{ t('MEETINGS.UNCONNECTED') }}</p>
          <p v-if="!calendar.admin">{{ t('MEETINGS.ADMIN_HELP') }}</p>
        </div>
        <form
          v-else-if="['book', 'reschedule'].includes(mode)"
          :id="editorFormId"
          class="grid gap-3.5"
          @submit.prevent="saveTime"
        >
          <fieldset
            v-if="mode === 'book'"
            class="grid gap-1 rounded-xl bg-n-alpha-2 p-1"
            :class="canCall ? 'grid-cols-3' : 'grid-cols-2'"
          >
            <legend class="sr-only">{{ t('MEETINGS.TYPE') }}</legend>
            <label
              v-for="type in types"
              :key="type.value"
              class="!m-0 flex min-w-0 cursor-pointer flex-col items-center justify-center gap-1 rounded-lg px-1 py-2 text-center text-xs sm:flex-row sm:gap-2 sm:text-sm font-medium focus-within:ring-2 focus-within:ring-n-brand"
              :class="
                form.meetingType === type.value
                  ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
                  : 'text-n-slate-11 hover:text-n-slate-12'
              "
            >
              <input
                v-model="form.meetingType"
                type="radio"
                name="meeting-type"
                class="sr-only"
                :value="type.value"
              />
              <span
                class="size-4 shrink-0"
                :class="[
                  type.icon,
                  { 'text-n-teal-11': form.meetingType === type.value },
                ]"
                aria-hidden="true"
              />
              {{ t(type.label) }}
            </label>
          </fieldset>
          <label v-if="mode === 'book'"
            >{{ t('MEETINGS.TITLE')
            }}<input
              v-model="form.title"
              type="text"
              required
              maxlength="160"
              class="!mb-0 mt-1 w-full"
          /></label>
          <div class="grid grid-cols-2 gap-3">
            <label class="text-sm font-medium"
              >{{ t('MEETINGS.DATE')
              }}<input
                v-model="form.date"
                type="date"
                required
                class="!mb-0 mt-1 w-full min-w-0" /></label
            ><label class="text-sm font-medium"
              >{{ t('MEETINGS.TIME')
              }}<input
                v-model="form.time"
                type="time"
                required
                class="!mb-0 mt-1 w-full min-w-0"
            /></label>
          </div>
          <div class="grid grid-cols-2 gap-3">
            <label class="min-w-0 text-sm font-medium">
              {{ t('MEETINGS.ZONE') }}
              <select v-model="zone" class="meeting-select !mb-0 mt-1 w-full">
                <option v-for="z in zones" :key="z" :value="z">
                  {{ z.replaceAll('_', ' ') }}
                </option>
              </select>
            </label>
            <label class="min-w-0 text-sm font-medium">
              {{ t('MEETINGS.LENGTH') }}
              <select
                v-model.number="form.duration"
                class="meeting-select !mb-0 mt-1 w-full"
              >
                <option v-for="n in [15, 30, 45, 60, 90]" :key="n" :value="n">
                  {{ t('MEETINGS.MINUTES', { n }) }}
                </option>
              </select>
            </label>
          </div>
          <label v-if="inPerson" class="text-sm font-medium">
            {{ t('MEETINGS.ADDRESS') }}
            <textarea
              v-model="form.location"
              name="location"
              rows="2"
              required
              maxlength="500"
              class="mt-1 !mb-0 !h-auto w-full"
              :placeholder="t('MEETINGS.ADDRESS_PLACEHOLDER')"
            />
          </label>
          <template v-if="mode === 'book'">
            <label class="text-sm font-medium"
              >{{ t('MEETINGS.GUEST') }}
              <span class="font-normal text-n-slate-11"
                >({{ t('MEETINGS.OPTIONAL') }})</span
              ><input
                v-model.trim="form.email"
                type="email"
                autocomplete="off"
                class="!mb-0 mt-1 w-full"
              /><small class="text-n-slate-11 font-normal">{{
                t('MEETINGS.GUEST_HELP')
              }}</small></label
            >
            <p class="m-0 flex items-center gap-2 text-xs text-n-slate-11">
              <span class="i-lucide-user-round size-4" />{{
                t('MEETINGS.HOST_LABEL', {
                  host: calendar.host_email || calendar.calendar_email,
                })
              }}
            </p>
          </template>
          <label class="text-sm font-medium">
            {{ t('MEETINGS.DESCRIPTION') }}
            <textarea
              v-model="form.description"
              :rows="inPerson ? 2 : 7"
              maxlength="4000"
              class="meeting-description mt-1 w-full !mb-0"
              :placeholder="t('MEETINGS.AGENDA')"
            />
            <small class="block font-normal text-n-slate-11">{{
              t(
                meetingType === 'whatsapp'
                  ? 'MEETINGS.CALL_HELP'
                  : 'MEETINGS.DESCRIPTION_HELP'
              )
            }}</small>
          </label>
        </form>
        <template v-else-if="mode === 'details' && meeting">
          <h3 class="text-lg font-semibold mb-1 break-words">
            {{ meeting.title }}
          </h3>
          <p class="text-sm mb-1">
            {{ when }} · {{ t('MEETINGS.MINUTES', { n: meeting.duration }) }}
          </p>
          <p class="text-xs text-n-slate-11 mb-3">
            {{ zone }} · {{ t('MEETINGS.' + statusKey(meeting)) }}
          </p>
          <div
            class="grid gap-2 rounded-xl border border-n-weak bg-n-alpha-1 p-3 text-sm"
          >
            <div v-if="inPerson" class="flex items-start gap-2">
              <span class="i-lucide-map-pin mt-0.5 size-4 shrink-0" />
              <a
                v-if="meeting.location"
                :href="
                  'https://www.google.com/maps/search/?api=1&query=' +
                  encodeURIComponent(meeting.location)
                "
                target="_blank"
                rel="noopener noreferrer"
                class="min-w-0 whitespace-pre-line break-words text-n-blue-11 hover:underline"
                :title="t('MEETINGS.MAPS')"
              >
                {{ meeting.location }}
              </a>
              <span v-else>{{ t('MEETINGS.MISSING_ADDRESS') }}</span>
            </div>
            <div class="flex gap-2">
              <span class="i-lucide-user-round size-4 shrink-0" /><span
                class="break-all"
                >{{
                  t('MEETINGS.HOST_LABEL', { host: meeting.hostEmail })
                }}</span
              >
            </div>
            <p v-if="meeting.guestEmail" class="m-0 break-all">
              {{ t('MEETINGS.EMAIL_SENT', { email: meeting.guestEmail }) }}
            </p>
            <p
              v-if="meeting.description"
              class="m-0 whitespace-pre-wrap break-words text-sm text-n-slate-11"
            >
              {{ meeting.description }}
            </p>
          </div>
          <div v-if="meeting.status !== 'cancelled'" class="mt-4">
            <template v-if="safeMeet(meeting.meetUrl)">
              <div class="mb-1 flex items-center justify-between gap-2">
                <label
                  :for="meetingLinkId"
                  class="!m-0 text-sm font-medium text-n-slate-12"
                  >{{ t('MEETINGS.MEETING_LINK') }}</label
                >
                <span role="status" class="text-xs text-n-teal-11">{{
                  linkCopied ? t('MEETINGS.LINK_COPIED') : ''
                }}</span>
              </div>
              <div
                class="mb-3 flex items-center gap-1 rounded-lg border border-n-weak bg-n-alpha-1 p-1 focus-within:border-n-brand"
              >
                <input
                  :id="meetingLinkId"
                  ref="meetingLinkInput"
                  type="text"
                  dir="ltr"
                  readonly
                  :value="meeting.meetUrl"
                  class="!m-0 !h-8 min-w-0 flex-1 !border-0 !bg-transparent !px-2 !py-0 text-sm !shadow-none"
                  @focus="$event.target.select()"
                />
                <Button
                  type="button"
                  sm
                  slate
                  faded
                  class="shrink-0"
                  :icon="linkCopied ? 'i-lucide-check' : 'i-lucide-copy'"
                  :label="t('MEETINGS.COPY_LINK')"
                  @click="copyMeetingLink"
                />
              </div>
            </template>
            <span
              v-else-if="meetingType === 'google_meet'"
              class="text-sm text-n-slate-11"
            >
              {{ t('MEETINGS.ABSENT_LINK') }}
            </span>
            <div
              v-if="googleCalendarUrl || meeting.calendarFile"
              class="mt-3 rounded-xl border border-n-weak p-3"
            >
              <span class="flex items-center gap-2 text-sm font-medium">
                <span class="i-lucide-calendar-plus size-4 text-n-teal-11" />
                {{ t('MEETINGS.GUEST_CALENDAR') }}
              </span>
              <div class="mt-2 flex flex-wrap items-center gap-2">
                <Button
                  v-if="googleCalendarUrl"
                  type="button"
                  sm
                  slate
                  faded
                  :icon="calendarCopied ? 'i-lucide-check' : 'i-lucide-copy'"
                  :label="t('MEETINGS.COPY_CALENDAR')"
                  @click="copyCalendarLink"
                />
                <Button
                  v-if="meeting.calendarFile"
                  type="button"
                  sm
                  slate
                  ghost
                  icon="i-lucide-download"
                  :label="t('MEETINGS.DOWNLOAD_CALENDAR')"
                  @click="downloadCalendar"
                />
              </div>
              <input
                v-if="showCalendarInput"
                ref="calendarLinkInput"
                readonly
                :value="googleCalendarUrl"
                class="mt-2 !mb-0 w-full"
                :aria-label="t('MEETINGS.GUEST_CALENDAR')"
              />
              <p
                role="status"
                class="mb-0 mt-1.5 text-xs"
                :class="calendarCopied ? 'text-n-teal-11' : 'text-n-slate-11'"
              >
                {{
                  t(
                    calendarCopied
                      ? 'MEETINGS.CALENDAR_COPIED'
                      : 'MEETINGS.CALENDAR_HELP'
                  )
                }}
              </p>
            </div>
          </div>
          <section
            v-if="meeting.status !== 'cancelled'"
            class="mt-5 border-t border-n-weak pt-3"
          >
            <div class="flex items-center justify-between">
              <h4 class="flex items-center gap-2 m-0 text-sm font-semibold">
                <span class="i-lucide-lock-keyhole size-4" />{{
                  t('MEETINGS.TRANSCRIPT')
                }}
              </h4>
              <Button
                sm
                ghost
                slate
                :label="
                  t(
                    meeting.hasTranscript
                      ? 'MEETINGS.READ_TRANSCRIPT'
                      : 'MEETINGS.ADD'
                  )
                "
                @click="enter(meeting.hasTranscript ? 'reader' : 'transcript')"
              />
            </div>
            <p
              v-if="!meeting.hasTranscript"
              class="my-1 text-xs text-n-slate-11"
            >
              {{ t('MEETINGS.NO_TRANSCRIPT') }}
            </p>
          </section>
        </template>
        <MeetingTranscriptReader
          v-else-if="mode === 'reader' && meeting"
          :meeting="meeting"
          :when="when"
        />
        <form
          v-else-if="mode === 'transcript'"
          :id="editorFormId"
          class="grid gap-3"
          @submit.prevent="saveTranscript"
        >
          <label class="text-sm"
            >{{ t('MEETINGS.TRANSCRIPT_HELP')
            }}<textarea
              v-model="transcript"
              rows="9"
              maxlength="250000"
              required
              class="transcript-editor mt-2 w-full"
              :placeholder="t('MEETINGS.PLACEHOLDER')"
            />
          </label>
        </form>
        <div v-else-if="mode === 'cancel'">
          <p class="text-sm">
            {{
              t(
                meeting.guestEmail
                  ? 'MEETINGS.CANCEL_WARNING'
                  : 'MEETINGS.CANCEL_NO_EMAIL'
              )
            }}
          </p>
        </div>
      </div>
      <footer
        class="meeting-footer border-t border-n-weak bg-n-solid-1"
        :class="{ 'reader-footer': mode === 'reader' && !leaveTarget }"
      >
        <template v-if="leaveTarget">
          <Button
            sm
            faded
            slate
            :label="t('MEETINGS.KEEP_EDITING')"
            @click="keepEditing"
          />
          <Button sm ruby :label="t('MEETINGS.DISCARD')" @click="discard" />
        </template>
        <template v-else-if="mode === 'book' || mode === 'reschedule'">
          <Button
            v-if="mode === 'reschedule'"
            type="button"
            sm
            ghost
            slate
            :label="t('MEETINGS.BACK')"
            @click="leave('details')"
          /><Button
            type="submit"
            :form="editorFormId"
            sm
            blue
            :is-loading="busy"
            :disabled="busy || (inPerson && !form.location.trim())"
            :label="t(mode === 'book' ? 'MEETINGS.BOOK' : 'MEETINGS.SAVE')"
          />
        </template>
        <template v-else-if="mode === 'transcript'">
          <Button
            sm
            ghost
            slate
            type="button"
            :label="t('MEETINGS.BACK')"
            @click="leave(editorBack)"
          /><Button
            sm
            blue
            type="submit"
            :form="editorFormId"
            :label="t('MEETINGS.SAVE_TEXT')"
            :disabled="busy || !transcript.trim()"
          />
        </template>
        <template v-else-if="mode === 'cancel'">
          <Button
            sm
            ghost
            slate
            :label="t('MEETINGS.KEEP')"
            @click="leave('details')"
          /><Button
            sm
            ruby
            :label="t('MEETINGS.CANCEL')"
            :disabled="busy"
            @click="cancelMeeting"
          />
        </template>
        <MeetingTranscriptActions
          v-else-if="mode === 'reader'"
          :meeting="meeting"
          @details="enter('details')"
          @edit="enter('transcript')"
        />
        <template
          v-else-if="mode === 'details' && meeting.status !== 'cancelled'"
        >
          <Button
            sm
            ghost
            slate
            icon="i-lucide-refresh-cw"
            :aria-label="t('MEETINGS.REFRESH')"
            :title="t('MEETINGS.REFRESH')"
            :disabled="busy"
            @click="refresh()"
          /><Button
            sm
            ghost
            slate
            :label="t('MEETINGS.RESCHEDULE')"
            :disabled="busy"
            @click="editTime"
          /><Button
            sm
            ghost
            ruby
            :label="t('MEETINGS.CANCEL')"
            :disabled="busy"
            @click="enter('cancel')"
          />
          <MeetingJoinLink
            v-if="safeMeet(meeting.meetUrl)"
            :href="meeting.meetUrl"
          />
        </template>
        <Button
          v-else-if="mode === 'details'"
          sm
          faded
          slate
          :label="
            t(
              meeting.hasTranscript
                ? 'MEETINGS.READ_TRANSCRIPT'
                : 'MEETINGS.ADD'
            )
          "
          @click="enter(meeting.hasTranscript ? 'reader' : 'transcript')"
        />
        <a
          v-else-if="mode === 'setup' && calendar.admin"
          class="text-n-blue-11 font-medium"
          :href="'/app/accounts/' + account + '/settings/general#meetings'"
          >{{ t('MEETINGS.SETTINGS') }}</a
        >
        <Button
          v-else-if="mode === 'loading' && error"
          sm
          :label="t('MEETINGS.RETRY')"
          @click="load"
        />
        <Button
          v-else
          sm
          ghost
          slate
          :label="t('MEETINGS.CLOSE')"
          @click="leave()"
        />
      </footer>
    </dialog>
  </Teleport>
</template>

<style scoped>
.meeting-dialog {
  --edge: clamp(0.75rem, 5dvh, 3rem);
  --available: calc(100dvh - 2 * var(--edge));
  position: fixed;
  inset: var(--edge) 0 auto;
  margin: 0 auto;
  width: min(30rem, calc(100vw - 1.5rem));
  max-width: none;
  max-height: var(--available);
  overflow: hidden;
}
.meeting-dialog[open] {
  display: flex;
  flex-direction: column;
}
.meeting-dialog[data-frame='book'] {
  height: min(50rem, var(--available));
}
.meeting-dialog[data-frame='reader'],
.meeting-dialog[data-frame='transcript'] {
  width: min(42rem, calc(100vw - 1.5rem));
  height: min(45rem, var(--available));
}
textarea.transcript-editor {
  height: clamp(12rem, 45dvh, 25rem);
  line-height: 1.65;
}
.meeting-dialog[data-frame='details'] {
  height: min(42rem, var(--available));
}
.meeting-dialog::backdrop {
  background: rgb(15 23 42 / 40%);
}
.meeting-body {
  overscroll-behavior: contain;
  scrollbar-gutter: stable;
  flex: 1 1 auto;
}
.meeting-footer {
  flex: 0 0 auto;
  margin-block-start: auto;
  padding: 0.75rem 1.25rem;
  padding-bottom: max(0.75rem, env(safe-area-inset-bottom));
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: flex-end;
  gap: 0.5rem;
}
@media (max-width: 34rem) {
  .reader-footer {
    display: grid;
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }
  .reader-footer > :is(a, button) {
    width: 100%;
    justify-content: center;
    margin: 0;
  }
}
.meeting-skeleton {
  display: grid;
  gap: 1.25rem;
}
.skeleton-field::before,
.skeleton-field::after {
  content: '';
  display: block;
  border-radius: 0.45rem;
  background: currentColor;
  opacity: 0.07;
}
.skeleton-field::before {
  width: 40%;
  max-width: 7rem;
  height: 0.75rem;
  margin: 0.25rem 0 0.5rem;
}
.skeleton-field::after {
  height: 2.5rem;
}
.skeleton-long::after {
  height: 7rem;
}
@media (prefers-reduced-motion: no-preference) {
  .meeting-dialog[open] {
    animation: meeting-in 150ms ease-out both;
  }
  .meeting-dialog[open]::backdrop {
    animation: meeting-fade 150ms ease-out both;
  }
  .meeting-dialog[data-closing='true'] {
    animation: meeting-out 110ms ease-in both;
  }
  .meeting-dialog[data-closing='true']::backdrop {
    animation: meeting-dim-out 110ms ease-in both;
  }
  .meeting-body {
    animation: meeting-fade 130ms ease-out;
  }
}
@keyframes meeting-in {
  from {
    opacity: 0;
    transform: translateY(4px);
  }
  to {
    opacity: 1;
    transform: none;
  }
}
@keyframes meeting-out {
  to {
    opacity: 0;
    transform: translateY(3px);
  }
}
@keyframes meeting-fade {
  from {
    opacity: 0;
  }
  to {
    opacity: 1;
  }
}
@keyframes meeting-dim-out {
  to {
    opacity: 0;
  }
}

textarea.meeting-description {
  height: auto;
}

select.meeting-select {
  appearance: none;
  cursor: pointer;
  padding-inline-end: 2.25rem;
  text-overflow: ellipsis;
  background-image: url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none' stroke='%2380838d' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'%3E%3Cpath d='m6 9 6 6 6-6'/%3E%3C/svg%3E");
  background-origin: padding-box;
  background-position: right 0.625rem center;
  background-repeat: no-repeat;
  background-size: 1rem;
}

:dir(rtl) select.meeting-select {
  background-position: left 0.625rem center;
}

@media (forced-colors: active) {
  select.meeting-select {
    appearance: auto;
    background-image: none;
  }
}
</style>
