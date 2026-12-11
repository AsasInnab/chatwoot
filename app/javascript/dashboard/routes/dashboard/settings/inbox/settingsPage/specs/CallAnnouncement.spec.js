import { flushPromises, mount } from '@vue/test-utils';
import CallAnnouncement from '../CallAnnouncement.vue';

const { dispatch, alert } = vi.hoisted(() => ({
  dispatch: vi.fn(),
  alert: vi.fn(),
}));
vi.mock('vuex', async original => ({
  ...(await original()),
  useStore: () => ({ dispatch }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));

const inbox = {
  id: 52,
  cloud_voice_default_purpose: 'customer support',
  cloud_voice_language: 'en_US',
  cloud_voice_default_permission_message: 'May we call?',
};
const form = override =>
  mount(CallAnnouncement, { props: { inbox: { ...inbox, ...override } } });

describe('WhatsApp announcement', () => {
  beforeEach(() => vi.clearAllMocks());

  it('previews and saves only the normalized wording for this inbox', async () => {
    const wrapper = form();
    const field = wrapper.get('textarea');
    expect(field.element.value).toBe('customer support');
    expect(field.attributes('maxlength')).toBe('250');
    expect(wrapper.get('button[type=submit]').element.disabled).toBe(true);
    await field.setValue('   ');
    await wrapper.get('form').trigger('submit');
    expect(dispatch).not.toHaveBeenCalled();
    await field.setValue('  order\nfollow-up ');
    expect(wrapper.get('strong').text()).toBe('order follow-up');
    await wrapper.get('form').trigger('submit');
    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      cloud_voice_purpose: 'order follow-up',
    });
    await wrapper.setProps({
      inbox: { ...inbox, cloud_voice_purpose: 'order follow-up' },
    });
    expect(wrapper.get('button[type=submit]').element.disabled).toBe(true);
  });

  it('keeps a failed draft for retry and saves null to restore the default', async () => {
    const wrapper = form({ cloud_voice_purpose: 'follow-up' });
    expect(wrapper.get('textarea').element.value).toBe('follow-up');
    await wrapper.get('button[type=button]').trigger('click');
    expect(wrapper.get('strong').text()).toBe('customer support');
    dispatch.mockRejectedValueOnce(new Error());
    await wrapper.get('form').trigger('submit');
    await flushPromises();
    expect(alert).toHaveBeenCalledWith('CLOUD_VOICE.ANNOUNCEMENT.ERROR');
    expect(wrapper.get('button[type=submit]').element.disabled).toBe(false);
    await wrapper.get('form').trigger('submit');
    expect(dispatch).toHaveBeenLastCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      cloud_voice_purpose: null,
    });
  });

  it('saves an optional message without replacing the recording purpose', async () => {
    const wrapper = form();
    const field = wrapper.get('#cloud-voice-permission-message');
    expect(field.element.value).toBe('May we call?');
    expect(field.attributes('maxlength')).toBe('1024');
    await field.setValue('  Can we discuss your order?  ');
    await wrapper.get('form').trigger('submit');
    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      cloud_voice_permission_message: 'Can we discuss your order?',
    });
  });

  it('distinguishes an intentionally blank request from the default', async () => {
    const wrapper = form();
    const field = wrapper.get('#cloud-voice-permission-message');
    await field.setValue('  ');
    await wrapper.get('form').trigger('submit');
    expect(dispatch).toHaveBeenCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      cloud_voice_permission_message: '',
    });
    await wrapper.setProps({
      inbox: { ...inbox, cloud_voice_permission_message: '' },
    });
    expect(field.element.value).toBe('');
    expect(wrapper.get('button[type=submit]').element.disabled).toBe(true);
    await wrapper.get('button[type=button]').trigger('click');
    expect(field.element.value).toBe('May we call?');
    await wrapper.get('form').trigger('submit');
    expect(dispatch).toHaveBeenLastCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      cloud_voice_permission_message: null,
    });
  });

  it('validates the purpose and submits both edits atomically', async () => {
    const wrapper = form({ cloud_voice_permission_message: '' });
    await wrapper.get('#cloud-voice-purpose').setValue('');
    await wrapper.get('#cloud-voice-permission-message').setValue('Hello');
    await wrapper.get('form').trigger('submit');
    expect(dispatch).not.toHaveBeenCalled();
    await wrapper.get('#cloud-voice-purpose').setValue('support');
    await wrapper.get('form').trigger('submit');
    expect(dispatch).toHaveBeenLastCalledWith('inboxes/updateInbox', {
      id: 52,
      formData: false,
      cloud_voice_permission_message: 'Hello',
      cloud_voice_purpose: 'support',
    });
  });
});
