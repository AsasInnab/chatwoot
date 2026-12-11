import { mount, flushPromises, DOMWrapper } from '@vue/test-utils';
import { afterEach, describe, expect, it, vi } from 'vitest';
import MeetingDialog from '../MeetingDialog.vue';

let wrapper;

function openDialog(response, props = {}) {
  vi.stubGlobal('axios', { get: vi.fn().mockReturnValue(response) });
  wrapper = mount(MeetingDialog, {
    props: { account: 1, conversation: 2, contact: { name: 'Maya' }, ...props },
    attachTo: document.body,
  });
  const dialog = new DOMWrapper(document.querySelector('dialog'));
  dialog.element.showModal = () => {
    dialog.element.open = true;
  };
  dialog.element.close = vi.fn();
  dialog.element.getAnimations = () => [];
  return dialog;
}

afterEach(() => {
  wrapper?.unmount();
  vi.unstubAllGlobals();
});

const calendar = {
  data: { connected: true, account_name: 'Coffee', host_name: 'Nick' },
};

describe('meeting dialog interactions', () => {
  it('uses the booking frame while loading and ignores a read that resolves after dismissal', async () => {
    let finish;
    const dialog = openDialog(
      new Promise(resolve => {
        finish = resolve;
      })
    );
    await flushPromises();
    expect(dialog.attributes('data-frame')).toBe('book');
    await dialog.trigger('cancel');
    await flushPromises();
    expect(wrapper.emitted('close')).toHaveLength(1);
    finish(calendar);
    await flushPromises();
    expect(dialog.find('form').exists()).toBe(false);
  });

  it('places the booking submit outside the scroll body and keeps native form ownership', async () => {
    const dialog = openDialog(Promise.resolve(calendar));
    await flushPromises();
    const form = dialog.get('form').element;
    const submit = dialog.get('footer button[type="submit"]').element;
    expect(submit.form).toBe(form);
    expect(submit.closest('.meeting-body')).toBeNull();
    expect(submit.closest('footer').parentElement).toBe(dialog.element);
  });

  it.each(['scheduled', 'cancelled'])(
    'respects the fetched meeting status when Edit meeting opens a %s meeting',
    async status => {
      const data = {
        id: 9,
        status,
        title: 'Coffee sourcing',
        starts_at: '2027-01-13T07:00:00Z',
        duration: 45,
        description: 'Review the samples.',
        has_transcript: true,
        transcript: 'Existing transcript',
      };
      const dialog = openDialog(Promise.resolve({ data }), {
        meetingId: 9,
        initialView: 'reschedule',
      });
      await flushPromises();
      if (status === 'cancelled') {
        expect(dialog.attributes('data-frame')).toBe('details');
        expect(dialog.find('form').exists()).toBe(false);
      } else {
        expect(dialog.attributes('data-frame')).toBe('reschedule');
        expect(dialog.get('textarea').element.value).toBe(data.description);
        expect(
          dialog.get('select:last-of-type option[value="45"]').element.selected
        ).toBe(true);
      }
    }
  );

  it('keeps an edited title when a user cancels dismissal, and closes after explicit discard', async () => {
    const dialog = openDialog(Promise.resolve(calendar));
    await flushPromises();
    const title = dialog.get('input[type="text"]');
    await title.setValue('Revised agenda');
    await dialog.trigger('cancel');
    expect(wrapper.emitted('close')).toBeUndefined();
    expect(dialog.attributes('data-frame')).toBe('compact');
    await dialog.trigger('cancel');
    expect(dialog.attributes('data-frame')).toBe('book');
    expect(title.element.value).toBe('Revised agenda');
    await dialog.trigger('cancel');
    const discard = dialog
      .findAll('button')
      .find(button => button.text() === 'MEETINGS.DISCARD');
    await discard.trigger('click');
    await flushPromises();
    expect(wrapper.emitted('close')).toHaveLength(1);
  });
});
