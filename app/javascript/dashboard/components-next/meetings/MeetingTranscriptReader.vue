<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { transcriptBlocks } from './transcript';

const props = defineProps({
  meeting: { type: Object, required: true },
  when: { type: String, required: true },
});
const { t } = useI18n();
const blocks = computed(() => transcriptBlocks(props.meeting.transcript));
</script>

<template>
  <div class="transcript-reader">
    <h3 class="mt-0 mb-1 break-words text-xl font-semibold text-n-slate-12">
      {{ meeting.title }}
    </h3>
    <p class="m-0 text-sm text-n-slate-11">
      {{ when }} · {{ t('MEETINGS.MINUTES', { n: meeting.duration }) }}
    </p>
    <article
      :aria-label="t('MEETINGS.TRANSCRIPT')"
      class="mt-4 border-t border-n-weak pt-5"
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
