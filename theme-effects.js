(() => {
  const winterThemes = new Set(['winter-magic', 'new-year', 'christmas']);
  const pumpkinLines = ['Бу! Знижки вже тут.', 'Не пропусти новий дроп!', 'Гарбузик схвалює цей лук.'];
  const motionPreference = window.matchMedia('(prefers-reduced-motion: reduce)');
  let layer;
  let canvas;
  let context;
  let sleigh;
  let pumpkin;
  let pumpkinLine;
  let particles = [];
  let animationFrame = 0;
  let sleighTimer = 0;
  let sleighEndTimer = 0;
  let particleWidth = 0;
  let pumpkinTimer = 0;
  let pumpkinTalkTimer = 0;
  let pumpkinLineIndex = 0;
  let lastFrame = 0;
  let config = {theme: 'dark', snow: false, santa: false, motion: true, intensity: 45, previewOverride: false};

  function ensureLayer() {
    if (layer) return;
    layer = document.createElement('div');
    layer.id = 'theme-effects';
    layer.className = 'theme-effects';
    layer.setAttribute('aria-hidden', 'true');
    layer.innerHTML = '<canvas class="theme-snow"></canvas><div class="theme-sleigh"><img src="santa-sleigh.webp" alt=""></div><div class="theme-pumpkin"><span class="theme-pumpkin-line"></span><span class="theme-pumpkin-icon">🎃</span></div>';
    document.body.append(layer);
    canvas = layer.querySelector('canvas');
    sleigh = layer.querySelector('.theme-sleigh');
    pumpkin = layer.querySelector('.theme-pumpkin');
    pumpkinLine = layer.querySelector('.theme-pumpkin-line');
    context = canvas.getContext('2d');
    if (!context) console.error('Theme effects canvas is unavailable.');
  }

  function motionEnabled() {
    const desktop = window.matchMedia('(min-width: 821px)').matches;
    return config.motion && (desktop || config.previewOverride || !motionPreference.matches) && !document.hidden;
  }

  function resizeCanvas() {
    if (!canvas || !context) return;
    const ratio = Math.min(window.devicePixelRatio || 1, 1.5);
    const width = Math.max(1, window.innerWidth);
    const height = Math.max(1, window.innerHeight);
    canvas.width = Math.round(width * ratio);
    canvas.height = Math.round(height * ratio);
    canvas.style.width = `${width}px`;
    canvas.style.height = `${height}px`;
    context.setTransform(ratio, 0, 0, ratio, 0, 0);

    const amount = Math.max(6, Math.round(Math.min(72, width / 18) * config.intensity / 100));
    const previousWidth = particleWidth || width;
    particles = Array.from({length: amount}, (_, index) => {
      const particle = particles[index];
      if (particle) return {...particle, x: particle.x * width / previousWidth};
      return {
        x: Math.random() * width,
        y: -Math.random() * Math.min(height, 180),
        radius: 0.8 + Math.random() * 2.2,
        speed: 0.35 + Math.random() * 0.9,
        drift: (Math.random() - 0.5) * 0.55,
        phase: Math.random() * Math.PI * 2
      };
    });
    particleWidth = width;
  }

  function drawSnow(now) {
    if (!motionEnabled() || !config.snow || !winterThemes.has(config.theme) || !context) {
      animationFrame = 0;
      return;
    }
    if (now - lastFrame < 32) {
      animationFrame = requestAnimationFrame(drawSnow);
      return;
    }
    const elapsed = Math.min(2, Math.max(0.5, (now - (lastFrame || now)) / 16.67));
    lastFrame = now;
    context.clearRect(0, 0, window.innerWidth, window.innerHeight);
    context.fillStyle = `rgba(255,255,255,${0.18 + config.intensity / 170})`;
    particles.forEach(particle => {
      particle.phase += 0.01 * elapsed;
      particle.x += (particle.drift + Math.sin(particle.phase) * 0.25) * elapsed;
      particle.y += particle.speed * elapsed;
      if (particle.y > window.innerHeight + 4) {
        particle.y = -4;
        particle.x = Math.random() * window.innerWidth;
      }
      if (particle.x < -4) particle.x = window.innerWidth + 4;
      else if (particle.x > window.innerWidth + 4) particle.x = -4;
      context.beginPath();
      context.arc(particle.x, particle.y, particle.radius, 0, Math.PI * 2);
      context.fill();
    });
    animationFrame = requestAnimationFrame(drawSnow);
  }

  function clearSleighTimers() {
    clearTimeout(sleighTimer);
    clearTimeout(sleighEndTimer);
    sleighTimer = 0;
    sleighEndTimer = 0;
    if (sleigh) sleigh.classList.remove('is-flying');
  }

  function scheduleSleigh(delay) {
    if (!motionEnabled() || !config.santa || !winterThemes.has(config.theme)) return;
    sleighTimer = window.setTimeout(() => {
      if (!motionEnabled()) return;
      sleigh.classList.add('is-flying');
      sleighEndTimer = window.setTimeout(() => {
        sleigh.classList.remove('is-flying');
        scheduleSleigh(26000 + Math.random() * 16000);
      }, 33000);
    }, delay);
  }

  function clearPumpkinTimers() {
    clearTimeout(pumpkinTimer);
    clearTimeout(pumpkinTalkTimer);
    pumpkinTimer = 0;
    pumpkinTalkTimer = 0;
    if (pumpkin) pumpkin.classList.remove('is-speaking');
  }

  function schedulePumpkin(delay) {
    if (!motionEnabled() || !config.pumpkin || config.theme !== 'halloween') return;
    pumpkinTimer = window.setTimeout(() => {
      pumpkinLineIndex = (pumpkinLineIndex + 1) % pumpkinLines.length;
      pumpkinLine.textContent = pumpkinLines[pumpkinLineIndex];
      pumpkin.classList.add('is-speaking');
      pumpkinTalkTimer = window.setTimeout(() => {
        pumpkin.classList.remove('is-speaking');
        schedulePumpkin(4500 + Math.random() * 3500);
      }, 1700);
    }, delay);
  }

  function refresh() {
    ensureLayer();
    const winter = winterThemes.has(config.theme);
    const snowActive = winter && config.snow && config.intensity > 0;
    const santaActive = winter && config.santa;
    const pumpkinActive = config.theme === 'halloween' && config.pumpkin;
    const moving = motionEnabled();
    document.documentElement.dataset.motion = moving ? 'on' : 'off';
    document.documentElement.style.setProperty('--theme-intensity', String(config.intensity / 100));
    canvas.hidden = !snowActive || !moving;

    if (animationFrame) cancelAnimationFrame(animationFrame);
    animationFrame = 0;
    lastFrame = 0;
    clearSleighTimers();
    clearPumpkinTimers();
    pumpkin.hidden = !pumpkinActive;
    if (pumpkinActive) {
      pumpkinLine.textContent = pumpkinLines[pumpkinLineIndex];
      pumpkin.style.setProperty('--pumpkin-opacity', String(0.65 + config.intensity / 285));
    }
    if (snowActive && moving) {
      resizeCanvas();
      animationFrame = requestAnimationFrame(drawSnow);
    } else if (context) {
      context.clearRect(0, 0, canvas.width, canvas.height);
    }
    if (santaActive && moving) scheduleSleigh(6500);
    if (pumpkinActive && moving) schedulePumpkin(2500);
  }

  function configure(next) {
    const intensity = Number(next?.intensity);
    config = {
      theme: String(next?.theme || 'dark'),
      snow: next?.snow === true,
      santa: next?.santa === true,
      pumpkin: next?.pumpkin === true,
      motion: next?.motion !== false,
      intensity: Number.isFinite(intensity) ? Math.min(100, Math.max(0, intensity)) : 45,
      previewOverride: next?.previewOverride === true
    };
    refresh();
  }

  window.addEventListener('resize', () => {
    if (config.snow && motionEnabled()) {
      resizeCanvas();
    }
  }, {passive: true});
  document.addEventListener('visibilitychange', refresh);
  if (motionPreference.addEventListener) motionPreference.addEventListener('change', refresh);
  else motionPreference.addListener(refresh);

  window.JaxeroThemeEffects = {configure};
})();
