<script setup>
import { useI18n } from 'vue-i18n';

defineProps({ href: { type: String, required: true } });
const { t } = useI18n();
</script>

<template>
  <a
    :href="href"
    target="_blank"
    rel="noopener noreferrer"
    class="inline-flex h-8 items-center justify-center gap-1.5 whitespace-nowrap rounded-lg bg-n-brand px-3 text-sm font-medium !text-white hover:brightness-110 focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand"
  >
    <span aria-hidden="true" class="i-lucide-video size-4" />
    {{ t('MEETINGS.JOIN') }}
  </a>
</template>
