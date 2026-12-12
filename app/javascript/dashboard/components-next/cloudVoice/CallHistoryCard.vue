<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { downloadFile } from '@chatwoot/utils';
import { messageTimestamp } from 'shared/helpers/timeHelper';
import { transcriptTurns } from './callHistory';
import AudioChip from '../message/chips/Audio.vue';

const props = defineProps({
  call: { type: Object, required: true },
  contactName: { type: String, default: '' },
});
const { t } = useI18n();
const expanded = ref(false);

async function toggleTranscript(event) {
  const card = event.currentTarget.closest('article');
  expanded.value = !expanded.value;
  await nextTick();
  if (expanded.value) card?.scrollIntoView({ block: 'nearest' });
}
const details = computed(() => props.call.info);
const message = computed(() => props.call.message);
const parts = computed(() => props.call.parts);
const incoming = computed(() => details.value.direction === 'incoming');
const missed = computed(() =>
  ['declined', 'missed', 'unanswered'].includes(details.value.state)
);
const label = key => t(`CLOUD_VOICE.HISTORY.${key}`);
const status = computed(() => {
  const { state, seconds } = details.value;
  if (state !== 'ended') return label(state.toUpperCase());
  if (seconds == null) return '';
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
});
const pending = computed(() => {
  const { capture, state } = details.value;
  const { audio, transcript, failed } = parts.value;
  if (state !== 'ended' || !capture || failed || (audio && transcript))
    return '';
  if (audio) return label('TEXT_PENDING');
  return label(transcript ? 'AUDIO_PENDING' : 'PENDING');
});
const transcript = computed(() => {
  const raw = parts.value.transcript?.content || '';
  const body = raw.replace(/^[^\n]*\r?\n\r?\n/, '').trim();
  return body === raw &&
    !raw.includes('\n') &&
    /^WhatsApp call transcript #\d+$/.test(raw)
    ? ''
    : body;
});
const recovered = computed(() =>
  parts.value.transcript?.content
    ?.split('\n', 1)[0]
    .includes('recovered from audio with Whisper')
);
const turns = computed(() =>
  transcriptTurns(transcript.value, {
    recovered: recovered.value,
    agent: message.value.sender?.name || message.value.sender?.availableName,
    customer: props.contactName,
  })
);
const documentUrl = computed(
  () => parts.value.transcript?.attachments?.[0]?.dataUrl
);
const download = () =>
  downloadFile({ url: documentUrl.value, type: 'file', extension: 'json' });
</script>

<template>
  <li
    :id="`message${message.id}`"
    :data-message-id="message.id"
    class="message-bubble-container flex justify-end w-full my-1.5"
  >
    <article
      class="call-history text-n-slate-12"
      :aria-label="$t('CLOUD_VOICE.CALL')"
    >
      <header class="flex items-center gap-3">
        <span
          class="call-badge grid place-items-center shrink-0 rounded-full"
          :class="
            missed ? 'bg-n-ruby-3 text-n-ruby-11' : 'bg-n-teal-4 text-n-teal-11'
          "
        >
          <span
            class="size-5"
            :class="
              missed
                ? 'i-lucide-phone-missed'
                : incoming
                  ? 'i-lucide-phone-incoming'
                  : 'i-lucide-phone-outgoing'
            "
          />
        </span>
        <div class="min-w-0 flex-1">
          <div class="font-semibold text-sm">{{ $t('CLOUD_VOICE.CALL') }}</div>
          <div class="flex items-center gap-1.5 text-xs text-n-slate-11 mt-0.5">
            <span>{{ label(incoming ? 'INCOMING' : 'OUTGOING') }}</span>
            <template v-if="status">
              <span>·</span
              ><span
                class="tabular-nums"
                :class="{ 'text-n-ruby-11': missed }"
                >{{ status }}</span
              >
            </template>
          </div>
        </div>
        <span class="inline-flex items-center gap-1 text-xs text-n-slate-11">
          <span class="i-lucide-lock-keyhole size-3" />{{ label('PRIVATE') }}
        </span>
      </header>
      <div
        v-if="parts.audio"
        :id="`message${parts.audio.id}`"
        class="recording mt-3"
      >
        <AudioChip
          :attachment="parts.audio.attachments[0]"
          :show-transcribed-text="false"
        />
      </div>
      <div
        v-if="parts.transcript"
        :id="`message${parts.transcript.id}`"
        class="transcript mt-3"
      >
        <button
          type="button"
          class="transcript-toggle flex items-center w-full gap-2 text-sm font-medium"
          :aria-expanded="expanded"
          :aria-controls="`transcript-${message.id}`"
          @click="toggleTranscript"
        >
          <span class="i-lucide-text-quote size-4 text-n-teal-11" />
          {{ label('TRANSCRIPT') }}
          <span
            class="i-lucide-chevron-down size-4 ms-auto transition-transform"
            :class="{ 'rotate-180': expanded }"
          />
        </button>
        <div v-show="expanded" :id="`transcript-${message.id}`" class="pb-3">
          <div class="transcript-body" dir="auto">
            <template v-if="turns.length">
              <div v-for="(turn, index) in turns" :key="index" class="turn">
                <span v-if="turn.role" class="speaker">
                  <bdi>{{ turn.name || label(turn.role) }}</bdi>
                  <span v-if="turn.name" class="font-normal text-n-slate-11">
                    · {{ label(turn.role) }}
                  </span>
                </span>
                <span>{{ turn.text }}</span>
              </div>
            </template>
            <span v-else>{{ label('EMPTY') }}</span>
          </div>
          <div
            class="mt-2 flex items-center flex-wrap gap-2 text-xs text-n-slate-11"
          >
            <span v-if="recovered">{{ label('RECOVERED') }}</span>
            <button
              v-if="documentUrl"
              class="download inline-flex items-center gap-1"
              type="button"
              @click="download"
            >
              <span class="i-lucide-download size-3.5" />{{ label('DOWNLOAD') }}
            </button>
          </div>
        </div>
      </div>
      <div
        v-if="pending"
        class="mt-3 flex items-center gap-1.5 text-xs text-n-slate-11"
        role="status"
      >
        <span class="size-3.5 i-lucide-clock-3" />{{ pending }}
      </div>
      <div
        v-if="parts.failed && (!parts.audio || !parts.transcript)"
        :id="`message${parts.failed.id}`"
        class="text-xs mt-2 text-n-ruby-11"
      >
        {{ parts.failed.content }}
      </div>
      <footer
        class="flex items-center justify-between gap-2 text-xs text-n-slate-11"
        :class="{ 'mt-3': !parts.transcript }"
      >
        <span class="truncate">{{ message.sender?.name }}</span>
        <time
          class="shrink-0"
          :datetime="new Date(message.createdAt * 1000).toISOString()"
          >{{ messageTimestamp(message.createdAt, 'LLL d, h:mm a') }}</time
        >
      </footer>
    </article>
  </li>
</template>

<style scoped>
.call-history {
  box-sizing: border-box;
  width: min(100%, 25rem);
  min-width: 0;
  background: #f6fbfa;
  border: 1px solid #cce5df;
  border-radius: 16px;
  padding: 15px 16px 12px;
  box-shadow: 0 1px 2px #10182808;
  --divider: #d8eae6;
  --accent: #087866;
}
.dark .call-history {
  background: #172928;
  border-color: #2b4744;
  --divider: #304744;
  --accent: #7ddfc8;
}
.call-badge {
  width: 38px;
  height: 38px;
}
.recording :deep(.rounded-xl) {
  border: 0;
  background: #12846c0e;
  box-shadow: none;
}
.recording :deep(input) {
  min-width: 0;
  accent-color: var(--accent);
}
.recording :deep(.flex-1) {
  min-width: 0;
}
.recording :deep(button:first-child) {
  color: var(--accent);
}
.transcript {
  border-top: 1px solid var(--divider);
}
.transcript-toggle,
.download {
  background: none;
  border: 0;
  color: inherit;
  padding: 0;
  cursor: pointer;
}
.transcript-toggle {
  min-height: 42px;
}
.transcript-toggle:hover,
.download {
  color: var(--accent);
}
.transcript-body {
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  font-size: 14px;
  line-height: 1.55;
  max-height: 17rem;
  overflow-y: auto;
}
.turn + .turn {
  margin-top: 9px;
}
.speaker {
  display: block;
  font-weight: 600;
  font-size: 12px;
  color: var(--accent);
  margin-bottom: 1px;
}
</style>
