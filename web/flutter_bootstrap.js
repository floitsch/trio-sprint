{{flutter_js}}
{{flutter_build_config}}

(() => {
  // Flutter observes the host size instead of measuring the full page on iOS.
  const hostElement = document.getElementById('trio-app');
  const viewport = window.visualViewport;
  function fitVisibleHeight() {
    // Let browser zoom magnify the board without fitting it back into view.
    const height = viewport && Math.abs(viewport.scale - 1) < 0.01
      ? Math.floor(viewport.height)
      : 0;
    hostElement.style.maxHeight = height > 0 ? `${height}px` : '';
  }
  viewport?.addEventListener('resize', fitVisibleHeight);
  window.addEventListener('resize', fitVisibleHeight);
  fitVisibleHeight();

  // Let install.js register the app's offline worker and handle updates.
  _flutter.loader.load({config: {hostElement}});
})();
