<script>
  // Language switcher flyout: click to toggle (desktop hover handled in CSS),
  // click outside to close.
  document.querySelectorAll('.site-lang-switcher').forEach(switcher => {
    const button = switcher.querySelector('.lang-button');
    button.addEventListener('click', event => {
      event.stopPropagation();
      const open = switcher.classList.toggle('open');
      button.setAttribute('aria-expanded', String(open));
    });
    document.addEventListener('click', () => {
      switcher.classList.remove('open');
      button.setAttribute('aria-expanded', 'false');
    });
  });
</script>
