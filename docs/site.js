(() => {
  'use strict';
  const find = selector => document.querySelector(selector);
  const all = selector => [...document.querySelectorAll(selector)];
  const motion = matchMedia('(prefers-reduced-motion: reduce)');
  const burger = find('.burger');
  const links = find('#links');
  function menu(open) {
    burger.setAttribute('aria-expanded', String(open));
    links.classList.toggle('visible', open);
  }
  burger.addEventListener('click', () => menu(!links.classList.contains('visible')));
  document.addEventListener('click', event => {
    if (!burger.contains(event.target)) menu(false);
  });
  document.addEventListener('keydown', event => {
    if (event.key === 'Escape' && links.classList.contains('visible')) {
      menu(false);
      burger.focus();
    }
  });

  const passage = find('#passage');
  const frame = find('.frame');
  const drag = find('.drag');
  const column = find('.column');
  const blocks = all('.block');
  const modes = all('[data-view]');
  const hint = find('#hint');
  const initialHint = hint.textContent;
  const full = [0, blocks.length - 1];
  let range = full;
  let timer, start;

  // Reserve the bilingual page height so the toolbar doesn't move under the pointer.
  function sizePage() {
    const preview = column.cloneNode(true);
    preview.style.cssText = 'position:absolute;visibility:hidden;min-height:0';
    preview.style.width = column.offsetWidth + 'px';
    preview.setAttribute('aria-hidden', 'true');
    preview.querySelector('.passage').dataset.mode = 'both';
    preview.querySelectorAll('.block').forEach(el => el.classList.add('translated'));
    column.after(preview);
    column.style.minHeight = preview.offsetHeight + 'px';
    preview.remove();
    positionFrame();
  }
  function positionFrame() {
    const first = blocks[range[0]], last = blocks[range[1]];
    frame.style.top = 'calc(' + first.offsetTop + 'px - var(--pad-y, 14px))';
    frame.style.bottom = 'calc(' + (passage.offsetHeight - last.offsetTop - last.offsetHeight) + 'px - var(--pad-y, 14px))';
  }
  function stop() {
    clearTimeout(timer);
    passage.classList.remove('scanning', 'flash', 'drawing');
    start = null;
  }
  function render(mode, selection = full, animate = true) {
    stop();
    range = selection;
    passage.dataset.mode = mode;
    blocks.forEach((block, i) => block.classList.toggle('translated', i >= range[0] && i <= range[1]));
    modes.forEach(button => button.setAttribute('aria-pressed', String(button.dataset.view === mode)));
    positionFrame();
    if (animate && mode !== 'original') passage.classList.add('flash');
  }
  function play() {
    render('both', full, false);
    hint.textContent = initialHint;
    if (motion.matches) return;
    passage.classList.add('scanning');
    timer = setTimeout(() => render('both'), 640);
  }
  sizePage();
  window.addEventListener('resize', sizePage);
  document.fonts.ready.then(sizePage);
  if (!motion.matches && !location.hash) {
    passage.classList.add('waiting');
    timer = setTimeout(() => {
      passage.classList.remove('waiting');
      play();
    }, 390);
  }
  function interact() {
    passage.classList.remove('waiting');
    stop();
  }
  find('#replay').addEventListener('click', () => { interact(); play(); });
  find('#try').addEventListener('click', () => {
    interact();
    render('original');
    hint.textContent = '在示例中拖选英文或点按任一段落，即可查看预置译文。';
  });
  modes.forEach(button => button.addEventListener('click', () => {
    interact();
    render(button.dataset.view, range);
    hint.textContent = initialHint;
  }));

  // The sample matches selected paragraphs only. Touch scrolling stays native.
  function point(event) {
    const rect = passage.getBoundingClientRect();
    return {
      x: Math.max(0, Math.min(event.clientX - rect.left, rect.width)),
      y: Math.max(0, Math.min(event.clientY - rect.top, rect.height))
    };
  }
  function paragraph(y) {
    const i = blocks.findIndex(el => y <= el.offsetTop + el.offsetHeight + 7);
    return i < 0 ? blocks.length - 1 : i;
  }
  passage.addEventListener('pointerdown', event => {
    if (!event.isPrimary || event.button !== 0) return;
    interact();
    passage.setPointerCapture(event.pointerId);
    start = { ...point(event), id: event.pointerId };
    drag.style.cssText = '';
    passage.classList.add('drawing');
  });
  passage.addEventListener('pointermove', event => {
    if (start?.id !== event.pointerId) return;
    const { x, y } = point(event);
    drag.style.left = Math.min(x, start.x) + 'px';
    drag.style.top = Math.min(y, start.y) + 'px';
    drag.style.width = Math.abs(x - start.x) + 'px';
    drag.style.height = Math.abs(y - start.y) + 'px';
  });
  passage.addEventListener('pointerup', event => {
    if (start?.id !== event.pointerId) return;
    const from = paragraph(start.y), to = paragraph(point(event).y);
    render(passage.dataset.mode === 'zh' ? 'zh' : 'both', [Math.min(from, to), Math.max(from, to)]);
    hint.textContent = '已选中 ' + (Math.abs(from - to) + 1) + ' 段 · 点击重播，恢复全文演示。';
  });
  passage.addEventListener('lostpointercapture', event => {
    if (start?.id === event.pointerId) stop();
  });

  const caps = find('.caps');
  const shortcuts = all('.key-list button');
  function press() {
    caps.classList.remove('play');
    void caps.offsetWidth;
    caps.classList.add('play');
  }
  shortcuts.forEach(button => button.addEventListener('click', () => {
    shortcuts.forEach(el => el.setAttribute('aria-pressed', String(el === button)));
    caps.replaceChildren(...button.dataset.keys.split(' ').map(value => {
      const key = document.createElement('kbd');
      key.textContent = value;
      if (value.length === 1) key.className = 'single';
      return key;
    }));
    find('#key-caption').textContent = button.dataset.caption;
    press();
  }));

  if ('IntersectionObserver' in window && !motion.matches) {
    const reveal = new IntersectionObserver(entries => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        entry.target.classList.remove('prepared');
        if (entry.target.id === 'keys') press();
        reveal.unobserve(entry.target);
      }
    }, { rootMargin: '0px 0px 25px' });
    all('.rise').forEach(el => {
      el.classList.add('prepared');
      reveal.observe(el);
    });
    const landscape = find('.scenery');
    let requested = false;
    window.addEventListener('scroll', () => {
      if (requested || scrollY > 1600) return;
      requested = true;
      requestAnimationFrame(() => {
        landscape.style.setProperty('--drift', motion.matches ? '0px' : Math.min(85, scrollY * .11) + 'px');
        requested = false;
      });
    }, { passive: true });
  }
})();
