/* ==========================================================================
   app.js — bootstrap: shell wiring, navigation, language/theme, quick search
   ========================================================================== */

import { store } from './core/store.js';
import { t, setLang, applyStatic, num } from './core/i18n.js';
import { auth } from './core/auth-adapter.js';
import { canAccessPage } from './core/permissions.js';
import { PAGES, NAV_GROUPS, pageById, pageTitle } from './pages/registry.js';
import { initRouter, render as renderRoute, navigate, parseRoute } from './core/router.js';
import { el, icon, toast, openModal, confirmDialog, debounce, clear } from './core/ui.js';

const dom = {};

function cacheDom() {
  dom.app = document.getElementById('app');
  dom.boot = document.getElementById('boot');
  dom.view = document.getElementById('view');
  dom.nav = document.getElementById('sidebarNav');
  dom.sidebar = document.getElementById('sidebar');
  dom.scrim = document.getElementById('scrim');
  dom.menuToggle = document.getElementById('menuToggle');
  dom.langToggle = document.getElementById('langToggle');
  dom.themeToggle = document.getElementById('themeToggle');
  dom.userMenuBtn = document.getElementById('userMenuBtn');
  dom.userMenuPop = document.getElementById('userMenuPop');
  dom.userName = document.getElementById('userName');
  dom.userRole = document.getElementById('userRole');
  dom.userAvatar = document.getElementById('userAvatar');
  dom.menuLogin = document.getElementById('menuLogin');
  dom.menuLogout = document.getElementById('menuLogout');
  dom.quickSearchBtn = document.getElementById('quickSearchBtn');
  dom.notifDot = document.getElementById('notifDot');
  dom.previewBanner = document.getElementById('previewBanner');
  dom.previewBannerText = document.getElementById('previewBannerText');
  dom.previewBannerExit = document.getElementById('previewBannerExit');
  dom.footerYear = document.getElementById('footerYear');
  dom.main = document.getElementById('main');
}

/* --------------------------------- Sidebar -------------------------------- */
function buildNav() {
  const user = auth.currentUser();
  const active = parseRoute();
  clear(dom.nav);

  NAV_GROUPS.forEach((group) => {
    const pages = PAGES.filter((page) => page.nav && page.group === group.id && canAccessPage(user, page.id));
    if (!pages.length) return;
    const section = el('div', { class: 'nav-group' },
      el('p', { class: 'nav-group__title', text: t(group.labelKey) })
    );
    pages.forEach((page) => {
      const link = el('a', {
        class: `nav-item ${page.id === active ? 'is-active' : ''}`,
        href: `#/${page.id}`,
        'aria-current': page.id === active ? 'page' : null,
        dataset: { pageId: page.id }
      },
        el('span', { class: 'nav-item__ico', html: icon(page.icon) }),
        el('span', { class: 'nav-item__label', text: t(page.titleKey) })
      );
      if (page.id === 'notifications' && store.unreadNotifications > 0) {
        link.appendChild(el('span', { class: 'nav-item__badge', text: num(store.unreadNotifications) }));
      }
      section.appendChild(link);
    });
    dom.nav.appendChild(section);
  });

  if (!dom.nav.children.length) {
    dom.nav.appendChild(el('p', { class: 'small muted', style: { padding: '0.75rem' }, text: t('auth.needLogin') }));
  }
}

/* ------------------------------- User menu -------------------------------- */
function paintIdentity() {
  const user = auth.currentUser();
  const isPreview = Boolean(user && user.isPreview);
  dom.userName.textContent = user ? user.name : t('nav.guest');
  dom.userRole.textContent = user ? t(`role.${user.role}`) : t('role.guest');
  dom.userAvatar.textContent = user && user.name
    ? String(user.name).trim().split(/\s+/).slice(0, 2).map((part) => part[0]).join('')
    : '؟';
  dom.menuLogin.hidden = Boolean(user);
  dom.menuLogout.hidden = !user;

  if (isPreview) {
    dom.previewBanner.hidden = false;
    dom.previewBannerText.textContent = t('preview.banner', { role: t(`role.${user.role}`) });
  } else {
    dom.previewBanner.hidden = true;
  }
  dom.notifDot.hidden = store.unreadNotifications === 0;
}

/* ------------------------------ Quick search ------------------------------ */
function openQuickSearch() {
  const user = auth.currentUser();
  const available = PAGES.filter((page) => canAccessPage(user, page.id));
  const input = el('input', {
    class: 'input', type: 'search', placeholder: t('search.placeholder'),
    'aria-label': t('search.title'), autofocus: true
  });
  const list = el('div', { class: 'list-rows', role: 'listbox', 'aria-label': t('search.title') });
  const hint = el('p', { class: 'small muted', style: { margin: '0.5rem 0 0' }, text: t('search.navHint') });

  let results = available.slice();
  let cursor = 0;

  function paint() {
    clear(list);
    if (!results.length) {
      list.appendChild(el('p', { class: 'empty__text', text: t('search.empty') }));
      return;
    }
    results.forEach((page, index) => {
      const row = el('a', {
        class: 'list-row',
        href: `#/${page.id}`,
        role: 'option',
        'aria-selected': index === cursor ? 'true' : 'false',
        style: { padding: '0.6rem 0.5rem', borderRadius: '8px', textDecoration: 'none', background: index === cursor ? 'var(--gold-tint)' : 'transparent' }
      },
        el('span', { class: 'nav-item__ico', html: icon(page.icon) }),
        el('span', { class: 'list-row__main' }, el('span', { class: 'list-row__title', text: t(page.titleKey) })),
        el('span', { class: 'badge', text: t(NAV_GROUPS.find((g) => g.id === page.group) ? `group.${page.group}` : 'group.public') })
      );
      row.addEventListener('click', () => modal.close());
      list.appendChild(row);
    });
  }

  const modal = openModal({
    title: t('search.title'),
    body: el('div', {}, input, el('div', { style: { marginTop: '0.75rem' } }, list), hint)
  });

  input.addEventListener('input', debounce(() => {
    const query = input.value.trim().toLowerCase();
    results = available.filter((page) => t(page.titleKey).toLowerCase().includes(query));
    cursor = 0;
    paint();
  }, 120));

  input.addEventListener('keydown', (event) => {
    if (event.key === 'ArrowDown') { event.preventDefault(); cursor = Math.min(cursor + 1, results.length - 1); paint(); }
    else if (event.key === 'ArrowUp') { event.preventDefault(); cursor = Math.max(cursor - 1, 0); paint(); }
    else if (event.key === 'Enter' && results[cursor]) { modal.close(); navigate(results[cursor].id); }
  });

  paint();
}

/* ------------------------------- Shell wiring ----------------------------- */
function closeSidebar() {
  dom.sidebar.classList.remove('is-open');
  dom.scrim.hidden = true;
  dom.menuToggle.setAttribute('aria-expanded', 'false');
}

function wireShell() {
  dom.menuToggle.addEventListener('click', () => {
    const open = dom.sidebar.classList.toggle('is-open');
    dom.scrim.hidden = !open;
    dom.menuToggle.setAttribute('aria-expanded', open ? 'true' : 'false');
  });
  dom.scrim.addEventListener('click', closeSidebar);

  dom.langToggle.addEventListener('click', () => {
    store.toggleLang();
  });

  dom.themeToggle.addEventListener('click', () => {
    store.toggleTheme();
  });

  dom.userMenuBtn.addEventListener('click', () => {
    const expanded = dom.userMenuBtn.getAttribute('aria-expanded') === 'true';
    dom.userMenuBtn.setAttribute('aria-expanded', expanded ? 'false' : 'true');
    dom.userMenuPop.hidden = expanded;
  });
  document.addEventListener('click', (event) => {
    if (!dom.userMenuBtn.contains(event.target) && !dom.userMenuPop.contains(event.target)) {
      dom.userMenuBtn.setAttribute('aria-expanded', 'false');
      dom.userMenuPop.hidden = true;
    }
  });

  dom.menuLogout.addEventListener('click', async () => {
    dom.userMenuPop.hidden = true;
    const confirmed = await confirmDialog({
      title: t('confirm.logoutTitle'),
      body: t('confirm.logoutBody'),
      confirmLabel: t('nav.logout')
    });
    if (!confirmed) return;
    auth.signOut();
    toast(t('toast.loggedOut'), 'ok');
    navigate('home');
  });

  dom.quickSearchBtn.addEventListener('click', openQuickSearch);
  document.addEventListener('keydown', (event) => {
    if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === 'k') {
      event.preventDefault();
      openQuickSearch();
    }
  });

  dom.previewBannerExit.addEventListener('click', () => {
    auth.stopPreview();
    toast(t('toast.loggedOut'), 'info');
    navigate('home');
  });

  dom.nav.addEventListener('click', (event) => {
    const link = event.target.closest('a.nav-item');
    if (link && window.innerWidth <= 1080) closeSidebar();
  });

  dom.main.addEventListener('click', (event) => {
    const link = event.target.closest('a[href^="#/"]');
    if (link && window.innerWidth <= 1080) closeSidebar();
  });
}

/* ----------------------------- Language & theme --------------------------- */
function onLanguageChange() {
  setLang(store.lang);
  dom.langToggle.querySelector('.pill-btn__label').textContent = t('nav.langSwitch');
  document.documentElement.setAttribute('dir', store.lang === 'ar' ? 'rtl' : 'ltr');
  applyStatic(document);
  buildNav();
  paintIdentity();
  renderRoute();
}

function onThemeChange() {
  dom.themeToggle.setAttribute('aria-label', t('nav.toggleTheme'));
}

/* -------------------------------- Bootstrap ------------------------------- */
async function boot() {
  cacheDom();
  store.init();
  setLang(store.lang);

  if (store.prefs.fontSize === 'large') document.documentElement.style.fontSize = '18px';
  dom.footerYear.textContent = String(new Date().getFullYear());
  dom.langToggle.querySelector('.pill-btn__label').textContent = t('nav.langSwitch');
  applyStatic(document);
  buildNav();
  paintIdentity();
  wireShell();

  store.subscribe((reason) => {
    if (reason === 'lang') onLanguageChange();
    if (reason === 'theme') onThemeChange();
    if (reason === 'session') { buildNav(); paintIdentity(); }
    if (reason === 'unread') { buildNav(); paintIdentity(); }
  });

  await initRouter({
    mount: dom.view,
    onAfterRender: (id) => {
      buildNav();
      paintIdentity();
      const active = dom.nav.querySelector(`[data-page-id="${id}"]`);
      if (active) active.scrollIntoView({ block: 'nearest' });
      window.scrollTo({ top: 0, behavior: 'instant' in window ? 'instant' : 'auto' });
      dom.main.focus({ preventScroll: true });
    }
  });

  dom.app.hidden = false;
  if (dom.boot) dom.boot.remove();

  if (auth.isPreview()) toast(t('toast.previewOnly'), 'info');
}

if (document.readyState === 'loading') {
  document.addEventListener('DOMContentLoaded', boot);
} else {
  boot();
}
