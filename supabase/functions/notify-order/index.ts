const escapeHtml = (value: unknown) =>
  String(value ?? '').replace(/[&<>"]/g, character => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
  })[character]!);

Deno.serve(async request => {
  if (request.method !== 'POST') {
    return new Response('Method not allowed', { status: 405 });
  }

  const expectedSecret = Deno.env.get('ORDER_WEBHOOK_SECRET');
  if (!expectedSecret || request.headers.get('x-order-webhook-secret') !== expectedSecret) {
    return new Response('Unauthorized', { status: 401 });
  }

  let payload: {
    type?: string;
    table?: string;
    schema?: string;
    record?: Record<string, unknown>;
  };
  try {
    payload = await request.json();
  } catch {
    return new Response('Invalid JSON', { status: 400 });
  }

  const order = payload.record;
  if (payload.type !== 'INSERT' || payload.table !== 'orders' || payload.schema !== 'public' || !order) {
    return new Response('Invalid order event', { status: 400 });
  }

  const botToken = Deno.env.get('TELEGRAM_BOT_TOKEN');
  const chatId = Deno.env.get('TELEGRAM_CHAT_ID');
  if (!botToken || !chatId) {
    console.error('Telegram order notification is missing required secrets');
    return new Response('Notification is not configured', { status: 500 });
  }

  const items = Array.isArray(order.items) ? order.items : [];
  const itemLines = items.map(item => {
    if (!item || typeof item !== 'object') return '';
    const line = item as Record<string, unknown>;
    const name = escapeHtml(String(line.name ?? '').slice(0, 120));
    const size = line.size ? ` · ${escapeHtml(line.size)}` : '';
    const quantity = Number(line.quantity) || 0;
    const unitPrice = Number(line.unit_price) || 0;
    return `• ${name}${size} × ${quantity} — ${unitPrice * quantity} ₴`;
  }).filter(Boolean);

  const orderId = escapeHtml(String(order.id ?? '').slice(0, 8));
  const message = [
    `<b>Нове замовлення #${orderId}</b>`,
    `Ім’я: ${escapeHtml(order.customer_name)}`,
    `Телефон: ${escapeHtml(order.phone)}`,
    `Область: ${escapeHtml(order.region)}`,
    `Місто: ${escapeHtml(order.city)}`,
    `Нова пошта: ${escapeHtml(order.delivery_details)}`,
    '',
    '<b>Товари:</b>',
    ...(itemLines.length ? itemLines : ['• Список товарів порожній']),
    `Попередня сума: ${Number(order.subtotal) || 0} ₴`,
    order.note ? `Коментар: ${escapeHtml(String(order.note).slice(0, 700))}` : '',
  ].filter(Boolean).join('\n');

  try {
    const response = await fetch(`https://api.telegram.org/bot${botToken}/sendMessage`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ chat_id: chatId, text: message, parse_mode: 'HTML' }),
    });
    const result = await response.json();
    if (!response.ok || !result.ok) {
      console.error('Telegram rejected order notification', response.status);
      return new Response('Telegram notification failed', { status: 502 });
    }
  } catch {
    console.error('Could not send order notification to Telegram');
    return new Response('Telegram notification failed', { status: 502 });
  }

  return new Response('Order notification sent', { status: 200 });
});
