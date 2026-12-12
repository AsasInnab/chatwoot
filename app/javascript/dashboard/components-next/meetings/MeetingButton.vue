<script setup>
import { ref } from 'vue';
import Button from 'next/button/Button.vue';
import MeetingDialog from './MeetingDialog.vue';
defineProps({
  account: Number,
  conversation: Number,
  contact: Object,
  canCall: Boolean,
});
const open = ref(false);
</script>

<template>
  <Button
    sm
    faded
    slate
    icon="i-lucide-calendar-plus"
    :aria-label="$t('MEETINGS.ACTION')"
    :title="$t('MEETINGS.ACTION')"
    @click="open = true"
  />
  <MeetingDialog
    v-if="open"
    :account="account"
    :conversation="conversation"
    :contact="contact"
    :can-call="canCall"
    @close="open = false"
  />
</template>
