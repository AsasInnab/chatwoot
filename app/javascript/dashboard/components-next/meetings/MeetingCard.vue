<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'next/button/Button.vue';
import MeetingDialog from './MeetingDialog.vue';
import MeetingJoinLink from './MeetingJoinLink.vue';
import { displayTime, meetingService, statusKey, safeMeet } from './meeting';
const props = defineProps({
  meeting: { type: Object, required: true },
  account: Number,
  conversation: Number,
});
const { t } = useI18n();
const activeView = ref(null);
const service = computed(() => meetingService(props.meeting.meetingType));
const cancelled = computed(() => props.meeting.status === 'cancelled');
const canJoin = computed(
  () =>
    safeMeet(props.meeting.meetUrl) && statusKey(props.meeting) === 'SCHEDULED'
);
const date = computed(() => new Date(props.meeting.startsAt));
const month = computed(() =>
  date.value.toLocaleDateString(undefined, { month: 'short' })
);
</script>

<template>
  <li class="flex justify-end px-1 py-2" data-clarity-mask="True">
    <article
      class="w-full max-w-sm rounded-2xl border border-n-weak bg-n-solid-1 shadow-sm overflow-hidden"
    >
      <header
        class="flex flex-wrap items-center justify-between gap-x-3 gap-y-1 px-4 py-3"
      >
        <p
          class="m-0 flex items-center gap-1.5 text-sm font-medium text-n-slate-12"
        >
          <span
            aria-hidden="true"
            class="size-4 text-n-teal-11"
            :class="service.icon"
          />
          {{ t(service.label) }}
        </p>
        <p class="m-0 flex items-center gap-1 text-xs text-n-slate-11">
          <span
            aria-hidden="true"
            class="i-lucide-lock-keyhole size-3 shrink-0"
          />
          {{ t('MEETINGS.CARD_VISIBILITY') }}
        </p>
      </header>
      <button
        type="button"
        class="group flex w-full items-center gap-3 rounded-none px-4 py-4 text-start hover:bg-n-alpha-1 focus-visible:outline focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-n-brand"
        :aria-label="t('MEETINGS.VIEW_DETAILS_FOR', { title: meeting.title })"
        :title="t('MEETINGS.DETAILS')"
        aria-haspopup="dialog"
        @click="activeView = 'details'"
      >
        <span
          class="shrink-0 flex flex-col items-center justify-center w-12 h-14 rounded-lg"
          :class="
            cancelled
              ? 'bg-n-alpha-2 text-n-slate-11'
              : 'bg-n-teal-9/10 text-n-teal-11'
          "
        >
          <span class="uppercase text-xs font-semibold">{{ month }}</span
          ><span class="text-xl font-semibold">{{ date.getDate() }}</span>
        </span>
        <span class="min-w-0 flex-1">
          <span
            class="block text-base font-semibold text-n-slate-12 break-words"
          >
            {{ meeting.title }}
          </span>
          <span class="block text-xs text-n-slate-11">
            {{ displayTime(meeting.startsAt) }} ·
            {{ t('MEETINGS.MINUTES', { n: meeting.duration }) }}
          </span>
          <span
            v-if="meeting.location"
            class="mt-1 block break-words text-xs text-n-slate-11"
          >
            {{ meeting.location }}
          </span>
          <span
            class="mt-1 mb-0 text-xs font-medium"
            :class="
              cancelled
                ? 'inline-flex items-center gap-1 rounded-full bg-n-ruby-9/10 px-2 py-0.5 text-n-ruby-11'
                : 'block text-n-teal-11'
            "
          >
            <span
              v-if="cancelled"
              aria-hidden="true"
              class="i-lucide-circle-x size-3.5"
            />
            {{ t('MEETINGS.' + statusKey(meeting)) }}
          </span>
        </span>
        <span
          aria-hidden="true"
          class="i-lucide-chevron-right size-4 shrink-0 text-n-slate-10 group-hover:text-n-slate-12"
        />
      </button>
      <footer
        v-if="canJoin || meeting.hasTranscript"
        class="flex flex-wrap items-center gap-2 border-t border-n-weak px-4 py-2.5"
      >
        <MeetingJoinLink v-if="canJoin" :href="meeting.meetUrl" />
        <Button
          v-if="meeting.hasTranscript"
          sm
          faded
          slate
          icon="i-lucide-file-text"
          :label="t('MEETINGS.TRANSCRIPT')"
          @click="activeView = 'reader'"
        />
      </footer>
    </article>
    <MeetingDialog
      v-if="activeView"
      :account="account"
      :conversation="conversation"
      :meeting-id="meeting.id"
      :initial-view="activeView"
      @close="activeView = null"
    />
  </li>
</template>
