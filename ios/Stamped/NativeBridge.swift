import Foundation

/// JavaScript injected before the page's own scripts run. It swaps a few web
/// APIs for native versions so the unchanged web app behaves like an iPhone app:
/// - bundled fonts (works offline; Google Fonts requests are blocked natively)
/// - navigator.share / canShare → the iOS share sheet (Save to Files, Photos, AirDrop…)
/// - navigator.vibrate → real haptics
/// - navigator.geolocation → Core Location (one permission prompt, not two)
/// - theme colour → status bar and background
/// - navigator.standalone = true, so the app uses its fixed home-screen layout
/// - window.StampedNative: location with real town names, automatic on-device backup
enum NativeBridge {
    static var script: String {
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "1.0"
        return source.replacingOccurrences(of: "__VERSION__", with: version)
    }

    private static let source = #"""
    (() => {
      const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.stamped;
      if (!handler) return;
      const call = (msg) => handler.postMessage(msg);

      try { Object.defineProperty(navigator, 'standalone', { get: () => true, configurable: true }); } catch (e) {}

      // Native features the page checks for (see "iPhone app" in index.html).
      window.StampedNative = {
        isApp: true,
        version: '__VERSION__',
        locate: (opts = {}) => call({ type: 'locate', prompt: opts.prompt !== false }),
        haptic: (style, intensity) => call({ type: 'haptic', style: style || 'soft', intensity: intensity == null ? 1 : intensity }),
        autosave: (text, stamps) => call({ type: 'autosave', text, stamps: stamps || 0 }),
        autosaveInfo: () => call({ type: 'autosaveInfo' }),
        cloudInfo: () => call({ type: 'cloudInfo' }),
        syncNow: () => call({ type: 'syncNow' }),
        widgetUpdate: (snapshot, images) => call({ type: 'widgetUpdate', snapshot, images }),
        plusInfo: () => call({ type: 'plusInfo' }),
        buyPlus: (id) => call({ type: 'buyPlus', id }),
        restorePlus: () => call({ type: 'restorePlus' }),
        managePlus: () => call({ type: 'managePlus' }),
        photoTrips: (home, deep) => call(Object.assign({ type: 'photoTrips', deep: !!deep }, home ? { homeLat: home.lat, homeLon: home.lon } : {})),
        photoAccess: () => call({ type: 'photoAccess' }),
        photoImage: (id, max) => call({ type: 'photoImage', id, max: max || 1400 }),
        readAutosave: () => call({ type: 'readAutosave' })
      };

      const fontCSS = `
        @font-face{font-family:'Inter';src:url('Inter.woff') format('woff');font-weight:100 900;font-style:normal;font-display:block}
        @font-face{font-family:'Sora';src:url('Sora.woff') format('woff');font-weight:100 800;font-display:block}
        @font-face{font-family:'Space Grotesk';src:url('SpaceGrotesk.woff') format('woff');font-weight:300 700;font-display:block}
        @font-face{font-family:'DM Serif Display';src:url('DMSerifDisplay.woff') format('woff');font-weight:400;font-display:block}
        @font-face{font-family:'DM Mono';src:url('DMMono-Regular.woff') format('woff');font-weight:400;font-display:block}
        @font-face{font-family:'DM Mono';src:url('DMMono-Medium.woff') format('woff');font-weight:500;font-display:block}
        @font-face{font-family:'Courier Prime';src:url('CourierPrime-Regular.woff') format('woff');font-weight:400;font-display:block}
        @font-face{font-family:'Courier Prime';src:url('CourierPrime-Bold.woff') format('woff');font-weight:700;font-display:block}
        @font-face{font-family:'Special Elite';src:url('SpecialElite.woff') format('woff');font-weight:400;font-display:block}
        @font-face{font-family:'Bricolage Grotesque';src:url('BricolageGrotesque.woff2') format('woff2');font-weight:200 800;font-display:block}
        @font-face{font-family:'Space Mono';src:url('SpaceMono-Regular.woff') format('woff');font-weight:400;font-display:block}
        @font-face{font-family:'Space Mono';src:url('SpaceMono-Bold.woff') format('woff');font-weight:700;font-display:block}
        @font-face{font-family:'Caveat';src:url('Caveat-Bold.woff') format('woff');font-weight:400 700;font-display:block}
        @font-face{font-family:'Pacifico';src:url('Pacifico.woff') format('woff');font-weight:400;font-display:block}
        @font-face{font-family:'Silkscreen';src:url('Silkscreen-Regular.woff') format('woff');font-weight:400;font-display:block}
        @font-face{font-family:'Silkscreen';src:url('Silkscreen-Bold.woff') format('woff');font-weight:700;font-display:block}
        @font-face{font-family:'IM Fell English';src:url('IMFellEnglish.woff') format('woff');font-weight:400;font-style:normal;font-display:block}
        @font-face{font-family:'IM Fell English';src:url('IMFellEnglish-Italic.woff') format('woff');font-weight:400;font-style:italic;font-display:block}
        html{-webkit-touch-callout:none}
      `;
      const addFonts = () => {
        if (document.getElementById('native-fonts')) return;
        const style = document.createElement('style');
        style.id = 'native-fonts';
        style.textContent = fontCSS;
        (document.head || document.documentElement).appendChild(style);
      };
      if (document.documentElement) addFonts(); else document.addEventListener('readystatechange', addFonts, { once: true });

      navigator.vibrate = (pattern) => {
        const ms = Array.isArray(pattern) ? (+pattern[0] || 0) : (+pattern || 0);
        if (ms > 0) call({ type: 'haptic', ms }).catch(() => {});
        return true;
      };

      const toBase64 = (blob) => new Promise((resolve, reject) => {
        const reader = new FileReader();
        reader.onload = () => resolve(String(reader.result).split(',')[1] || '');
        reader.onerror = () => reject(reader.error);
        reader.readAsDataURL(blob);
      });
      navigator.canShare = (data) => !!data && !!(data.files || data.url || data.text || data.title);
      navigator.share = async (data = {}) => {
        const files = [];
        for (const f of (data.files || [])) files.push({ name: f.name || 'file', type: f.type || '', data: await toBase64(f) });
        try {
          await call({ type: 'share', title: data.title || '', text: data.text || '', url: data.url || '', files });
        } catch (e) {
          const message = String((e && e.message) || e);
          if (message.includes('AbortError')) throw new DOMException('Share cancelled', 'AbortError');
          throw new DOMException(message, 'NotAllowedError');
        }
      };

      const geolocation = {
        getCurrentPosition(success, failure) {
          call({ type: 'locate', prompt: true }).then((p) => {
            if (success) success({ coords: { latitude: p.lat, longitude: p.lon, accuracy: p.acc, altitude: null, altitudeAccuracy: null, heading: null, speed: null }, timestamp: Date.now() });
          }).catch((e) => {
            const message = String((e && e.message) || e);
            if (failure) failure({ code: message.includes('denied') ? 1 : 2, message, PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 });
          });
        },
        watchPosition(success, failure) { this.getCurrentPosition(success, failure); return 1; },
        clearWatch() {}
      };
      try { Object.defineProperty(navigator, 'geolocation', { get: () => geolocation, configurable: true }); } catch (e) {}

      const sendTheme = () => {
        const meta = document.querySelector('meta[name=theme-color]');
        if (meta && meta.content) call({ type: 'theme', color: meta.content }).catch(() => {});
      };
      document.addEventListener('DOMContentLoaded', () => {
        const viewport = document.querySelector('meta[name=viewport]');
        if (viewport && !/user-scalable/.test(viewport.content)) viewport.content += ', maximum-scale=1, user-scalable=no';
        sendTheme();
        const meta = document.querySelector('meta[name=theme-color]');
        if (meta) new MutationObserver(sendTheme).observe(meta, { attributes: true, attributeFilter: ['content'] });
      });
    })();
    """#
}
