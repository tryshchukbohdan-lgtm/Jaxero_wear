type TelegramMessage = {
  text?: string;
  chat?: { id?: number; type?: string };
  from?: { id?: number };
};

type OrderRow = {
  id: string;
  created_at: string;
  status: string;
  items: unknown;
  subtotal: number | string;
};

const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === 'object' && value !== null && !Array.isArray(value);

const isOrderRow = (value: unknown): value is OrderRow =>
  isRecord(value)
  && typeof value.id === 'string'
  && typeof value.created_at === 'string'
  && typeof value.status === 'string'
  && (typeof value.subtotal === 'number' || typeof value.subtotal === 'string');

const cleanText = (value: unknown, limit = 120) =>
  String(value ?? '').replace(/[\u0000-\u001f\u007f]/g, ' ').trim().slice(0, limit);

async function callRpc(name: string, payload: Record<string, unknown>): Promise<unknown> {
  const projectUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!projectUrl || !serviceRoleKey) {
    throw new Error('Supabase function secrets are missing');
  }

  const response = await fetch(`${projectUrl.replace(/\/+$/, '')}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: {
      apikey: serviceRoleKey,
      Authorization: `Bearer ${serviceRoleKey}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(payload),
  });
  if (!response.ok) {
    console.error(`Supabase RPC ${name} failed`, response.status);
    throw new Error('Supabase RPC failed');
  }
  return await response.json();
}

async function sendMessage(botToken: string, chatId: number, text: string) {
  const response = await fetch(`https://api.telegram.org/bot${botToken}/sendMessage`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ chat_id: chatId, text: text.slice(0, 3900) }),
  });
  const result: unknown = await response.json();
  if (!response.ok || !isRecord(result) || result.ok !== true) {
    console.error('Telegram rejected customer bot message', response.status);
    throw new Error('Telegram sendMessage failed');
  }
}

function formatOrders(rows: OrderRow[]) {
  const labels: Record<string, string> = {
    new: 'Нове',
    confirmed: 'Підтверджене',
    cancelled: 'Скасоване',
    completed: 'Завершене',
  };
  let text = 'Ваші останні замовлення:\n\n';

  for (const order of rows) {
    const items = Array.isArray(order.items) ? order.items : [];
    const lines = items.slice(0, 5).flatMap(item => {
      if (!isRecord(item)) return [];
      const name = cleanText(item.name, 80);
      if (!name) return [];
      const size = item.size ? ` · ${cleanText(item.size, 24)}` : '';
      const quantity = Number(item.quantity) || 0;
      const unitPrice = Number(item.unit_price) || 0;
      return [`• ${name}${size} × ${quantity} — ${unitPrice * quantity} ₴`];
    });
    if (items.length > 5) lines.push(`• та ще ${items.length - 5} товар(и)`);

    const date = new Date(order.created_at);
    const dateLabel = Number.isNaN(date.getTime()) ? '' : date.toLocaleString('uk-UA');
    const block = [
      `Замовлення #${cleanText(order.id, 8)}`,
      dateLabel ? `Дата: ${dateLabel}` : '',
      `Статус: ${labels[order.status] || cleanText(order.status, 32)}`,
      ...lines,
      `Сума: ${Number(order.subtotal) || 0} ₴`,
    ].filter(Boolean).join('\n');

    if (text.length + block.length + 2 > 3900) break;
    text += `${block}\n\n`;
  }

  return text.trim();
}

Deno.serve(async request => {
  if (request.method !== 'POST') {
    return new Response('Method not allowed', { status: 405 });
  }

  const webhookSecret = Deno.env.get('TELEGRAM_WEBHOOK_SECRET');
  const botToken = Deno.env.get('TELEGRAM_BOT_TOKEN');
  if (!webhookSecret || !botToken) {
    console.error('Telegram customer bot is missing required secrets');
    return new Response('Bot is not configured', { status: 500 });
  }
  if (request.headers.get('x-telegram-bot-api-secret-token') !== webhookSecret) {
    return new Response('Unauthorized', { status: 401 });
  }

  let update: { message?: TelegramMessage };
  try {
    update = await request.json();
  } catch {
    return new Response('Invalid JSON', { status: 400 });
  }

  const message = update.message;
  const text = message?.text?.trim();
  const chatId = message?.chat?.id;
  const telegramUserId = message?.from?.id;
  if (!text || typeof chatId !== 'number' || typeof telegramUserId !== 'number'
    || !Number.isSafeInteger(chatId) || !Number.isSafeInteger(telegramUserId)) {
    return new Response('OK');
  }
  if (message?.chat?.type !== 'private' || chatId !== telegramUserId) {
    return new Response('OK');
  }

  const command = text.split(/\s+/, 1)[0].split('@', 1)[0];
  try {
    if (command === '/start') {
      const token = text.split(/\s+/)[1] || '';
      if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(token)) {
        await sendMessage(botToken, chatId, 'Вітаю! Після оформлення замовлення відкрийте бота кнопкою з підтвердження, щоб прив’язати його.');
        return new Response('OK');
      }

      const result = await callRpc('claim_order_telegram_link', {
        p_token: token,
        p_telegram_user_id: telegramUserId,
        p_telegram_chat_id: chatId,
      });
      const rows = Array.isArray(result) ? result : [];
      if (!rows.length || !isRecord(rows[0]) || typeof rows[0].order_id !== 'string') {
        await sendMessage(botToken, chatId, 'Посилання недійсне, прострочене або вже прив’язане до іншого Telegram-акаунта. Поверніться до підтвердження замовлення та створіть нове посилання.');
        return new Response('OK');
      }

      await sendMessage(botToken, chatId, `Замовлення #${rows[0].order_id.slice(0, 8)} прив’язане. Надалі надішліть /orders, щоб переглянути його.`);
      return new Response('OK');
    }

    if (command === '/orders') {
      const result = await callRpc('get_customer_telegram_orders', {
        p_telegram_user_id: telegramUserId,
        p_telegram_chat_id: chatId,
      });
      const rows = Array.isArray(result) ? result.filter(isOrderRow) : [];
      await sendMessage(
        botToken,
        chatId,
        rows.length
          ? formatOrders(rows)
          : 'Поки немає прив’язаних замовлень. Після оформлення відкрийте бота через кнопку в підтвердженні.',
      );
      return new Response('OK');
    }

    await sendMessage(botToken, chatId, 'Команди: /orders — переглянути прив’язані замовлення.');
    return new Response('OK');
  } catch {
    console.error('Telegram customer bot request failed');
    return new Response('Temporary failure', { status: 500 });
  }
});
