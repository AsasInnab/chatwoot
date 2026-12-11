<script setup>
import { computed, ref, watch } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const props = defineProps({ inbox: { type: Object, required: true } });
const { t } = useI18n();
const store = useStore();
const label = (key, params) => t(`CLOUD_VOICE.ANNOUNCEMENT.${key}`, params);
const PURPOSE_LIMIT = 250;
const MESSAGE_LIMIT = 1024;
const saving = ref(false);
const fallback = computed(() => props.inbox.cloud_voice_default_purpose || '');
const saved = computed(() => props.inbox.cloud_voice_purpose || fallback.value);
const language = computed(() => props.inbox.cloud_voice_language);
const draft = ref(saved.value);
const purpose = computed(() => draft.value.trim().replace(/\s+/g, ' '));
const defaultMessage = computed(
  () => props.inbox.cloud_voice_default_permission_message
);
const savedMessage = computed(
  () => props.inbox.cloud_voice_permission_message ?? defaultMessage.value
);
const messageDraft = ref(savedMessage.value);
const message = computed(() => messageDraft.value?.trim());
const purposeChanged = computed(() => purpose.value !== saved.value);
const messageChanged = computed(() => message.value !== savedMessage.value);
const canSave = computed(
  () =>
    !saving.value &&
    (purposeChanged.value || messageChanged.value) &&
    (!purposeChanged.value || !!purpose.value)
);

watch(savedMessage, value => {
  messageDraft.value = value;
});

watch(saved, value => {
  draft.value = value;
});

async function save() {
  if (!canSave.value) return;
  saving.value = true;
  try {
    const changes = { id: props.inbox.id, formData: false };
    if (purposeChanged.value) {
      changes.cloud_voice_purpose =
        purpose.value === fallback.value ? null : purpose.value;
    }
    if (messageChanged.value) {
      changes.cloud_voice_permission_message =
        message.value === defaultMessage.value ? null : message.value;
    }
    await store.dispatch('inboxes/updateInbox', changes);
    useAlert(label('SAVED'));
  } catch {
    useAlert(label('ERROR'));
  } finally {
    saving.value = false;
  }
}
</script>

<template>
  <form class="flex flex-col gap-5 max-w-2xl" @submit.prevent="save">
    <div class="flex gap-3">
      <div
        class="flex items-center justify-center size-10 shrink-0 rounded-xl bg-n-teal-3 text-n-teal-11"
      >
        <span class="i-lucide-phone-call size-5" aria-hidden="true" />
      </div>
      <div>
        <h2 class="text-base font-semibold text-n-slate-12">
          {{ label('TITLE') }}
        </h2>
        <p class="mt-1 text-sm leading-5 text-n-slate-11">
          {{ label('DESCRIPTION') }}
        </p>
      </div>
    </div>
    <TextArea
      id="cloud-voice-purpose"
      v-model="draft"
      :label="label('LABEL')"
      :max-length="PURPOSE_LIMIT"
      :disabled="saving"
      show-character-count
      auto-height
    />
    <div
      class="flex flex-col gap-2 p-4 rounded-xl bg-n-slate-2 border border-n-weak"
    >
      <div class="flex items-center gap-2 text-sm font-medium text-n-slate-11">
        <span class="i-lucide-audio-lines size-4" aria-hidden="true" />
        {{ label('PREVIEW') }}
      </div>
      <p v-if="!purpose" class="text-sm text-n-ruby-11">{{ label('EMPTY') }}</p>
      <p v-else class="text-sm leading-6 text-n-slate-12 break-words">
        {{
          language?.startsWith('en')
            ? label('PREFIX')
            : label('LOCALIZED', { language })
        }}
        <strong class="text-n-teal-11 font-semibold">{{ purpose }}</strong>
      </p>
    </div>
    <div v-if="fallback && purpose !== fallback" class="flex justify-end">
      <NextButton
        type="button"
        ghost
        slate
        :disabled="saving"
        :label="label('RESET')"
        @click="draft = fallback"
      />
    </div>
    <section
      v-if="defaultMessage"
      class="flex flex-col gap-4 pt-5 border-t border-n-weak"
    >
      <div class="flex gap-3">
        <div
          class="flex items-center justify-center size-10 shrink-0 rounded-xl bg-n-teal-3 text-n-teal-11"
        >
          <span class="i-lucide-message-circle size-5" aria-hidden="true" />
        </div>
        <div>
          <h2 class="text-base font-semibold text-n-slate-12">
            {{ label('PERMISSION_TITLE') }}
          </h2>
          <p class="mt-1 text-sm leading-5 text-n-slate-11">
            {{ label('PERMISSION_DESCRIPTION') }}
          </p>
        </div>
      </div>
      <TextArea
        id="cloud-voice-permission-message"
        v-model="messageDraft"
        :label="label('PERMISSION_LABEL')"
        :placeholder="label('PERMISSION_EMPTY')"
        :max-length="MESSAGE_LIMIT"
        :disabled="saving"
        show-character-count
        auto-height
      />
    </section>
    <div class="flex flex-wrap items-center justify-end gap-2">
      <NextButton
        v-if="defaultMessage && message !== defaultMessage"
        type="button"
        ghost
        slate
        :disabled="saving"
        :label="label('PERMISSION_RESET')"
        @click="messageDraft = defaultMessage"
      />
      <NextButton
        type="submit"
        :disabled="!canSave"
        :is-loading="saving"
        :label="label('SAVE')"
      />
    </div>
  </form>
</template>
