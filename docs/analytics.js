/*
 * FloatSub website analytics — privacy-conscious, opt-in GA4.
 *
 * HOW TO CONNECT GA4
 * ------------------
 * 1. Create a GA4 property at https://analytics.google.com.
 * 2. Add a "Web" data stream for https://pengfanz.github.io/FloatSub/.
 * 3. Copy the Measurement ID (starts with "G-").
 * 4. Set the value of GA4_MEASUREMENT_ID below.
 * 5. Commit and push. No other changes are needed.
 *
 * HOW TO VERIFY
 * -------------
 * Open the site, accept analytics in the banner, then check GA4 Realtime
 * for a page_view event from /FloatSub/.
 *
 * PRIVACY
 * -------
 * - No requests are sent before the visitor opts in via the consent banner.
 * - Consent is stored in localStorage and can be withdrawn at any time.
 * - Withdrawing consent also deletes this site's Google Analytics cookies.
 * - Only page views and CTA click events are tracked. No app usage, audio,
 *   or content data is collected.
 */

const GA4_MEASUREMENT_ID = 'G-V8V8121V1X';  // FloatSub website stream

const CONSENT_KEY = 'floatsub_analytics_consent';

function getConsent() {
  return localStorage.getItem(CONSENT_KEY);
}

function setConsent(value) {
  localStorage.setItem(CONSENT_KEY, value);
}

function removeConsent() {
  localStorage.removeItem(CONSENT_KEY);
}

function deleteCookie(name) {
  const expired = name + '=; Max-Age=0; path=/';
  document.cookie = expired;
  document.cookie = expired + '; domain=' + location.hostname;
}

function removeAnalyticsCookies() {
  deleteCookie('_ga_' + GA4_MEASUREMENT_ID.slice(2));
  // _ga is shared by every GA4 site on this host, so keep it if another uses it
  if (!/(^|; )_ga_/.test(document.cookie)) deleteCookie('_ga');
}

function loadGtag() {
  if (!GA4_MEASUREMENT_ID || document.getElementById('gtag-script')) return;
  const s = document.createElement('script');
  s.id = 'gtag-script';
  s.async = true;
  s.src = 'https://www.googletagmanager.com/gtag/js?id=' + encodeURIComponent(GA4_MEASUREMENT_ID);
  document.head.appendChild(s);
  window.dataLayer = window.dataLayer || [];
  function gtag() { window.dataLayer.push(arguments); }
  window.gtag = gtag;
  gtag('js', new Date());
  gtag('config', GA4_MEASUREMENT_ID, { send_page_view: true });
}

function trackClick(label) {
  if (typeof window.gtag === 'function') {
    window.gtag('event', 'cta_click', { event_label: label });
  }
}

function showBanner() {
  const banner = document.getElementById('consent-banner');
  if (banner) banner.classList.add('visible');
}

function hideBanner() {
  const banner = document.getElementById('consent-banner');
  if (banner) banner.classList.remove('visible');
}

function handleAccept() {
  window['ga-disable-' + GA4_MEASUREMENT_ID] = false;
  setConsent('granted');
  hideBanner();
  loadGtag();
}

function handleDecline() {
  setConsent('denied');
  hideBanner();
}

function handleWithdraw() {
  window['ga-disable-' + GA4_MEASUREMENT_ID] = true;
  removeConsent();
  // Remove gtag script and dataLayer to stop further hits
  const s = document.getElementById('gtag-script');
  if (s) s.remove();
  window.dataLayer = [];
  window.gtag = undefined;
  removeAnalyticsCookies();
  showBanner();
}

// Initialise on DOMContentLoaded
document.addEventListener('DOMContentLoaded', function () {
  if (!/^G-[A-Z0-9]+$/.test(GA4_MEASUREMENT_ID)) return;
  document.getElementById('analytics-controls').hidden = false;
  var consent = getConsent();
  if (consent === 'granted') {
    loadGtag();
  } else if (consent !== 'denied') {
    showBanner();
  }

  // Wire up banner buttons
  var acceptBtn = document.getElementById('consent-accept');
  var declineBtn = document.getElementById('consent-decline');
  if (acceptBtn) acceptBtn.addEventListener('click', handleAccept);
  if (declineBtn) declineBtn.addEventListener('click', handleDecline);

  // Wire up withdraw link in footer
  var withdrawLink = document.getElementById('withdraw-consent');
  if (withdrawLink) {
    withdrawLink.addEventListener('click', function (e) {
      e.preventDefault();
      handleWithdraw();
    });
  }

  // Track CTA clicks
  document.querySelectorAll('[data-track]').forEach(function (el) {
    el.addEventListener('click', function () {
      trackClick(el.getAttribute('data-track'));
    });
  });
});
