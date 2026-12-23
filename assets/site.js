// Rsync Commander – project page: marks the visitor's system in Download and copies install commands.
(function () {
  "use strict";
  var ua = (navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform || navigator.userAgent || "";
  // iPad v režime počítača sa hlási ako Mac – prezradí ho dotyková obrazovka.
  var os = /mac/i.test(ua) && !/iphone|ipad/i.test(navigator.userAgent) && !(navigator.maxTouchPoints > 1) ? "macos"
         : /win/i.test(ua) ? "windows"
         : /linux|x11/i.test(ua) && !/android/i.test(navigator.userAgent) ? "linux" : null;
  if (os) {
    var box = document.getElementById("dl-" + os);
    if (box) box.classList.add("mine");
    var hero = document.getElementById("hero-download");
    if (hero && hero.dataset[os]) {
      hero.textContent = hero.dataset[os];
      hero.href = hero.dataset[os + "Href"];
    }
  }
  // Windows na ARM: veľké tlačidlo vo vrchu ponúkne natívnu ARM64 verziu (obe sú aj v zozname nižšie).
  // Prehliadač sa hlási ako Windows aj na ARM; architektúru povie len userAgentData (Chromium).
  if (os === "windows" && navigator.userAgentData && navigator.userAgentData.getHighEntropyValues) {
    navigator.userAgentData.getHighEntropyValues(["architecture"]).then(function (values) {
      var hero = document.getElementById("hero-download");
      if (values && values.architecture === "arm" && hero) hero.href = hero.href.replace("windows-x64-setup", "windows-arm64-setup");
    }).catch(function () {});
  }
  document.querySelectorAll(".cmd").forEach(function (block) {
    var button = block.querySelector("button");
    var pre = block.querySelector("pre");
    if (!button || !pre || !navigator.clipboard) { if (button) button.hidden = true; return; }
    button.addEventListener("click", function () {
      navigator.clipboard.writeText(pre.textContent.trim()).then(function () {
        var label = button.textContent;
        button.textContent = button.dataset.copied;
        button.setAttribute("data-done", "");
        setTimeout(function () { button.textContent = label; button.removeAttribute("data-done"); }, 1800);
      }).catch(function () {
        // Prehliadač kopírovanie nepovolil: aspoň označíme text, nech sa dá skopírovať ručne.
        var range = document.createRange();
        range.selectNodeContents(pre);
        var selection = window.getSelection();
        selection.removeAllRanges();
        selection.addRange(range);
      });
    });
  });
  // Náhľady: klik zväčší obrázok v okne nad stránkou; ďalej sa ide šípkami (na obrazovke, na klávesnici) alebo potiahnutím prsta.
  // Bez skriptu (alebo bez <dialog>) odkaz otvorí samotný obrázok.
  if (typeof HTMLDialogElement === "function") {
    var links = Array.prototype.slice.call(document.querySelectorAll(".thumbs a"));
    var words = { sk: ["Predchádzajúci obrázok", "Ďalší obrázok"], cs: ["Předchozí obrázek", "Další obrázek"],
                  pl: ["Poprzedni obraz", "Następny obraz"], fr: ["Image précédente", "Image suivante"],
                  es: ["Imagen anterior", "Imagen siguiente"], en: ["Previous picture", "Next picture"] };
    var labels = words[document.documentElement.lang.slice(0, 2)] || words.en;
    var make = function (tag, name, text) {
      var element = document.createElement(tag);
      if (tag === "button") element.type = "button";
      element.className = name;
      if (text) element.textContent = text;
      return element;
    };
    var open = function (index) {
      var dialog = make("dialog", "zoom");
      var close = make("button", "close", links[index].dataset.close);
      var back = make("button", "step back", "\u2039");
      var next = make("button", "step next", "\u203a");
      var image = make("img", "");
      var caption = make("p", "caption");
      back.setAttribute("aria-label", labels[0]);
      next.setAttribute("aria-label", labels[1]);
      caption.setAttribute("aria-live", "polite");
      var show = function (to) {
        index = (to + links.length) % links.length;
        var figure = links[index].closest("figure");
        var text = figure && figure.querySelector("figcaption");
        image.src = links[index].href;
        image.alt = links[index].querySelector("img").alt;
        caption.textContent = (text ? text.textContent.trim() + " \u00b7 " : "") + (index + 1) + " / " + links.length;
        // Susedné obrázky vopred, nech sa pri šípke nečaká.
        [index + 1, index - 1].forEach(function (near) {
          new Image().src = links[(near + links.length) % links.length].href;
        });
      };
      back.addEventListener("click", function () { show(index - 1); });
      next.addEventListener("click", function () { show(index + 1); });
      image.addEventListener("click", function () { show(index + 1); });
      close.addEventListener("click", function () { dialog.close(); });
      // Klik mimo obrázka a tlačidiel okno zavrie.
      dialog.addEventListener("click", function (event) { if (event.target === dialog) dialog.close(); });
      dialog.addEventListener("keydown", function (event) {
        if (event.altKey || event.ctrlKey || event.metaKey) return;
        if (event.key === "ArrowLeft") show(index - 1);
        else if (event.key === "ArrowRight") show(index + 1);
        else return;
        event.preventDefault();
      });
      var startX = null, startY = 0;
      dialog.addEventListener("touchstart", function (event) {
        startX = event.touches.length === 1 ? event.touches[0].clientX : null;
        startY = event.touches[0].clientY;
      }, { passive: true });
      dialog.addEventListener("touchend", function (event) {
        if (startX === null) return;
        var x = event.changedTouches[0].clientX - startX, y = event.changedTouches[0].clientY - startY;
        startX = null;
        if (Math.abs(x) > 50 && Math.abs(x) > 2 * Math.abs(y)) show(index + (x < 0 ? 1 : -1));
      });
      dialog.addEventListener("close", function () {
        dialog.remove();
        // Späť na náhľad, pri ktorom sa skončilo.
        links[index].focus();
      });
      dialog.append(close, back, image, next, caption);
      document.body.append(dialog);
      show(index);
      dialog.showModal();
      next.focus();
    };
    links.forEach(function (link, index) {
      link.addEventListener("click", function (event) {
        if (event.ctrlKey || event.metaKey || event.shiftKey) return;
        event.preventDefault();
        open(index);
      });
    });
  }
})();
