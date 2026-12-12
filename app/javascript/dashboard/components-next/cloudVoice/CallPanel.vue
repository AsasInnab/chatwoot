<script setup>
import { computed, watch, onUnmounted } from 'vue';
import { useI18n } from 'vue-i18n';
import { useNow, useEventListener } from '@vueuse/core';
import Button from 'dashboard/components-next/button/Button.vue';
import {
  call,
  start,
  dismiss,
  decline,
  hangup,
  requestPermission,
  checkDelivery,
  mute,
  play,
  leave,
} from './session';

const props = defineProps({ account: { type: Number, required: true } });
const { tm, rt, t } = useI18n();
const deliveryReason = computed(() => {
  const code = call.value.deliveryError;
  if (code === 131042) return t('CLOUD_VOICE.DELIVERY.BILLING');
  if (code === 131047) return t('CLOUD_VOICE.DELIVERY.WINDOW');
  if (code === 131026) return t('CLOUD_VOICE.DELIVERY.UNREACHABLE');
  return t('CLOUD_VOICE.DELIVERY.OTHER');
});
const now = useNow({ interval: 1000 });
const elapsed = computed(() => {
  const seconds = Math.max(
    0,
    Math.floor((now.value.getTime() - call.value.started) / 1000)
  );
  return [Math.floor(seconds / 60), seconds % 60]
    .map(n => String(n).padStart(2, '0'))
    .join(':');
});
const ready = computed(() => ['ready', 'ringing'].includes(call.value.state));
const active = computed(() =>
  ['live', 'connecting', 'dialing', 'retry'].includes(call.value.state)
);
watch(() => props.account, leave);
useEventListener(window, 'pagehide', leave);
onUnmounted(leave);
</script>

<template>
  <section
    v-if="call && call.account === account"
    class="fixed bottom-5 end-5 z-50 w-80 max-w-[calc(100vw-2.5rem)] p-4 rounded-2xl bg-n-solid-1 shadow-xl ring-1 ring-n-slate-5 flex flex-col gap-4 text-n-slate-12"
    role="dialog"
    :aria-label="$t('CLOUD_VOICE.CALL')"
  >
    <div class="flex items-center gap-3">
      <div
        class="flex items-center justify-center size-10 shrink-0 rounded-full bg-n-teal-3 text-n-teal-11"
      >
        <span
          class="size-5"
          :class="
            call.state === 'ringing'
              ? 'i-lucide-phone-incoming'
              : 'i-lucide-phone'
          "
        />
      </div>
      <div class="flex-1 min-w-0">
        <h3 class="text-base font-semibold truncate">{{ call.name }}</h3>
        <p class="text-sm text-n-slate-11" aria-live="polite">
          {{ rt(tm('CLOUD_VOICE.STATES')[call.state]) }}
          <span v-if="call.code">{{
            $t('CLOUD_VOICE.CODE', { code: call.code })
          }}</span>
        </p>
      </div>
      <span
        v-if="call.state === 'live'"
        class="text-sm text-n-teal-11 tabular-nums"
      >
        {{ elapsed }}
      </span>
    </div>
    <div
      v-if="call.calling_number"
      class="flex items-center gap-2 text-xs text-n-slate-11"
    >
      <span class="i-lucide-phone-outgoing size-4" aria-hidden="true" />
      {{ $t('CLOUD_VOICE.LINK.VIA', { number: call.calling_number }) }}
    </div>
    <div
      v-if="call.deliveryError != null"
      role="alert"
      class="flex items-start gap-2.5 p-3 rounded-xl bg-n-ruby-2 text-n-ruby-11"
    >
      <span
        class="i-lucide-circle-alert size-4 shrink-0 mt-0.5"
        aria-hidden="true"
      />
      <div class="text-sm leading-5">
        <p class="font-medium">
          {{
            call.state === 'permission'
              ? $t('CLOUD_VOICE.DELIVERY.PREVIOUS')
              : $t('CLOUD_VOICE.DELIVERY.FAILED')
          }}
        </p>
        <p class="mt-1 text-n-slate-12">{{ deliveryReason }}</p>
        <p v-if="call.deliveryError" class="mt-2 text-xs">
          {{ $t('CLOUD_VOICE.CODE', { code: call.deliveryError }) }}
        </p>
      </div>
    </div>
    <p v-else-if="call.state === 'unconfirmed'" class="text-sm text-n-slate-11">
      {{ $t('CLOUD_VOICE.DELIVERY.WAIT') }}
    </p>
    <div
      v-if="call.state === 'permission' && call.can_request && call.template"
      class="p-3 rounded-xl bg-n-slate-2 text-sm whitespace-pre-line break-words"
    >
      <p class="mb-1 text-xs text-n-slate-11">
        {{ $t('CLOUD_VOICE.LINK.APPROVED') }}
      </p>
      {{ call.template }}
    </div>
    <label
      v-if="ready && call.purpose"
      class="flex items-start gap-2 p-3 rounded-xl bg-n-slate-2 cursor-pointer"
    >
      <input v-model="call.capture" type="checkbox" class="mt-1 shrink-0" />
      <span class="flex flex-col gap-1">
        <span class="font-medium text-sm">{{ $t('CLOUD_VOICE.RECORD') }}</span>
        <span class="text-xs leading-5 text-n-slate-11">{{
          $t('CLOUD_VOICE.NOTICE')
        }}</span>
      </span>
    </label>
    <p
      v-if="call.state === 'live' && call.capture"
      class="text-xs text-n-ruby-11 flex items-center gap-2"
    >
      <span class="rounded-full bg-n-ruby-9 size-2" />{{
        $t('CLOUD_VOICE.CAPTURE')
      }}
    </p>
    <p
      v-if="call.state === 'permission' && !call.can_request"
      class="text-xs text-n-slate-11"
    >
      {{
        call.calling_number
          ? $t('CLOUD_VOICE.LINK.WINDOW')
          : $t('CLOUD_VOICE.WINDOW')
      }}
    </p>
    <Button
      v-if="call.blocked"
      icon="i-lucide-volume-2"
      :label="$t('CLOUD_VOICE.PLAY')"
      @click="play"
    />
    <div v-if="call.state !== 'ending'" class="flex gap-2">
      <template v-if="active">
        <Button
          v-if="call.state === 'live'"
          class="flex-1"
          slate
          faded
          :icon="call.muted ? 'i-lucide-mic-off' : 'i-lucide-mic'"
          :label="
            call.muted ? $t('CLOUD_VOICE.UNMUTE') : $t('CLOUD_VOICE.MUTE')
          "
          @click="mute"
        />
        <Button
          class="flex-1"
          ruby
          icon="i-lucide-phone-off"
          :label="$t('CLOUD_VOICE.END')"
          @click="hangup"
        />
      </template>
      <template v-else>
        <Button
          v-if="call.state === 'ringing'"
          class="flex-1"
          ruby
          faded
          :label="$t('CLOUD_VOICE.DECLINE')"
          @click="decline"
        />
        <Button
          v-else
          class="flex-1"
          slate
          faded
          :label="$t('CLOUD_VOICE.CLOSE')"
          @click="dismiss"
        />
        <Button
          v-if="ready"
          class="flex-1"
          teal
          icon="i-lucide-phone"
          :label="
            call.state === 'ringing'
              ? $t('CLOUD_VOICE.ANSWER')
              : $t('CLOUD_VOICE.DIAL')
          "
          @click="start"
        />
        <Button
          v-if="call.state === 'unconfirmed' && call.receiptId"
          icon="i-lucide-refresh-cw"
          :label="$t('CLOUD_VOICE.DELIVERY.CHECK')"
          @click="checkDelivery()"
        />
        <Button
          v-if="call.state === 'permission' && call.can_request"
          teal
          :label="$t('CLOUD_VOICE.ASK')"
          @click="requestPermission"
        />
      </template>
    </div>
  </section>
  <template v-else />
</template>
