import assert from 'node:assert/strict';
import { existsSync, writeFileSync } from 'node:fs';
import { DbConnection, tables } from './generated_reference/index.ts';

const [server, readyFile, doneFile] = process.argv.slice(2);
let connection;
let interval;
const timeout = setTimeout(() => finish(new Error('Official SDK observer timed out')), 120_000);
const quantities = () => Array.from(connection.db.item.iter(), row => [row.id, row.quantity])
  .sort((left, right) => left[0] - right[0]);
const changes = new Set();

function finish(error) {
  clearInterval(interval);
  clearTimeout(timeout);
  connection?.disconnect();
  if (error) {
    console.error(error);
    process.exitCode = 1;
  }
}

connection = DbConnection.builder()
  .withUri(server)
  .withDatabaseName('starfield-catalog')
  .onConnect(db => {
    db.db.item.onUpdate((_context, _before, after) => changes.add(after.id + '=' + after.quantity));
    db.subscriptionBuilder()
      .onApplied(() => {
        try {
          assert.deepEqual(quantities(), [[1, 10], [2, 20]]);
          writeFileSync(readyFile, 'ready');
          interval = setInterval(() => {
            if (!existsSync(doneFile)) return;
            try {
              assert.deepEqual(quantities(), [[1, 7], [2, 23], [4, 18]]);
              for (const change of ['1=7', '2=23', '4=16', '4=17', '4=18']) {
                assert.ok(changes.has(change), 'Missing SDK change ' + change);
              }
              console.log('Official TypeScript SDK snapshot and updates match the Gleam observer');
              finish();
            } catch (error) {
              finish(error);
            }
          }, 30);
        } catch (error) {
          finish(error);
        }
      })
      .onError(() => finish(new Error('Official SDK subscription failed')))
      .subscribe(tables.item);
  })
  .onConnectError((_ctx, error) => finish(error))
  .build();
