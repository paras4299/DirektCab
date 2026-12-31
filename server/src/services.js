// Outside services: email, push messages and online plan payments. Each one is optional.
import { createHmac, createSign, randomBytes, scrypt, timingSafeEqual } from 'node:crypto'; import { promisify } from 'node:util'; import fs from 'node:fs';
const post = async (url, o) => { const r = await fetch(url, { method: 'POST', signal: AbortSignal.timeout(10e3), ...o }); return { ok: r.ok, status: r.status, body: await r.json().catch(() => ({})) }; };

/** Email for password codes, through resend.com. Without it, the admin gives the code by phone. */
export function createMail(env) {
  const on = !!(env.RESEND_KEY && env.MAIL_FROM);
  return { on, async send(to, subject, text) { const r = await post(env.RESEND_URL || 'https://api.resend.com/emails', { headers: { Authorization: `Bearer ${env.RESEND_KEY}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ from: env.MAIL_FROM, to: [to], subject, text }) }).catch(e => ({ ok: false, body: { message: e.message } })); if (!r.ok) console.error('email failed:', r.status || '', r.body?.message || ''); return r.ok; } };
}

const slow = promisify(scrypt), COST = { N: 32768, r: 8, p: 1, maxmem: 64 * 1024 * 1024 };
export const passwords = {
  async hash(p) { const salt = randomBytes(16); return `${salt.toString('base64')}.${(await slow(p.normalize('NFKC'), salt, 32, COST)).toString('base64')}`; },
  /** Takes the same time when the account does not exist. */
  async check(p, saved) { const [salt, want] = (saved || `${'A'.repeat(24)}.${'A'.repeat(44)}`).split('.').map(x => Buffer.from(x, 'base64')), got = await slow(p.normalize('NFKC'), salt, 32, COST); return want.length === 32 && timingSafeEqual(got, want) && !!saved; },
};

export function createPush(env, db) {
  const raw = env.FCM_SERVICE_ACCOUNT; if (!raw) return { on: false, send: async () => {}, call: async () => {} };
  const acc = JSON.parse(raw.trim().startsWith('{') ? raw : fs.readFileSync(raw, 'utf8')); let token, until = 0;
  const b64 = o => Buffer.from(JSON.stringify(o)).toString('base64url');
  async function auth() {
    if (Date.now() < until) return token;
    const t = Math.floor(Date.now() / 1000), tokenUrl = acc.token_uri || 'https://oauth2.googleapis.com/token';
    const head = `${b64({ alg: 'RS256', typ: 'JWT' })}.${b64({ iss: acc.client_email, scope: 'https://www.googleapis.com/auth/firebase.messaging', aud: tokenUrl, iat: t, exp: t + 3600 })}`;
    const jwt = `${head}.${createSign('RSA-SHA256').update(head).sign(acc.private_key, 'base64url')}`;
    const r = await post(tokenUrl, { headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams({ grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion: jwt }) });
    if (!r.body.access_token) throw new Error('Firebase login failed'); token = r.body.access_token; until = Date.now() + 50 * 6e4; return token;
  }
  async function deliver(userId, message) {
      const list = await db.q('select token from push_tokens where user_id=$1', [userId]); if (!list.length) return;
      const key = await auth();
      await Promise.all(list.map(async ({ token: t }) => {
        const r = await post(`${env.FCM_URL || 'https://fcm.googleapis.com'}/v1/projects/${acc.project_id}/messages:send`, { headers: { Authorization: `Bearer ${key}`, 'Content-Type': 'application/json' }, body: JSON.stringify({ message: { token: t, ...message } }) });
        if (r.status === 404 || r.body?.error?.details?.some(d => d.errorCode === 'UNREGISTERED')) await db.q('delete from push_tokens where token=$1', [t]);
        else if (!r.ok) console.error('push failed:', r.status, r.body?.error?.message);
      }));
  }
  return {
    on: true,
    send: (userId, text, link) => deliver(userId, { notification: { title: 'DirektCab', body: text }, data: { link: JSON.stringify(link || {}) }, android: { priority: 'HIGH', notification: { channel_id: 'rides', sound: 'default' } }, apns: { payload: { aps: { sound: 'default' } } } }),
    /** Android gets data only, and our own code rings the phone. An iPhone shows a normal message. */
    call: (userId, d) => deliver(userId, { data: { ...d, url: env.PUBLIC_URL || '' }, android: { priority: 'HIGH', ttl: '40s' }, ...(d.call === 'ring' ? { apns: { headers: { 'apns-priority': '10', 'apns-expiration': String(Math.floor(Date.now() / 1000) + 40) }, payload: { aps: { alert: { title: d.name, body: 'DirektCab call' }, sound: 'default' }, link: JSON.stringify({ view: 'call', id: d.id }) } } } : {}) }),
  };
}

export function createPayments(env) {
  const on = !!(env.RAZORPAY_KEY_ID && env.RAZORPAY_KEY_SECRET && env.RAZORPAY_WEBHOOK_SECRET && env.PUBLIC_URL);
  return {
    on,
    async link({ id, amount, name, phone, days }) {
      const r = await post(`${env.RAZORPAY_URL || 'https://api.razorpay.com'}/v1/payment_links`, { headers: { Authorization: 'Basic ' + Buffer.from(`${env.RAZORPAY_KEY_ID}:${env.RAZORPAY_KEY_SECRET}`).toString('base64'), 'Content-Type': 'application/json' }, body: JSON.stringify({ amount: amount * 100, currency: 'INR', reference_id: id, description: `DirektCab driver plan, ${days} days`, customer: { name, contact: '+91' + phone }, notify: { sms: false, email: false }, callback_url: `${env.PUBLIC_URL}/paid`, callback_method: 'get' }) });
      if (!r.ok || !r.body.short_url) throw new Error(`Razorpay answered ${r.status}: ${r.body?.error?.description || ''}`);
      return { id: r.body.id, url: r.body.short_url };
    },
    /** Returns the paid link's details, or null when the message is not genuine or not about a paid link. */
    webhook(raw, signature) {
      const want = createHmac('sha256', env.RAZORPAY_WEBHOOK_SECRET || '').update(raw).digest(), got = Buffer.from(String(signature || ''), 'hex');
      if (!on || got.length !== want.length || !timingSafeEqual(got, want)) return { valid: false };
      const e = JSON.parse(raw.toString()); if (e.event !== 'payment_link.paid') return { valid: true };
      return { valid: true, paid: { linkId: e.payload.payment_link.entity.id, amount: e.payload.payment_link.entity.amount_paid / 100, ref: e.payload.payment?.entity?.id } };
    },
  };
}

/** Helps two phones to find each other. When no direct way exists, the voice goes through our own relay (coturn). */
export function createTurn(env) {
  const host = env.TURN_HOST || (env.PUBLIC_URL ? new URL(env.PUBLIC_URL).hostname : 'localhost'), secret = env.TURN_SECRET;
  if (!secret) return async () => [{ urls: env.STUN_URL || 'stun:stun.l.google.com:19302' }];
  return async uid => { const username = `${Math.floor(Date.now() / 1000) + 6 * 3600}:${uid}`, credential = createHmac('sha1', secret).update(username).digest('base64'), at = `${host}:${env.TURN_PORT || 3478}`; return [{ urls: `stun:${at}` }, { urls: [`turn:${at}?transport=udp`, `turn:${at}?transport=tcp`], username, credential }]; };
}
