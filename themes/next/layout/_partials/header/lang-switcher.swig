{# Site language switcher (flyout, VitePress-style): shown only when the
   counterpart page exists (page.lang_toggles is computed in scripts/i18n-posts.js) #}
{%- if theme.language_switcher and page.lang_toggles and page.lang_toggles.length %}
  <div class="site-lang-switcher">
    <button type="button" class="lang-button" aria-haspopup="true" aria-expanded="false" aria-label="{{ __('accessibility.lang_switcher') }}">
      <i class="fa fa-language"></i>
      <i class="fa fa-angle-down lang-chevron"></i>
    </button>
    <div class="lang-menu">
      <p class="lang-menu-title">{{ language_name(page.lang) }}</p>
      {%- for toggle in page.lang_toggles %}
        <a class="lang-menu-link" href="{{ toggle.url }}" rel="section">{{ language_name(toggle.lang) }}</a>
      {%- endfor %}
    </div>
  </div>
{%- endif %}
