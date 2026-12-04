import ace from 'ace-builds';

import { Controller } from '@hotwired/stimulus'
import { aceTheme } from 'preview_controllers/ace_theme'

export default class extends Controller {
  connect() {
    ace.config.set('basePath', '/ace/');
    var editor = ace.edit("editor");
    editor.setTheme(aceTheme());
    editor.session.setMode("ace/mode/xml");
    // MODS lines run well past 80 columns, so the print margin marks no limit
    // anyone works to. The load preview's viewer leaves it off too.
    editor.setShowPrintMargin(false);
    // Ace types into a hidden textarea of its own, which is what a screen
    // reader lands on; without a name it is announced as a bare "edit text".
    editor.textInput.getElement().setAttribute('aria-label', document.getElementById('editor').dataset.label || 'MODS XML');

    // Opening another record reloads the page and drops the buffer, so the
    // record picker asks first once there is an edit to lose. A repair's
    // setValue counts as an edit too: it is not saved until Save.
    const picker = document.getElementById('xml_format_picker');
    if (picker) {
      editor.getSession().on('change', () => {
        picker.dataset.turboConfirm = 'Your changes to this record are not saved. Opening another record discards them.';
        picker.dataset.turboConfirmTitle = 'Discard unsaved changes?';
        picker.dataset.turboConfirmButton = 'Discard and open';
      });
    }

    // Sync the editor's current content into the hidden raw_xml field at
    // form-submit time. Single source of truth — doesn't matter whether
    // the user typed, undid, or just clicked Validate without touching
    // the editor; the hidden field always reflects what's in the editor
    // at the moment the form submits.
    const form = document.getElementById('raw_xml_form');
    if (form) {
      form.addEventListener('submit', () => {
        document.getElementById("raw_xml").value = editor.getSession().getValue().trim();
      });
    }

    // Word wrap, off until asked for. Reached by id like the form and the
    // Validate button below, because this controller is mounted on the preview
    // pane and the checkbox lives in the editor's column. Nothing resets it: no
    // turbo-stream on this page replaces the editor column, so the choice
    // survives a Validate and a repair.
    const wrapToggle = document.getElementById('toggle_word_wrap');
    if (wrapToggle) {
      wrapToggle.addEventListener('change', () => {
        editor.getSession().setUseWrapMode(wrapToggle.checked);
      });
    }

    // Fade the loading-state spinner in when Validate is clicked. The
    // turbo_stream response template handles fading it back out.
    const validateBtn = document.getElementById('validate_button');
    if (validateBtn) {
      validateBtn.addEventListener('click', () => {
        document.querySelectorAll(".loading-state").forEach((el) => {
          el.style.visibility = "visible";
          el.style.opacity = "0";
          el.style.transition = "opacity 500ms";
          requestAnimationFrame(() => { el.style.opacity = "1"; });
        });
      });
    }
  }
}
