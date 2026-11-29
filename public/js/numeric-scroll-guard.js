/* Scrolling must never step a focused numeric field, including dynamic dialogs. */
(() => {
  'use strict';
  if (window.wmsNumericScrollGuard) return;
  window.wmsNumericScrollGuard = true;
  document.addEventListener('wheel', event => {
    const input = event.target;
    if (input instanceof HTMLInputElement && input.type === 'number' && document.activeElement === input) {
      // Remove the number control's wheel default while retaining native page/modal scrolling.
      input.blur();
    }
  }, { capture: true, passive: true });
})();
