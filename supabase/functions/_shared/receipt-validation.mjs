export const MAX_RECEIPT_BYTES = 5 * 1024 * 1024;

export function isReceiptSizeValid(size) {
  return Number.isSafeInteger(size) && size > 0 && size <= MAX_RECEIPT_BYTES;
}

export function detectReceiptType(value) {
  const bytes = value instanceof Uint8Array ? value : new Uint8Array(value);
  const startsWith = (...signature) => signature.every((byte, index) => bytes[index] === byte);

  if (startsWith(0xff, 0xd8, 0xff)) return { mime: 'image/jpeg', extension: 'jpg' };
  if (startsWith(0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a)) {
    return { mime: 'image/png', extension: 'png' };
  }
  if (
    bytes.length >= 12 &&
    startsWith(0x52, 0x49, 0x46, 0x46) &&
    bytes[8] === 0x57 &&
    bytes[9] === 0x45 &&
    bytes[10] === 0x42 &&
    bytes[11] === 0x50
  ) {
    return { mime: 'image/webp', extension: 'webp' };
  }
  if (startsWith(0x25, 0x50, 0x44, 0x46, 0x2d)) {
    return { mime: 'application/pdf', extension: 'pdf' };
  }
  return null;
}

export function normalizePhone(value) {
  const digits = String(value || '').replace(/\D/g, '');
  const normalized = digits.length === 10 && digits.startsWith('0')
    ? `380${digits.slice(1)}`
    : digits;
  return /^[1-9]\d{7,14}$/.test(normalized) ? normalized : null;
}

export function isUuid(value) {
  return typeof value === 'string' &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
}
