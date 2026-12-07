// Spacemark's Edit mode: the rendered page, editable like a word processor, with a formatting bar.
// Milkdown (ProseMirror + remark) reads and writes the markdown, so tables, task lists and the rest round-trip.
// The bar follows systm: SegmentedControl's gliding hover pill, the white indicator, Tooltip and Menu.
import { Editor, rootCtx, defaultValueCtx, editorViewCtx, editorViewOptionsCtx, commandsCtx, preserveSourceCtx } from '@milkdown/kit/core';
import {
  commonmark,
  toggleStrongCommand,
  toggleEmphasisCommand,
  toggleInlineCodeCommand,
  wrapInHeadingCommand,
  turnIntoTextCommand,
  wrapInBulletListCommand,
  wrapInOrderedListCommand,
  wrapInBlockquoteCommand,
  liftListItemCommand,
  createCodeBlockCommand,
  insertHrCommand,
} from '@milkdown/kit/preset/commonmark';
import { gfm, toggleStrikethroughCommand, insertTableCommand, toggleTaskListCommand } from '@milkdown/kit/preset/gfm';
import { history, undoCommand, redoCommand } from '@milkdown/kit/plugin/history';
import { clipboard } from '@milkdown/kit/plugin/clipboard';
import { trailing } from '@milkdown/kit/plugin/trailing';
import { callCommand, getMarkdown, $markSchema, $remark, $command, $inputRule, $useKeymap, $prose } from '@milkdown/kit/utils';
import { keymap } from '@milkdown/kit/prose/keymap';
import { toggleMark, lift } from '@milkdown/kit/prose/commands';
import { markRule } from '@milkdown/kit/prose';
import { TextSelection, Plugin, PluginKey } from '@milkdown/kit/prose/state';
import { Decoration, DecorationSet } from '@milkdown/kit/prose/view';
import { icons } from './icons.js';

// MARK: Highlight: ==text==, the convention of Obsidian, Bear, Typora and iA Writer (not part of GFM)

/** remark plugin: reads ==text== into `highlight` nodes and writes them back the same way. */
function remarkHighlight() {
  const data = this.data();
  (data.toMarkdownExtensions ??= []).push({
    handlers: {
      highlight(node, _parent, state, info) {
        const exit = state.enter('highlight');
        const value = state.containerPhrasing(node, { ...info, before: '=', after: '=' });
        exit();
        return `==${value}==`;
      },
    },
  });
  const skip = new Set(['code', 'inlineCode', 'html', 'math', 'inlineMath']);
  const split = (node) => {
    if (!node.children || skip.has(node.type)) return;
    const out = [];
    for (const child of node.children) {
      if (child.type !== 'text' || !child.value.includes('==')) { split(child); out.push(child); continue; }
      const re = /==(?=\S)([^=\n]*?\S)==/g;
      let last = 0;
      for (const m of child.value.matchAll(re)) {
        if (m.index > last) out.push({ type: 'text', value: child.value.slice(last, m.index) });
        out.push({ type: 'highlight', children: [{ type: 'text', value: m[1] }] });
        last = m.index + m[0].length;
      }
      if (last < child.value.length) out.push({ type: 'text', value: child.value.slice(last) });
    }
    node.children = out;
  };
  return (tree) => split(tree);
}

const highlightRemark = $remark('remarkHighlight', () => remarkHighlight);
const highlightSchema = $markSchema('highlight', () => ({
  parseDOM: [{ tag: 'mark' }],
  toDOM: () => ['mark', 0],
  parseMarkdown: {
    match: (node) => node.type === 'highlight',
    runner: (state, node, markType) => { state.openMark(markType); state.next(node.children); state.closeMark(markType); },
  },
  toMarkdown: {
    match: (mark) => mark.type.name === 'highlight',
    runner: (state, mark) => { state.withMark(mark, 'highlight'); },
  },
}));
const toggleHighlightCommand = $command('ToggleHighlight', (ctx) => () => toggleMark(highlightSchema.type(ctx)));
const highlightInputRule = $inputRule((ctx) => markRule(/(?:==)([^=\s](?:[^=]*[^=\s])?)(?:==)$/, highlightSchema.type(ctx)));
const highlightKeymap = $useKeymap('highlightKeymap', {
  ToggleHighlight: {
    shortcuts: 'Mod-Shift-h',
    command: (ctx) => () => ctx.get(commandsCtx).call(toggleHighlightCommand.key),
  },
});
const highlight = [highlightRemark, highlightSchema, toggleHighlightCommand, highlightInputRule, highlightKeymap].flat();

// MARK: Underline: <u>text</u>. Markdown has no syntax of its own; this HTML tag renders on GitHub, Obsidian and Typora

/** remark plugin: joins <u> … </u> inline HTML into `underline` nodes, and writes them back as the same tags. */
function remarkUnderline() {
  const data = this.data();
  (data.toMarkdownExtensions ??= []).push({
    handlers: {
      underline(node, _parent, state, info) {
        const exit = state.enter('underline');
        const value = state.containerPhrasing(node, { ...info, before: '>', after: '<' });
        exit();
        return `<u>${value}</u>`;
      },
    },
  });
  const isOpen = (n) => n.type === 'html' && /^<u>$/i.test(n.value);
  const isClose = (n) => n.type === 'html' && /^<\/u>$/i.test(n.value);
  const join = (node) => {
    if (!node.children) return;
    node.children.forEach(join);
    const out = [];
    for (let i = 0; i < node.children.length; i++) {
      const child = node.children[i];
      const end = isOpen(child) ? node.children.findIndex((n, j) => j > i && isClose(n)) : -1;
      if (end > i) {
        out.push({ type: 'underline', children: node.children.slice(i + 1, end) });
        i = end;
      } else {
        out.push(child);
      }
    }
    node.children = out;
  };
  return (tree) => join(tree);
}

const underlineRemark = $remark('remarkUnderline', () => remarkUnderline);
const underlineSchema = $markSchema('underline', () => ({
  parseDOM: [{ tag: 'u' }],
  toDOM: () => ['u', 0],
  parseMarkdown: {
    match: (node) => node.type === 'underline',
    runner: (state, node, markType) => { state.openMark(markType); state.next(node.children); state.closeMark(markType); },
  },
  toMarkdown: {
    match: (mark) => mark.type.name === 'underline',
    runner: (state, mark) => { state.withMark(mark, 'underline'); },
  },
}));
const toggleUnderlineCommand = $command('ToggleUnderline', (ctx) => () => toggleMark(underlineSchema.type(ctx)));
const underline = [underlineRemark, underlineSchema, toggleUnderlineCommand].flat();

// MARK: GitHub alerts: > [!NOTE] and friends. Tinted like the Space preview, and written back unescaped

const alertKinds = ['note', 'tip', 'important', 'warning', 'caution'];
const alertsKey = new PluginKey('alerts');

function alertDecorations(doc) {
  const decorations = [];
  doc.descendants((node, pos) => {
    if (node.type.name !== 'blockquote') return !node.isTextblock; // alerts are blocks: never look inside text
    const first = node.firstChild;
    const match = first?.type.name === 'paragraph' && /^\[!(\w+)\]/.exec(first.textContent);
    const kind = match && alertKinds.includes(match[1].toLowerCase()) ? match[1].toLowerCase() : null;
    if (kind) {
      decorations.push(Decoration.node(pos, pos + node.nodeSize, { class: 'alert', 'data-kind': kind }));
      decorations.push(Decoration.inline(pos + 2, pos + 2 + match[0].length, { class: 'alert__marker' }));
    }
    return false;
  });
  return DecorationSet.create(doc, decorations);
}

const alerts = $prose(() => new Plugin({
  key: alertsKey,
  state: {
    init: (_config, state) => alertDecorations(state.doc),
    apply: (tr, set) => (tr.docChanged ? alertDecorations(tr.doc) : set),
  },
  props: { decorations: (state) => alertsKey.getState(state) },
}));

/** remark escapes the "[" of an alert marker; put it back so GitHub still sees an alert. */
const fixMarkdown = (md) => md.replace(/^((?:[ \t]*>)+[ \t]*)\\\[!(note|tip|important|warning|caution)\]/gim, '$1[!$2]');

// MARK: Shortcuts: the ones Google Docs, Notion, Bear and Typora share (Milkdown's own stay as extras)

const conventionalKeys = $prose(() => {
  const go = (fn) => () => { fn(); return true; };
  return keymap({
    'Mod-u': go(() => run(toggleUnderlineCommand.key)),
    'Mod-Shift-x': go(() => run(toggleStrikethroughCommand.key)),
    'Mod-Shift-8': go(() => setList('bullet')),
    'Mod-Shift-7': go(() => setList('ordered')),
    'Mod-Shift-9': go(() => setList('task')),
    'Mod-k': go(() => linkPrompt()),
    'Mod-Alt-t': go(() => run(insertTableCommand.key, { row: 3, col: 3 })),
  });
});

const native = window.webkit?.messageHandlers?.spacemark;
const post = (message) => native?.postMessage(message);

// One page hosts every open tab: each tab is a pane with its own editor (and undo history); only the open
// tab's pane shows. One web process for the whole app, however many tabs are open.
const docs = new Map(); // id → { editor, pane, scroll, loadDoc, savedDoc, flushed, changed }
if (typeof TEST !== 'undefined' && TEST) window.__docs = docs; // test builds only
let activeId = null;
let editor = null; // the open tab's editor
let state = {}; // what applies at the cursor, for the bar

// MARK: Commands

const run = (key, payload) => editor?.action(callCommand(key, payload));
const view = () => editor?.action((ctx) => ctx.get(editorViewCtx));
const focus = () => view()?.focus();

function setBlock(id) {
  if (id === 'p') run(turnIntoTextCommand.key);
  else run(wrapInHeadingCommand.key, Number(id.slice(1)));
}

function setList(id) {
  if (state.list === id) { run(liftListItemCommand.key); return; } // same list again: back to text
  if (id === 'task') run(toggleTaskListCommand.key);
  else if (state.list === 'task') { run(toggleTaskListCommand.key); if (id === 'ordered') run(wrapInOrderedListCommand.key); }
  else run(id === 'bullet' ? wrapInBulletListCommand.key : wrapInOrderedListCommand.key);
}

// MARK: The bar's contents

// Block types: the paragraph styles plus the two block containers people reach for
const blocks = [
  { id: 'p', label: 'Text', icon: 'type', keys: ['⌘', '⌥', '0'], on: () => state.block === 'p', run: () => setBlock('p') },
  { id: 'h1', label: 'Heading 1', icon: 'heading-1', keys: ['⌘', '⌥', '1'], on: () => state.block === 'h1', run: () => setBlock('h1') },
  { id: 'h2', label: 'Heading 2', icon: 'heading-2', keys: ['⌘', '⌥', '2'], on: () => state.block === 'h2', run: () => setBlock('h2') },
  { id: 'h3', label: 'Heading 3', icon: 'heading-3', keys: ['⌘', '⌥', '3'], on: () => state.block === 'h3', run: () => setBlock('h3') },
];
const lists = [
  { id: 'bullet', label: 'Bulleted list', icon: 'list', keys: ['⌘', '⇧', '8'], on: () => state.list === 'bullet', run: () => setList('bullet') },
  { id: 'ordered', label: 'Numbered list', icon: 'list-ordered', keys: ['⌘', '⇧', '7'], on: () => state.list === 'ordered', run: () => setList('ordered') },
  { id: 'task', label: 'Checklist', icon: 'list-check', keys: ['⌘', '⇧', '9'], on: () => state.list === 'task', run: () => setList('task') },
  { id: 'quote', label: 'Quote', icon: 'quote', keys: ['⌘', '⇧', 'B'], on: () => state.quote, run: () => quote() },
];
// Inline styles used less often than bold, italic and underline
const moreMarks = [
  { id: 'strike', label: 'Strikethrough', icon: 'strikethrough', keys: ['⌘', '⇧', 'X'], on: () => state.strike, run: () => run(toggleStrikethroughCommand.key) },
  // paintbrush until a highlighter icon exists
  { id: 'highlight', label: 'Highlight', icon: icons.highlight ? 'highlight' : 'paintbrush', keys: ['⌘', '⇧', 'H'], on: () => state.highlight, run: () => run(toggleHighlightCommand.key) },
];
const inserts = [
  { id: 'table', label: 'Table', icon: 'table', keys: ['⌘', '⌥', 'T'], on: () => false, run: () => run(insertTableCommand.key, { row: 3, col: 3 }) },
  { id: 'hr', label: 'Divider', icon: 'minus', on: () => false, run: () => run(insertHrCommand.key) },
];

// Each entry: a button, a menu trigger or a separator.
// Menu triggers: `icon()` is what the trigger shows, `chevron` adds ⌄, `on()` lights it up.
const items = [
  { menu: 'block', label: 'Text style', options: blocks, chevron: true,
    icon: () => (blocks.slice().reverse().find((b) => b.on()) ?? blocks[0]).icon, on: () => false },
  '|',
  { id: 'bold', label: 'Bold', icon: 'bold', keys: ['⌘', 'B'], action: () => run(toggleStrongCommand.key) },
  { id: 'italic', label: 'Italic', icon: 'italic', keys: ['⌘', 'I'], action: () => run(toggleEmphasisCommand.key) },
  { id: 'underline', label: 'Underline', icon: 'underline', keys: ['⌘', 'U'], action: () => run(toggleUnderlineCommand.key) },
  { menu: 'marks', label: 'More styles', options: moreMarks, chevron: false,
    icon: () => 'more-horizontal', on: () => moreMarks.some((m) => m.on()) },
  '|',
  { menu: 'list', label: 'Lists and quote', options: lists, chevron: true,
    icon: () => (lists.find((l) => l.on()) ?? lists[0]).icon, on: () => Boolean(state.list) || state.quote },
  { id: 'code', label: 'Code', icon: 'code', keys: ['⌘', 'E'], action: () => run(toggleInlineCodeCommand.key) },
  { id: 'codeblock', label: 'Code block', icon: 'code-block', keys: ['⌘', '⌥', 'C'], action: () => codeBlock() },
  { id: 'link', label: 'Link (⌘-click a link to open it)', icon: 'link', keys: ['⌘', 'K'], action: () => linkPrompt() },
  '|',
  { menu: 'insert', label: 'Insert', options: inserts, chevron: true, icon: () => 'plus', on: () => false },
];

function quote() {
  const v = view();
  if (!v) return;
  if (state.quote) lift(v.state, v.dispatch); // already a quote: back to plain text
  else run(wrapInBlockquoteCommand.key);
}

function codeBlock() {
  if (state.codeblock) run(turnIntoTextCommand.key);
  else run(createCodeBlockCommand.key);
}

const svg = (name) => icons[name] ?? '';
const keysHTML = (keys, cls) => (keys ? `<span class="${cls}">${keys.map((k) => `<kbd>${k}</kbd>`).join('')}</span>` : '');

// MARK: Building the bar

let bar, hoverPill, tip, menu, tipTimer;
let hovered = null;
let openMenu = null;

function buildBar() {
  bar = document.createElement('div');
  bar.className = 'bar';
  bar.setAttribute('role', 'toolbar');
  bar.setAttribute('aria-label', 'Formatting');

  hoverPill = el('span', 'bar__hover');
  tip = el('span', 'tip');
  tip.setAttribute('role', 'tooltip');
  menu = el('div', 'menu');
  menu.setAttribute('role', 'menu');
  bar.append(hoverPill);

  for (const item of items) {
    if (item === '|') { bar.append(el('span', 'bar__sep')); continue; }
    const button = el('button', 'bar__btn');
    button.type = 'button';
    button.setAttribute('aria-label', item.label);
    if (item.menu) {
      button.classList.add('bar__btn--menu');
      button.dataset.menu = item.menu;
      button.setAttribute('aria-haspopup', 'menu');
      button.addEventListener('click', () => toggleMenu(item, button));
    } else {
      button.dataset.id = item.id;
      button.innerHTML = svg(item.icon);
      button.addEventListener('click', () => { item.action(); focus(); });
    }
    button._item = item;
    button.addEventListener('mousedown', (e) => e.preventDefault()); // keep the text selection
    button.addEventListener('pointerenter', () => hover(button));
    button.addEventListener('pointerdown', () => { hoverPill.toggleAttribute('data-pressed', true); hideTip(); });
    button.addEventListener('focus', () => showTip(button, true));
    button.addEventListener('blur', hideTip);
    bar.append(button);
  }

  bar.addEventListener('pointerleave', () => { hover(null); });
  window.addEventListener('pointerup', () => hoverPill.removeAttribute('data-pressed'));

  bar.append(tip, menu);
  renderTriggers();
  return bar;
}

function el(tag, className) {
  const node = document.createElement(tag);
  node.className = className;
  return node;
}

// MARK: Hover pill (systm SegmentedControl): fades in where it is, glides between items, darkens when pressed

function hover(button) {
  hideTip();
  if (!button) {
    hovered = null;
    hoverPill.removeAttribute('data-shown');
    return;
  }
  const wasShown = hoverPill.hasAttribute('data-shown');
  hovered = button;
  placePill(button, !wasShown);
  hoverPill.setAttribute('data-shown', '');
  if (!openMenu) tipTimer = setTimeout(() => showTip(button), 450);
}

const vertical = () => document.documentElement.dataset.bar === 'left';

function placePill(button, jump) {
  if (jump) hoverPill.style.transition = 'none'; // appear in place rather than sliding from the last spot
  hoverPill.style.setProperty('--x', `${button.offsetLeft}px`);
  hoverPill.style.setProperty('--y', `${button.offsetTop}px`);
  hoverPill.style.setProperty('--w', `${button.offsetWidth}px`);
  hoverPill.style.setProperty('--h', `${button.offsetHeight}px`);
  if (jump) { void hoverPill.offsetWidth; hoverPill.style.transition = ''; }
}

// MARK: Tooltip (systm Tooltip): black, above, 450ms on hover, straight away on keyboard focus

function showTip(button, immediate = false) {
  clearTimeout(tipTimer);
  if (openMenu || linkCard) return;
  const item = button._item;
  tip.innerHTML = `<span>${item.label}</span>${keysHTML(item.keys, 'tip__keys')}`;
  // Above the button on the bottom bar, to its right on the left bar
  tip.style.left = vertical() ? '' : `${button.offsetLeft + button.offsetWidth / 2}px`;
  tip.style.top = vertical() ? `${button.offsetTop + button.offsetHeight / 2}px` : '';
  tip.removeAttribute('data-shown');
  void tip.offsetWidth;
  tip.setAttribute('data-shown', '');
  if (immediate) tip.style.animation = 'none';
  else tip.style.animation = '';
}

function hideTip() {
  clearTimeout(tipTimer);
  tip.removeAttribute('data-shown');
}

// MARK: Menu (systm Menu on the Popover card): opens above the trigger, check on the current choice

function toggleMenu(item, button) {
  if (openMenu === item) { closeMenu(); return; }
  hideTip();
  openMenu = item;
  const role = item.menu === 'marks' ? 'menuitemcheckbox' : item.menu === 'insert' ? 'menuitem' : 'menuitemradio';
  menu.innerHTML = item.options.map((o, i) => `
    <button type="button" class="menu__item" role="${role}" aria-checked="${o.on()}" data-i="${i}">
      ${svg(o.icon)}<span class="menu__text">${o.label}</span>${keysHTML(o.keys, 'menu__keys')}
      <span class="menu__check">${o.on() ? svg('check') : ''}</span>
    </button>`).join('');
  // Open above the trigger; the last trigger's menu lines up with its right edge so it stays in the window
  if (vertical()) {
    // To the right of the left bar, centred on its trigger and kept inside the window
    menu.style.left = '';
    menu.style.right = '';
    menu.style.transformOrigin = 'left center';
    menu.setAttribute('data-open', '');
    const h = menu.offsetHeight;
    const barTop = bar.getBoundingClientRect().top;
    let top = button.offsetTop + button.offsetHeight / 2 - h / 2;
    top = Math.max(8 - barTop, Math.min(top, window.innerHeight - 8 - barTop - h));
    menu.style.top = `${top}px`;
  } else {
    const alignEnd = button.offsetLeft + 220 > bar.offsetWidth;
    menu.style.top = '';
    menu.style.left = alignEnd ? '' : `${button.offsetLeft}px`;
    menu.style.right = alignEnd ? `${bar.offsetWidth - button.offsetLeft - button.offsetWidth}px` : '';
    menu.style.transformOrigin = alignEnd ? 'bottom right' : 'bottom left';
  }
  menu.setAttribute('data-open', '');
  button.setAttribute('aria-expanded', 'true');
  menu._button = button;

  // One hover pill for the whole menu (systm): fades in where it starts, glides between rows, darkens when pressed
  const pill = el('span', 'menu__hover');
  menu.prepend(pill);
  const moveTo = (row) => {
    const first = !pill.hasAttribute('data-shown');
    if (first) pill.style.transition = 'none'; // appear in place rather than sliding from the last spot
    pill.style.setProperty('--y', `${row.offsetTop}px`);
    pill.style.setProperty('--h', `${row.offsetHeight}px`);
    if (first) { void pill.offsetWidth; pill.style.transition = ''; }
    pill.setAttribute('data-shown', '');
  };
  menu.onpointerleave = () => pill.removeAttribute('data-shown');
  for (const row of menu.querySelectorAll('.menu__item')) {
    row.addEventListener('mousedown', (e) => e.preventDefault());
    row.addEventListener('click', () => choose(item, item.options[Number(row.dataset.i)]));
    row.addEventListener('pointerenter', () => row.focus({ preventScroll: true }));
    row.addEventListener('focus', () => moveTo(row));
    row.addEventListener('pointerdown', () => pill.setAttribute('data-pressed', ''));
    row.addEventListener('pointerup', () => pill.removeAttribute('data-pressed'));
  }
  const start = menu.querySelector('[aria-checked="true"]') ?? menu.querySelector('.menu__item');
  start?.focus({ preventScroll: true });
}

function choose(item, option) {
  closeMenu();
  option.run();
  focus();
}

function closeMenu() {
  if (!openMenu) return;
  openMenu = null;
  menu.removeAttribute('data-open');
  menu._button?.removeAttribute('aria-expanded');
}

document.addEventListener('keydown', (e) => {
  if (!openMenu) return;
  const rows = [...menu.querySelectorAll('.menu__item')];
  const i = rows.indexOf(document.activeElement);
  if (e.key === 'Escape') { e.preventDefault(); closeMenu(); focus(); }
  else if (e.key === 'ArrowDown') { e.preventDefault(); rows[(i + 1) % rows.length].focus(); }
  else if (e.key === 'ArrowUp') { e.preventDefault(); rows[(i - 1 + rows.length) % rows.length].focus(); }
  else if (e.key === 'Enter' && i >= 0) { e.preventDefault(); rows[i].click(); }
});
document.addEventListener('pointerdown', (e) => {
  if (openMenu && !menu.contains(e.target) && !menu._button?.contains(e.target)) closeMenu();
});

// MARK: Link: a one-line field right above the selected text (like Raycast), in a systm popover card

let linkCard = null;
const linkTargetKey = new PluginKey('linkTarget');

/** Keeps the text being linked highlighted while focus is in the link field. */
const linkTarget = $prose(() => new Plugin({
  key: linkTargetKey,
  state: {
    init: () => null,
    apply: (tr, range) => {
      const meta = tr.getMeta(linkTargetKey);
      if (meta !== undefined) return meta;
      return range && { from: tr.mapping.map(range.from), to: tr.mapping.map(range.to) };
    },
  },
  props: {
    decorations: (state) => {
      const range = linkTargetKey.getState(state);
      if (!range || range.from === range.to) return null;
      return DecorationSet.create(state.doc, [Decoration.inline(range.from, range.to, { class: 'link-target' })]);
    },
  },
}));

/** The link mark's range around a position, if there is one. */
function linkRangeAt(doc, pos, type) {
  const $pos = doc.resolve(pos);
  const start = $pos.start();
  const ranges = [];
  let current = null;
  $pos.parent.forEach((child, offset) => {
    const mark = type.isInSet(child.marks);
    const from = start + offset;
    const to = from + child.nodeSize;
    if (mark && current && current.mark.eq(mark) && current.to === from) current.to = to;
    else if (mark) { current = { from, to, mark }; ranges.push(current); }
    else current = null;
  });
  return ranges.find((r) => r.from <= pos && pos <= r.to) ?? null;
}

/** The word around a position (letters, digits, underscores), or null in a gap. */
function wordRangeAt(state, pos) {
  const $pos = state.doc.resolve(pos);
  const parent = $pos.parent;
  const text = parent.textBetween(0, parent.content.size, undefined, '\ufffc'); // one character per position
  const isWord = (c) => c !== undefined && /[\p{L}\p{N}_]/u.test(c);
  let a = $pos.parentOffset;
  let b = a;
  while (a > 0 && isWord(text[a - 1])) a--;
  while (b < text.length && isWord(text[b])) b++;
  return a === b ? null : { from: $pos.start() + a, to: $pos.start() + b };
}

// MARK: Toast: systm's floating card, just above the bar; in from below, gone after a few seconds

let toastTimer;
function toast(title, description) {
  document.querySelector('.toast')?.remove();
  clearTimeout(toastTimer);
  const card = el('div', 'toast');
  card.setAttribute('role', 'status');
  card.innerHTML = `<span class="toast__visual"><span class="toast__dot"></span></span>
    <span class="toast__text"><span class="toast__title">${title}</span><span class="toast__desc">${description}</span></span>`;
  document.body.append(card);
  setTimeout(() => card.setAttribute('data-mounted', ''), 16); // next frame: in from below
  toastTimer = setTimeout(() => {
    card.setAttribute('data-removing', '');
    setTimeout(() => card.remove(), 320);
  }, 3200);
}

const looksLikeURL = (text) => /^(https?:\/\/|mailto:)\S+$/i.test(text) || /^(www\.)?[\w-]+(\.[\w-]+)+(\/\S*)?$/i.test(text);

/** Adds https:// to bare domains; leaves real schemes, anchors and paths alone. */
function normalizeURL(raw) {
  const url = raw.trim();
  if (!url) return '';
  if (/^[a-z][a-z0-9+.-]*:/i.test(url) || url.startsWith('#') || url.startsWith('/')) return url;
  return `https://${url}`;
}

function linkPrompt() {
  const v = view();
  if (!v) return;
  closeMenu();
  hideTip();
  if (linkCard) { closeLinkCard(); return; }
  const { state } = v;
  const type = state.schema.marks.link;
  const { from, to, empty } = state.selection;
  const existing = linkRangeAt(state.doc, empty ? from : Math.min(from + 1, to), type);
  let range = existing ? { from: existing.from, to: existing.to } : { from, to };
  if (!existing && empty) {
    // No selection: the word under the cursor, like Raycast; else a hint
    const word = wordRangeAt(state, from);
    if (!word) { toast('Select text to add a link', 'Place the cursor inside a word or select text first.'); return; }
    range = word;
  }
  const href = existing?.mark.attrs.href ?? '';
  v.dispatch(state.tr.setMeta(linkTargetKey, range));

  const card = el('div', 'link-card');
  card.setAttribute('role', 'dialog');
  card.setAttribute('aria-label', existing ? 'Edit link' : 'Add link');
  card.innerHTML = `
    <input class="link-card__input" type="url" spellcheck="false" placeholder="Enter a link…" aria-label="Link">
    <span class="link-card__sep"></span>
    ${existing ? `<button type="button" class="link-card__btn" data-act="open" title="Open in browser">${svg('external-link')}</button>` : ''}
    <button type="button" class="link-card__btn" data-act="save" title="Save (↵)">${svg('check')}</button>
    ${existing ? `<button type="button" class="link-card__btn" data-act="remove" title="Remove link">${svg('trash')}</button>` : ''}`;
  document.body.append(card);
  linkCard = { el: card, range, existing: Boolean(existing) };

  const input = card.querySelector('input');
  input.value = href;
  card.addEventListener('mousedown', (e) => { if (e.target !== input) e.preventDefault(); });
  card.querySelector('[data-act=save]').addEventListener('click', () => saveLink(input.value));
  card.querySelector('[data-act=remove]')?.addEventListener('click', removeLink);
  card.querySelector('[data-act=open]')?.addEventListener('click', () => { const url = normalizeURL(input.value); if (url) post({ type: 'open', url }); });
  input.addEventListener('keydown', (e) => {
    if (e.key === 'Enter') { e.preventDefault(); saveLink(input.value); }
    else if (e.key === 'Escape') { e.preventDefault(); closeLinkCard(); focus(); }
  });

  placeLinkCard();
  input.focus();
  input.select();
  if (!href) post({ type: 'clipboard' }); // Swift answers with spacemark.clipboard(text)
}

/** Above the text being linked, centred on it; below it if there's no room above. */
function placeLinkCard() {
  if (!linkCard) return;
  const v = view();
  const { from, to } = linkCard.range;
  const start = v.coordsAtPos(from);
  const end = v.coordsAtPos(to);
  const card = linkCard.el;
  const width = card.offsetWidth;
  const height = card.offsetHeight;
  const centre = start.top === end.top ? (start.left + end.right) / 2 : start.left + width / 2;
  const left = Math.max(12, Math.min(centre - width / 2, window.innerWidth - width - 12));
  let top = start.top - height - 8;
  if (top < 12) top = end.bottom + 8;
  card.style.left = `${left}px`;
  card.style.top = `${top}px`;
}

function saveLink(raw) {
  const url = normalizeURL(raw);
  const v = view();
  if (!linkCard || !v) return;
  if (!url) { if (linkCard.existing) removeLink(); else { closeLinkCard(); focus(); } return; }
  const { state } = v;
  const type = state.schema.marks.link;
  const { from, to } = linkCard.range;
  let tr = state.tr.setMeta(linkTargetKey, null);
  if (from === to) {
    // Nothing selected: the address goes in as its own link
    const marks = state.doc.resolve(from).marks().filter((m) => m.type !== type).concat(type.create({ href: url }));
    tr = tr.insert(from, state.schema.text(url, marks));
    tr = tr.setSelection(TextSelection.create(tr.doc, from + url.length));
  } else {
    tr = tr.removeMark(from, to, type).addMark(from, to, type.create({ href: url }));
    tr = tr.setSelection(TextSelection.create(tr.doc, to));
  }
  v.dispatch(tr.removeStoredMark(type));
  closeLinkCard();
  focus();
}

function removeLink() {
  const v = view();
  if (!linkCard || !v) return;
  const { from, to } = linkCard.range;
  v.dispatch(v.state.tr.removeMark(from, to, v.state.schema.marks.link).setMeta(linkTargetKey, null));
  closeLinkCard();
  focus();
}

function closeLinkCard() {
  if (!linkCard) return;
  linkCard.el.remove();
  linkCard = null;
  const v = view();
  if (v && linkTargetKey.getState(v.state)) v.dispatch(v.state.tr.setMeta(linkTargetKey, null));
}

document.addEventListener('pointerdown', (e) => {
  if (linkCard && !linkCard.el.contains(e.target)) closeLinkCard();
});
window.addEventListener('resize', placeLinkCard);
window.addEventListener('scroll', placeLinkCard, true);

/** Pasting an address over selected text links it (like Notion and Slack). */
function pasteLink(v, event) {
  const text = event.clipboardData?.getData('text/plain')?.trim();
  if (!text || !looksLikeURL(text) || v.state.selection.empty) return false;
  const { from, to } = v.state.selection;
  const type = v.state.schema.marks.link;
  v.dispatch(v.state.tr.removeMark(from, to, type).addMark(from, to, type.create({ href: normalizeURL(text) })));
  return true;
}

/** ⌘-click a link to open it in the browser. */
function openLinkOnClick(v, pos, event) {
  if (!event.metaKey) return false;
  const range = linkRangeAt(v.state.doc, pos, v.state.schema.marks.link);
  if (!range) return false;
  post({ type: 'open', url: range.mark.attrs.href });
  return true;
}

// MARK: State at the cursor

function readState() {
  const v = view();
  if (!v) return {};
  const s = v.state;
  const { $from, from, to, empty } = s.selection;
  const marks = s.storedMarks ?? $from.marks();
  const has = (name) => {
    const type = s.schema.marks[name];
    if (!type) return false;
    return empty ? marks.some((m) => m.type === type) : s.doc.rangeHasMark(from, to, type);
  };
  let list = null;
  let quote = false;
  for (let d = $from.depth; d > 0; d--) {
    const node = $from.node(d);
    if (!list && node.type.name === 'list_item' && node.attrs.checked != null) list = 'task';
    if (!list && node.type.name === 'bullet_list') list = 'bullet';
    if (!list && node.type.name === 'ordered_list') list = 'ordered';
    if (node.type.name === 'blockquote') quote = true;
  }
  const block = $from.parent;
  return {
    block: block.type.name === 'heading' && block.attrs.level <= 3 ? `h${block.attrs.level}` : 'p',
    list,
    bold: has('strong'),
    italic: has('emphasis'),
    underline: has('underline'),
    strike: has('strike_through'),
    highlight: has('highlight'),
    code: has('inlineCode'),
    codeblock: block.type.name === 'code_block',
    link: has('link'),
    quote,
  };
}

function update() {
  state = readState();
  for (const button of bar.querySelectorAll('.bar__btn[data-id]')) {
    button.toggleAttribute('data-on', Boolean(state[button.dataset.id]));
  }
  renderTriggers();
}

/** The two menu triggers show the current choice: "Heading 2 ⌄" and the current list's icon. */
function renderTriggers() {
  for (const button of bar.querySelectorAll('.bar__btn--menu')) {
    const item = button._item;
    button.innerHTML = svg(item.icon()) + (item.chevron ? svg('chevron-small-down') : '');
    button.classList.toggle('bar__btn--chevron', item.chevron);
    button.toggleAttribute('data-on', item.on());
    if (hovered === button) placePill(button, false);
  }
}

// Click a checklist box to tick it
function onTaskClick(event) {
  const li = event.target.closest?.('li[data-item-type="task"]');
  if (!li || event.offsetX > 22) return false;
  const v = view();
  const pos = v.posAtDOM(li, 0) - 1;
  const node = v.state.doc.nodeAt(pos);
  if (!node || node.attrs.checked == null) return false;
  event.preventDefault();
  v.dispatch(v.state.tr.setNodeMarkup(pos, undefined, { ...node.attrs, checked: !node.attrs.checked }));
  return true;
}

// MARK: Lifecycle, called from Swift

/** Creates (or recreates) a tab's editor. `propsHTML` is the front matter card, kept out of the editor. */
async function load(id, markdown, propsHTML = '') {
  const old = docs.get(id);
  if (old) { docs.delete(id); old.pane.remove(); await old.editor?.destroy(); }

  const pane = el('section', 'pane');
  pane.dataset.id = id;
  pane.innerHTML = propsHTML ? `<div class="editor-props">${propsHTML}</div>` : '';
  const mount = el('div', 'pane__mount');
  pane.append(mount);
  document.getElementById('panes').append(pane);
  const entry = { pane, scroll: 0, editor: null, loadDoc: null, savedDoc: null, flushed: null, changed: false };
  docs.set(id, entry);
  if (id === activeId) pane.setAttribute('data-active', '');

  entry.editor = await Editor.make()
    .config((ctx) => {
      ctx.set(rootCtx, mount);
      ctx.set(defaultValueCtx, markdown);
      // Saving keeps the file's own text for every block you didn't touch (its table padding, list marks,
      // reference links…); only edited blocks are written fresh. Milkdown checks the result reads back the same.
      ctx.set(preserveSourceCtx, true);
      ctx.update(editorViewOptionsCtx, (prev) => ({
        ...prev,
        attributes: { class: 'doc editor', spellcheck: 'true' },
        handleDOMEvents: { mousedown: (_v, e) => onTaskClick(e) },
        handlePaste: pasteLink,
        handleClick: openLinkOnClick,
      }));
    })
    .use(watcher(id, entry))
    .use(conventionalKeys)
    .use(linkTarget)
    .use(alerts)
    .use(commonmark)
    .use(gfm)
    .use(highlight)
    .use(underline)
    .use(history)
    .use(clipboard)
    .use(trailing)
    .create();

  entry.loadDoc = entry.savedDoc = docOf(entry);
  if (id === activeId) { editor = entry.editor; window.scrollTo(0, 0); update(); }
  post({ type: 'ready', id });
}

/**
 * Watches one editor: keeps the bar in step with the cursor, and tells Swift when the tab becomes edited or goes back
 * to how it was saved (the unsaved dot and the close prompt). Comparing documents is cheap, since ProseMirror shares
 * every untouched block, so this runs on every change. The markdown itself is only written when Swift asks (flush).
 */
function watcher(id, entry) {
  return $prose(() => new Plugin({
    view: () => ({
      update(view, prev) {
        if (id === activeId) update();
        if (prev.doc === view.state.doc || !entry.savedDoc) return;
        const changed = !sameDoc(view.state.doc, entry.savedDoc);
        if (changed === entry.changed) return;
        entry.changed = changed;
        post({ type: changed ? 'change' : 'revert', id });
      },
    }),
  }));
}

/** Same content, ignoring the empty paragraph the editor keeps at the end. */
function sameDoc(a, b) {
  const length = (doc) => {
    let count = doc.childCount;
    while (count > 0 && doc.child(count - 1).type.name === 'paragraph' && doc.child(count - 1).content.size === 0) count--;
    return count;
  };
  const count = length(a);
  if (count !== length(b)) return false;
  for (let i = 0; i < count; i++) if (!a.child(i).eq(b.child(i))) return false;
  return true;
}

const docOf = (entry) => entry.editor.action((ctx) => ctx.get(editorViewCtx)).state.doc;

/**
 * Before saving, closing or switching to Markdown: the tab's markdown, or null when it's still the file as loaded
 * (Swift then keeps the file's text exactly). Untouched blocks keep their original text (preserveSourceCtx).
 */
function flush(id) {
  const entry = docs.get(id);
  if (!entry?.editor) return null;
  const doc = docOf(entry);
  entry.flushed = doc;
  return sameDoc(doc, entry.loadDoc) ? null : fixMarkdown(entry.editor.action(getMarkdown()));
}

/** The file was saved with what the last flush returned: that's the new "unedited". */
function saved(id) {
  const entry = docs.get(id);
  if (!entry?.editor || !entry.flushed) return;
  entry.savedDoc = entry.flushed;
  const changed = !sameDoc(docOf(entry), entry.savedDoc);
  if (changed !== entry.changed) { entry.changed = changed; post({ type: changed ? 'change' : 'revert', id }); }
}

/**
 * Shows a tab's pane (with a short fade) and makes its editor the one the bar works on. A tab's window can appear
 * before its document has loaded: the id is remembered, and load() shows the pane as soon as it exists.
 */
function show(id) {
  if (id === activeId) return;
  const entry = docs.get(id);
  const previous = docs.get(activeId);
  if (previous) previous.scroll = window.scrollY;
  closeMenu();
  hideTip();
  closeLinkCard();
  hover(null);
  for (const [key, doc] of docs) doc.pane.toggleAttribute('data-active', key === id);
  activeId = id;
  editor = entry?.editor ?? null;
  window.scrollTo(0, entry?.scroll ?? 0);
  if (editor) update();
}

async function destroy(id) {
  const entry = docs.get(id);
  if (!entry) return;
  docs.delete(id);
  entry.pane.remove();
  if (activeId === id) { activeId = null; editor = null; }
  await entry.editor?.destroy();
}

document.getElementById('bar-slot').replaceWith(buildBar());

window.spacemark = {
  load,
  show,
  destroy,
  flush,
  saved,
  focus,
  undo: () => run(undoCommand.key),
  redo: () => run(redoCommand.key),
  state: () => JSON.stringify(state),
  markdown: (id = activeId) => { const ed = docs.get(id)?.editor; return ed ? fixMarkdown(ed.action(getMarkdown())) : null; },
  /** Swift's answer to { type: 'clipboard' }: prefill the link field if the clipboard holds an address */
  clipboard(text) {
    const input = linkCard?.el.querySelector('input');
    const value = (text ?? '').trim();
    if (input && !input.value && looksLikeURL(value)) { input.value = value; input.select(); }
  },
  /** Bottom (horizontal) or left (vertical) toolbar */
  setBar(position) {
    closeMenu();
    hideTip();
    hover(null);
    document.documentElement.dataset.bar = position;
  },
};
post({ type: 'boot' });
