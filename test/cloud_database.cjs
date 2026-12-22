// Run with @electric-sql/pglite installed. No live project is touched.
const { PGlite } = require('@electric-sql/pglite');
const { readFileSync } = require('node:fs');
const assert = require('node:assert/strict');

async function run() {
  const db = new PGlite();
  const a = '11111111-1111-4111-8111-111111111111';
  const b = '22222222-2222-4222-8222-222222222222';
  try {
    await db.exec(`
      create role authenticated;
      create role anon;
      create schema auth;
      create table auth.users(id uuid primary key);
      insert into auth.users values ('${a}'), ('${b}');
      create function auth.uid() returns uuid language sql stable as
        $$ select current_setting('request.jwt.claim.sub',true)::uuid $$;
      grant usage on schema auth to authenticated;
    `);
    await db.exec(readFileSync('supabase/migrations/202612220001_jugni.sql','utf8'));
    const read = 'select * from jugni_libraries';
    await db.exec('set role anon');
    await assert.rejects(db.query(read), {code:'42501'});
    await db.exec(`set role authenticated; set request.jwt.claim.sub = '${a}'`);
    const insert = `insert into jugni_libraries(library) values ('{"favorites":["track"]}') returning *`;
    assert.equal((await db.query(insert)).rows[0].owner, a);
    await assert.rejects(db.query(insert), {code:'23505'});
    const patch = "update jugni_libraries set revision=2 where revision=1 returning *";
    await db.exec(`set request.jwt.claim.sub = '${b}'`);
    assert.equal((await db.query(read)).rows.length, 0);
    assert.equal((await db.query(patch)).rows.length, 0);
    await assert.rejects(db.query(`insert into jugni_libraries(owner,library) values ('${a}','{}')`), {code:'42501'});
    assert.equal((await db.query(insert)).rows[0].owner, b);
    assert.equal((await db.query(patch)).rows.length, 1);
    assert.equal((await db.query(patch)).rows.length, 0);
    await db.exec(`set request.jwt.claim.sub = '${a}'`);
    assert.equal(Number((await db.query(read)).rows[0].revision), 1);
    await db.exec(`reset role; delete from auth.users where id='${a}'`);
    assert.deepEqual((await db.query(read)).rows.map(row=>row.owner), [b]);
    console.log('PostgreSQL migration, isolation, conflict and cascade checks passed');
  } finally {
    await db.close();
  }
}
run().catch(error => { console.error(error); process.exitCode=1; });
