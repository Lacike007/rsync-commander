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
  // Náhľady: klik zväčší obrázok v okne nad stránkou. Bez skriptu (alebo bez <dialog>) odkaz otvorí samotný obrázok.
  if (typeof HTMLDialogElement === "function") {
    document.querySelectorAll(".thumbs a").forEach(function (link) {
      link.addEventListener("click", function (event) {
        if (event.ctrlKey || event.metaKey || event.shiftKey) return;
        event.preventDefault();
        var dialog = document.createElement("dialog");
        dialog.className = "zoom";
        var close = document.createElement("button");
        close.type = "button";
        close.textContent = link.dataset.close;
        var image = document.createElement("img");
        image.src = link.href;
        image.alt = link.querySelector("img").alt;
        dialog.append(close, image);
        dialog.addEventListener("click", function () { dialog.close(); });
        dialog.addEventListener("close", function () { dialog.remove(); });
        document.body.append(dialog);
        dialog.showModal();
      });
    });
  }
})();
