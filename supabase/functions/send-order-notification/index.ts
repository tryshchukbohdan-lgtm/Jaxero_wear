import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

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

function formatOrderMessage(data: {
  order_id: string;
  customer_name: string;
  phone: string;
  city: string;
  delivery_details: string;
  items: Array<{
    name: string;
    kind: string;
    size?: string;
    quantity: number;
    unit_price: number;
  }>;
  subtotal: number;
  payment_method: string;
  created_at: string;
}): string {
  const itemsText = data.items.map((item, i) => {
    const sizeText = item.size ? `, ${item.size}` : '';
    const kindText = item.kind === 'orig' ? ' (ориг.)' : ' (репл.)';
    return `${i + 1}. ${item.name}${kindText}${sizeText} × ${item.quantity} — ${item.unit_price} грн`;
  }).join('\n');

  const paymentMethodText = data.payment_method === 'cod'
    ? 'Накладений платіж (передплата 150 грн)'
    : 'Банківський переказ';

  const date = new Date(data.created_at).toLocaleString('uk-UA', {
    day: '2-digit',
    month: '2-digit',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });

  return (
    `🆕 <b>Нове замовлення #${data.order_id.slice(0, 8)}</b>\n\n` +
    `👤 <b>Клієнт:</b> ${data.customer_name}\n` +
    `📞 <b>Телефон:</b> ${data.phone}\n` +
    `🏙 <b>Місто:</b> ${data.city}\n` +
    `📦 <b>Доставка:</b> ${data.delivery_details}\n` +
    `💳 <b>Оплата:</b> ${paymentMethodText}\n` +
    `🕐 <b>Час:</b> ${date}\n\n` +
    `📋 <b>Товари:</b>\n${itemsText}\n\n` +
    `💰 <b>Разом:</b> ${data.subtotal} грн\n\n` +
    `<a href="https://tryshchukbohdan-lgtm.github.io/Jaxero_wear/#orders">Відкрити в адмінці</a>`
  );
}

async function sendTelegramMessage(
  botToken: string,
  chatId: string,
  text: string
): Promise<{ ok: boolean; error?: string }> {
  const url = `https://api.telegram.org/bot${botToken}/sendMessage`;
  const response = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      chat_id: chatId,
      text,
      parse_mode: 'HTML',
      disable_web_page_preview: true,
    }),
  });

  const result = await response.json();
  if (!result.ok) {
    console.error('Telegram API error:', result);
    return { ok: false, error: result.description || 'Unknown Telegram error' };
  }
  return { ok: true };
}

Deno.serve(async (request: Request) => {
  const origin = request.headers.get('origin') || '';

  // Handle CORS preflight
  if (request.method === 'OPTIONS') {
    return new Response('ok', { status: 204, headers: headersFor(origin) });
  }

  // Only allow POST
  if (request.method !== 'POST') {
    return respond(origin, 405, { error: 'Method not allowed' });
  }

  // Verify service role authorization
  const authHeader = request.headers.get('authorization');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!serviceRoleKey || authHeader !== `Bearer ${serviceRoleKey}`) {
    return respond(origin, 401, { error: 'Unauthorized' });
  }

  let payload: {
    order_id: string;
    customer_name: string;
    phone: string;
    city: string;
    delivery_details: string;
    items: Array<{
      name: string;
      kind: string;
      size?: string;
      quantity: number;
      unit_price: number;
    }>;
    subtotal: number;
    payment_method: string;
    created_at: string;
  };

  try {
    payload = await request.json();
  } catch {
    return respond(origin, 400, { error: 'Invalid JSON payload' });
  }

  // Validate required fields
  if (!payload.order_id || !payload.customer_name || !payload.phone) {
    return respond(origin, 400, { error: 'Missing required fields' });
  }

  // Get bot settings from database
  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  if (!supabaseUrl || !serviceRoleKey) {
    return respond(origin, 503, { error: 'Server configuration error' });
  }

  // The Edge Function URL for the trigger (uses same project)
  const functionUrl = `${supabaseUrl}/functions/v1/send-order-notification`;

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  const { data: settings, error: settingsError } = await supabase
    .from('store_settings')
    .select('bot_token, admin_chat_id')
    .eq('id', 'main')
    .single();

  if (settingsError || !settings) {
    console.error('Failed to fetch bot settings:', settingsError);
    return respond(origin, 500, { error: 'Could not load bot configuration' });
  }

  const { bot_token, admin_chat_id } = settings;

  if (!bot_token || !admin_chat_id) {
    // Bot not configured — not an error, just skip silently
    return respond(origin, 200, { ok: true, skipped: true, reason: 'Bot not configured' });
  }

  // Format and send message
  const messageText = formatOrderMessage(payload);
  const result = await sendTelegramMessage(bot_token, admin_chat_id, messageText);

  if (!result.ok) {
    return respond(origin, 500, { error: result.error || 'Failed to send Telegram message' });
  }

  return respond(origin, 200, { ok: true });
});