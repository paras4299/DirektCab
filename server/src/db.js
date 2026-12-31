// PostgreSQL access: connection pool, transactions, migrations and cross-server events.
import fs from 'node:fs'; import path from 'node:path'; import { fileURLToPath } from 'node:url'; import pg from 'pg';

const toDate = pg.types.getTypeParser(1184);
pg.types.setTypeParser(1184, v => { const d = toDate(v); return d instanceof Date ? d.getTime() : d; }); // timestamptz -> milliseconds
pg.types.setTypeParser(1082, v => v); // date -> 'YYYY-MM-DD'
pg.types.setTypeParser(20, Number); // count(*)
pg.types.setTypeParser(1700, Number);

export function createDb(url, ssl) {
  const conn = { connectionString: url, ssl: ssl ? { rejectUnauthorized: ssl !== 'no-verify' } : undefined };
  const pool = new pg.Pool({ ...conn, max: 15, idleTimeoutMillis: 30e3, connectionTimeoutMillis: 10e3, statement_timeout: 15e3 });
  pool.on('error', e => console.error('database connection lost:', e.message));
  const aux = new pg.Pool({ ...conn, max: 3 }); aux.on('error', () => {}); // counters use their own connections, so a busy pool cannot block itself
  const wrap = c => ({
    q: async (text, args = []) => (await c.query(text, args)).rows,
    one: async (text, args = []) => (await c.query(text, args)).rows[0],
  });
  return {
    ...wrap(pool), pool, aux: wrap(aux),
    async tx(fn) {
      for (let n = 0; ; n++) {
        const c = await pool.connect(); const after = [];
        try {
          await c.query('begin'); const out = await fn({ ...wrap(c), after: f => after.push(f) }); await c.query('commit');
          c.release(); after.forEach(f => { try { Promise.resolve(f()).catch(e => console.error(e)); } catch (e) { console.error(e); } });
          return out;
        } catch (e) {
          await c.query('rollback').catch(() => {}); c.release();
          if (['40P01', '40001'].includes(e.code) && n < 3) continue; // another request was in the way: try again
          throw e;
        }
      }
    },
    async migrate() {
      const dir = path.join(path.dirname(fileURLToPath(import.meta.url)), '../sql'), c = await pool.connect();
      try {
        await c.query('select pg_advisory_lock(7261)');
        await c.query('create table if not exists migrations (name text primary key, at timestamptz not null default now())');
        const done = new Set((await c.query('select name from migrations')).rows.map(r => r.name));
        for (const f of fs.readdirSync(dir).filter(f => f.endsWith('.sql')).sort()) {
          if (done.has(f)) continue;
          await c.query('begin');
          try { await c.query(fs.readFileSync(path.join(dir, f), 'utf8')); await c.query('insert into migrations(name) values($1)', [f]); await c.query('commit'); }
          catch (e) { await c.query('rollback'); throw e; }
        }
      } finally { await c.query('select pg_advisory_unlock(7261)').catch(() => {}); c.release(); }
    },
    // Events reach every running copy of the server through the database.
    listen(onEvent) {
      let c, stopped = false;
      const go = async () => {
        if (stopped) return;
        c = new pg.Client(conn);
        c.on('error', () => {}); c.on('end', () => { if (!stopped) setTimeout(go, 2000); });
        c.on('notification', m => { try { onEvent(JSON.parse(m.payload)); } catch (e) { console.error(e); } });
        try { await c.connect(); await c.query('listen dc'); } catch (e) { console.error('listen:', e.message); c.end().catch(() => {}); }
      };
      go(); return () => { stopped = true; return c?.end().catch(() => {}); };
    },
    close: () => Promise.all([pool.end(), aux.end()]),
  };
}
