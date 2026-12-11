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
const MAX_LENGTH = 250;
const saving = ref(false);
const fallback = computed(() => props.inbox.cloud_voice_default_purpose || '');
const saved = computed(() => props.inbox.cloud_voice_purpose || fallback.value);
const language = computed(() => props.inbox.cloud_voice_language);
const draft = ref(saved.value);
const purpose = computed(() => draft.value.trim().replace(/\s+/g, ' '));
const canSave = computed(
  () => !saving.value && !!purpose.value && purpose.value !== saved.value
);

watch(saved, value => {
  draft.value = value;
});

async function save() {
  if (!canSave.value) return;
  saving.value = true;
  try {
    await store.dispatch('inboxes/updateInbox', {
      id: props.inbox.id,
      formData: false,
      cloud_voice_purpose:
        purpose.value === fallback.value ? null : purpose.value,
    });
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
      :max-length="MAX_LENGTH"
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
    <div class="flex flex-wrap items-center justify-end gap-2">
      <NextButton
        v-if="fallback && purpose !== fallback"
        type="button"
        ghost
        slate
        :disabled="saving"
        :label="label('RESET')"
        @click="draft = fallback"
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
