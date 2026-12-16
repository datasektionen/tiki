// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html";
// Establish Phoenix Socket and LiveView configuration.
import { Socket } from "phoenix";
import { LiveSocket } from "phoenix_live_view";
import topbar from "../vendor/topbar";
import { InitCheckout } from "./checkout";
import { InitSorting } from "./sortable";
import Scanner from "./scanner";
import { hooks as colocated } from "phoenix-colocated/tiki";

let Hooks = {
  InitCheckout: InitCheckout,
  Scanner: Scanner,
  InitSorting: InitSorting,
  ...colocated,
};

let Uploaders = {};

// S3 live uploads
Uploaders.S3 = function (entries, onViewError) {
  entries.forEach((entry) => {
    let formData = new FormData();
    let { url, fields } = entry.meta;

    Object.entries(fields).forEach(([key, val]) => formData.append(key, val));
    formData.append("file", entry.file);

    let xhr = new XMLHttpRequest();
    onViewError(() => xhr.abort());
    xhr.onload = () =>
      xhr.status === 204 ? entry.progress(100) : entry.error();
    xhr.onerror = () => entry.error();

    xhr.upload.addEventListener("progress", (event) => {
      if (event.lengthComputable) {
        let percent = Math.round((event.loaded / event.total) * 100);
        if (percent < 100) {
          entry.progress(percent);
        }
      }
    });

    xhr.open("POST", url, true);
    xhr.send(formData);
  });
};

let csrfToken = document
  .querySelector("meta[name='csrf-token']")
  .getAttribute("content");

let liveSocket = new LiveSocket("/live", Socket, {
  params: { _csrf_token: csrfToken },
  hooks: Hooks,
  uploaders: Uploaders,
});

// Show progress bar on live navigation and form submits
topbar.config({ barColors: { 0: "#29d" }, shadowColor: "rgba(0, 0, 0, .3)" });
window.addEventListener("phx:page-loading-start", (_info) => topbar.show(300));
window.addEventListener("phx:page-loading-stop", (_info) => topbar.hide());

// connect if there are any LiveViews on the page
liveSocket.connect();

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket;

// Allows to execute JS commands from the server
window.addEventListener("phx:js-exec", ({ detail }) => {
  document.querySelectorAll(detail.to).forEach((el) => {
    liveSocket.execJS(el, el.getAttribute(detail.attr));
  });
});

// Ticks the form's checkboxes named `detail.name` with one of `detail.values`,
// or unticks them if they are all ticked, then lets the form's phx-change know.
// Used by the ticket type picker to (de)select a whole batch.
window.addEventListener("tiki:toggle-checkboxes", ({ target, detail }) => {
  const boxes = [...target.form.elements].filter(
    (el) =>
      el.type === "checkbox" &&
      el.name === detail.name &&
      detail.values.includes(el.value),
  );
  if (boxes.length === 0) return;

  const checked = !boxes.every((box) => box.checked);
  boxes.forEach((box) => (box.checked = checked));
  boxes[0].dispatchEvent(new Event("input", { bubbles: true }));
});

// Set dark/light mode
function applyColorMode(mode) {
  document.documentElement.classList.toggle("dark", mode === "dark");
}

window
  .matchMedia("(prefers-color-scheme: dark)")
  .addEventListener("change", (event) => {
    if (!("theme" in localStorage)) {
      applyColorMode(event.matches ? "dark" : "light");
    }
  });

applyColorMode(
  window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light",
);
