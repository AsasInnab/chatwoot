<script setup>
import { computed, ref, watchEffect } from 'vue';
import { useI18n } from 'vue-i18n';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import Button from 'next/button/Button.vue';

const props = defineProps({
  meeting: { type: Object, required: true },
});
defineEmits(['details', 'edit']);
const { t } = useI18n();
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
  <Button
    sm
    ghost
    slate
    class="me-auto"
    icon="i-lucide-arrow-left"
    :label="t('MEETINGS.DETAILS')"
    @click="$emit('details')"
  />
  <Button
    sm
    ghost
    slate
    icon="i-lucide-pencil"
    :label="t('MEETINGS.EDIT')"
    @click="$emit('edit')"
  />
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
  <p
    role="status"
    :class="
      feedback === 'error'
        ? 'col-span-full basis-full m-0 text-xs text-n-slate-11'
        : 'sr-only'
    "
  >
    {{
      feedback === 'copied'
        ? t('MEETINGS.TRANSCRIPT_COPIED')
        : feedback === 'error'
          ? t('MEETINGS.TRANSCRIPT_COPY_FAILED')
          : ''
    }}
  </p>
</template>
