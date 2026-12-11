# Jaxero Wear: запуск адмінки

Каталог, фото та заявки на замовлення зберігаються в Supabase, сайт публікується через GitHub Pages. Для входу адміністратора використовується email і пароль, а права адміністратора додатково перевіряються в базі даних.

## 1. Створити Supabase-проєкт

1. Створи проєкт на [supabase.com](https://supabase.com/).
2. У **SQL Editor** виконай увесь файл `supabase/schema.sql`. Якщо раніше вже запускав попередню версію схеми, запусти оновлений файл повторно — він додасть галерею фото, область у замовленні та сповіщення про нові заявки.
3. У **Authentication → Providers → Email** вимкни публічну реєстрацію користувачів.
4. У **Authentication → Users** вручну створи користувача з email і паролем адміністратора та підтверди його.
5. Скопіюй UUID цього користувача й виконай запит, підставивши UUID:

   ```sql
   insert into public.store_admins (user_id)
   values ('UUID_АДМІНІСТРАТОРА');
   ```

## Перегляд замовлень покупцем через Telegram

1. Використовуй Supabase-проєкт `gbpqfgjmughkhfrrtuwk`. Створи бота через **@BotFather** або використай уже наявного. Після оформлення покупець прив’язує замовлення кнопкою в підтвердженні; одноразове посилання діє 24 години.
2. У `store-config.js` запиши username бота без `@`:

   ```js
   telegramBotUsername: 'my_jaxero_bot'
   ```

3. Виконай оновлений `supabase/schema.sql` у [SQL Editor цього проєкту](https://supabase.com/dashboard/project/gbpqfgjmughkhfrrtuwk/sql/new). Він створює захищене прив’язування замовлень до Telegram-акаунта та RPC, які повертають покупцеві тільки дату, статус, товари й суму.
4. Увійди й прив’яжи Supabase-проєкт через CLI, потім розгорни функцію:

   ```sh
   supabase login
   supabase link --project-ref gbpqfgjmughkhfrrtuwk
   supabase functions deploy telegram-customer-orders --no-verify-jwt
   supabase secrets set TELEGRAM_BOT_TOKEN=<bot-token> TELEGRAM_WEBHOOK_SECRET=<random-secret>
   ```

   `SUPABASE_SERVICE_ROLE_KEY` і `SUPABASE_URL` функція отримує від Supabase автоматично. Не додавай service-role ключ до сайту.
5. Зареєструй webhook бота, підставивши значення локально (не зберігай їх у репозиторії):

   ```powershell
   $botToken = '<bot-token>'
   $webhookSecret = '<same-TELEGRAM_WEBHOOK_SECRET>'
   $projectRef = 'gbpqfgjmughkhfrrtuwk'
   $body = @{ url = "https://$projectRef.supabase.co/functions/v1/telegram-customer-orders"; secret_token = $webhookSecret } | ConvertTo-Json
   Invoke-RestMethod -Uri "https://api.telegram.org/bot$botToken/setWebhook" -Method Post -ContentType 'application/json' -Body $body
   ```

6. Після прив’язування покупець надсилає боту `/orders`. Замовлення доступні лише в приватному чаті Telegram, де їх прив’язали. SMS не потрібні.

## Налаштувати Telegram-сповіщення

1. Створи Telegram-бота через **@BotFather**, напиши боту `/start` і визнач його `chat_id`. Додай бота в потрібний чат/групу, якщо сповіщення мають приходити туди.
2. У [секрети Edge Functions цього проєкту](https://supabase.com/dashboard/project/gbpqfgjmughkhfrrtuwk/functions/secrets) додай `TELEGRAM_BOT_TOKEN`, `TELEGRAM_CHAT_ID`, `ORDER_WEBHOOK_SECRET` та `TELEGRAM_WEBHOOK_SECRET`. Згенеруй окремі випадкові секрети для двох webhook-механізмів; не використовуй для них токен бота.
3. Встанови Supabase CLI, увійди та прив’яжи цей проєкт (`supabase login`, `supabase link --project-ref gbpqfgjmughkhfrrtuwk`). Із папки проєкту розгорни функцію:

   ```sh
   supabase functions deploy notify-order --no-verify-jwt
   ```

4. У Supabase **SQL Editor** збережи адресу проєкту й той самий `ORDER_WEBHOOK_SECRET` у Vault (підстав свої значення):

   ```sql
   select vault.create_secret('https://gbpqfgjmughkhfrrtuwk.supabase.co', 'order_webhook_url');
   select vault.create_secret('<ORDER_WEBHOOK_SECRET>', 'order_webhook_secret');
   ```

5. Після тестового замовлення перевір повідомлення в Telegram і логи функції `notify-order`. Навіть якщо Telegram тимчасово недоступний, заявка все одно збережеться та буде доступна в адмінці.

## 2. Підключити сайт

У `store-config.js` вкажи **Project URL** і **Publishable key** з розділу **Project Settings → API Keys**:

```js
window.STORE_CONFIG = {
  supabaseUrl: 'https://gbpqfgjmughkhfrrtuwk.supabase.co',
  supabaseAnonKey: 'sb_publishable_...',
  telegramBotUsername: 'my_jaxero_bot'
};
```

Publishable key призначений для браузера. **Не вставляй у файл `service_role` key, пароль бази даних чи пароль адміністратора.**

## 3. Опублікувати на GitHub Pages

1. Завантаж репозиторій до GitHub у гілку `main` або `master`.
2. Відкрий у репозиторії **Settings → Pages**.
3. У розділі **Build and deployment** обери **Source: GitHub Actions**.
4. Після наступного push або ручного запуску workflow **Deploy to GitHub Pages** сайт буде доступний за адресою `https://<username>.github.io/<repository>/`.
5. У Supabase відкрий **Authentication → URL Configuration** і додай адресу GitHub Pages до **Site URL** та **Redirect URLs**.
6. Відкрий сайт, унизу натисни **Вхід адміністратора**, введи email і пароль.

Покупець додає товари й розміри в кошик, заповнює контакти, область, місто та дані Нової пошти. Заявка зберігається в адмінці, а після налаштування Telegram-сповіщень надходить адміністратору в чат. Сума й ціни для заявки перевіряються в базі за актуальним каталогом; приховані або вже видалені товари не приймаються. Адміністратор переглядає заявки в кнопці **Замовлення** у нижній панелі та змінює їхній статус. У редакторі товару можна завантажити кілька фотографій, а покупець переглядає їх у картці товару.

Наразі онлайн-оплата не підключена: менеджер спершу підтверджує наявність, фінальну вартість і доставку, після чого узгоджує оплату з покупцем. Інтеграцію платіжного сервісу можна додати окремо; секретні ключі мають зберігатися лише на сервері, не в `store-config.js`. Пароль адміністратора не зберігається в коді сайту.

Форма замовлення зберігає ім’я, телефон, область, місто, дані Нової пошти та коментар із позначкою згоди покупця. Адміністратор переглядає заявки в адмінці; покупець може прив’язати замовлення до Telegram та надалі бачити статус, товари й суму командою `/orders`. Перед публічним запуском додай на сайт свою політику конфіденційності й правила обробки замовлень.
