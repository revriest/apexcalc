/* CalcQI shared client-side enhancements.
 *  - Registers the service worker (enables install-to-home-screen + offline fallback)
 *  - Injects a reserved, inert ad slot so an ad network can be enabled later
 *    without touching 35 pages or retrofitting safe-area layout.
 *
 * The site is ad-free while AD_CONFIG.enabled is false: the slot stays hidden
 * and no third-party ad script is loaded.
 */
(function () {
  'use strict';

  var AD_CONFIG = {
    enabled: false,              // flip to true once an ad network is approved
    slotId: 'calcqi-ad-slot',
    label: 'Advertisement'
  };

  function injectAdStyles() {
    if (document.getElementById('calcqi-ad-styles')) return;
    var style = document.createElement('style');
    style.id = 'calcqi-ad-styles';
    style.textContent = [
      '.ad-slot{',
      '  display:block;margin:0 auto;padding:0.5rem 0.75rem calc(0.5rem + env(safe-area-inset-bottom, 0px));',
      '  max-width:1100px;text-align:center;',
      '  background:var(--bg-surface,#10141c);border-top:1px solid var(--border-subtle,#20262f);',
      '}',
      '.ad-slot[hidden]{display:none;}'
    ].join('');
    document.head.appendChild(style);
  }

  function injectAdSlot() {
    if (document.getElementById(AD_CONFIG.slotId)) return;
    var footer = document.querySelector('.app-footer');
    if (!footer || !footer.parentNode) return;
    var slot = document.createElement('aside');
    slot.id = AD_CONFIG.slotId;
    slot.className = 'ad-slot';
    slot.setAttribute('aria-label', AD_CONFIG.label);
    slot.hidden = !AD_CONFIG.enabled;
    footer.parentNode.insertBefore(slot, footer);
  }

  function registerServiceWorker() {
    if (!('serviceWorker' in navigator)) return;
    if (location.protocol !== 'https:' && location.hostname !== 'localhost' && location.hostname !== '127.0.0.1') return;
    window.addEventListener('load', function () {
      navigator.serviceWorker.register('/sw.js').catch(function () { /* non-fatal */ });
    });
  }

  function init() {
    injectAdStyles();
    injectAdSlot();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
  registerServiceWorker();
})();
