<script setup>
import Button from 'dashboard/components-next/button/Button.vue';
import { call, checkPermission } from './session';

defineProps({
  account: { type: Number, required: true },
  conversation: { type: Number, required: true },
  name: { type: String, required: true },
  callingInboxId: { type: Number, default: undefined },
});
</script>

<template>
  <Button
    sm
    faded
    teal
    icon="i-lucide-phone"
    :label="$t('CLOUD_VOICE.CALL')"
    :disabled="!!call"
    @click="checkPermission(account, conversation, name, callingInboxId)"
  />
</template>
