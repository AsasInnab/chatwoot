<script setup>
import { computed, ref, watch } from 'vue';
import { useStore } from 'vuex';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import SelectInput from 'next/select/Select.vue';
import Button from 'next/button/Button.vue';

const props = defineProps({ inbox: { type: Object, required: true } });
const store = useStore();
const { t } = useI18n();
const label = (key, params) => t('CLOUD_VOICE.LINK.' + key, params);
const saving = ref(false);
const callingId = ref('');
const agentId = ref('');
const templateId = ref('');

watch(
  () => props.inbox,
  inbox => {
    callingId.value = inbox.calling_inbox_id || '';
    agentId.value = inbox.calling_notifier_id || '';
    templateId.value = inbox.calling_template_id || '';
  },
  { immediate: true }
);

const inboxes = computed(() =>
  store.getters['inboxes/getInboxes'].filter(
    item =>
      item.cloud_voice &&
      item.id !== props.inbox.id &&
      (!item.messaging_inbox_id || item.messaging_inbox_id === props.inbox.id)
  )
);
const calling = computed(() =>
  inboxes.value.find(item => item.id === callingId.value)
);
const lines = computed(() => [
  { value: '', label: label('OFF') },
  ...inboxes.value.map(item => ({
    value: item.id,
    label: item.name + ' · ' + item.phone_number,
  })),
]);
const agents = computed(() =>
  store.getters['agents/getAgents'].map(agent => ({
    value: agent.id,
    label: agent.name,
  }))
);
const templates = computed(() => [
  { value: '', label: label('SESSION_ONLY') },
  ...(calling.value?.message_templates || [])
    .filter(template => {
      const parts = template.components || [];
      return (
        template.id &&
        template.status?.toUpperCase() === 'APPROVED' &&
        parts.some(part => part.type === 'CALL_PERMISSION_REQUEST') &&
        parts.some(part => part.type === 'BODY' && part.text) &&
        parts.every(
          part =>
            ['BODY', 'FOOTER', 'CALL_PERMISSION_REQUEST'].includes(part.type) &&
            !part.text?.includes('{{')
        )
      );
    })
    .map(template => ({
      value: String(template.id),
      label: template.name + ' · ' + template.language,
    })),
]);
const ready = computed(() => {
  const inbox = props.inbox;
  if (!callingId.value) return Boolean(inbox.calling_inbox_id);
  if (!calling.value || !agentId.value) return false;
  return (
    callingId.value !== inbox.calling_inbox_id ||
    agentId.value !== inbox.calling_notifier_id ||
    templateId.value !== (inbox.calling_template_id || '')
  );
});
const mainLink = computed(
  () => 'https://wa.me/' + props.inbox.phone_number.replace(/\D/g, '')
);

async function save() {
  if (!ready.value || saving.value) return;
  saving.value = true;
  try {
    await store.dispatch('inboxes/updateInbox', {
      id: props.inbox.id,
      formData: false,
      calling_link: {
        inbox_id: callingId.value || null,
        notifier_id: agentId.value || null,
        template_id: templateId.value || null,
      },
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
    <div class="flex gap-3 items-start">
      <div
        class="grid place-items-center size-10 shrink-0 rounded-xl bg-n-teal-3 text-n-teal-11"
      >
        <span aria-hidden="true" class="i-lucide-phone-forwarded size-5" />
      </div>
      <div>
        <h2 class="text-base font-semibold text-n-slate-12">
          {{ label('TITLE') }}
        </h2>
        <p class="mt-1 text-sm leading-5 text-n-slate-11">
          {{ label('INTRO', { number: inbox.phone_number }) }}
        </p>
      </div>
    </div>
    <div class="flex flex-col gap-2">
      <span class="text-sm font-medium">{{ label('LINE') }}</span>
      <SelectInput
        v-model="callingId"
        :aria-label="label('LINE')"
        :options="lines"
        :disabled="saving"
        class="!w-full [&_select]:w-full"
        @update:model-value="templateId = ''"
      />
    </div>
    <template v-if="calling">
      <div class="flex flex-col gap-2">
        <span class="text-sm font-medium">{{ label('TEMPLATE') }}</span>
        <SelectInput
          v-model="templateId"
          :aria-label="label('TEMPLATE')"
          :options="templates"
          :disabled="saving"
          class="!w-full [&_select]:w-full"
        />
        <p class="text-xs text-n-slate-11">{{ label('TEMPLATE_HELP') }}</p>
      </div>
      <section class="border-t border-n-weak pt-5 flex flex-col gap-3">
        <h3 class="text-sm font-semibold">{{ label('MESSAGES') }}</h3>
        <p class="text-sm text-n-slate-11">{{ label('ROUTING') }}</p>
        <div class="rounded-xl border border-n-weak bg-n-slate-2 p-4">
          <p
            class="flex items-center gap-1.5 text-xs font-medium text-n-slate-11"
          >
            <span class="i-lucide-reply size-4" aria-hidden="true" />{{
              label('REDIRECT')
            }}
          </p>
          <p class="mt-2 text-sm leading-6 break-words whitespace-pre-line">
            {{ label('COPY', { link: mainLink }) }}
          </p>
        </div>
        <span class="text-sm font-medium">{{ label('AGENT') }}</span>
        <SelectInput
          v-model="agentId"
          :aria-label="label('AGENT')"
          :placeholder="label('SELECT_AGENT')"
          :options="agents"
          :disabled="saving"
          class="!w-full [&_select]:w-full"
        />
        <p class="text-xs text-n-slate-11">{{ label('AGENT_HELP') }}</p>
      </section>
    </template>
    <div class="flex justify-end border-t border-n-weak pt-4">
      <Button
        type="submit"
        :label="$t('CLOUD_VOICE.ANNOUNCEMENT.SAVE')"
        :disabled="!ready || saving"
        :is-loading="saving"
      />
    </div>
  </form>
</template>
