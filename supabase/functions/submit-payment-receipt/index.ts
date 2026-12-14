import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import {
  detectReceiptType,
  isReceiptSizeValid,
  isUuid,
  MAX_RECEIPT_BYTES,
  normalizePhone,
} from '../_shared/receipt-validation.mjs';

const RECEIPT_BUCKET = 'payment-receipts';
const MAX_FORM_BYTES = MAX_RECEIPT_BYTES + 128 * 1024;
const ALLOWED_ORIGINS = new Set([
  'https://tryshchukbohdan-lgtm.github.io',
  'https://jaxero-wear.pp.ua',
  'http://127.0.0.1:8765',
  'http://localhost:8765',
]);

function headersFor(origin: string) {
  const headers = new Headers({
    'Access-Control-Allow-Headers': 'authorization, apikey, x-client-info, content-type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Cache-Control': 'no-store',
    'Content-Type': 'application/json; charset=utf-8',
    Vary: 'Origin',
  });
  if (origin && ALLOWED_ORIGINS.has(origin)) {
    headers.set('Access-Control-Allow-Origin', origin);
  }
  return headers;
}

function respond(origin: string, status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), { status, headers: headersFor(origin) });
}

async function releaseClaim(
  client: ReturnType<typeof createClient>,
  orderId: string,
  phone: string,
  uploadToken: string,
) {
  try {
    const { error } = await client.rpc('release_store_payment_receipt_upload', {
      p_order_id: orderId,
      p_phone: phone,
      p_upload_token: uploadToken,
    });
    if (error) console.error('Receipt upload claim release failed:', error.code);
  } catch (error) {
    console.error('Receipt upload claim release request failed:', error instanceof Error ? error.name : 'Unknown error');
  }
}

async function sendReceiptTelegramNotice(
  client: ReturnType<typeof createClient>,
  orderId: string,
  phone: string,
) {
  try {
    const { data: settings, error: settingsError } = await client
      .from('store_settings')
      .select('bot_token,admin_chat_id')
      .eq('id', 'main')
      .single();
    if (settingsError || !settings?.bot_token || !settings?.admin_chat_id) return;

    const text =
      `💳 <b>Квитанція оплати отримана</b>\n\n` +
      `Номер замовлення: <code>${orderId.slice(0, 8)}</code>\n` +
      `Телефон: ${phone}\n` +
      `Перевірте квитанцію в адмінці Jaxero Wear.`;

    const response = await fetch(
      `https://api.telegram.org/bot${settings.bot_token}/sendMessage`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          chat_id: settings.admin_chat_id,
          text,
          parse_mode: 'HTML',
          disable_web_page_preview: true,
        }),
      },
    );
    const result = await response.json();
    if (!result.ok) console.error('Receipt Telegram API error:', result);
  } catch (error) {
    console.error(
      'Receipt Telegram notice failed:',
      error instanceof Error ? error.message : 'Unknown error',
    );
  }
}

Deno.serve(async (request: Request) => {
  const origin = request.headers.get('origin') || '';
  if (origin && !ALLOWED_ORIGINS.has(origin)) {
    return respond('', 403, { error: 'Origin is not allowed.' });
  }
  if (request.method === 'OPTIONS') {
    return new Response('ok', { status: 204, headers: headersFor(origin) });
  }
  if (request.method !== 'POST') {
    return respond(origin, 405, { error: 'Method not allowed.' });
  }

  const contentLength = request.headers.get('content-length');
  if (contentLength && (!/^\d+$/.test(contentLength) || Number(contentLength) > MAX_FORM_BYTES)) {
    return respond(origin, 413, { error: 'Receipt must be no larger than 5 MB.' });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !serviceRoleKey) {
    console.error('Receipt function is missing Supabase server environment configuration.');
    return respond(origin, 503, { error: 'Receipt upload is temporarily unavailable.' });
  }

  let form: FormData;
  try {
    form = await request.formData();
  } catch {
    return respond(origin, 400, { error: 'Invalid receipt upload request.' });
  }

  const orderIdValue = form.get('orderId');
  const rawPhone = form.get('phone');
  const phone = typeof rawPhone === 'string' ? normalizePhone(rawPhone) : null;
  const receiptFiles = form.getAll('receipt');
  const fileEntry = receiptFiles[0];
  const honeypot = form.get('website');
  if (typeof honeypot === 'string' && honeypot.trim()) {
    return respond(origin, 400, { error: 'Invalid receipt upload request.' });
  }
  if (
    typeof orderIdValue !== 'string' ||
    !isUuid(orderIdValue) ||
    !phone ||
    receiptFiles.length !== 1 ||
    !(fileEntry instanceof File)
  ) {
    return respond(origin, 400, { error: 'Check the order details and attach one receipt.' });
  }

  const orderId = orderIdValue;
  const file = fileEntry;
  if (!isReceiptSizeValid(file.size)) {
    return respond(origin, 413, { error: 'Receipt must be no larger than 5 MB.' });
  }

  let detectedType;
  try {
    detectedType = detectReceiptType(new Uint8Array(await file.arrayBuffer()));
  } catch {
    return respond(origin, 400, { error: 'Could not read the attached receipt.' });
  }
  if (!detectedType) {
    return respond(origin, 415, { error: 'Use a genuine JPG, PNG, WEBP, or PDF receipt.' });
  }
  if (file.type && file.type.toLowerCase() !== detectedType.mime) {
    return respond(origin, 415, { error: 'The receipt contents do not match its file type.' });
  }

  const client = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  let claimResult;
  try {
    claimResult = await client.rpc('claim_store_payment_receipt_upload', {
      p_order_id: orderId,
      p_phone: phone,
    });
  } catch (error) {
    console.error('Receipt upload claim request failed:', error instanceof Error ? error.name : 'Unknown error');
    return respond(origin, 503, { error: 'Could not verify the order. Try again later.' });
  }
  const { data: uploadToken, error: claimError } = claimResult;
  if (claimError) {
    console.error('Receipt upload claim failed:', claimError.code);
    return respond(origin, 503, { error: 'Could not verify the order. Try again later.' });
  }
  if (!isUuid(uploadToken)) {
    return respond(origin, 409, { error: 'The order was not found or a receipt was already submitted.' });
  }

  let receiptPath = '';
  let uploaded = false;
  try {
    const storage = client.storage.from(RECEIPT_BUCKET);
    const { data: existingFiles, error: listError } = await storage.list(orderId, { limit: 100 });
    if (listError) throw new Error(`Receipt cleanup listing failed: ${listError.name}`);
    const orphanPaths = (existingFiles || [])
      .filter(fileEntry => fileEntry.id && /^[0-9a-f-]{36}[.](jpg|jpeg|png|webp|pdf)$/i.test(fileEntry.name))
      .map(fileEntry => `${orderId}/${fileEntry.name}`);
    if (orphanPaths.length) {
      const { error: cleanupError } = await storage.remove(orphanPaths);
      if (cleanupError) throw new Error(`Receipt cleanup failed: ${cleanupError.name}`);
    }

    receiptPath = `${orderId}/${crypto.randomUUID()}.${detectedType.extension}`;
    const { error: uploadError } = await storage.upload(receiptPath, file, {
      contentType: detectedType.mime,
      upsert: false,
    });
    if (uploadError) throw new Error(`Receipt storage upload failed: ${uploadError.name}`);
    uploaded = true;

    const { error: noticeError } = await client.rpc('submit_store_payment_notice', {
      p_order_id: orderId,
      p_phone: phone,
      p_receipt_path: receiptPath,
      p_upload_token: uploadToken,
    });
    if (noticeError) throw new Error(`Receipt notice save failed: ${noticeError.code}`);

    await sendReceiptTelegramNotice(client, orderId, phone);

    return respond(origin, 200, { ok: true, paymentReceiptPath: receiptPath });
  } catch (error) {
    if (uploaded && receiptPath) {
      try {
        const { error: cleanupError } = await client.storage.from(RECEIPT_BUCKET).remove([receiptPath]);
        if (cleanupError) console.error('Failed to remove an unconfirmed receipt:', cleanupError.name);
      } catch (cleanupError) {
        console.error('Unconfirmed receipt cleanup request failed:', cleanupError instanceof Error ? cleanupError.name : 'Unknown error');
      }
    }
    await releaseClaim(client, orderId, phone, uploadToken);
    console.error('Receipt submission failed:', error instanceof Error ? error.message : 'Unknown error');
    return respond(origin, 500, { error: 'Receipt could not be submitted. Check your connection and try again.' });
  }
});
