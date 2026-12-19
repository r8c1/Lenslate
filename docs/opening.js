// Direct the opening on top of the real layout. All temporary effects belong
// to one playback, so a scroll, resize, or first interaction can finish it.
(() => {
  'use strict';
  const $ = selector => document.querySelector(selector);
  const root = document.documentElement;
  const toggle = $('#opening');
  const reduce = matchMedia('(prefers-reduced-motion: reduce)');
  const ease = 'cubic-bezier(.33,0,.18,1)';
  const tools = { layout: '#7545d8', image: '#007f73', lens: '#1268da' };
  let active;

  function finish() {
    if (!active) return;
    const { effects, layer, deadline } = active;
    active = null;
    clearTimeout(deadline);
    effects.forEach(effect => effect.cancel());
    layer.remove();
    root.classList.remove('building');
    toggle.querySelector('span').textContent = '重播开场';
  }

  function start() {
    const layer = document.createElement('div');
    layer.className = 'workshop';
    layer.setAttribute('aria-hidden', 'true');
    const effects = [];
    active = { effects, layer, width: root.clientWidth, deadline: setTimeout(finish, 6800) };
    try {
      document.dispatchEvent(new Event('lenslate:reset'));
      root.classList.add('building');
      toggle.querySelector('span').textContent = '跳过开场';
      document.body.append(layer);
      compose(layer, effects);
      // Only the last animation is responsible for normal completion.
      effects.at(-1).onfinish = finish;
    } catch (error) {
      finish();
      console.error(error);
    }
  }

  function compose(layer, effects) {
    const width = root.clientWidth;
    const height = innerHeight;
    const narrow = width <= 680;
    const box = selector => $(selector).getBoundingClientRect();
    const point = (r, x = .5, y = .5) => [r.left + r.width * x, r.top + r.height * y];
    const logo = box('header .brand img');
    const title = box('#headline .line');
    const landscape = box('.scenery');
    const primary = box('.pitch .primary');
    const sample = box('#try');
    const pdf = box('.window');
    const photo = box('.photo');
    const selection = box('.frame');
    const origin = [width / 2, Math.min(height * .43, 390)];
    const offset = (x, y) => [origin[0] + x, origin[1] + y];
    const delta = (a, b) => 'translate(' + (a[0] - b[0]) + 'px,' + (a[1] - b[1]) + 'px)';

    function run(target, from, duration, frames, easing = ease) {
      const el = typeof target === 'string' ? $(target) : target;
      const animation = el.animate(frames, { delay: from, duration, easing, fill: 'both' });
      effects.push(animation);
    }
    function pop(target, from, dx = 0, dy = 8) {
      run(target, from, 340, [
        { opacity: 0, transform: 'translate(' + dx + 'px,' + dy + 'px) scale(.65)' },
        { opacity: 1, transform: 'scale(1.05)', offset: .74 },
        { opacity: 1, transform: 'none' }
      ]);
    }
    function overlay(type, tool) {
      const el = document.createElement('div');
      el.className = type;
      el.style.setProperty('--tool', tools[tool]);
      layer.append(el);
      return el;
    }

    // Each stop gives the actual screen point of the arrow tip. A repeated
    // position is a pause, and a shorter scale is the mouse-down gesture.
    function hand(tool, name, stops, flip = false) {
      const hand = overlay('hand' + (flip ? ' flip' : ''), tool);
      hand.append($('.cursor').cloneNode(true));
      const tag = document.createElement('span');
      tag.textContent = name;
      hand.append(tag);
      const end = stops.at(-1)[0];
      run(hand, 0, end, stops.map(([time, [x, y], scale = 1, angle = 0, opacity = 1, curve = ease]) => ({
        offset: time / end, opacity, easing: curve,
        transform: 'translate(' + x + 'px,' + y + 'px) rotate(' + angle + 'deg) scale(' + scale + ')'
      })), 'linear');
    }

    function guide(tool, rect, from, duration, scale = .015) {
      const el = overlay('guide', tool);
      Object.assign(el.style, {
        left: rect.x + 'px', top: rect.y + 'px', width: rect.width + 'px', height: rect.height + 'px'
      });
      const tag = document.createElement('span');
      tag.textContent = Math.round(rect.width) + ' × ' + Math.round(rect.height);
      el.append(tag);
      run(el, from, duration, [{ transform: 'scale(' + scale + ')' }, { transform: 'scale(1)' }]);
      run(el, from, duration + 380, [
        { opacity: 0 }, { opacity: 1, offset: .02 }, { opacity: 1, offset: .75 }, { opacity: 0 }
      ], 'linear');
      run(tag, from + duration * .68, 120, [{ opacity: 0 }, { opacity: 1 }]);
    }

    // Measure real glyph positions once, including line breaks. Clipping the
    // text preserves wrapping, accessibility, selection and the final height.
    function type(el, from, duration) {
      const rect = el.getBoundingClientRect();
      const range = document.createRange();
      const nodes = document.createTreeWalker(el, NodeFilter.SHOW_TEXT);
      const frames = [{ clipPath: 'polygon(0 0,0 0,0 0,0 0,0 0,0 0)', easing: 'steps(1,end)' }];
      let first, last;
      for (let node = nodes.nextNode(); node; node = nodes.nextNode()) {
        for (let index = 0; index < node.length; index++) {
          range.setStart(node, index);
          range.setEnd(node, index + 1);
          const r = range.getBoundingClientRect();
          if (!r.width) continue;
          first ??= [r.x, r.y + r.height * .6];
          last = [r.right, r.y + r.height * .6];
          const x = Math.ceil(r.right - rect.left) + 'px';
          const top = Math.max(0, Math.round(r.y - rect.y)) + 'px';
          const bottom = Math.ceil(r.bottom - rect.y) + 'px';
          frames.push({
            clipPath: 'polygon(0 0,100% 0,100% ' + top + ',' + x + ' ' + top + ',' + x + ' ' + bottom + ',0 ' + bottom + ')',
            easing: 'steps(1,end)'
          });
        }
      }
      frames.push({ clipPath: 'polygon(-8px -8px,110% -8px,110% 110%,110% 110%,110% 110%,-8px 110%)' });
      run(el, from, duration, frames, 'linear');
      return [first, last];
    }

    // Begin with the lens, then move it directly into its slot in the header.
    const center = delta(origin, point(logo));
    const magnify = narrow ? 2.2 : 2.9;
    run('header .brand img', 0, 1060, [
      { transform: center + ' scale(.15) rotate(-25deg)', opacity: 0, easing: ease },
      { transform: center + ' scale(' + magnify + ')', opacity: 1, offset: .31 },
      { transform: center + ' scale(' + magnify + ')', opacity: 1, offset: .56, easing: ease },
      { transform: 'none', opacity: 1 }
    ], 'linear');
    pop('.nav .brand b', 960);
    pop('.nav .brand span', 1040);
    [...document.querySelectorAll('#links a, .github, .burger')].forEach((el, i) => pop(el, 1110 + i * 82, -16, 0));

    // Pull the wallpaper across the dotted canvas. The frame tracks the
    // pointer along both axes; the image itself stays at its final scale.
    run('.scenery', 1000, 1190, [{ clipPath: 'inset(0 100% 100% 0)' }, { clipPath: 'inset(0 0 0 0)' }]);
    const small = narrow ? .8 : .64;
    const titleOrigin = point(title, 0, 0);
    const titleCorner = point(title, small, small);
    const penY = title.y + title.height * small * .56;
    type($('#headline .line'), 940, 790);
    run('#headline .line', 1830, 480, [
      { transformOrigin: 'top left', transform: 'scale(' + small + ')' },
      { transformOrigin: 'top left', transform: 'scale(1)' }
    ]);
    guide('lens', title, 1830, 480, small);
    const [begin, end] = type($('.pitch p'), 2150, 830);
    // Keep both hit targets in place if a visitor taps during assembly.
    pop('.pitch .primary', 2610, 0, 0);
    pop('#try', 2890, 0, 0);
    pop('.version', 3100);

    // Draw the document bounds before adding its chrome, picture and article.
    guide('layout', pdf, 2750, 690);
    run('.window', 3080, 430, [
      { opacity: 0, clipPath: 'inset(0 14% 19% 0 round 17px)' },
      { opacity: 1, clipPath: 'inset(-85px -100px -120px -100px round 17px)' }
    ]);
    [...document.querySelectorAll('.lights i,.chrome span,#replay')].forEach((el, i) => pop(el, 3370 + i * 60));
    run('.photo', 3450, 770, [
      { opacity: 0, transform: 'translate(-82%,18%) rotate(-11deg) scale(.45)' },
      { opacity: 1, transform: 'translate(-5%,1%) rotate(-3deg) scale(.91)', offset: .7 },
      { opacity: 1, transform: 'none' }
    ]);
    pop('.rubric', 3610);
    const english = [...document.querySelectorAll('.passage .en')];
    const [first, last] = type(english[0], 3740, 520);
    english.slice(1).forEach((el, i) => type(el, 3920 + i * 170, 460));
    run('.frame', 4600, 570, [
      { transformOrigin: 'top left', transform: 'scale(.001)' },
      { transformOrigin: 'top left', transform: 'scale(1)' }
    ]);
    run('.cursor', 5120, 180, [{ opacity: 0 }, { opacity: 1 }]);
    [...document.querySelectorAll('.passage .zh')].forEach((el,i) => type(el, 5190 + i * 125, 420));
    pop('.modes', 5130);
    pop('#hint', 5290);

    const grip = narrow ? 30 : 43;
    hand('layout', '排版', [
      [20,[-48,height * .8],1,18], [460,offset(-grip,grip),1,18],
      [594,offset(-grip,grip),.78], [1060,point(logo,.75,.7)],
      [1290,[width * .35,logo.bottom],1,-12], [1620,[width * .72,logo.bottom],1,12],
      [2080,begin,.9,0,1,'linear'], [2520,point(primary,0,0),1,13],
      [2690,point(primary,.12,.52),.8], [2750,point(pdf,0,0),.88],
      [3440,point(pdf,1,1)], [3640,point(pdf,1,1),.83],
      [4150,[width+60,pdf.bottom-100],1,22,0]
    ]);
    hand('image', '取景', [
      [10,[width+60,30],1,28], [490,offset(-grip,-grip),1,12],
      [660,offset(-grip,-grip),.85], [1000,[0,0],.8],
      [2190,point(landscape,1,1)], [2550,[width * .86, sample.y + 42],1,8],
      [2940,point(sample,.93,.5),.78,12], [3140,point(sample,.95,.6),1,12],
      [3450,point(photo,-.18,.72),.87,14], [4220,point(photo,.65,.65),1,0],
      [4420,point(photo,.65,.65),.85], [4880,[-64,photo.y+55],1,25,0]
    ],true);
    hand('lens', '译镜', [
      [30,[width*.66,height+60]], [520,offset(grip,grip),1,-18],
      [890,[titleOrigin[0],penY],.85,0,1,'linear'],
      [1730,[titleCorner[0],penY]], [1830,titleCorner,.82],
      [2310,point(title,1,1)], [2440,point(title,1,1),.83],
      [2910,end,.9], [3230,point(pdf,.48,.04),1,10],
      [3710,first,.85,0,1,'linear'], [4260,last],
      [4600,point(selection,0,0),.82], [5170,point(selection,1,1)],
      [5300,point(selection,1,1),.92,0,0]
    ]);
    // The final clip ends after every typed translation has settled.
    run(layer, 5690, 220, [{ opacity: 1 }, { opacity: 0 }]);
  }

  toggle.addEventListener('click', () => {
    if (active) return finish();
    window.scrollTo({ top: 0, behavior: 'instant' });
    start();
  });
  function interrupt(event) {
    if (!active) return;
    // Mobile browsers emit resize on initial layout and address-bar changes.
    if (event.type === 'resize' && active.width === root.clientWidth) return;
    if (event.type === 'pointerdown' && toggle.contains(event.target)) return;
    if (event.type === 'keydown' && toggle.contains(event.target) && ['Enter',' '].includes(event.key)) return;
    if (event.type === 'scroll' && scrollY === 0) return;
    finish();
  }
  for (const name of ['pointerdown','resize','scroll','keydown','hashchange','pagehide']) {
    window.addEventListener(name, interrupt, { passive: true, capture: true });
  }
  reduce.addEventListener('change', () => {
    finish();
    toggle.hidden = reduce.matches;
  });
  toggle.hidden = reduce.matches;
  const autoplay = root.classList.contains('starting') && !reduce.matches && !scrollY && !location.hash;
  root.classList.remove('starting');
  if (autoplay) start();
})();
