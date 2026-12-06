import test from 'node:test';
import assert from 'node:assert/strict';
import { isoToViDate, viDateToIso } from '../src/utils/viDate.js';

test('isoToViDate formats YYYY-MM-DD as Vietnamese DD/MM/YYYY', () => {
  assert.equal(isoToViDate('2026-12-01'), '01/12/2026');
  assert.equal(isoToViDate('2026-12-06'), '06/12/2026');
  assert.equal(isoToViDate(''), '');
  assert.equal(isoToViDate('invalid'), '');
});

test('viDateToIso parses Vietnamese DD/MM/YYYY inputs and rejects invalid calendar dates', () => {
  assert.equal(viDateToIso('01/12/2026'), '2026-12-01');
  assert.equal(viDateToIso('6/12/2026'), '2026-12-06');
  assert.equal(viDateToIso('06-12-2026'), '2026-12-06');
  assert.equal(viDateToIso('06122026'), '2026-12-06');
  assert.equal(viDateToIso('29/02/2024'), '2024-02-29');
  assert.equal(viDateToIso(''), '');
  assert.equal(viDateToIso('31/02/2026'), null);
  assert.equal(viDateToIso('29/02/2026'), null);
  assert.equal(viDateToIso('06/13/2026'), null);
});
