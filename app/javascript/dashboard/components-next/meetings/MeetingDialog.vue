<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  watch,
  reactive,
  ref,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'next/button/Button.vue';
import {
  asMeeting,
  calendarPath,
  displayTime,
  localFields,
  localZone,
  meetingDescriptionTemplate,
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
  meetingId: { type: Number, default: null },
});
const emit = defineEmits(['close']);
const { t } = useI18n();
const dialog = ref(null);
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
  title: t('MEETINGS.DEFAULT_TITLE', {
    name: props.contact.name || t('MEETINGS.DEFAULT_NAME'),
  }),
  ...localFields(defaults, zone.value),
  duration: 30,
  email: props.contact.email || '',
  description: descriptionTemplate.text,
});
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
const heading = computed(() =>
  t(
    'MEETINGS.' +
      ({
        book: 'NEW',
        reschedule: 'RESCHEDULE',
        transcript: 'TRANSCRIPT',
        cancel: 'CANCEL',
        setup: 'SETUP',
      }[mode.value] || 'DETAILS')
  )
);
function enter(view) {
  mode.value = view;
  error.value = '';
  notice.value = '';
}
function accept(raw) {
  meeting.value = asMeeting(raw);
  transcript.value = meeting.value.transcript || '';
  enter('details');
}
async function run(fn) {
  if (busy.value) return;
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
  }
}
async function load() {
  await run(async () => {
    if (props.meetingId) {
      accept((await window.axios.get(detailsUrl())).data);
      return;
    }
    const response = await window.axios.get(calendarPath(props.account));
    calendar.value = response.data;
    enter(calendar.value.connected ? 'book' : 'setup');
  });
}
onMounted(async () => {
  await nextTick();
  dialog.value?.showModal();
  await load();
});
onBeforeUnmount(() => {
  alive = false;
  clearTimeout(refreshTimer);
});
function close() {
  if (!busy.value) emit('close');
}
function editTime() {
  Object.assign(
    form,
    localFields(new Date(meeting.value.startsAt), zone.value),
    {
      duration: meeting.value.duration,
      description: meeting.value.description || '',
    }
  );
  enter('reschedule');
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
    if (mode.value === 'reschedule') {
      accept((await window.axios.patch(detailsUrl(), params)).data);
      return;
    }
    Object.assign(params, {
      title: form.title.trim(),
      guest_email: form.email.trim(),
    });
    const signature = JSON.stringify(params);
    try {
      const prior = JSON.parse(
        sessionStorage.getItem(requestStorage) || 'null'
      );
      if (prior?.signature === signature) requestKey = prior.key;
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
  });
}
async function refresh(manual = true) {
  if (!manual && mode.value !== 'details') return;
  await run(async () =>
    accept((await window.axios.post(detailsUrl() + '/refresh')).data)
  );
}
async function saveTranscript() {
  await run(async () => {
    accept(
      (
        await window.axios.post(detailsUrl() + '/transcript', {
          transcript: transcript.value,
        })
      ).data
    );
    notice.value = t('MEETINGS.SAVED');
  });
}
async function cancelMeeting() {
  await run(async () => accept((await window.axios.delete(detailsUrl())).data));
}
function invitation() {
  const m = meeting.value;
  return (
    t('MEETINGS.CONFIRM', {
      title: m.title,
      when: when.value,
      zone: zone.value,
      duration: m.duration,
      url: m.meetUrl,
    }) + (m.description ? '\n\n' + m.description : '')
  );
}
async function copyBotRequest() {
  const m = meeting.value;
  const thread =
    window.location.origin +
    '/app/accounts/' +
    props.account +
    '/conversations/' +
    props.conversation;
  try {
    await copyTextToClipboard(
      t('MEETINGS.BOT_PROMPT', {
        url: m.meetUrl,
        when: when.value,
        zone: zone.value,
        thread,
        title: m.title,
      })
    );
    notice.value = t('MEETINGS.BOT_COPIED');
  } catch {
    error.value = t('MEETINGS.ERROR');
  }
}
async function copyInvite() {
  try {
    await copyTextToClipboard(invitation());
    notice.value = t('MEETINGS.COPIED');
  } catch {
    error.value = t('MEETINGS.ERROR');
  }
}
function draft() {
  emitter.emit(BUS_EVENTS.MEETING_INVITATION, {
    account: props.account,
    conversation: props.conversation,
    text: invitation(),
  });
  close();
}
function scheduleRefresh() {
  clearTimeout(refreshTimer);
  if (alive && meeting.value?.status === 'preparing' && refreshCount < 5) {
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
      class="fixed inset-0 m-auto max-h-[90dvh] w-[min(30rem,94vw)] max-w-full overflow-y-auto rounded-2xl border border-n-weak bg-n-solid-1 p-0 text-n-slate-12 shadow-2xl backdrop:bg-black/50"
      aria-labelledby="meeting-heading"
      @cancel.prevent="close"
    >
      <header class="flex items-center gap-3 border-b border-n-weak px-5 py-4">
        <span
          class="flex size-10 items-center justify-center rounded-xl bg-n-teal-9/10 text-n-teal-11"
          ><span class="i-lucide-video size-5"
        /></span>
        <div class="flex-1">
          <p class="m-0 text-xs text-n-slate-11">{{ t('MEETINGS.SERVICE') }}</p>
          <h2 id="meeting-heading" class="m-0 text-lg font-semibold">
            {{ heading }}
          </h2>
        </div>
        <Button
          sm
          ghost
          slate
          icon="i-lucide-x"
          :aria-label="t('MEETINGS.CLOSE')"
          :disabled="busy"
          @click="close"
        />
      </header>
      <div class="p-5">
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
          <Button v-if="error" sm :label="t('MEETINGS.RETRY')" @click="load" />
          <p v-else class="text-sm">{{ t('MEETINGS.LOADING') }}</p>
        </div>
        <div v-else-if="mode === 'setup'" class="grid gap-3 text-sm">
          <p class="m-0">{{ t('MEETINGS.UNCONNECTED') }}</p>
          <a
            v-if="calendar.admin"
            class="text-n-blue-11 font-medium"
            :href="'/app/accounts/' + account + '/settings/general#meetings'"
            >{{ t('MEETINGS.SETTINGS') }}</a
          >
          <p v-else>{{ t('MEETINGS.ADMIN_HELP') }}</p>
        </div>
        <form
          v-else-if="['book', 'reschedule'].includes(mode)"
          class="grid gap-3.5"
          @submit.prevent="saveTime"
        >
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
              rows="8"
              maxlength="4000"
              class="meeting-description mt-1 w-full !mb-0"
              :placeholder="t('MEETINGS.AGENDA')"
            />
            <small class="block font-normal text-n-slate-11">{{
              t('MEETINGS.DESCRIPTION_HELP')
            }}</small>
          </label>
          <div class="flex justify-end gap-2 border-t border-n-weak pt-4">
            <Button
              v-if="mode === 'reschedule'"
              type="button"
              sm
              ghost
              slate
              :label="t('MEETINGS.BACK')"
              @click="enter('details')"
            /><Button
              type="submit"
              sm
              blue
              :is-loading="busy"
              :disabled="busy"
              :label="t(mode === 'book' ? 'MEETINGS.BOOK' : 'MEETINGS.SAVE')"
            />
          </div>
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
          <div
            v-if="meeting.status !== 'cancelled'"
            class="mt-3 flex flex-wrap items-center gap-2"
          >
            <template v-if="safeMeet(meeting.meetUrl)">
              <a
                class="inline-flex items-center gap-1 rounded-lg bg-n-brand px-3 py-1.5 text-sm text-white"
                target="_blank"
                rel="noopener noreferrer"
                :href="meeting.meetUrl"
                >{{ t('MEETINGS.JOIN')
                }}<span class="i-lucide-arrow-up-right size-4" /></a
              ><Button
                sm
                faded
                slate
                icon="i-lucide-message-square"
                :label="t('MEETINGS.DRAFT')"
                @click="draft"
              /><Button
                sm
                ghost
                slate
                icon="i-lucide-copy"
                :title="t('MEETINGS.COPY')"
                :aria-label="t('MEETINGS.COPY')"
                @click="copyInvite"
              />
            </template>
            <span v-else class="text-sm text-n-slate-11">{{
              t('MEETINGS.ABSENT_LINK')
            }}</span>
          </div>
          <Button
            v-if="safeMeet(meeting.meetUrl) && meeting.status !== 'cancelled'"
            class="mt-2"
            sm
            ghost
            slate
            icon="i-lucide-clipboard"
            :label="t('MEETINGS.BOT_REQUEST')"
            @click="copyBotRequest"
          />
          <section class="mt-5 border-t border-n-weak pt-3">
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
                  t(meeting.hasTranscript ? 'MEETINGS.EDIT' : 'MEETINGS.ADD')
                "
                @click="enter('transcript')"
              />
            </div>
            <p
              v-if="meeting.hasTranscript"
              class="max-h-64 overflow-y-auto whitespace-pre-wrap break-words text-sm"
            >
              {{ meeting.transcript }}
            </p>
            <p v-else class="my-1 text-xs text-n-slate-11">
              {{ t('MEETINGS.NO_TRANSCRIPT') }}
            </p>
          </section>
          <footer
            v-if="meeting.status !== 'cancelled'"
            class="flex flex-wrap gap-1 mt-4 border-t border-n-weak pt-3"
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
          </footer>
        </template>
        <form
          v-else-if="mode === 'transcript'"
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
              class="mt-2 w-full"
              :placeholder="t('MEETINGS.PLACEHOLDER')"
            />
          </label>
          <div class="flex justify-end gap-2">
            <Button
              sm
              ghost
              slate
              type="button"
              :label="t('MEETINGS.BACK')"
              @click="enter('details')"
            /><Button
              sm
              blue
              type="submit"
              :label="t('MEETINGS.SAVE_TEXT')"
              :disabled="busy || !transcript.trim()"
            />
          </div>
        </form>
        <div v-else-if="mode === 'cancel'">
          <p class="text-sm">{{ t('MEETINGS.CANCEL_WARNING') }}</p>
          <div class="flex gap-2 justify-end">
            <Button
              sm
              ghost
              slate
              :label="t('MEETINGS.KEEP')"
              @click="enter('details')"
            /><Button
              sm
              ruby
              :label="t('MEETINGS.CANCEL')"
              :disabled="busy"
              @click="cancelMeeting"
            />
          </div>
        </div>
      </div>
    </dialog>
  </Teleport>
</template>

<style scoped>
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
