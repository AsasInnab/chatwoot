<script setup>
import { ref, watch } from 'vue';
import { useRoute } from 'vue-router';
import { useI18n } from 'vue-i18n';
import Button from 'next/button/Button.vue';
import { calendarPath } from './meeting';
const route = useRoute();
const { t } = useI18n();
const data = ref(null);
const host = ref('');
const feedback = ref('');
const busy = ref(false);
async function load(id) {
  data.value = null;
  feedback.value = '';
  try {
    const { data: result } = await window.axios.get(calendarPath(id));
    if (Number(route.params.accountId) !== Number(id)) return;
    data.value = result;
    host.value = result.host_email || '';
    const status = {
      connected: 'SUCCESS',
      declined: 'DENIED',
      failed: 'AUTH_FAILED',
    }[route.query.meeting_calendar];
    if (status) feedback.value = t('MEETINGS.' + status);
    if (window.location.hash === '#meetings')
      document.getElementById('meetings')?.scrollIntoView({ block: 'start' });
  } catch {
    feedback.value = t('MEETINGS.ERROR');
  }
}
watch(() => route.params.accountId, load, { immediate: true });
async function connect() {
  busy.value = true;
  try {
    const { data: result } = await window.axios.post(
      calendarPath(route.params.accountId) + '/authorize_google'
    );
    window.location.assign(result.url);
  } catch {
    feedback.value = t('MEETINGS.ERROR');
    busy.value = false;
  }
}
async function save() {
  busy.value = true;
  try {
    await window.axios.patch(calendarPath(route.params.accountId), {
      host_email: host.value,
    });
    feedback.value = t('MEETINGS.SAVED');
  } catch {
    feedback.value = t('MEETINGS.EMAIL_VALID');
  } finally {
    busy.value = false;
  }
}
</script>

<template>
  <section id="meetings" class="py-6 border-t border-n-weak">
    <h3 class="text-base font-semibold text-n-slate-12">
      {{ t('MEETINGS.CALENDAR') }}
    </h3>
    <p class="mt-1 mb-4 text-sm text-n-slate-11">
      {{ t('MEETINGS.CONFIG_HELP') }}
    </p>
    <div
      v-if="data"
      class="grid gap-4 rounded-xl border border-n-weak bg-n-solid-1 p-4"
    >
      <div class="flex items-center gap-3">
        <span class="i-lucide-calendar-days size-5 text-n-teal-11" />
        <div>
          <strong class="block text-sm">{{
            data.calendar_email || t('MEETINGS.IDLE')
          }}</strong
          ><span class="text-xs text-n-slate-11">{{
            t(data.connected ? 'MEETINGS.CONNECTED_AS' : 'MEETINGS.CHOOSE')
          }}</span>
        </div>
      </div>
      <form v-if="data.connected" class="grid gap-2" @submit.prevent="save">
        <label class="text-sm"
          >{{ t('MEETINGS.HOST')
          }}<input
            v-model.trim="host"
            type="email"
            :placeholder="data.calendar_email"
            class="!mb-0" /></label
        ><small class="text-n-slate-11">{{ t('MEETINGS.HOST_HELP') }}</small
        ><Button
          type="submit"
          class="justify-self-start"
          sm
          blue
          :disabled="busy"
          :label="t('MEETINGS.SAVE')"
        />
      </form>
      <Button
        class="justify-self-start"
        type="button"
        sm
        faded
        slate
        icon="i-lucide-calendar-plus"
        :disabled="busy"
        :label="t(data.connected ? 'MEETINGS.RECONNECT' : 'MEETINGS.CONNECT')"
        @click="connect"
      />
    </div>
    <p v-if="feedback" class="text-sm mt-2 text-n-slate-11" role="status">
      {{ feedback }}
    </p>
  </section>
</template>
