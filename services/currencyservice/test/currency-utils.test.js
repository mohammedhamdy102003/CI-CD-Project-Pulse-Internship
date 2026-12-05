const test = require('node:test');
const assert = require('node:assert/strict');
const { carry } = require('../currency-utils');

test('carry converts fractional units into nanos', () => {
  const amount = { units: 1.5, nanos: 0 };

  assert.deepEqual(carry(amount), {
    units: 1,
    nanos: 500000000
  });
});

test('carry moves excess nanos into units', () => {
  const amount = { units: 1, nanos: 1500000000 };

  assert.deepEqual(carry(amount), {
    units: 2,
    nanos: 500000000
  });
});
