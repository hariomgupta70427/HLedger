// The app's "try a spend first", with example numbers.
(() => {
  const tank = document.querySelector('.tank');
  const slider = tank?.querySelector('input');
  if (!slider) return;
  const { today, tomorrow, spend, left, over, start } = tank.dataset;
  const allowance = 1240;
  const daysAfter = 11;
  const rupees = new Intl.NumberFormat('en-IN');
  const water = tank.querySelector('.water');
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  let level = 0;
  let target = 0.68;
  let running = false;

  const write = () => {
    const spent = Number(slider.value);
    const rest = allowance - spent;
    const next = Math.max(0, Math.round((allowance * daysAfter + rest) / daysAfter));
    const words = {
      what: spent ? spend.replace('{x}', rupees.format(spent)) : today,
      sum: `₹${rupees.format(Math.abs(rest))}`,
      then: spent
        ? `${rest >= 0 ? left : over} ${tomorrow.replace('{y}', rupees.format(next))}`
        : start,
    };
    for (const [name, text] of Object.entries(words)) {
      tank.querySelectorAll(`[data-${name}]`).forEach((el) => { el.textContent = text; });
    }
    slider.setAttribute('aria-valuetext', `${words.what}: ${words.sum} ${words.then}`);
    tank.style.setProperty('--spent', `${(spent / slider.max) * 100}%`);
    target = 0.68 * Math.max(0, rest / allowance);
  };

  const draw = (time) => {
    level += (target - level) * 0.09;
    const swell = 1.2 * Math.min(1, level * 5);
    const points = [];
    for (let x = 0; x <= 100; x += 5) {
      const y = 100 - level * 100 + swell * Math.sin(x / 15 + time / 900);
      points.push(`${x}% ${y.toFixed(2)}%`);
    }
    water.style.clipPath = `polygon(${points.join(',')},100% 100%,0 100%)`;
  };
  const loop = (time) => {
    if (!running) return;
    draw(time);
    requestAnimationFrame(loop);
  };
  const settle = () => { level = target; draw(0); };

  slider.addEventListener('input', () => {
    write();
    if (still.matches) settle();
  });
  write();
  if (still.matches) return settle();
  new IntersectionObserver(([entry]) => {
    const was = running;
    running = entry.isIntersecting;
    if (running && !was) requestAnimationFrame(loop);
  }).observe(tank);
})();
