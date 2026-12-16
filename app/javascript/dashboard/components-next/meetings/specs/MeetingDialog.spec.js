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
  it('defaults to Meet, changes the call description, and preserves a custom agenda', async () => {
    const dialog = openDialog(Promise.resolve(calendar), { canCall: true });
    await flushPromises();
    expect(dialog.get('[value="google_meet"]').element.checked).toBe(true);
    await dialog.get('[value="whatsapp"]').setValue(true);
    expect(dialog.get('textarea').element.value).toBe(
      'MEETINGS.CALL_DESCRIPTION'
    );
    await dialog.get('textarea').setValue('Discuss samples');
    await dialog.get('[value="google_meet"]').setValue(true);
    expect(dialog.get('textarea').element.value).toBe('Discuss samples');
  });

  it('only offers WhatsApp when the conversation has calling', async () => {
    const dialog = openDialog(Promise.resolve(calendar));
    await flushPromises();
    expect(dialog.find('[value="whatsapp"]').exists()).toBe(false);
  });

  it('books an in-person meeting without calling enabled and opens the address in Maps', async () => {
    const dialog = openDialog(Promise.resolve(calendar));
    await flushPromises();
    await dialog.get('[value="in_person"]').setValue(true);
    expect(dialog.get('.meeting-description').element.value).toBe(
      'MEETINGS.IN_PERSON_DESCRIPTION'
    );
    const address = dialog.get('[name="location"]');
    await address.setValue('  ');
    expect(dialog.get('button[type="submit"]').element.disabled).toBe(true);
    await address.setValue(' Tower A & B ');
    await dialog.get('input[type="email"]').setValue('guest@example.com');
    window.axios.post = vi.fn(async (url, data) => ({
      data: {
        ...data,
        id: 8,
        status: 'scheduled',
        calendar_file: 'BEGIN:VCALENDAR',
      },
    }));
    await dialog.get('form').trigger('submit');
    await flushPromises();
    expect(window.axios.post).toHaveBeenCalledWith(
      '/api/v1/accounts/1/conversations/2/meetings',
      expect.objectContaining({
        meeting_type: 'in_person',
        location: 'Tower A & B',
        guest_email: 'guest@example.com',
      })
    );
    expect(dialog.get('a').attributes('href')).toBe(
      'https://www.google.com/maps/search/?api=1&query=Tower%20A%20%26%20B'
    );
    expect(dialog.text()).toContain('MEETINGS.DOWNLOAD_CALENDAR');
    expect(dialog.text()).not.toContain('MEETINGS.ABSENT_LINK');
    expect(dialog.text()).not.toContain('MEETINGS.JOIN');
  });

  it('excludes a previous address when switching to a video meeting', async () => {
    const dialog = openDialog(Promise.resolve(calendar));
    await flushPromises();
    await dialog.get('[value="in_person"]').setValue(true);
    await dialog.get('[name="location"]').setValue('Private office');
    await dialog.get('[value="google_meet"]').setValue(true);
    expect(dialog.find('[name="location"]').exists()).toBe(false);
    window.axios.post = vi.fn().mockRejectedValue(new Error());
    await dialog.get('form').trigger('submit');
    await flushPromises();
    expect(window.axios.post.mock.calls[0][1]).not.toHaveProperty('location');
  });

  it('loads and resubmits the address on edit', async () => {
    const data = {
      id: 9,
      meeting_type: 'in_person',
      title: 'Coffee',
      status: 'scheduled',
      location: 'Office A',
      duration: 30,
      starts_at: '2030-01-01T12:00:00Z',
    };
    const dialog = openDialog(Promise.resolve({ data }), {
      meetingId: 9,
      initialView: 'reschedule',
    });
    await flushPromises();
    const address = dialog.get('[name="location"]');
    expect(address.element.value).toBe('Office A');
    await address.setValue('Office B');
    window.axios.patch = vi
      .fn()
      .mockResolvedValue({ data: { ...data, location: 'Office B' } });
    await dialog.get('form').trigger('submit');
    await flushPromises();
    expect(window.axios.patch).toHaveBeenCalledWith(
      '/api/v1/accounts/1/conversations/2/meetings/9',
      expect.objectContaining({ location: 'Office B' })
    );
    expect(dialog.text()).toContain('Office B');
  });

  it('shows the guest calendar button without a video link on scheduled calls', async () => {
    const dialog = openDialog(
      Promise.resolve({
        data: {
          id: 5,
          title: 'Coffee order',
          starts_at: '2030-01-01T12:00:00Z',
          duration: 30,
          status: 'scheduled',
          meeting_type: 'whatsapp',
          calendar_url:
            'https://calendar.google.com/calendar/r/eventedit?action=TEMPLATE',
          calendar_file: 'BEGIN:VCALENDAR',
        },
      }),
      { meetingId: 5 }
    );
    await flushPromises();
    expect(dialog.text()).toContain('MEETINGS.COPY_CALENDAR');
    expect(dialog.text()).toContain('MEETINGS.DOWNLOAD_CALENDAR');
    expect(dialog.text()).not.toContain('MEETINGS.ABSENT_LINK');
    expect(dialog.find('a').exists()).toBe(false);
  });

  it('never offers an old internal invitation URL', async () => {
    const dialog = openDialog(
      Promise.resolve({
        data: {
          id: 6,
          title: 'Coffee',
          starts_at: '2030-01-01T12:00:00Z',
          duration: 30,
          status: 'scheduled',
          meeting_type: 'whatsapp',
          calendar_url: 'https://crm.example.org/calendar/invite?token=old',
        },
      }),
      { meetingId: 6 }
    );
    await flushPromises();
    expect(dialog.text()).not.toContain('MEETINGS.COPY_CALENDAR');
  });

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
