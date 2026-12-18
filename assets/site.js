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
})();
