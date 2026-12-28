/**
 * Per-user turns. Each user has one Durable Object, which handles its requests
 * one at a time, so a burst cannot slip past the count and no user can use up
 * another's share.
 */

const DAY_SECONDS = 86400;

export class UserQuota {
  constructor(state) {
    this.storage = state.storage;
  }

  async fetch(request) {
    const { perMinute, perDay } = await request.json();
    const now = Math.floor(Date.now() / 1000);
    const minute = Math.floor(now / 60);
    // Days turn at midnight in India, where the users are, not in London.
    const day = Math.floor((now + 19800) / DAY_SECONDS);

    const last = (await this.storage.get('used')) || {};
    const used = {
      minute,
      day,
      inMinute: last.minute === minute ? last.inMinute : 0,
      inDay: last.day === day ? last.inDay : 0,
    };
    if (used.inDay >= perDay) return new Response('day');
    if (used.inMinute >= perMinute) return new Response('minute');

    used.inMinute += 1;
    used.inDay += 1;
    await this.storage.put('used', used);
    if (used.inDay === 1) {
      await this.storage.setAlarm(Date.now() + 2 * DAY_SECONDS * 1000);
    }
    return new Response('ok');
  }

  /** Nothing is kept about someone who stopped chatting. */
  async alarm() {
    await this.storage.deleteAll();
  }
}

/** 'ok', 'minute' or 'day'. */
export async function takeTurn(env, uid) {
  if (!env.USER_QUOTA) {
    console.log('USER_QUOTA not bound: abuse protection disabled');
    return 'ok';
  }
  try {
    const stub = env.USER_QUOTA.get(env.USER_QUOTA.idFromName(uid));
    const response = await stub.fetch('https://quota/take', {
      method: 'POST',
      body: JSON.stringify({
        perMinute: Number(env.RATE_MAX_PER_MINUTE || 10),
        perDay: Number(env.RATE_MAX_PER_DAY || 80),
      }),
    });
    return await response.text();
  } catch (error) {
    // A counter that is down is not a reason to refuse a signed-in user.
    console.log(`quota unavailable: ${error?.message}`);
    return 'ok';
  }
}
