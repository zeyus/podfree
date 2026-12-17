// Starts the app and drives the loading screen in index.html.
{{flutter_js}}
{{flutter_build_config}}

(() => {
  const screen = document.getElementById('loading');
  const bar = screen.querySelector('progress');
  const status = screen.querySelector('p');
  const step = (percent, text) => {
    bar.value = percent;
    status.textContent = text;
  };
  const fail = (e) => {
    console.error(e);
    screen.classList.add('failed');
    status.textContent =
      'Podfree couldn\'t start. Check your connection and reload the page.';
  };

  addEventListener('flutter-first-frame', () => {
    bar.value = 100;
    screen.classList.add('done');
    setTimeout(() => screen.remove(), 300);
  });

  step(15, 'Loading the app…');
  // Reports a failed download of the app itself, which the loader doesn't.
  addEventListener(
    'error',
    (e) => {
      if (e.target?.tagName === 'SCRIPT') fail(e);
    },
    true,
  );
  _flutter.loader
    .load({
      config: {
        // WebAssembly wherever it runs, not only in Chromium (Flutter's
        // default). Browsers without it get the JavaScript version.
        wasmAllowList: { blink: true, gecko: true, webkit: true },
        // More threads need a cross-origin isolated page, which couldn't play
        // episodes from most podcast hosts.
        forceSingleThreadedSkwasm: true,
      },
      onEntrypointLoaded: async (engine) => {
        try {
          step(55, 'Loading the app…');
          const app = await engine.initializeEngine();
          step(85, 'Opening your podcasts…');
          await app.runApp();
        } catch (e) {
          fail(e);
        }
      },
    })
    .catch(fail);
})();
