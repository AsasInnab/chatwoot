<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'next/button/Button.vue';
import MeetingDialog from './MeetingDialog.vue';
import MeetingJoinLink from './MeetingJoinLink.vue';
import { displayTime, statusKey, safeMeet } from './meeting';
const props = defineProps({
  meeting: { type: Object, required: true },
  account: Number,
  conversation: Number,
});
const { t } = useI18n();
const activeView = ref(null);
const cancelled = computed(() => props.meeting.status === 'cancelled');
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
      <header class="flex items-start justify-between gap-3 px-4 pt-3">
        <div class="min-w-0">
          <p
            class="m-0 flex items-center gap-1.5 text-sm font-medium text-n-slate-12"
          >
            <span
              aria-hidden="true"
              class="i-lucide-video size-4 text-n-teal-11"
            />
            {{ t('MEETINGS.SERVICE') }}
          </p>
          <p class="mt-1 mb-0 flex items-center gap-1 text-xs text-n-slate-11">
            <span
              aria-hidden="true"
              class="i-lucide-lock-keyhole size-3 shrink-0"
            />
            {{ t('MEETINGS.CARD_VISIBILITY') }}
          </p>
        </div>
        <Button
          v-if="!cancelled"
          sm
          faded
          slate
          class="shrink-0"
          icon="i-lucide-pencil"
          :label="t('MEETINGS.EDIT_ACTION')"
          :aria-label="t('MEETINGS.RESCHEDULE')"
          :title="t('MEETINGS.RESCHEDULE')"
          @click="activeView = 'reschedule'"
        />
      </header>
      <div class="flex items-center gap-3 px-4 py-4">
        <div
          class="shrink-0 flex flex-col items-center justify-center w-12 h-14 rounded-lg"
          :class="
            cancelled
              ? 'bg-n-alpha-2 text-n-slate-11'
              : 'bg-n-teal-9/10 text-n-teal-11'
          "
        >
          <span class="uppercase text-xs font-semibold">{{ month }}</span
          ><span class="text-xl font-semibold">{{ date.getDate() }}</span>
        </div>
        <div class="min-w-0">
          <h4 class="m-0 text-base font-semibold text-n-slate-12 break-words">
            {{ meeting.title }}
          </h4>
          <p class="m-0 text-xs text-n-slate-11">
            {{ displayTime(meeting.startsAt) }} ·
            {{ t('MEETINGS.MINUTES', { n: meeting.duration }) }}
          </p>
          <p
            class="mt-1 mb-0 text-xs font-medium"
            :class="
              cancelled
                ? 'inline-flex items-center gap-1 rounded-full bg-n-ruby-9/10 px-2 py-0.5 text-n-ruby-11'
                : 'text-n-teal-11'
            "
          >
            <span
              v-if="cancelled"
              aria-hidden="true"
              class="i-lucide-circle-x size-3.5"
            />
            {{ t('MEETINGS.' + statusKey(meeting)) }}
          </p>
        </div>
      </div>
      <footer
        class="flex flex-wrap items-center gap-2 border-t border-n-weak px-4 py-2.5"
      >
        <MeetingJoinLink
          v-if="safeMeet(meeting.meetUrl) && statusKey(meeting) === 'SCHEDULED'"
          :href="meeting.meetUrl"
        />
        <Button
          sm
          faded
          slate
          :icon="
            meeting.hasTranscript
              ? 'i-lucide-file-text'
              : 'i-lucide-calendar-days'
          "
          :label="
            t(meeting.hasTranscript ? 'MEETINGS.TRANSCRIPT' : 'MEETINGS.MANAGE')
          "
          @click="activeView = meeting.hasTranscript ? 'reader' : 'details'"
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
