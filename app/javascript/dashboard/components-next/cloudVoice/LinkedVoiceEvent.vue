<script setup>
/* global axios */
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useEmitter } from 'dashboard/composables/emitter';
import { useCamelCase } from 'dashboard/composables/useTransformKeys';
import { messageTimestamp } from 'shared/helpers/timeHelper';
import Button from 'next/button/Button.vue';
import Popover from 'next/popover/Popover.vue';
import CallHistoryCard from './CallHistoryCard.vue';
import { groupCallHistory } from './callHistory';

const props = defineProps({
  marker: { type: Object, required: true },
  contactName: { type: String, default: '' },
  canReply: Boolean,
});
const emit = defineEmits(['loaded']);
const { t } = useI18n();
const label = key => t('CLOUD_VOICE.LINK.' + key);
const entry = ref(null);
const redirect = ref('');
const failed = ref(false);
const status = computed(
  () =>
    ({
      sent: label('SENT'),
      queued: label('QUEUED'),
      failed: label('FAILED'),
    })[redirect.value]
);

function display(data) {
  const [event] = groupCallHistory(data.messages);
  if (event.callHistory) {
    event.callHistory.message = {
      ...event.callHistory.message,
      id: props.marker.id,
    };
  }
  entry.value = event;
  redirect.value = data.redirect;
}

let request = 0;
async function load() {
  request += 1;
  const current = request;
  const { accountId, id } = props.marker;
  failed.value = false;
  try {
    const { data } = await axios.get(
      '/api/v1/accounts/' + accountId + '/linked_voice_events/' + id
    );
    if (current !== request) return;
    display(useCamelCase(data, { deep: true }));
    emit('loaded');
  } catch {
    if (current !== request) return;
    failed.value = true;
    entry.value = null;
  }
}
watch(
  () => props.marker.id,
  () => {
    if (props.marker.linkedVoiceEvent) {
      display(props.marker.linkedVoiceEvent);
      return;
    }
    entry.value = null;
    load();
  },
  { immediate: true }
);
useEmitter('linked-voice-updated', id => {
  if (id === props.marker.id) load();
});
</script>

<template>
  <CallHistoryCard
    v-if="entry?.callHistory"
    :call="entry.callHistory"
    :contact-name="contactName"
  />
  <li
    v-else
    :id="'message' + marker.id"
    :data-message-id="marker.id"
    class="message-bubble-container flex flex-col items-start gap-2 my-2 w-full"
  >
    <div v-if="!entry" class="flex items-center gap-2 text-xs text-n-slate-11">
      {{ label(failed ? 'UNAVAILABLE' : 'LOADING') }}
      <Button
        v-if="failed"
        sm
        ghost
        slate
        :label="label('RETRY')"
        @click="load"
      />
    </div>
    <template v-else>
      <article
        class="max-w-full w-fit bg-n-solid-1 rounded-2xl border border-n-weak shadow-sm px-4 py-3 text-n-slate-12"
      >
        <header class="flex items-center justify-between flex-wrap gap-3 mb-2">
          <Popover align="start">
            <template #default="{ isOpen }">
              <button
                type="button"
                class="inline-flex items-center gap-1.5 rounded-full px-2 py-1 text-xs font-medium bg-n-amber-3 text-n-amber-11 hover:bg-n-amber-4 aria-expanded:bg-n-amber-4 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
                :aria-expanded="isOpen"
                :aria-label="label('ABOUT')"
              >
                <span
                  class="i-lucide-phone-incoming size-3.5"
                  aria-hidden="true"
                />
                {{ label('BADGE') }}
                <span class="i-lucide-info size-3.5" aria-hidden="true" />
              </button>
            </template>
            <template #content="{ hide }">
              <div
                class="w-full md:w-72 p-4 text-sm text-n-slate-12 bg-n-solid-1"
              >
                <div class="flex items-center justify-between gap-3 mb-2">
                  <h3 class="font-semibold text-sm">{{ label('ABOUT') }}</h3>
                  <Button
                    xs
                    slate
                    ghost
                    icon="i-lucide-x"
                    :aria-label="$t('CLOUD_VOICE.CLOSE')"
                    @click="hide"
                  />
                </div>
                <p class="text-n-slate-11 leading-5">
                  {{ label('EXPLANATION') }}
                </p>
                <p class="mt-2 leading-5">{{ label('REPLY_FROM') }}</p>
              </div>
            </template>
          </Popover>
          <time class="text-xs text-n-slate-11">{{
            messageTimestamp(entry.createdAt, 'LLL d, h:mm a')
          }}</time>
        </header>
        <p
          v-if="entry.content"
          dir="auto"
          class="max-w-sm whitespace-pre-wrap break-words text-sm leading-6"
        >
          {{ entry.content }}
        </p>
        <template v-for="file in entry.attachments" :key="file.id">
          <a
            v-if="file.dataUrl"
            :href="file.dataUrl"
            target="_blank"
            rel="noopener noreferrer"
            class="flex items-center gap-1.5 text-sm text-n-blue-11 mt-2"
          >
            <span class="i-lucide-paperclip size-4" />{{
              file.fileName || label('ATTACHMENT')
            }}
          </a>
        </template>
        <a
          v-if="
            !entry.content && !entry.attachments?.some(file => file.dataUrl)
          "
          class="text-sm text-n-blue-11"
          :href="
            '/app/accounts/' +
            marker.accountId +
            '/conversations/' +
            entry.conversationId
          "
        >
          {{ label('OPEN') }}
        </a>
      </article>
      <div
        v-if="status"
        class="flex items-center gap-1.5 px-1 text-xs"
        :class="redirect === 'failed' ? 'text-n-ruby-11' : 'text-n-slate-11'"
      >
        <span
          :class="
            redirect === 'failed'
              ? 'i-lucide-circle-alert'
              : 'i-lucide-corner-down-right'
          "
          class="size-3.5 shrink-0"
        />
        {{ status }}
      </div>
      <p v-if="!canReply && status" class="px-1 text-xs text-n-slate-11">
        {{ label('CLOSED') }}
      </p>
    </template>
  </li>
</template>
