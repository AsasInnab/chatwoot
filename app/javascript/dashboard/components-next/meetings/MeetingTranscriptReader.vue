<script setup>
import { computed, ref, watchEffect } from 'vue';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'next/button/Button.vue';
import { transcriptBlocks } from './transcript';

const props = defineProps({
  meeting: { type: Object, required: true },
  when: { type: String, required: true },
});
defineEmits(['details', 'edit']);
const { t } = useI18n();
const blocks = computed(() => transcriptBlocks(props.meeting.transcript));
const downloadUrl = ref('');
const feedback = ref('');
const filename = computed(() => {
  const title = props.meeting.title
    .replace(/[^\p{L}\p{M}\p{N} &()_-]+/gu, ' ')
    .trim();
  return (
    (Array.from(title).slice(0, 55).join('').trimEnd() ||
      String(props.meeting.id)) + '-transcript.txt'
  );
});
watchEffect(onCleanup => {
  const url = URL.createObjectURL(
    new Blob([props.meeting.transcript], { type: 'text/plain;charset=utf-8' })
  );
  downloadUrl.value = url;
  onCleanup(() => URL.revokeObjectURL(url));
});
async function copyTranscript() {
  try {
    await copyTextToClipboard(props.meeting.transcript);
    feedback.value = 'copied';
  } catch {
    feedback.value = 'error';
  }
}
</script>

<template>
  <div class="transcript-reader">
    <Button
      sm
      ghost
      slate
      icon="i-lucide-arrow-left"
      :label="t('MEETINGS.DETAILS')"
      @click="$emit('details')"
    />
    <h3 class="mt-3 mb-1 break-words text-xl font-semibold text-n-slate-12">
      {{ meeting.title }}
    </h3>
    <p class="m-0 text-sm text-n-slate-11">
      {{ when }} · {{ t('MEETINGS.MINUTES', { n: meeting.duration }) }}
    </p>
    <div class="my-4 flex flex-wrap items-center gap-2">
      <Button
        sm
        faded
        slate
        :icon="feedback === 'copied' ? 'i-lucide-check' : 'i-lucide-copy'"
        :label="t('MEETINGS.COPY_TRANSCRIPT')"
        @click="copyTranscript"
      />
      <a
        :href="downloadUrl"
        :download="filename"
        class="inline-flex h-8 items-center gap-1.5 rounded-lg bg-n-alpha-2 px-3 text-sm font-medium !text-n-slate-12 hover:bg-n-alpha-3 focus-visible:outline-n-brand"
        ><span aria-hidden="true" class="i-lucide-download size-4" />{{
          t('MEETINGS.EXPORT_TRANSCRIPT')
        }}</a
      >
      <Button
        sm
        ghost
        slate
        icon="i-lucide-pencil"
        :label="t('MEETINGS.EDIT')"
        @click="$emit('edit')"
      />
    </div>
    <p
      role="status"
      :class="feedback === 'error' ? 'mb-3 text-xs text-n-slate-11' : 'sr-only'"
    >
      {{
        feedback === 'copied'
          ? t('MEETINGS.TRANSCRIPT_COPIED')
          : feedback === 'error'
            ? t('MEETINGS.TRANSCRIPT_COPY_FAILED')
            : ''
      }}
    </p>
    <article
      :aria-label="t('MEETINGS.TRANSCRIPT')"
      class="border-t border-n-weak pt-5"
    >
      <div
        v-for="(block, index) in blocks"
        :key="index"
        class="transcript-block"
      >
        <div
          v-if="block.name"
          class="mb-1 flex flex-wrap items-baseline gap-x-2 text-sm"
        >
          <strong dir="auto" class="font-semibold text-n-slate-12">{{
            block.name
          }}</strong>
          <span
            v-if="block.time"
            class="text-xs tabular-nums text-n-slate-11"
            >{{ block.time.slice(1, -1) }}</span
          >
        </div>
        <p
          v-if="block.text"
          dir="auto"
          class="transcript-text m-0 text-n-slate-12"
        >
          {{ block.text }}
        </p>
      </div>
    </article>
  </div>
</template>

<style scoped>
.transcript-reader {
  max-width: 65ch;
  margin-inline: auto;
}
.transcript-block + .transcript-block {
  margin-top: 1.25rem;
}
.transcript-text {
  white-space: pre-wrap;
  overflow-wrap: anywhere;
  font-size: 0.9375rem;
  line-height: 1.7;
}
</style>
