<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'next/button/Button.vue';
import MeetingDialog from './MeetingDialog.vue';
import { displayTime, statusKey, safeMeet } from './meeting';
const props = defineProps({
  meeting: { type: Object, required: true },
  account: Number,
  conversation: Number,
});
const { t } = useI18n();
const open = ref(false);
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
        class="flex items-center justify-between gap-2 px-4 pt-3 text-xs text-n-slate-11"
      >
        <span class="flex items-center gap-1.5"
          ><span class="i-lucide-video size-4 text-n-teal-11" />{{
            t('MEETINGS.SERVICE')
          }}</span
        ><span class="flex items-center gap-1"
          ><span class="i-lucide-lock-keyhole size-3" />{{
            t('MEETINGS.PRIVATE')
          }}</span
        >
      </header>
      <div class="flex items-center gap-3 px-4 py-4">
        <div
          class="shrink-0 flex flex-col items-center justify-center w-12 h-14 rounded-lg bg-n-teal-9/10 text-n-teal-11"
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
          <p class="mt-1 mb-0 text-xs font-medium text-n-teal-11">
            {{ t('MEETINGS.' + statusKey(meeting)) }}
          </p>
        </div>
      </div>
      <footer
        class="flex flex-wrap items-center gap-2 border-t border-n-weak px-3 py-2"
      >
        <a
          v-if="safeMeet(meeting.meetUrl) && statusKey(meeting) === 'SCHEDULED'"
          class="px-2 text-sm font-medium text-n-blue-11"
          :href="meeting.meetUrl"
          target="_blank"
          rel="noopener noreferrer"
          >{{ t('MEETINGS.JOIN') }}</a
        >
        <Button
          sm
          ghost
          slate
          :icon="
            meeting.hasTranscript
              ? 'i-lucide-file-text'
              : 'i-lucide-calendar-days'
          "
          :label="
            t(meeting.hasTranscript ? 'MEETINGS.TRANSCRIPT' : 'MEETINGS.MANAGE')
          "
          @click="open = true"
        />
      </footer>
    </article>
    <MeetingDialog
      v-if="open"
      :account="account"
      :conversation="conversation"
      :meeting-id="meeting.id"
      @close="open = false"
    />
  </li>
</template>
