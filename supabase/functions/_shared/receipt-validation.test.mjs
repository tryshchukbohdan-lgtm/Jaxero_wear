import assert from 'node:assert/strict';
import test from 'node:test';
import {
  detectReceiptType,
  isReceiptSizeValid,
  isUuid,
  MAX_RECEIPT_BYTES,
  normalizePhone,
} from './receipt-validation.mjs';

test('detects supported receipt signatures independent of filenames', () => {
  assert.deepEqual(detectReceiptType(Uint8Array.from([0xff, 0xd8, 0xff, 0x00])), {
    mime: 'image/jpeg',
    extension: 'jpg',
  });
  assert.deepEqual(detectReceiptType(Uint8Array.from([
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a,
  ])), { mime: 'image/png', extension: 'png' });
  assert.deepEqual(detectReceiptType(Uint8Array.from([
    0x52, 0x49, 0x46, 0x46, 0x00, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50,
  ])), { mime: 'image/webp', extension: 'webp' });
  assert.deepEqual(detectReceiptType(new TextEncoder().encode('%PDF-1.7')), {
    mime: 'application/pdf',
    extension: 'pdf',
  });
});

test('rejects unsupported and truncated signatures', () => {
  assert.equal(detectReceiptType(new TextEncoder().encode('<script>')), null);
  assert.equal(detectReceiptType(Uint8Array.from([0x52, 0x49, 0x46, 0x46])), null);
});

test('enforces the receipt size limit', () => {
  assert.equal(isReceiptSizeValid(1), true);
  assert.equal(isReceiptSizeValid(MAX_RECEIPT_BYTES), true);
  assert.equal(isReceiptSizeValid(MAX_RECEIPT_BYTES + 1), false);
  assert.equal(isReceiptSizeValid(0), false);
  assert.equal(isReceiptSizeValid(Number.NaN), false);
});

test('normalizes Ukrainian phone numbers and rejects invalid values', () => {
  assert.equal(normalizePhone('+380 (67) 123-45-67'), '380671234567');
  assert.equal(normalizePhone('0671234567'), '380671234567');
  assert.equal(normalizePhone('abc'), null);
});

test('accepts only UUID order identifiers', () => {
  assert.equal(isUuid('123e4567-e89b-12d3-a456-426614174000'), true);
  assert.equal(isUuid('../orders'), false);
  assert.equal(isUuid(''), false);
});
