/* Interactive mock of the Roguelike UI redesign.
 *
 * The layout maths below are a direct port of mods/current/RoguelikeUI/lua/layout.lua
 * (preset selection, columns, rows, pagination, category-aware arrangement),
 * and the cell vocabulary comes from catalog.js, which is generated from
 * lua/catalog.lua. If the Lua and this mock ever disagree, the Lua is right.
 */
(function () {
  'use strict';

  const CAT = window.ROGUI_CATALOG;
  const M = {
    // A strip, not a slab: 36x38 cells, 17 px icon, twelve across = 488 units
    // (a quarter of 1920), one row = 70 units tall.
    cellW: 36, cellH: 38, gapX: 4, gapY: 3,
    padding: 6, headerH: 20, railH: 14, iconTop: 3, valueTop: 21,
    iconSize: 17, valueSize: 10,
    // hard bound: the sheet is a strip, not a wall (see RoguiPlan)
    maxColumns: 12, hintH: 22,
    cardW: 168, cardH: 236, cardGap: 6, cardLines: 6,
  };

  // Values in the same shape lua/bridge.lua produces: percent stats as
  // fractions, splash/veterancy as absolute levels, kill progress as have/need.
  const DEMO_STATS = {
    land_health: 0.35, land_damage: 0.12, land_range: 0.09, land_speed: 0.05,
    land_rof: 0.06, land_aoe: 3, land_vet: 2, land_cost: -0.06,
    air_health: 0.18, air_damage: 0.10, air_range: 0, air_rof: 0.08,
    air_aoe: 0, air_vet: 0, air_cost: 0.04,
    navy_health: 0.20, navy_damage: 0.10, navy_range: 0.04, navy_speed: -0.05,
    navy_rof: 0, navy_aoe: 2, navy_vet: 1, navy_cost: 0,
    structures_health: 0.45, structures_damage: 0, structures_range: 0.12,
    structures_rof: 0, structures_aoe: 2, structures_buildpower: 0.20,
    structures_cost: -0.03,
    shields_strength: 0.25, shields_regen: 0.10, shields_size: 0.15,
    economy_massprod: 0.15, economy_energyprod: -0.06,
    economy_income: 1.5, economy_masstotal: 4000,
    regen_flat: 4, regen_pct: 0.08,
    acu_health: 0.25, acu_damage: 0.10, acu_range: 0.05, acu_speed: 0,
    acu_rof: 0, acu_aoe: 0, acu_buildpower: 0.15,
    special_spawned: 12, special_killline: { have: 34, need: 60 },
  };

  // The mod's sim sends card text as finished strings (detail/detailNeg in
  // Sync.RLX.Offers), so they cannot be translated by this mod. The mock shows
  // them exactly as they will appear in game.
  const OFFER = [
    {
      title: 'Reinforced Plating', category: 'land', rarity: 'rare',
      lines: [
        { text: 'Land health +18%', tone: 'good' },
        { text: 'Land speed -6%', tone: 'bad' },
      ],
    },
    {
      title: 'Autoloader Drill', category: 'land', rarity: 'uncommon',
      lines: [
        { text: 'Land rate of fire +9%', tone: 'good' },
        { text: 'Rate of fire costs triple: the card gives less', tone: 'note' },
      ],
    },
    {
      title: 'Orbital Cache', category: 'economy', rarity: 'legendary',
      lines: [
        { text: 'Instantly gain 500 mass', tone: 'good' },
        { text: 'Spawn 8 x T2 Land', tone: 'good' },
        { text: 'Energy production -10%', tone: 'bad' },
      ],
    },
  ];

  const LABELS = {
    auto: 'авто', wide: 'широкая', compact: 'компакт', minimal: 'минимум',
    top: 'сверху', bottom: 'снизу', left: 'слева', right: 'справа',
    follow_ui: 'вместе с HUD', idle_fade: 'по простою', always: 'всегда',
    hide: 'скрыта', show: 'показана',
  };

  const RARITY = {
    common: '#b8c4cc', uncommon: '#79d68a', rare: '#64b5f6',
    epic: '#c184f0', legendary: '#ffc95c',
  };

  const CAT_COLOR = {
    land: '#9fd18a', navy: '#6fb8e8', air: '#b6a3ef', structures: '#d5c184',
    shields: '#a89af6', economy: '#7fd9c4', regen: '#96e2aa',
    special: '#e08ac0', acu: '#8fb8ff',
  };

  const state = {
    width: 1920, height: 1080, uiScale: 1.0,
    preset: 'auto', dock: 'top', hideMode: 'follow_ui',
    showZeros: false, rails: false, pickCount: 12,
    scenario: 'none', offer: true, pinned: false, lang: 'ru',
    page: 0, settingsOpen: false, collapsed: false,
    x: null, y: null,
    stats: Object.assign({}, DEMO_STATS),
    picks: 7,
    rerolls: 2,
    tabHidden: false,
    originalPanel: 'hide',
    attach: true,
    slotX: null,
    ownCards: false,
    offerTaken: false,
    lastInteraction: 0,
    hovering: false,
  };

  const els = {
    game: document.getElementById('game'),
    monitor: document.getElementById('monitor'),
    panel: document.getElementById('panel'),
    head: document.getElementById('head'),
    grid: document.getElementById('grid'),
    picks: document.getElementById('picks'),
    badge: document.getElementById('badge'),
    buttons: document.getElementById('buttons'),
    settings: document.getElementById('settings'),
    cards: document.getElementById('cards'),
    tab: document.getElementById('tab'),
    tabArrow: document.getElementById('tabArrow'),
    tip: document.getElementById('tip'),
    orderGrid: document.getElementById('orderGrid'),
  };

  // ------------------------------------------------------------ helpers

  // Card text arrives from the mod as finished strings; catalogue texts are
  // { us, ru } pairs. Both go through here.
  const text = (pair) => {
    if (pair === undefined || pair === null) return '';
    if (typeof pair === 'string') return pair;
    return (state.lang === 'ru' ? (pair.ru || pair.us) : (pair.us || pair.ru)) || '';
  };
  const categoryById = {};
  CAT.categories.forEach((category) => { categoryById[category.id] = category; });

  const EPSILON = 0.0005;

  function trimNumber(value) {
    const rounded = Math.round(value * 10) / 10;
    return Number.isInteger(rounded) ? String(rounded) : rounded.toFixed(1);
  }

  // Mirrors RoguiFormatValue in lua/catalog.lua.
  function formatValue(stat, value) {
    if (stat.na) return 'n/a';
    if (value === undefined || value === null) return '-';
    if (stat.kind === 'killline') {
      if (!value || !value.need) return '-';
      return Math.floor(value.have) + '/' + Math.floor(value.need);
    }
    if (typeof value !== 'number') return '?';
    if (stat.kind === 'percent' || stat.kind === 'cost') {
      if (Math.abs(value) < EPSILON) return '-';
      return (value < 0 ? '−' : '+') + trimNumber(Math.abs(value) * 100) + '%';
    }
    if (stat.kind === 'signed') {
      if (Math.abs(value) < EPSILON) return '-';
      return (value < 0 ? '−' : '+') + trimNumber(Math.abs(value));
    }
    if (stat.kind === 'income') {
      if (value <= EPSILON) return '-';
      return '+' + value.toFixed(1) + '/s';
    }
    if (stat.kind === 'count') {
      if (value <= 0) return '-';
      return String(Math.floor(value));
    }
    return String(value);
  }

  // Mirrors RoguiValueTone in lua/catalog.lua: a cost discount is good news.
  function tone(value, stat) {
    if (stat && stat.na) return 'na';
    if (value === undefined || value === null) return 'unknown';
    if (stat && stat.kind === 'killline') {
      if (!value || !value.need) return 'unknown';
      return value.have >= value.need ? 'good' : 'zero';
    }
    if (typeof value !== 'number') return 'unknown';
    if (Math.abs(value) < EPSILON) return 'zero';
    let negative = value < 0;
    if (stat && stat.invert) negative = !negative;
    return negative ? 'bad' : 'good';
  }

  function presetFor(designWidth, requested) {
    if (requested === 'wide' || requested === 'compact' || requested === 'minimal') return requested;
    if (designWidth >= 1600) return 'wide';
    if (designWidth >= 1100) return 'compact';
    return 'minimal';
  }

  const MAX_ROWS = { wide: 3, compact: 2, minimal: 1 };

  function planGrid() {
    const designWidth = state.width / state.uiScale;
    const preset = presetFor(designWidth, state.preset);
    const designHeight = state.height / state.uiScale;
    // Three rows only on a 1920x1080 screen with the wide preset chosen.
    let rowsAllowed = MAX_ROWS[preset];
    if (preset === 'wide' && (designWidth < 1900 || designHeight < 1000)) rowsAllowed = 2;
    const narrow = state.dock === 'left' || state.dock === 'right';
    const percent = narrow ? 0.55 : 1;
    let available = Math.floor((designWidth - M.padding * 2) * percent);
    const fraction = preset === 'compact' ? 0.56 : preset === 'minimal' ? 0.6 : 0.52;
    const capped = Math.floor(designWidth * fraction);
    if (available > capped) available = capped;
    if (available < M.cellW + M.padding * 2) available = M.cellW + M.padding * 2;
    let columns = Math.floor((available + M.gapX) / (M.cellW + M.gapX));
    if (columns < 1) columns = 1;
    const maxColumns = Math.floor((designWidth - M.padding * 2 + M.gapX) / (M.cellW + M.gapX));
    if (columns > maxColumns) columns = maxColumns;
    if (columns > M.maxColumns) columns = M.maxColumns;

    const cells = visibleStats();
    let rows = rowsAllowed;
    let capacity = columns * rows;
    if (capacity > cells.length && cells.length > 0) {
      const needed = Math.ceil(cells.length / columns);
      if (needed < rows) rows = needed;
      capacity = columns * rows;
    }
    let pageCount = capacity > 0 && cells.length > capacity ? Math.ceil(cells.length / capacity) : 1;
    const showRail = state.rails === true;
    const railOffset = showRail ? M.railH + 2 : 0;

    // Nothing taken yet: a narrow header and one line of text, not an empty grid.
    if (cells.length === 0) {
      return {
        preset, designWidth, columns: 0, rows: 0, capacity: 0, pageCount: 1,
        width: 220, height: M.padding * 2 + M.headerH + M.hintH,
        cells, showRail: false, railOffset: 0, empty: true,
        designHeight,
      };
    }

    const width = M.padding * 2 + columns * M.cellW + (columns - 1) * M.gapX;
    let height = M.padding * 2 + M.headerH + railOffset + rows * M.cellH + (rows - 1) * M.gapY;

    // Height guard: never more than 26 percent of the screen; drop a row and
    // paginate instead.
    const limit = Math.floor(designHeight * 0.26);
    while (rows > 1 && height > limit) {
      rows -= 1;
      capacity = columns * rows;
      pageCount = cells.length > capacity ? Math.ceil(cells.length / capacity) : 1;
      height = M.padding * 2 + M.headerH + railOffset + rows * M.cellH + (rows - 1) * M.gapY;
    }
    return { preset, designWidth, designHeight, columns, rows, capacity, pageCount, width, height, cells, showRail, railOffset };
  }

  // Only the stats that were actually taken are drawn ("changed only"), and the
  // slider decides how many cards have been taken so far.
  function valueOf(stat, index) {
    if (index >= state.pickCount) return 0;
    return state.stats[stat.id];
  }

  function visibleStats() {
    return CAT.stats.filter((stat, index) => {
      if (state.showZeros) return true;
      const value = valueOf(stat, index);
      return value !== undefined && value !== 0;
    });
  }

  // same category-aware placement as RoguiArrangeCells
  function arrange(plan) {
    const placed = [];
    let row = 0, column = 0, page = 0, previous = null, groupStart = true;
    const cells = plan.cells;
    for (let i = 0; i < cells.length; i += 1) {
      const cell = cells[i];
      if (previous !== cell.category) {
        let remaining = 0;
        for (let j = i; j < cells.length; j += 1) {
          if (cells[j].category !== cell.category) break;
          remaining += 1;
        }
        const free = plan.columns - column;
        if (column > 0 && free < 2 && remaining > free) {
          column = 0;
          row += 1;
          if (row >= plan.rows) { row = 0; column = 0; page += 1; }
        }
        previous = cell.category;
        groupStart = true;
      }
      if (column >= plan.columns) { column = 0; row += 1; }
      if (row >= plan.rows) { row = 0; column = 0; page += 1; }
      placed.push({
        cell, page, row, column, groupStart,
        x: M.padding + column * (M.cellW + M.gapX),
        y: M.padding + M.headerH + plan.railOffset + row * (M.cellH + M.gapY),
      });
      groupStart = false;
      column += 1;
    }
    return placed;
  }

  // The edge tab and the cards follow the cutscene and the "hide with the UI"
  // rule, but not the idle fade and not the tab switch.
  function overlayAllowed() {
    if (state.scenario === 'cutscene') return false;
    if (state.hideMode === 'always') return true;
    return state.scenario !== 'hidden';
  }

  function effectiveVisible() {
    if (state.scenario === 'cutscene') return false;
    if (state.tabHidden) return false;
    if (state.hideMode === 'always') return true;
    if (state.scenario === 'hidden') return false;
    if (state.hideMode === 'follow_ui') return true;
    if (state.pinned) return true;
    if (state.hovering) return true;
    return Date.now() - state.lastInteraction < 6000;
  }

  function pixelScale() {
    const cssWidth = els.monitor.clientWidth || 800;
    return (cssWidth / state.width) * state.uiScale;
  }

  // ------------------------------------------------------------ render

  function iconPath(name) { return 'icons/' + name + '.png'; }

  function button(icon, title, onClick, opts) {
    const btn = document.createElement('button');
    btn.title = title;
    if (opts && opts.on) btn.classList.add('on');
    const img = document.createElement('img');
    img.src = iconPath(icon);
    img.alt = title;
    btn.appendChild(img);
    btn.addEventListener('click', (event) => { event.stopPropagation(); onClick(); });
    return btn;
  }

  // Where Roguelike Mode puts its own stat panel: a 252x700 column against the
  // right edge, under the game's top bar (the mod's own metrics).
  // The mod's own default placement: AtLeftTopIn(root, 18, 132), 252x430
  // (stat_panel.lua). The mock lets you drag it to the right side, the way the
  // mod's own dragger does, and the sheet follows.
  function modSlot(gameW, gameH, k) {
    const slotW = Math.min(252 * k, gameW * 0.5);
    const slotH = Math.min(430 * k, gameH - 150 * k);
    const top = 132 * k;
    const left = state.slotX !== null ? state.slotX * k : 18 * k;
    return { left, top, right: left + slotW, bottom: top + slotH };
  }

  function renderPanel() {
    const plan = planGrid();
    state.pageCount = plan.pageCount;
    if (state.page >= plan.pageCount) state.page = plan.pageCount - 1;
    if (state.page < 0) state.page = 0;

    const k = pixelScale();
    const panel = els.panel;
    panel.classList.toggle('collapsed', state.collapsed);
    const width = plan.width * k;
    const height = (state.collapsed ? M.padding * 2 + M.headerH : plan.height) * k;
    panel.style.width = width + 'px';
    panel.style.height = height + 'px';
    panel.style.fontSize = Math.max(9, 11 * k) + 'px';

    // dock or parked position
    const gameW = els.game.clientWidth;
    const gameH = els.game.clientHeight;
    let x, y;
    const slot = modSlot(gameW, gameH, k);
    if (state.attach) {
      // The mod's own panel keeps its 252x700 column on the right; the sheet
      // takes that slot: same top edge, same outer edge.
      x = Math.max(0, slot.right - width);
      y = Math.max(0, slot.top);
    } else if (state.x !== null && state.y !== null) {
      x = state.x * k;
      y = state.y * k;
    } else if (state.dock === 'bottom') {
      x = (gameW - width) / 2;
      y = gameH - height - 8 * k;
    } else if (state.dock === 'left') {
      x = 8 * k;
      y = (gameH - height) / 2;
    } else if (state.dock === 'right') {
      x = gameW - width - 8 * k;
      y = (gameH - height) / 2;
    } else {
      const topBar = document.querySelector('.hud-top');
      const barHeight = topBar ? topBar.getBoundingClientRect().height : 0;
      x = (gameW - width) / 2;
      y = Math.max(barHeight + 4, 30 * k);
    }
    x = Math.max(0, Math.min(x, gameW - width));
    y = Math.max(0, Math.min(y, gameH - height));
    panel.style.left = x + 'px';
    panel.style.top = y + 'px';
    const slotEl = document.getElementById('modslot');
    if (slotEl) {
      slotEl.style.left = slot.left + 'px';
      slotEl.style.top = slot.top + 'px';
      slotEl.style.width = (slot.right - slot.left) + 'px';
      slotEl.style.height = (slot.bottom - slot.top) + 'px';
      slotEl.style.display = state.attach ? 'block' : 'none';
    }

    // header
    els.picks.textContent = 'PICKS ' + state.picks;
    els.badge.textContent = 'DEMO FEED';
    els.buttons.innerHTML = '';
    if (plan.pageCount > 1) {
      els.buttons.appendChild(button('arrow-left', 'Назад', () => { state.page = Math.max(0, state.page - 1); render(); }));
      const label = document.createElement('span');
      label.style.cssText = 'font-size:9px;color:#67798a;align-self:center;padding:0 2px';
      label.textContent = (state.page + 1) + '/' + plan.pageCount;
      els.buttons.appendChild(label);
      els.buttons.appendChild(button('arrow-right', 'Вперёд', () => { state.page = Math.min(plan.pageCount - 1, state.page + 1); render(); }));
    }
    els.buttons.appendChild(button('pin', 'Закрепить', () => {
      state.pinned = !state.pinned;
      render();
    }, { on: state.pinned }));
    els.buttons.appendChild(button('collapse', 'Свернуть', () => {
      state.collapsed = !state.collapsed;
      state.settingsOpen = false;
      render();
    }, { on: state.collapsed }));
    els.buttons.appendChild(button('gear', 'Настройки', () => {
      state.settingsOpen = !state.settingsOpen;
      render();
    }, { on: state.settingsOpen }));

    // the header is the only part of the panel laid out by the browser, so its
    // height and the button size have to follow the same scale as the cells
    els.head.style.height = M.headerH * k + 'px';
    els.head.style.padding = '0 ' + M.padding * k + 'px';
    els.head.style.fontSize = Math.max(8, 11 * k) + 'px';
    els.buttons.querySelectorAll('button').forEach((btn) => {
      btn.style.width = 18 * k + 'px';
      btn.style.height = 18 * k + 'px';
      const img = btn.querySelector('img');
      if (img) { img.style.width = 14 * k + 'px'; img.style.height = 14 * k + 'px'; }
    });

    // settings: a plate of its own beside the sheet, with a header and a close
    // button - not a list painted over the sheet's own header.
    els.settings.innerHTML = '';
    els.settings.classList.toggle('open', state.settingsOpen);
    const menuW = 250 * k;
    let menuX = x + width + 6 * k;
    if (menuX + menuW > gameW) menuX = x - menuW - 6 * k;
    if (menuX < 0) menuX = Math.max(0, gameW - menuW);
    const menuH = (24 + 9 * 24 + 28) * k;
    let menuY = y;
    if (menuY + menuH > gameH) menuY = Math.max(0, gameH - menuH);
    els.settings.style.left = menuX + 'px';
    els.settings.style.top = menuY + 'px';
    els.settings.style.width = menuW + 'px';
    if (state.settingsOpen) {
      const head = document.createElement('div');
      head.className = 'shead';
      head.innerHTML = '<span>НАСТРОЙКИ</span>';
      const close = document.createElement('button');
      close.className = 'sclose';
      close.textContent = '×';
      close.addEventListener('click', () => { state.settingsOpen = false; render(); });
      head.appendChild(close);
      els.settings.appendChild(head);
      const rows = [
        ['Раскладка', LABELS[state.preset] || state.preset, () => cycle('preset', ['auto', 'wide', 'compact', 'minimal'])],
        ['Причал', LABELS[state.dock] || state.dock, () => cycle('dock', ['top', 'bottom', 'left', 'right'])],
        ['Скрытие', LABELS[state.hideMode] || state.hideMode, () => cycle('hideMode', ['follow_ui', 'idle_fade', 'always'])],
        ['Нулевые статы', state.showZeros ? 'да' : 'нет', () => { state.showZeros = !state.showZeros; state.page = 0; render(); }],
        ['Рейлы категорий', state.rails ? 'да' : 'нет', () => { state.rails = !state.rails; render(); }],
        ['Привязка к панели мода', state.attach ? 'да' : 'нет', () => { state.attach = !state.attach; render(); }],
        ['Свои карты', state.ownCards ? 'да' : 'нет', () => { state.ownCards = !state.ownCards; render(); }],
        ['Источник', 'Sync.RLX', () => {}],
        ['Панель мода', LABELS[state.originalPanel], () => {
          state.originalPanel = state.originalPanel === 'hide' ? 'show' : 'hide';
          render();
        }],
      ];
      rows.forEach((row) => {
        const div = document.createElement('div');
        div.className = 'srow';
        div.innerHTML = '<span>' + row[0] + '</span><b>' + row[1] + '</b>';
        div.addEventListener('click', row[2]);
        els.settings.appendChild(div);
      });
      const reset = document.createElement('div');
      reset.className = 'srow reset';
      reset.textContent = 'Сбросить положение';
      reset.addEventListener('click', () => { state.x = null; state.y = null; render(); });
      els.settings.appendChild(reset);
    }

    // grid
    els.grid.innerHTML = '';
    els.grid.style.height = Math.max(0, (plan.height - M.headerH - M.padding)) * k + 'px';
    const placed = arrange(plan);
    let railCount = 0;
    placed.forEach((slot) => {
      if (slot.page !== state.page || state.collapsed) return;
      const value = valueOf(slot.cell, CAT.stats.indexOf(slot.cell));
      const cell = document.createElement('div');
      cell.className = 'cell';
      cell.style.left = slot.x * k + 'px';
      cell.style.top = (slot.y - M.headerH) * k + 'px';
      cell.style.width = M.cellW * k + 'px';
      cell.style.height = M.cellH * k + 'px';

      const accent = document.createElement('div');
      accent.className = 'accent';
      accent.style.background = CAT_COLOR[slot.cell.category];
      cell.appendChild(accent);

      const img = document.createElement('img');
      img.src = iconPath(slot.cell.icon);
      img.alt = text(slot.cell.name);
      img.style.width = 22 * k + 'px';
      img.style.height = 22 * k + 'px';
      img.style.marginTop = (M.iconTop - 1) * k + 'px';
      cell.appendChild(img);

      const val = document.createElement('span');
      val.className = 'value';
      val.textContent = formatValue(slot.cell, value);
      const cellTone = tone(value, slot.cell);
      val.style.color = 'var(--' + cellTone + ')';
      if (cellTone === 'na') val.classList.add('tone-na');
      val.style.fontSize = Math.max(7, 11 * k) + 'px';
      val.style.bottom = Math.max(1, 3 * k) + 'px';
      cell.appendChild(val);

      cell.addEventListener('mouseenter', (event) => showTip(event, slot.cell, value));
      cell.addEventListener('mousemove', moveTip);
      cell.addEventListener('mouseleave', hideTip);
      els.grid.appendChild(cell);

      if (slot.groupStart && plan.preset !== 'minimal') {
        const rail = document.createElement('div');
        rail.className = 'rail';
        rail.style.left = slot.x * k + 'px';
        rail.style.top = (slot.y - M.headerH - M.railH - 2) * k + 'px';
        rail.style.width = M.cellW * k + 'px';
        rail.style.height = M.railH * k + 'px';
        rail.style.fontSize = Math.max(7, 9 * k) + 'px';
        const rimg = document.createElement('img');
        rimg.src = iconPath(categoryById[slot.cell.category].icon);
        rimg.style.width = 10 * k + 'px';
        rimg.style.height = 10 * k + 'px';
        rail.appendChild(rimg);
        if (plan.preset === 'wide') {
          const label = document.createElement('span');
          label.textContent = text(categoryById[slot.cell.category].name);
          rail.appendChild(label);
        }
        els.grid.appendChild(rail);
        railCount += 1;
      }
    });

    return { plan, placed, railCount };
  }

  function cycle(key, values) {
    const index = values.indexOf(state[key]);
    state[key] = values[(index + 1) % values.length];
    if (key === 'preset' || key === 'dock' || key === 'hideMode') {
      state.page = 0;
      if (key === 'dock') { state.x = null; state.y = null; }
    }
    syncControls();
    render();
  }

  function renderCards(panelVisible) {
    const queued = state.scenario === 'cutscene';
    const show = state.offer && !state.offerTaken && panelVisible && !queued;
    els.cards.classList.toggle('shown', show);
    els.tab.classList.toggle('shown', overlayAllowed());
    els.cards.innerHTML = '';
    if (state.offer && !state.offerTaken && state.rerolls > 0) {
      const chip = document.createElement('div');
      chip.className = 'reroll';
      chip.textContent = 'REROLL ' + state.rerolls;
      chip.addEventListener('click', () => {
        state.rerolls -= 1;
        render();
      });
      els.cards.appendChild(chip);
    }
    if (!state.offer || state.offerTaken) return;
    OFFER.forEach((card) => {
      const el = document.createElement('div');
      el.className = 'card' + (queued ? ' queued' : '');
      el.style.borderColor = RARITY[card.rarity];
      const edge = document.createElement('div');
      edge.className = 'edge';
      edge.style.background = RARITY[card.rarity];
      el.appendChild(edge);

      const meta = document.createElement('div');
      meta.className = 'meta';
      const cat = document.createElement('span');
      cat.className = 'cat';
      cat.textContent = text(categoryById[card.category].name);
      cat.style.color = CAT_COLOR[card.category];
      const rar = document.createElement('span');
      rar.className = 'rar';
      rar.textContent = card.rarity;
      rar.style.color = RARITY[card.rarity];
      meta.appendChild(cat);
      meta.appendChild(rar);
      el.appendChild(meta);

      const name = document.createElement('div');
      name.className = 'name';
      name.textContent = text(card.title);
      el.appendChild(name);

      card.lines.slice(0, M.cardLines).forEach((line) => {
        const l = document.createElement('div');
        l.className = 'line ' + line.tone;
        l.textContent = text(line.text);
        el.appendChild(l);
      });

      const foot = document.createElement('div');
      foot.className = 'foot';
      foot.textContent = queued ? 'ждёт конца катсцены' : 'клик — взять карту';
      el.appendChild(foot);

      if (!queued) {
        el.addEventListener('click', () => {
          state.offerTaken = true;
          state.picks += 1;
          state.lastInteraction = Date.now();
          render();
        });
      }
      els.cards.appendChild(el);
    });
  }

  function renderHudState(panelVisible, extra) {
    els.game.classList.toggle('cutscene', state.scenario === 'cutscene');
    els.panel.classList.toggle('shown', panelVisible);
    const st = (id, value) => { document.getElementById(id).textContent = value; };
    st('stPreset', extra.plan.preset);
    st('stGrid', extra.plan.columns + ' × ' + extra.plan.rows);
    st('stCells', extra.plan.cells.length + ' / ' + extra.plan.pageCount);
    // Design units, not the mock's stage pixels: this is what the game gets.
    st('stSize', extra.plan.width + ' × ' + extra.plan.height + ' ед.');
    st('stAttach', state.attach ? 'к панели мода' : 'свободно');
    st('stShare', Math.round((extra.plan.width / extra.plan.designWidth) * 100) + ' % × '
      + Math.round((extra.plan.height / (extra.plan.designHeight || 1080)) * 100) + ' %');
    st('stVisible', panelVisible ? (state.collapsed ? 'свёрнута' : 'показана') : (state.scenario === 'cutscene' ? 'скрыта катсценой' : 'скрыта'));
    st('stCards', !state.offer ? 'нет предложения' : state.offerTaken ? 'выбрана' : state.scenario === 'cutscene' ? 'в очереди' : 'показаны');
    st('stSource', 'demo');
  }

  // The tab hangs on the screen border, on the side the panel is docked to, and
  // its arrow flips: at the edge to tuck the sheet away, back into the screen to
  // bring it back.
  function renderTab(x, y) {
    const tab = els.tab;
    const gameW = els.game.clientWidth;
    const gameH = els.game.clientHeight;
    const dock = state.dock;
    const vertical = dock === 'left' || dock === 'right';
    const tabW = vertical ? 14 : 26;
    const tabH = vertical ? 26 : 14;
    tab.classList.toggle('vertical', vertical);
    let tx, ty, arrow;
    if (dock === 'bottom') {
      tx = x; ty = gameH - tabH;
      arrow = state.tabHidden ? 'arrow-up' : 'arrow-down';
    } else if (dock === 'left') {
      tx = 0; ty = y;
      arrow = state.tabHidden ? 'arrow-right' : 'arrow-left';
    } else if (dock === 'right') {
      tx = gameW - tabW; ty = y;
      arrow = state.tabHidden ? 'arrow-left' : 'arrow-right';
    } else {
      tx = x; ty = 0;
      arrow = state.tabHidden ? 'arrow-down' : 'arrow-up';
    }
    tab.style.left = Math.max(0, tx) + 'px';
    tab.style.top = Math.max(0, ty) + 'px';
    els.tabArrow.src = iconPath(arrow);
  }

  function renderEmpty(plan) {
    const hint = els.panel.querySelector('.empty-hint');
    if (!hint) return;
    hint.style.display = plan.empty ? 'block' : 'none';
  }

  function render() {
    const extra = renderPanel();
    renderEmpty(extra.plan);
    const visible = effectiveVisible();
    renderTab(parseFloat(els.panel.style.left) || 0, parseFloat(els.panel.style.top) || 0);
    renderHudState(visible, extra);
    // Cards are the mod's window now: the mock only paints them on request.
    if (state.ownCards) {
      renderCards(overlayAllowed());
    } else {
      els.cards.querySelectorAll('.card').forEach((card) => { card.style.display = 'none'; });
    }
  }

  // ------------------------------------------------------------ tooltip

  function showTip(event, stat, value) {
    state.hovering = true;
    state.lastInteraction = Date.now();
    els.tip.innerHTML = '';
    const title = document.createElement('div');
    title.className = 'tip-title';
    title.textContent = text(stat.name);
    els.tip.appendChild(title);
    const val = document.createElement('div');
    val.className = 'tip-value';
    val.textContent = 'сейчас: ' + formatValue(stat, value);
    els.tip.appendChild(val);
    const body = document.createElement('div');
    body.textContent = text(stat.desc);
    body.style.marginTop = '5px';
    els.tip.appendChild(body);
    els.tip.classList.add('show');
    moveTip(event);
    if (state.hideMode === 'idle_fade') render();
  }

  function moveTip(event) {
    const rect = els.game.getBoundingClientRect();
    const tipW = els.tip.offsetWidth || 300;
    let x = event.clientX - rect.left + 14;
    let y = event.clientY - rect.top + 16;
    if (x + tipW > rect.width - 8) x = event.clientX - rect.left - tipW - 14;
    if (y + els.tip.offsetHeight > rect.height - 8) y = rect.height - els.tip.offsetHeight - 8;
    els.tip.style.left = Math.max(4, x) + 'px';
    els.tip.style.top = Math.max(4, y) + 'px';
  }

  function hideTip() {
    state.hovering = false;
    els.tip.classList.remove('show');
    if (state.hideMode === 'idle_fade') render();
  }

  // ------------------------------------------------------------ drag

  (function enableDrag() {
    let dragging = false;
    let origin = null;
    els.head.addEventListener('mousedown', (event) => {
      if (event.button !== 0) return;
      if (event.target.closest('button')) return;
      const k = pixelScale();
      dragging = true;
      origin = {
        mouseX: event.clientX,
        mouseY: event.clientY,
        x: parseFloat(els.panel.style.left) || 0,
        y: parseFloat(els.panel.style.top) || 0,
        k,
      };
      event.preventDefault();
    });
    window.addEventListener('mousemove', (event) => {
      if (!dragging) return;
      const dx = event.clientX - origin.mouseX;
      const dy = event.clientY - origin.mouseY;
      els.panel.style.left = origin.x + dx + 'px';
      els.panel.style.top = origin.y + dy + 'px';
      state.x = (origin.x + dx) / origin.k;
      state.y = (origin.y + dy) / origin.k;
      state.lastInteraction = Date.now();
    });
    window.addEventListener('mouseup', () => {
      if (!dragging) return;
      dragging = false;
      render();
    });
  })();

  // ------------------------------------------------------------ controls

  function segment(id, key, parse) {
    const group = document.getElementById(id);
    group.addEventListener('click', (event) => {
      const target = event.target.closest('button');
      if (!target) return;
      group.querySelectorAll('button').forEach((b) => b.classList.remove('on'));
      target.classList.add('on');
      state[key] = parse ? parse(target) : target.dataset.v;
      if (key === 'scenario') {
        state.lastInteraction = Date.now();
      }
      render();
    });
  }

  segment('presets', 'preset');
  segment('docks', 'dock');
  segment('hideModes', 'hideMode');
  segment('scenario', 'scenario');
  segment('languages', 'lang');

  document.getElementById('pickCount').addEventListener('input', (event) => {
    state.pickCount = +event.target.value;
    document.getElementById('pickCountOut').textContent = event.target.value;
    state.picks = state.pickCount;
    state.page = 0;
    render();
  });
  document.getElementById('showZeros').addEventListener('change', (event) => {
    state.showZeros = event.target.checked;
    state.page = 0;
    render();
  });

  document.getElementById('modslotpos').addEventListener('click', (event) => {
    const button = event.target.closest('button');
    if (!button) return;
    [...event.currentTarget.querySelectorAll('button')].forEach((b) => b.classList.toggle('on', b === button));
    state.slotX = button.dataset.v === 'right' ? (state.width - 252 - 18) : null;
    render();
  });

  document.getElementById('attach').addEventListener('change', (event) => {
    state.attach = event.target.checked;
    if (state.attach) { state.x = null; state.y = null; }
    render();
  });

  document.getElementById('ownCards').addEventListener('change', (event) => {
    state.ownCards = event.target.checked;
    render();
  });
  document.getElementById('offer').addEventListener('change', (event) => {
    state.offer = event.target.checked;
    state.offerTaken = false;
    render();
  });
  document.getElementById('pinned').addEventListener('change', (event) => {
    state.pinned = event.target.checked;
    render();
  });
  document.getElementById('uiScale').addEventListener('input', (event) => {
    state.uiScale = +event.target.value / 100;
    document.getElementById('uiScaleOut').textContent = event.target.value + '%';
    state.page = 0;
    render();
  });

  // resolution buttons carry the simulated monitor size
  document.getElementById('resolutions').addEventListener('click', (event) => {
    const target = event.target.closest('button');
    if (!target) return;
    state.width = +target.dataset.w;
    state.height = +target.dataset.h;
    els.monitor.style.aspectRatio = state.width + ' / ' + state.height;
    state.x = null;
    state.y = null;
    state.page = 0;
    render();
  });

  function syncControls() {
    const mark = (id, value, key) => {
      document.getElementById(id).querySelectorAll('button').forEach((b) => {
        b.classList.toggle('on', b.dataset[key] === value);
      });
    };
    mark('presets', state.preset, 'v');
    mark('docks', state.dock, 'v');
    mark('hideModes', state.hideMode, 'v');
    mark('scenario', state.scenario, 'v');
    mark('languages', state.lang, 'v');
    document.getElementById('offer').checked = state.offer;
    document.getElementById('pinned').checked = state.pinned;
    document.getElementById('showZeros').checked = state.showZeros;
    document.getElementById('pickCount').value = state.pickCount;
    document.getElementById('pickCountOut').textContent = String(state.pickCount);
  }

  // faux order card grid
  for (let i = 0; i < 20; i += 1) {
    els.orderGrid.appendChild(document.createElement('div'));
  }

  // the edge tab hides and shows the sheet, exactly like the mod does
  els.tab.addEventListener('click', () => {
    state.tabHidden = !state.tabHidden;
    state.lastInteraction = Date.now();
    render();
  });

  // idle fade keeps the panel alive when the mouse is over it
  els.panel.addEventListener('mouseenter', () => { state.hovering = true; });
  els.panel.addEventListener('mouseleave', () => { state.hovering = false; });
  els.panel.addEventListener('mousemove', () => { state.lastInteraction = Date.now(); });

  setInterval(() => {
    if (state.hideMode === 'idle_fade') render();
  }, 1000);

  window.addEventListener('resize', () => render());

  render();
  syncControls();
})();
