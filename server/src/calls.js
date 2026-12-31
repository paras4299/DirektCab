// Calls inside the app: who may call whom, ringing, and passing the connection details between the two phones.
const RING = 45e3, GONE = 40e3;

export function createCalls({ fail, id, limit, changed, notify, push, turn, DRV, ACTIVE, settings }) {
  const now = () => Date.now(), text = (v, n) => String(v ?? '').slice(0, n);
  const tell = (c, users, r, extra = {}) => changed(c, users, { t: 'call', id: r.id, status: r.status, ...extra });
  const other = (r, u) => u.id === r.caller ? r.callee : r.caller;
  /** The name and photo that this person sees for the other one. */
  async function peer(c, r, me) {
    const o = me === r.caller ? r.callee : r.caller;
    if (o === r.driver_id) { const d = await c.one('select name, photo, car from drivers where id=$1', [o]); return { name: d.name, photo: d.photo, about: d.car }; }
    return { name: (await c.one('select name from users where id=$1', [o]))?.name || 'Customer', photo: null, about: 'Customer' };
  }
  const own = async (c, callId, u, lock = true) => { const r = await c.one(`select * from calls where id=$1 ${lock ? 'for update' : ''}`, [text(callId, 40)]); if (!r || ![r.caller, r.callee].includes(u.id)) fail(404, 'This call is over.'); return r; };
  async function close(c, r, status) {
    await c.q('update calls set status=$2, ended_at=now() where id=$1', [r.id, status]); await c.q('delete from call_signals where call_id=$1', [r.id]); r.status = status;
    await tell(c, [r.caller, r.callee], r); c.after(() => push.call?.(r.callee, { call: 'end', id: r.id }));
    if (status === 'missed' || status === 'cancelled') await notify(c, r.callee, `Missed call from ${(await peer(c, r, r.callee)).name}`, { view: 'calls' });
  }
  /** Calls that a phone left without saying goodbye. */
  async function tidy(c, users) {
    const l = await c.q(`select * from calls where status in ('ringing','active') ${users ? 'and (caller = any($1) or callee = any($1))' : ''} for update skip locked`, users ? [users] : []);
    for (const r of l) {
      if (r.status === 'ringing' && now() - r.created_at > RING) await close(c, r, 'missed');
      else if (r.status === 'active' && (now() - r.caller_at > GONE || now() - (r.callee_at || r.answered_at) > GONE)) await close(c, r, 'ended');
      else if (r.status === 'ringing' && now() - r.caller_at > GONE / 2) await close(c, r, 'missed');
    }
  }
  const view = async (c, r, u) => ({ id: r.id, status: r.status, incoming: u.id === r.callee, peer: await peer(c, r, u.id), rang: !!r.rang_at, at: r.created_at, answeredAt: r.answered_at, ice: ['ringing', 'active'].includes(r.status) ? await turn(u.id) : [], relayOnly: false });

  /** Customers may call any working driver. Drivers may call only people who already contacted them. */
  async function target(c, q, u) {
    if (q.callId) { const r = await c.one('select * from calls where id=$1', [text(q.callId, 40)]); if (!r || ![r.caller, r.callee].includes(u.id)) fail(404, 'This call was not found.'); q = u.id === r.driver_id ? { customerId: other(r, u) } : { driverId: r.driver_id }; }
    if (q.customerId && q.customerId !== u.id) {
      const cu = await c.one('select id from users where id=$1 and not blocked and not deleted', [text(q.customerId, 40)]);
      const known = cu && await c.one(`select 1 from bookings where driver_id=$1 and customer_id=$2 and created_at > now() - interval '60 days' and (status in ('requested','countered','confirmed','arrived','live') or done_at > now() - interval '2 days')
        union all select 1 from messages m join trips t on t.id=m.trip_id where t.driver_id=$1 and m.customer_id=$2 and m.sender=$2 and m.at > now() - interval '7 days'
        union all select 1 from calls where driver_id=$1 and callee=$1 and caller=$2 and created_at > now() - interval '2 days' limit 1`, [u.id, cu.id]);
      if (!known) fail(403, 'You can call a customer after they contact you.'); return { to: cu.id, driver: u.id };
    }
    const d = await c.one(`${DRV} where d.id=$1`, [text(q.driverId, 40)]); if (!d) fail(404, 'This driver was not found.'); if (d.id === u.id) fail(400, 'This is your own number.');
    const booked = await c.one("select 1 from bookings where driver_id=$1 and customer_id=$2 and (status in ('requested','countered','confirmed','arrived','live') or done_at > now() - interval '2 days')", [d.id, u.id]);
    if (!booked && !await c.one(`${DRV} where d.id=$1 and ${ACTIVE}`, [d.id])) fail(409, 'This driver does not take calls right now.'); return { to: d.id, driver: d.id };
  }

  const A = {
    async 'call.start'(c, q, u) {
      if (!(await settings(c)).calls) fail(403, 'Calls inside the app are off right now.');
      const { to, driver } = await target(c, q, u); await limit('call' + u.id, 30, 36e5, 'Too many calls. Please try again later.'); await limit(`call${u.id}>${to}`, 6, 6e5, 'You called several times. Send a message, or try again in 10 minutes.');
      for (const k of [u.id, to].sort()) await c.q('select pg_advisory_xact_lock(hashtext($1))', ['call' + k]); // two people cannot call each other at the same moment
      await tidy(c, [u.id, to]); if (await c.one("select 1 from calls where status in ('ringing','active') and (caller=$1 or callee=$1)", [u.id])) fail(409, 'You are already on a call.');
      const busy = !!await c.one("select 1 from calls where status in ('ringing','active') and (caller=$1 or callee=$1)", [to]);
      const r = await c.one('insert into calls(id,caller,callee,driver_id,status,secret,ended_at) values($1,$2,$3,$4,$5,$6,$7) returning *', [id(16), u.id, to, driver, busy ? 'busy' : 'ringing', id(24), busy ? new Date() : null]);
      if (busy) await notify(c, to, `Missed call from ${(await peer(c, r, to)).name}`, { view: 'calls' });
      else { const p = await peer(c, r, to); await tell(c, to, r, { incoming: true }); c.after(() => push.call?.(to, { call: 'ring', id: r.id, name: p.name, secret: r.secret })); }
      return view(c, r, u);
    },
    async 'call.get'(c, q, u) { return view(c, await own(c, q.id, u, false), u); },
    /** The call that is ringing for me, for a phone that has just woken up. */
    async 'call.current'(c, _q, u) { await tidy(c, [u.id]); const r = await c.one("select * from calls where callee=$1 and status='ringing' order by created_at desc limit 1", [u.id]); return { call: r ? await view(c, r, u) : null }; },
    async 'call.rang'(c, q, u) { const r = await own(c, q.id, u); if (r.status === 'ringing' && u.id === r.callee && !r.rang_at) { await c.q('update calls set rang_at=now() where id=$1', [r.id]); await tell(c, r.caller, r, { rang: true }); } return {}; },
    async 'call.accept'(c, q, u) {
      const r = await own(c, q.id, u); if (u.id !== r.callee) fail(403, 'Not allowed.'); if (r.status !== 'ringing') fail(409, r.status === 'active' ? 'You answered this call on another phone.' : 'This call is over.');
      const n = await c.one("update calls set status='active', answered_at=now(), callee_at=now(), caller_at=now() where id=$1 returning *", [r.id]); await tell(c, [n.caller, n.callee], n); c.after(() => push.call?.(r.callee, { call: 'end', id: r.id })); return view(c, n, u);
    },
    async 'call.decline'(c, q, u) { // the Decline button of a notification works without opening the app, with the call's own secret
      const r = await c.one('select * from calls where id=$1 for update', [text(q.id, 40)]); if (!r || !(u?.id === r.callee || (q.secret && q.secret === r.secret))) fail(404, 'This call is over.'); if (r.status === 'ringing') await close(c, r, 'declined'); return {};
    },
    async 'call.end'(c, q, u) {
      const r = await own(c, q.id, u); if (r.status === 'active') await close(c, r, 'ended'); else if (r.status === 'ringing') await close(c, r, u.id === r.callee ? 'declined' : q.timeout ? 'missed' : 'cancelled'); return {};
    },
    async 'call.signal'(c, q, u) {
      const r = await own(c, q.id, u, false); if (!['ringing', 'active'].includes(r.status)) fail(409, 'This call is over.'); const l = Array.isArray(q.data) ? q.data.slice(0, 40) : [];
      if ((await c.one('select count(*) n from call_signals where call_id=$1', [r.id])).n > 600) fail(429, 'Too many messages.');
      for (const x of l) { const k = x?.sdp ? { sdp: text(x.sdp, 20000), type: x.type === 'answer' ? 'answer' : 'offer' } : x?.candidate !== undefined ? { candidate: text(x.candidate, 1000), mid: x.mid == null ? null : text(x.mid, 40), line: Number.isInteger(x.line) ? x.line : null } : x?.restart ? { restart: true } : null; if (k) await c.q('insert into call_signals(call_id,sender,data) values($1,$2,$3)', [r.id, u.id, JSON.stringify(k)]); }
      if (l.length) await tell(c, other(r, u), r, { signal: true }); return {};
    },
    /** New messages from the other phone. Asking also tells the server that this phone is still on the call. */
    async 'call.signals'(c, q, u) {
      const r = await own(c, q.id, u, false); if (['ringing', 'active'].includes(r.status)) await c.q(`update calls set ${u.id === r.caller ? 'caller_at' : 'callee_at'}=now() where id=$1`, [r.id]);
      return { status: r.status, rang: !!r.rang_at, answeredAt: r.answered_at, list: (await c.q('select id, data from call_signals where call_id=$1 and sender<>$2 and id>$3 order by id limit 100', [r.id, u.id, Math.max(0, Math.floor(Number(q.after)) || 0)])).map(x => ({ id: x.id, ...x.data })) };
    },
    async 'call.list'(c, _q, u) {
      const out = []; for (const r of await c.q("select * from calls where (caller=$1 or callee=$1) and status not in ('ringing','active') order by created_at desc limit 50", [u.id])) out.push({ id: r.id, incoming: r.callee === u.id, status: r.status, at: r.created_at, seconds: r.answered_at ? Math.round((r.ended_at - r.answered_at) / 1000) : null, peer: await peer(c, r, u.id) });
      return out;
    },
  };
  return { A, sweep: async c => { await tidy(c); await c.q("delete from calls where created_at < now() - interval '90 days' and status not in ('ringing','active')"); } };
}
